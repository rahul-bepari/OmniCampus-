-- Academics: catalog, sections, enrollment, timetable, assignments/exams, grades, attendance.
create table public.campus_locations (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  campus_id uuid references public.campuses on delete set null,
  name text not null, category text not null default 'building'
    check (category in ('building','library','dining','service','health','transit','other')),
  room text, latitude double precision, longitude double precision,
  step_free boolean not null default false,
  unique (university_id, name)
);

create table public.courses (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  department_id uuid references public.departments on delete set null,
  code text not null, title text not null,
  credits numeric(4,2) not null check (credits >= 0),
  description text, prerequisites text[] not null default '{}',
  unique (university_id, code)
);
create table public.course_sections (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  course_id uuid not null references public.courses on delete cascade,
  term_id uuid not null references public.academic_terms on delete cascade,
  section_code text not null default '01',
  instructor_id uuid references auth.users on delete set null,
  syllabus_url text, capacity int check (capacity > 0),
  unique (course_id, term_id, section_code)
);
create index on public.course_sections (instructor_id);

create table public.student_enrollments (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  section_id uuid not null references public.course_sections on delete cascade,
  student_id uuid not null references auth.users on delete cascade,
  status text not null default 'enrolled' check (status in ('enrolled','waitlisted','dropped','completed')),
  unique (section_id, student_id)
);
create index on public.student_enrollments (student_id);

create table public.class_sessions (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  section_id uuid not null references public.course_sections on delete cascade,
  weekday smallint not null check (weekday between 1 and 7),  -- ISO: 1 = Monday
  starts_at time not null, ends_at time not null,
  location_id uuid references public.campus_locations on delete set null,
  room text, kind text not null default 'lecture',
  check (ends_at > starts_at)
);
create index on public.class_sessions (section_id);

create table public.course_materials (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  section_id uuid not null references public.course_sections on delete cascade,
  title text not null, url text not null check (url ~ '^https://'),
  created_by uuid references auth.users, created_at timestamptz not null default now()
);

create table public.assignments (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  section_id uuid not null references public.course_sections on delete cascade,
  title text not null, description text,
  kind text not null default 'assignment' check (kind in ('assignment','quiz','exam')),
  due_at timestamptz not null, location text,
  max_points numeric(6,2), published boolean not null default true
);
create index on public.assignments (section_id, due_at);

create table public.assignment_submissions (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  assignment_id uuid not null references public.assignments on delete cascade,
  student_id uuid not null references auth.users on delete cascade,
  submitted_at timestamptz not null default now(),
  unique (assignment_id, student_id)
);

create table public.grade_entries (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  enrollment_id uuid not null unique references public.student_enrollments on delete cascade,
  score_percent numeric(5,2) check (score_percent between 0 and 100),
  letter text, grade_points numeric(5,2),
  status text not null default 'provisional' check (status in ('provisional','official')),
  published_at timestamptz,                       -- null = not visible to the student
  entered_by uuid references auth.users
);

create table public.attendance_records (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  enrollment_id uuid not null references public.student_enrollments on delete cascade,
  session_date date not null,
  status text not null check (status in ('present','absent','late','excused')),
  source text not null default 'instructor' check (source in ('instructor','import','beacon')),
  verified boolean not null default true,
  unique (enrollment_id, session_date)
);

-- Which of my sections: as a student or as the instructor.
create function app.is_section_instructor(p_section uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.course_sections s
    where s.id = p_section and s.instructor_id = auth.uid()) $$;
create function app.is_enrolled(p_section uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.student_enrollments e
    where e.section_id = p_section and e.student_id = auth.uid() and e.status in ('enrolled','completed')) $$;

