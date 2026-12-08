-- OmniCampus messaging delivery service: a SEPARATE database from the university backend.
-- It stores ONLY ciphertext envelopes, public key material and minimal routing/authorisation data.
-- There is deliberately no column anywhere that could hold message plaintext, and no private keys.
-- The delivery service connects with role msg_service and sets msg.user_id (from a verified JWT) per request.

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'msg_service') then create role msg_service nologin; end if;
end $$;
create schema if not exists msg;
grant usage on schema msg to msg_service;

-- Each device has its own identity (public parts only).
create table msg.devices (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null,                      -- opaque id from the university backend
  registration_id integer not null,
  identity_public_key bytea not null,         -- PUBLIC key only
  signed_prekey_id integer not null, signed_prekey_public bytea not null, signed_prekey_signature bytea not null,
  created_at timestamptz not null default now(),
  revoked_at timestamptz
);
create index on msg.devices (user_id) where revoked_at is null;
create table msg.one_time_prekeys (
  device_id uuid not null references msg.devices on delete cascade,
  key_id integer not null, public_key bytea not null,
  primary key (device_id, key_id)
);

-- Conversation membership mirrored from the university backend by a signed server-to-server call.
create table msg.conversations (
  id uuid primary key, kind text not null check (kind in ('direct','group')),
  created_at timestamptz not null default now()
);
create table msg.conversation_members (
  conversation_id uuid not null references msg.conversations on delete cascade,
  user_id uuid not null, removed_at timestamptz,
  primary key (conversation_id, user_id)
);

-- Encrypted envelope queue. Expiry is mandatory; delivered rows are deleted on acknowledgement.
create table msg.envelopes (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references msg.conversations on delete cascade,
  sender_user_id uuid not null, sender_device_id uuid not null references msg.devices,
  recipient_device_id uuid not null references msg.devices on delete cascade,
  ciphertext bytea not null check (octet_length(ciphertext) between 1 and 262144),
  enqueued_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '14 days',
  check (expires_at <= enqueued_at + interval '30 days')
);
create index on msg.envelopes (recipient_device_id, enqueued_at);
create index on msg.envelopes (expires_at);

-- Encrypted attachment blobs: the server only ever holds ciphertext; keys travel inside E2EE messages.
create table msg.attachment_blobs (
  id uuid primary key default gen_random_uuid(),
  uploader_user_id uuid not null, conversation_id uuid not null references msg.conversations on delete cascade,
  storage_path text not null, size_bytes bigint not null check (size_bytes between 1 and 26214400),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '30 days'
);

alter table msg.devices enable row level security;
alter table msg.one_time_prekeys enable row level security;
alter table msg.conversations enable row level security;
alter table msg.conversation_members enable row level security;
alter table msg.envelopes enable row level security;
alter table msg.attachment_blobs enable row level security;

create function msg.me() returns uuid language sql stable as
$$ select nullif(current_setting('msg.user_id', true), '')::uuid $$;
create function msg.is_active_member(p_conv uuid, p_user uuid) returns boolean
language sql stable security definer set search_path = msg, pg_temp as $$
  select exists (select 1 from msg.conversation_members m where m.conversation_id = p_conv and m.user_id = p_user and m.removed_at is null) $$;
create function msg.owns_device(p_device uuid) returns boolean
language sql stable security definer set search_path = msg, pg_temp as $$
  select exists (select 1 from msg.devices d where d.id = p_device and d.user_id = msg.me()) $$;

-- Public identity keys are needed by peers to start sessions, but only for people sharing a conversation.
create policy read_peer_devices on msg.devices for select to msg_service
  using (user_id = msg.me() or exists (select 1 from msg.conversation_members a join msg.conversation_members b
          on a.conversation_id = b.conversation_id and a.removed_at is null and b.removed_at is null
          where a.user_id = msg.me() and b.user_id = devices.user_id));
