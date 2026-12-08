-- OmniCampus core: tenants, configuration, identity, memberships, helpers.
create schema if not exists app;
grant usage on schema app to anon, authenticated, service_role;

create type public.membership_role   as enum ('student','faculty','university_admin');
create type public.membership_status as enum ('pending','active','suspended');

create table public.universities (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique check (slug ~ '^[a-z0-9-]{2,40}$'),
  name text not null,
  short_name text not null,
  country text,
  timezone text not null default 'UTC',
  email_domains text[] not null default '{}',
  is_demo boolean not null default false,
  status text not null default 'active' check (status in ('active','suspended')),
  created_at timestamptz not null default now()
);

-- Platform administrators are managed with the service role only (no client policies).
create table public.platform_admins (
  user_id uuid primary key references auth.users on delete cascade,
  created_at timestamptz not null default now()
);

create table public.campuses (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  name text not null, city text,
  unique (university_id, name)
);
create table public.departments (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  code text not null, name text not null,
  unique (university_id, code)
);
create table public.programs (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  department_id uuid references public.departments on delete set null,
  name text not null, degree text not null default 'B.S.',
  total_credits numeric(6,2) not null check (total_credits > 0),
  unique (university_id, name)
);
create table public.academic_terms (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  name text not null, starts_on date not null, ends_on date not null,
  is_current boolean not null default false,
  check (ends_on > starts_on),
  unique (university_id, name)
);
create unique index one_current_term_per_university on public.academic_terms (university_id) where is_current;

create table public.grading_schemes (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  name text not null,
  scale_max numeric(5,2) not null check (scale_max > 0),
  rounding_decimals smallint not null default 2 check (rounding_decimals between 0 and 4),
  pass_min_points numeric(5,2) not null default 0.01,
  unique (university_id, name)
);
create table public.grading_scheme_rules (
  id uuid primary key default gen_random_uuid(),
  scheme_id uuid not null references public.grading_schemes on delete cascade,
  letter text not null,
  min_percent numeric(5,2) not null check (min_percent between 0 and 100),
  grade_points numeric(5,2) not null check (grade_points >= 0),
  unique (scheme_id, letter), unique (scheme_id, min_percent)
);

create table public.university_settings (
  university_id uuid primary key references public.universities on delete cascade,
  version integer not null default 1,
  default_grading_scheme_id uuid references public.grading_schemes on delete set null,
  branding jsonb not null default '{"accent":"#4F46E5"}',
  config jsonb not null default '{}',
  sso_domain text,
  updated_by uuid references auth.users,
  updated_at timestamptz not null default now(),
  check (jsonb_typeof(config) = 'object'),
  check (branding ->> 'accent' ~ '^#[0-9A-Fa-f]{6}$'),
  check (coalesce((config ->> 'ai_daily_limit')::int, 1) >= 0)
);
create table public.university_setting_versions (
  university_id uuid not null references public.universities on delete cascade,
  version integer not null,
  branding jsonb not null, config jsonb not null,
  changed_by uuid, changed_at timestamptz not null default now(),
  primary key (university_id, version)
);
create table public.feature_flags (
  university_id uuid not null references public.universities on delete cascade,
  key text not null check (key ~ '^[a-z_]{2,40}$'),
  enabled boolean not null default false,
  primary key (university_id, key)
);

create table public.user_profiles (
  user_id uuid primary key references auth.users on delete cascade,
  display_name text not null check (char_length(display_name) between 1 and 80),
  locale text not null default 'en',
  created_at timestamptz not null default now()
);

create table public.university_memberships (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  user_id uuid not null references auth.users on delete cascade,
  role public.membership_role not null default 'student',
  status public.membership_status not null default 'pending',
  student_number text,
  department_id uuid references public.departments on delete set null,
  program_id uuid references public.programs on delete set null,
  cohort_year smallint,
  created_at timestamptz not null default now(),
  unique (university_id, user_id),
  unique (university_id, student_number)
);
create index on public.university_memberships (user_id);

create table public.advisor_assignments (
  university_id uuid not null references public.universities on delete cascade,
  student_id uuid not null references auth.users on delete cascade,
  advisor_id uuid not null references auth.users on delete cascade,
  primary key (university_id, student_id)
);

create table public.audit_events (
  id bigint generated always as identity primary key,
  university_id uuid references public.universities on delete set null,
  actor_id uuid,
  action text not null,
  entity_type text not null,
  entity_id text,
  details jsonb not null default '{}',
  created_at timestamptz not null default now()
);
create index on public.audit_events (university_id, created_at desc);

create function app.is_member(p_uni uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.university_memberships m
    where m.university_id = p_uni and m.user_id = auth.uid() and m.status = 'active') $$;

create function app.has_role(p_uni uuid, p_role public.membership_role) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.university_memberships m
    where m.university_id = p_uni and m.user_id = auth.uid() and m.status = 'active' and m.role = p_role) $$;

create function app.is_admin(p_uni uuid) returns boolean
language sql stable as $$ select app.has_role(p_uni, 'university_admin') $$;

create function app.is_platform_admin() returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.platform_admins where user_id = auth.uid()) $$;

create function app.shares_university(p_user uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.university_memberships a
    join public.university_memberships b on a.university_id = b.university_id
    where a.user_id = auth.uid() and a.status = 'active'
      and b.user_id = p_user and b.status = 'active') $$;

create function app.audit(p_uni uuid, p_action text, p_type text, p_id text, p_details jsonb default '{}')
returns void language sql security definer set search_path = public, pg_temp as $$
  insert into public.audit_events (university_id, actor_id, action, entity_type, entity_id, details)
  values (p_uni, auth.uid(), p_action, p_type, p_id, coalesce(p_details,'{}')) $$;
revoke execute on function app.audit(uuid,text,text,text,jsonb) from public, anon, authenticated;

create function app.bump_settings_version() returns trigger language plpgsql
security definer set search_path = public, pg_temp as $$
begin
  if tg_op = 'UPDATE' then new.version := old.version + 1; end if;
  new.updated_at := now(); new.updated_by := auth.uid();
  insert into public.university_setting_versions (university_id, version, branding, config, changed_by)
  values (new.university_id, new.version, new.branding, new.config, auth.uid());
  perform app.audit(new.university_id, 'settings.'||lower(tg_op), 'university_settings', new.university_id::text,
                    jsonb_build_object('version', new.version));
  return new;
end $$;
create trigger settings_version before insert or update on public.university_settings
  for each row execute function app.bump_settings_version();