-- Official GPA from published grades, using the university's configured scheme (RLS applies).
create function public.student_gpa(p_university uuid, p_term uuid default null)
returns table (gpa numeric, credits_attempted numeric, credits_earned numeric, scale_max numeric)
language plpgsql stable set search_path = public, pg_temp as $$
declare v_scheme public.grading_schemes;
begin
  select g.* into v_scheme from public.grading_schemes g
    join public.university_settings s on s.default_grading_scheme_id = g.id
    where s.university_id = p_university;
  if not found then
    return query select null::numeric, 0::numeric, 0::numeric, null::numeric; return;
  end if;
  return query
  select case when sum(c.credits) filter (where ge.grade_points is not null) > 0
           then round(sum(ge.grade_points * c.credits) filter (where ge.grade_points is not null)
                      / sum(c.credits) filter (where ge.grade_points is not null), v_scheme.rounding_decimals::int)
           end,
         coalesce(sum(c.credits) filter (where ge.grade_points is not null), 0),
         coalesce(sum(c.credits) filter (where ge.grade_points >= v_scheme.pass_min_points), 0),
         v_scheme.scale_max
  from public.grade_entries ge
  join public.student_enrollments e on e.id = ge.enrollment_id
  join public.course_sections sec on sec.id = e.section_id
  join public.courses c on c.id = sec.course_id
  where e.student_id = auth.uid() and e.university_id = p_university
    and ge.published_at is not null
    and (p_term is null or sec.term_id = p_term);
end $$;

-- Views run with the caller's rights (security_invoker) so RLS on base tables still applies.
create view public.my_timetable with (security_invoker = true) as
select cs.id, cs.university_id, cs.section_id, cs.weekday, cs.starts_at, cs.ends_at,
       coalesce(cs.room, l.name) as room, cs.kind, c.code as course_code, c.title as course_title,
       sec.term_id, ip.display_name as instructor_name,
       case when sec.instructor_id = auth.uid() then 'instructor' else 'student' end as my_role
from public.class_sessions cs
join public.course_sections sec on sec.id = cs.section_id
join public.courses c on c.id = sec.course_id
left join public.campus_locations l on l.id = cs.location_id
left join public.user_profiles ip on ip.user_id = sec.instructor_id
where sec.instructor_id = auth.uid()
   or exists (select 1 from public.student_enrollments e
              where e.section_id = cs.section_id and e.student_id = auth.uid() and e.status = 'enrolled');

create view public.my_assignments with (security_invoker = true) as
select a.id, a.university_id, a.section_id, a.title, a.kind, a.due_at, a.location, a.max_points,
       c.code as course_code, c.title as course_title,
       (s.id is not null) as submitted
from public.assignments a
join public.course_sections sec on sec.id = a.section_id
join public.courses c on c.id = sec.course_id
left join public.assignment_submissions s on s.assignment_id = a.id and s.student_id = auth.uid()
where a.published and exists (select 1 from public.student_enrollments e
      where e.section_id = a.section_id and e.student_id = auth.uid() and e.status = 'enrolled');

create view public.my_results with (security_invoker = true) as
select e.id as enrollment_id, e.university_id, c.code as course_code, c.title as course_title, c.credits,
       t.name as term_name, ge.score_percent, ge.letter, ge.grade_points, ge.status
from public.grade_entries ge
join public.student_enrollments e on e.id = ge.enrollment_id
join public.course_sections sec on sec.id = e.section_id
join public.courses c on c.id = sec.course_id
join public.academic_terms t on t.id = sec.term_id
where e.student_id = auth.uid() and ge.published_at is not null;

create view public.my_attendance with (security_invoker = true) as
select e.university_id, c.code as course_code, c.title as course_title,
       count(*) filter (where ar.status in ('present','late')) as attended,
       count(*) filter (where ar.status <> 'excused') as counted
from public.attendance_records ar
join public.student_enrollments e on e.id = ar.enrollment_id
join public.course_sections sec on sec.id = e.section_id
join public.courses c on c.id = sec.course_id
where e.student_id = auth.uid() and ar.verified
group by e.university_id, c.code, c.title;
