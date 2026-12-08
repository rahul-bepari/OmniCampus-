-- A student's OWN class schedule: universities that have not published sections (e.g. IUB) leave the official
-- timetable empty, so students add their classes themselves. Strictly personal, like `tasks`.
create table public.personal_classes (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  code text not null check (char_length(btrim(code)) between 1 and 20),
  title text not null default '' check (char_length(title) <= 120),
  weekday smallint not null check (weekday between 1 and 7),   -- 1 = Monday ... 7 = Sunday (same as Dart's DateTime.weekday)
  starts_at time not null,
  ends_at time not null,
  room text check (char_length(room) <= 60),
  instructor text check (char_length(instructor) <= 80),
  created_at timestamptz not null default now(),
  check (ends_at > starts_at)
);
create index on public.personal_classes (user_id, university_id, weekday);

alter table public.personal_classes enable row level security;
create policy own on public.personal_classes for all to authenticated
  using (user_id = auth.uid() and app.is_member(university_id))
  with check (user_id = auth.uid() and app.is_member(university_id));
revoke all on public.personal_classes from anon, authenticated;
grant select, insert, update, delete on public.personal_classes to authenticated;
