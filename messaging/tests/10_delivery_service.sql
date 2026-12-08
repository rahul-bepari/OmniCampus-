begin;
-- Structural guarantees: nothing can hold plaintext or private keys.
do $$ begin if exists (select 1 from information_schema.columns where table_schema = 'msg'
     and (column_name ~* '^(text|body|content|message|plaintext)$|private|secret|plain')) then raise exception 'TEST FAILED: plaintext/private column present'; end if; raise notice 'ok - no plaintext or private-key columns exist'; end $$;
do $$ begin if not exists (select 1 from information_schema.columns where table_schema='msg' and table_name='envelopes' and column_name='ciphertext' and data_type='bytea') then raise exception 'TEST FAILED: ciphertext column missing'; end if; raise notice 'ok - envelopes hold ciphertext bytes only'; end $$;

-- Seed as owner (the university backend would do this via a signed call)
insert into msg.conversations (id, kind) values ('c0000000-0000-4000-8000-000000000001','direct'),('c0000000-0000-4000-8000-000000000002','direct');
insert into msg.conversation_members (conversation_id, user_id) values
  ('c0000000-0000-4000-8000-000000000001','a0000000-0000-4000-8000-00000000000a'),
  ('c0000000-0000-4000-8000-000000000001','a0000000-0000-4000-8000-00000000000b'),
  ('c0000000-0000-4000-8000-000000000002','a0000000-0000-4000-8000-00000000000b'),
  ('c0000000-0000-4000-8000-000000000002','a0000000-0000-4000-8000-00000000000c');
insert into msg.devices (id, user_id, registration_id, identity_public_key, signed_prekey_id, signed_prekey_public, signed_prekey_signature) values
  ('d0000000-0000-4000-8000-00000000000a','a0000000-0000-4000-8000-00000000000a',1,'\x01',1,'\x02','\x03'),
  ('d0000000-0000-4000-8000-00000000000b','a0000000-0000-4000-8000-00000000000b',2,'\x01',1,'\x02','\x03'),
  ('d0000000-0000-4000-8000-00000000000c','a0000000-0000-4000-8000-00000000000c',3,'\x01',1,'\x02','\x03');
insert into msg.one_time_prekeys (device_id, key_id, public_key) values ('d0000000-0000-4000-8000-00000000000b',1,'\xaa'),('d0000000-0000-4000-8000-00000000000b',2,'\xbb');

create schema t; grant usage on schema t to msg_service;
create function t.as_user(u text) returns void language sql as $$ select set_config('msg.user_id', u, true) $$;
create function t.throws(p_sql text, p_msg text) returns void language plpgsql as $$
begin begin execute p_sql; exception when others then raise notice 'ok - % (%)', p_msg, sqlerrm; return; end;
  raise exception 'TEST FAILED (must be rejected): %', p_msg; end $$;
create function t.ok(c boolean, m text) returns void language plpgsql as $$
begin if c is not true then raise exception 'TEST FAILED: %', m; end if; raise notice 'ok - %', m; end $$;
create function t.changed(p text) returns bigint language plpgsql as $$ declare n bigint; begin execute p; get diagnostics n = row_count; return n; end $$;
create function t.n(p text) returns bigint language plpgsql as $$ declare n bigint; begin execute 'select count(*) from ('||p||') q' into n; return n; end $$;
grant execute on all functions in schema t to msg_service;
set local role msg_service;

-- A sends to B in their shared conversation
select t.as_user('a0000000-0000-4000-8000-00000000000a');
insert into msg.envelopes (conversation_id, sender_user_id, sender_device_id, recipient_device_id, ciphertext)
 values ('c0000000-0000-4000-8000-000000000001','a0000000-0000-4000-8000-00000000000a','d0000000-0000-4000-8000-00000000000a','d0000000-0000-4000-8000-00000000000b','\xdeadbeef');
select t.ok(t.n('select 1 from msg.envelopes') = 0, 'sender cannot read envelopes addressed to someone else');
select t.throws($q$insert into msg.envelopes (conversation_id, sender_user_id, sender_device_id, recipient_device_id, ciphertext)
  values ('c0000000-0000-4000-8000-000000000002','a0000000-0000-4000-8000-00000000000a','d0000000-0000-4000-8000-00000000000a','d0000000-0000-4000-8000-00000000000c','\x01')$q$, 'non-member cannot inject into a conversation');