create policy register_own_device on msg.devices for insert to msg_service with check (user_id = msg.me());
create policy revoke_own_device on msg.devices for update to msg_service
  using (user_id = msg.me()) with check (user_id = msg.me());
create policy own_prekeys_write on msg.one_time_prekeys for insert to msg_service with check (msg.owns_device(device_id));
-- one-time prekeys are consumed via fetch_prekey_bundle(), never listed
create policy read_my_conversations on msg.conversations for select to msg_service using (msg.is_active_member(id, msg.me()));
create policy read_members on msg.conversation_members for select to msg_service using (msg.is_active_member(conversation_id, msg.me()));
create policy read_my_envelopes on msg.envelopes for select to msg_service using (msg.owns_device(recipient_device_id) and expires_at > now());
create policy ack_my_envelopes on msg.envelopes for delete to msg_service using (msg.owns_device(recipient_device_id));
create policy send_envelope on msg.envelopes for insert to msg_service
  with check (sender_user_id = msg.me() and msg.owns_device(sender_device_id)
              and msg.is_active_member(conversation_id, msg.me())
              and exists (select 1 from msg.devices rd where rd.id = recipient_device_id and rd.revoked_at is null
                          and msg.is_active_member(conversation_id, rd.user_id)));
create policy read_blob_meta on msg.attachment_blobs for select to msg_service
  using (msg.is_active_member(conversation_id, msg.me()) and expires_at > now());
create policy add_blob on msg.attachment_blobs for insert to msg_service
  with check (uploader_user_id = msg.me() and msg.is_active_member(conversation_id, msg.me()));

grant select, insert, update on msg.devices to msg_service;
grant select, insert on msg.one_time_prekeys to msg_service;
grant select on msg.conversations, msg.conversation_members to msg_service;
grant select, insert, delete on msg.envelopes to msg_service;
grant select, insert on msg.attachment_blobs to msg_service;

-- Atomically hand out one one-time prekey (each used at most once).
create function msg.fetch_prekey_bundle(p_device uuid) returns table (
  device_id uuid, registration_id int, identity_public_key bytea, signed_prekey_id int,
  signed_prekey_public bytea, signed_prekey_signature bytea, prekey_id int, prekey_public bytea)
language plpgsql security definer set search_path = msg, pg_temp as $$
declare v_dev msg.devices; v_pk msg.one_time_prekeys;
begin
  select * into v_dev from msg.devices d where d.id = p_device and d.revoked_at is null;
  if not found then raise exception 'unknown or revoked device' using errcode = 'P0002'; end if;
  if not exists (select 1 from msg.conversation_members a join msg.conversation_members b
       on a.conversation_id = b.conversation_id and a.removed_at is null and b.removed_at is null
       where a.user_id = msg.me() and b.user_id = v_dev.user_id) then
    raise exception 'no shared conversation' using errcode = '42501'; end if;
  delete from msg.one_time_prekeys where ctid = (select ctid from msg.one_time_prekeys p where p.device_id = p_device
       order by key_id limit 1 for update skip locked) returning * into v_pk;
  return query select v_dev.id, v_dev.registration_id, v_dev.identity_public_key, v_dev.signed_prekey_id,
    v_dev.signed_prekey_public, v_dev.signed_prekey_signature, v_pk.key_id, v_pk.public_key;
end $$;
grant execute on function msg.fetch_prekey_bundle(uuid) to msg_service;
grant execute on function msg.me() to msg_service;

-- Retention job (run by the service's scheduler under a privileged role).
create function msg.purge_expired() returns table (envelopes_deleted bigint, blobs_expired bigint)
language plpgsql security definer set search_path = msg, pg_temp as $$
declare a bigint; b bigint;
begin
  delete from msg.envelopes where expires_at <= now(); get diagnostics a = row_count;
  select count(*) into b from msg.attachment_blobs where expires_at <= now();
  -- blob rows are removed after the storage object is deleted by the service worker
  return query select a, b;
end $$;
revoke execute on function msg.purge_expired() from public;
