-- Productivity, campus, community, notifications, AI knowledge, services, petitions, imports.

-- ===== Productivity (personal data, user-owned) =====
create table public.tasks (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  user_id uuid not null references auth.users on delete cascade default auth.uid(),
  client_id uuid not null default gen_random_uuid(),           -- idempotency key from the app
  title text not null check (char_length(title) between 1 and 200),
  notes text, due_at timestamptz, remind_at timestamptz,
  priority smallint not null default 2 check (priority between 1 and 3),
  status text not null default 'open' check (status in ('open','done')),
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  unique (user_id, client_id)
);
create index on public.tasks (user_id, status, due_at);
create table public.study_sessions (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  user_id uuid not null references auth.users on delete cascade default auth.uid(),
  task_id uuid references public.tasks on delete set null,
  starts_at timestamptz not null, duration_min int not null check (duration_min between 5 and 600)
);

-- ===== Official content =====
create table public.announcements (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  title text not null, body text not null,
  published_by uuid not null references auth.users default auth.uid(),
  published_at timestamptz not null default now()
);
create table public.campus_events (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  title text not null, description text,
  starts_at timestamptz not null, ends_at timestamptz,
  location_id uuid references public.campus_locations on delete set null
);
create table public.library_items (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  title text not null, author text, isbn text,
  available_copies int not null default 0 check (available_copies >= 0)
);
create table public.career_opportunities (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  title text not null, organization text not null,
  kind text not null check (kind in ('internship','job','scholarship','fellowship')),
  deadline date, eligibility text, url text check (url is null or url ~ '^https://')
);
create table public.saved_opportunities (
  user_id uuid not null references auth.users on delete cascade default auth.uid(),
  opportunity_id uuid not null references public.career_opportunities on delete cascade,
  primary key (user_id, opportunity_id)
);

-- ===== Services & payments (payments are read-only mirrors written by trusted backend) =====
create table public.service_requests (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  user_id uuid not null references auth.users on delete cascade default auth.uid(),
  category text not null, subject text not null check (char_length(subject) between 3 and 150),
  body text not null,
  status text not null default 'open' check (status in ('open','in_progress','resolved','rejected')),
  created_at timestamptz not null default now()
);
create table public.payment_records (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  student_id uuid not null references auth.users on delete cascade,
  description text not null, amount_minor bigint not null, currency char(3) not null,
  kind text not null check (kind in ('charge','payment')),
  occurred_on date not null, external_ref text
);

-- ===== Community =====
create table public.communities (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  name text not null, kind text not null check (kind in ('course','study_group','club','general')),
  is_private boolean not null default false,
  created_by uuid not null references auth.users default auth.uid(),
  unique (university_id, name)
);
create table public.community_memberships (
  community_id uuid not null references public.communities on delete cascade,
  user_id uuid not null references auth.users on delete cascade,
  role text not null default 'member' check (role in ('member','moderator','owner')),
  primary key (community_id, user_id)
);
create table public.posts (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  community_id uuid not null references public.communities on delete cascade,
  author_id uuid not null references auth.users on delete cascade default auth.uid(),
  body text not null check (char_length(body) between 1 and 5000),
  created_at timestamptz not null default now(), deleted_at timestamptz
);
create index on public.posts (community_id, created_at desc);
create table public.comments (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  post_id uuid not null references public.posts on delete cascade,
  author_id uuid not null references auth.users on delete cascade default auth.uid(),
  body text not null check (char_length(body) between 1 and 2000),
  created_at timestamptz not null default now()
);
create table public.reactions (
  post_id uuid not null references public.posts on delete cascade,
  user_id uuid not null references auth.users on delete cascade default auth.uid(),
  primary key (post_id, user_id)
);
create table public.saved_posts (
  post_id uuid not null references public.posts on delete cascade,
  user_id uuid not null references auth.users on delete cascade default auth.uid(),
  primary key (post_id, user_id)
);
create table public.reports (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  post_id uuid not null references public.posts on delete cascade,
  reporter_id uuid not null references auth.users default auth.uid(),
  reason text not null check (char_length(reason) between 3 and 500),
  status text not null default 'open' check (status in ('open','actioned','dismissed')),
  created_at timestamptz not null default now(),
  unique (post_id, reporter_id)
);

create function app.can_see_community(p_community uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.communities c
    where c.id = p_community and app.is_member(c.university_id)
      and (not c.is_private or exists (select 1 from public.community_memberships m
            where m.community_id = c.id and m.user_id = auth.uid()))) $$;
create function app.is_community_mod(p_community uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.community_memberships m
    where m.community_id = p_community and m.user_id = auth.uid() and m.role in ('moderator','owner'))
  or exists (select 1 from public.communities c where c.id = p_community and app.is_admin(c.university_id)) $$;