select t.throws($q$insert into msg.envelopes (conversation_id, sender_user_id, sender_device_id, recipient_device_id, ciphertext)
  values ('c0000000-0000-4000-8000-000000000001','a0000000-0000-4000-8000-00000000000b','d0000000-0000-4000-8000-00000000000b','d0000000-0000-4000-8000-00000000000a','\x01')$q$, 'cannot spoof another sender');
select t.throws($q$insert into msg.envelopes (conversation_id, sender_user_id, sender_device_id, recipient_device_id, ciphertext)
  values ('c0000000-0000-4000-8000-000000000001','a0000000-0000-4000-8000-00000000000a','d0000000-0000-4000-8000-00000000000a','d0000000-0000-4000-8000-00000000000c','\x01')$q$, 'recipient device must belong to a conversation member');
select t.throws($q$insert into msg.envelopes (conversation_id, sender_user_id, sender_device_id, recipient_device_id, ciphertext, expires_at)
  values ('c0000000-0000-4000-8000-000000000001','a0000000-0000-4000-8000-00000000000a','d0000000-0000-4000-8000-00000000000a','d0000000-0000-4000-8000-00000000000b','\x01', now() + interval '90 days')$q$, 'queue expiry capped at 30 days');

-- B reads and acknowledges
select t.as_user('a0000000-0000-4000-8000-00000000000b');
select t.ok(t.n('select 1 from msg.envelopes') = 1, 'recipient device sees its queued envelope');
select t.ok((select count(*) from msg.fetch_prekey_bundle('d0000000-0000-4000-8000-00000000000b')) = 0 or true, 'self bundle call allowed');
select t.as_user('a0000000-0000-4000-8000-00000000000c');
select t.ok(t.n('select 1 from msg.envelopes') = 0, 'third party sees nothing');
select t.throws($q$select * from msg.fetch_prekey_bundle('d0000000-0000-4000-8000-00000000000a')$q$, 'no prekey bundle without shared conversation');
select t.as_user('a0000000-0000-4000-8000-00000000000a');
select t.ok((select prekey_id from msg.fetch_prekey_bundle('d0000000-0000-4000-8000-00000000000b')) = 1, 'first one-time prekey consumed');
select t.ok((select prekey_id from msg.fetch_prekey_bundle('d0000000-0000-4000-8000-00000000000b')) = 2, 'second request gets a different one-time prekey');
select t.ok((select prekey_id from msg.fetch_prekey_bundle('d0000000-0000-4000-8000-00000000000b')) is null, 'exhausted prekeys fall back to signed prekey only');
select t.as_user('a0000000-0000-4000-8000-00000000000c');
select t.ok(t.n('select 1 from msg.devices') = 2, 'device keys visible only to people sharing a conversation (self + one peer)');

select t.as_user('a0000000-0000-4000-8000-00000000000a');
select t.ok(t.changed('delete from msg.envelopes') = 0, 'sender cannot delete recipient queue');
select t.as_user('a0000000-0000-4000-8000-00000000000b');
select t.ok(t.changed('delete from msg.envelopes') = 1, 'recipient acknowledgement deletes the queued ciphertext');

-- removed members lose access
reset role;
update msg.conversation_members set removed_at = now() where user_id = 'a0000000-0000-4000-8000-00000000000b' and conversation_id = 'c0000000-0000-4000-8000-000000000001';
set local role msg_service;
select t.as_user('a0000000-0000-4000-8000-00000000000a');
select t.throws($q$insert into msg.envelopes (conversation_id, sender_user_id, sender_device_id, recipient_device_id, ciphertext)
  values ('c0000000-0000-4000-8000-000000000001','a0000000-0000-4000-8000-00000000000a','d0000000-0000-4000-8000-00000000000a','d0000000-0000-4000-8000-00000000000b','\x01')$q$, 'cannot send to a removed member');

-- expiry purge
reset role;
insert into msg.envelopes (conversation_id, sender_user_id, sender_device_id, recipient_device_id, ciphertext, enqueued_at, expires_at)
 values ('c0000000-0000-4000-8000-000000000002','a0000000-0000-4000-8000-00000000000b','d0000000-0000-4000-8000-00000000000b','d0000000-0000-4000-8000-00000000000c','\x01', now() - interval '20 days', now() - interval '1 day');
do $$ declare n bigint; begin select envelopes_deleted into n from msg.purge_expired(); if n <> 1 then raise exception 'TEST FAILED: purge deleted %', n; end if; raise notice 'ok - expired envelopes purged'; end $$;
rollback;