-- ===== Notifications =====
create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  user_id uuid not null references auth.users on delete cascade,
  category text not null check (category in ('academic','assignment','exam','announcement','community','event','reminder')),
  title text not null, body text, deep_link text,
  dedupe_key text, read_at timestamptz, created_at timestamptz not null default now(),
  unique (user_id, dedupe_key)
);
create table public.notification_preferences (
  user_id uuid not null references auth.users on delete cascade default auth.uid(),
  category text not null, enabled boolean not null default true,
  show_previews boolean not null default false,       -- lock-screen previews off by default
  primary key (user_id, category)
);
create table public.device_tokens (
  token text primary key, user_id uuid not null references auth.users on delete cascade default auth.uid(),
  platform text not null check (platform in ('android','ios','web')), updated_at timestamptz not null default now()
);

-- ===== AI assistant: authorised knowledge + user's own history =====
create table public.knowledge_documents (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  title text not null, source_ref text,
  audience public.membership_role[] not null default '{student,faculty,university_admin}',
  created_by uuid references auth.users default auth.uid(), created_at timestamptz not null default now()
);
create table public.knowledge_chunks (
  id uuid primary key default gen_random_uuid(),
  document_id uuid not null references public.knowledge_documents on delete cascade,
  university_id uuid not null references public.universities on delete cascade,
  section_label text, content text not null,
  tsv tsvector generated always as (to_tsvector('english', content)) stored
);
create index on public.knowledge_chunks using gin (tsv);
create table public.ai_conversations (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  user_id uuid not null references auth.users on delete cascade default auth.uid(),
  title text, created_at timestamptz not null default now()
);
create table public.ai_messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.ai_conversations on delete cascade,
  role text not null check (role in ('user','assistant')),
  content text not null, citations jsonb not null default '[]',
  feedback smallint check (feedback in (-1,1)), created_at timestamptz not null default now()
);
create table public.ai_usage (
  user_id uuid not null references auth.users on delete cascade,
  day date not null, requests int not null default 0,
  primary key (user_id, day)
);

-- Retrieval honours tenant AND audience; runs with caller rights so RLS also applies.
create function public.search_knowledge(p_university uuid, p_query text, p_limit int default 5)
returns table (chunk_id uuid, document_id uuid, document_title text, section_label text, content text, rank real)
language sql stable set search_path = public, pg_temp as $$
  select k.id, d.id, d.title, k.section_label, k.content,
         ts_rank(k.tsv, websearch_to_tsquery('english', p_query))
  from public.knowledge_chunks k
  join public.knowledge_documents d on d.id = k.document_id
  join public.university_memberships m on m.university_id = d.university_id and m.user_id = auth.uid() and m.status = 'active'
  where d.university_id = p_university and m.role = any (d.audience)
    and k.tsv @@ websearch_to_tsquery('english', p_query)
  order by 6 desc limit least(greatest(p_limit,1),10) $$;

-- Atomic daily quota. Returns false when the limit is reached.
create function public.consume_ai_quota(p_university uuid) returns boolean
language plpgsql security definer set search_path = public, pg_temp as $$
declare v_limit int; v_used int;
begin
  if not app.is_member(p_university) then raise exception 'not a member' using errcode = '42501'; end if;
  select coalesce((config ->> 'ai_daily_limit')::int, 30) into v_limit
    from public.university_settings where university_id = p_university;
  v_limit := coalesce(v_limit, 30);
  insert into public.ai_usage (user_id, day, requests) values (auth.uid(), current_date, 0)
    on conflict do nothing;
  update public.ai_usage set requests = requests + 1
    where user_id = auth.uid() and day = current_date and requests < v_limit
    returning requests into v_used;
  return v_used is not null;
end $$;

-- ===== Petitions / registrar workflow (separate from messaging, fully audited) =====
create table public.petitions (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  student_id uuid not null references auth.users default auth.uid(),
  advisor_id uuid references auth.users,
  kind text not null default 'prerequisite_override',
  course_id uuid not null references public.courses,
  justification text not null check (char_length(justification) between 20 and 3000),
  status text not null default 'advisor_review'
    check (status in ('advisor_review','registrar_review','approved','rejected','withdrawn')),
  created_at timestamptz not null default now()
);
create table public.petition_events (
  id bigint generated always as identity primary key,
  petition_id uuid not null references public.petitions on delete cascade,
  actor_id uuid not null, action text not null, note text,
  created_at timestamptz not null default now()
);

-- ===== Imports & integrations =====
create table public.data_import_jobs (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  kind text not null check (kind in ('departments','courses')),
  status text not null default 'created' check (status in ('created','staged','committed','failed','cancelled')),
  created_by uuid not null references auth.users default auth.uid(),
  summary jsonb not null default '{}', created_at timestamptz not null default now()
);
create table public.data_import_rows (
  id bigint generated always as identity primary key,
  job_id uuid not null references public.data_import_jobs on delete cascade,
  row_no int not null, data jsonb not null, errors text[] not null default '{}'
);
create table public.integration_configs (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  kind text not null check (kind in ('sso_saml','sis_api','lms_canvas','payments','push_fcm','ai_provider')),
  enabled boolean not null default false,
  config jsonb not null default '{}',   -- NON-secret settings only
  secret_ref text,                      -- name of the secret in the secret manager, never the secret
  unique (university_id, kind)
);
