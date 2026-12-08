-- Transcript import: a student uploads their IUB transcript PDF; the app parses it ON THE DEVICE and sends
-- only the extracted rows here. The PDF itself is never uploaded or stored.
--
-- Trust model: these rows are STUDENT-UPLOADED, not official university records. They live in their own tables and
-- never feed `grade_entries` / `student_gpa()` (which are "official results only"). `verification` says how much
-- we can corroborate: 'email_match' = the student ID on the transcript equals the ID in their confirmed university
-- email; 'self_reported' = no corroboration; 'verified' is reserved for a future registrar check.

create table public.transcript_imports (
  id uuid primary key default gen_random_uuid(),
  university_id uuid not null references public.universities on delete cascade,
  student_id uuid not null references auth.users on delete cascade,
  student_number text not null check (student_number ~ '^[0-9]{5,12}$'),
  name_on_transcript text check (char_length(name_on_transcript) <= 120),
  major text check (char_length(major) <= 120),
  minor text check (char_length(minor) <= 120),
  reported_cgpa numeric(4,2) check (reported_cgpa between 0 and 4.5),
  reported_credits_earned numeric(6,1) check (reported_credits_earned between 0 and 400),
  reported_credits_attempted numeric(6,1) check (reported_credits_attempted between 0 and 400),
  reported_grade_points numeric(8,2) check (reported_grade_points between 0 and 2000),
  verification text not null default 'self_reported' check (verification in ('self_reported','email_match','verified')),
  imported_at timestamptz not null default now(),
  unique (university_id, student_id)
);

create table public.transcript_entries (
  id uuid primary key default gen_random_uuid(),
  import_id uuid not null references public.transcript_imports on delete cascade,
  university_id uuid not null references public.universities on delete cascade,
  student_id uuid not null references auth.users on delete cascade,
  position int not null,
  course_code text not null check (course_code ~ '^[A-Z]{2,6}[0-9]{3}L?$'),
  course_title text not null check (char_length(course_title) between 1 and 200),
  course_type text not null check (course_type in ('regular','retake','transfer')),
  grade text not null check (grade in ('A','A-','B+','B','B-','C+','C','C-','D+','D','F','W','I')),
  credit numeric(4,2) not null check (credit between 0 and 12),
  credit_earned numeric(4,2) not null check (credit_earned between 0 and 12),
  grade_point numeric(6,2) not null check (grade_point between 0 and 60),
  semester text not null check (char_length(semester) between 6 and 30)
);
create index on public.transcript_entries (import_id, position);
create index on public.transcript_entries (university_id, course_code);   -- future: admin catalog suggestions

alter table public.transcript_imports enable row level security;
alter table public.transcript_entries enable row level security;
-- A transcript is personal: only its owner can read it. No client write policies at all (RPC only).
create policy owner_read on public.transcript_imports for select to authenticated using (student_id = auth.uid());
create policy owner_read on public.transcript_entries for select to authenticated using (student_id = auth.uid());
revoke all on public.transcript_imports, public.transcript_entries from anon, authenticated;
grant select on public.transcript_imports, public.transcript_entries to authenticated;

-- Find or create the department named by the transcript's major (admins can rename/merge later).
create function app.department_for_major(p_uni uuid, p_major text) returns uuid
language plpgsql security definer set search_path = public, pg_temp as $$
declare v_name text := btrim(regexp_replace(coalesce(p_major, ''), '\s+', ' ', 'g')); v_id uuid; v_code text;
begin
  if v_name = '' or char_length(v_name) > 80 or v_name !~ '^[A-Za-z0-9 &,.''/()-]+$' then return null; end if;
  select id into v_id from public.departments where university_id = p_uni and lower(name) = lower(v_name);
  if v_id is not null then return v_id; end if;
  if (select count(*) from public.departments where university_id = p_uni) >= 200 then return null; end if;
  v_code := upper(left(regexp_replace(v_name, '[^A-Za-z0-9]', '', 'g'), 12));
  if exists (select 1 from public.departments where university_id = p_uni and code = v_code) then
    v_code := left(v_code, 6) || '-' || left(md5(lower(v_name)), 5);
  end if;
  insert into public.departments (university_id, code, name) values (p_uni, v_code, v_name) returning id into v_id;
  return v_id;
end $$;
revoke execute on function app.department_for_major(uuid, text) from public, anon, authenticated;

create function public.import_transcript(p_university uuid, p_payload jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_uid uuid := auth.uid();
  v_m public.university_memberships;
  v_email text;
  v_num text := btrim(coalesce(p_payload ->> 'student_number', ''));
  v_import uuid; v_dept uuid; v_ver text; v_n int; v_major text;
begin
  if v_uid is null then raise exception 'not authenticated' using errcode = '28000'; end if;
  select * into v_m from public.university_memberships
    where university_id = p_university and user_id = v_uid and role = 'student' and status in ('pending','active');
  if not found then raise exception 'join this university as a student first' using errcode = '42501'; end if;

  if jsonb_typeof(p_payload -> 'courses') is distinct from 'array'
     or jsonb_array_length(p_payload -> 'courses') not between 1 and 400 then
    raise exception 'transcript has no readable courses' using errcode = '22023';
  end if;
  if v_num !~ '^[0-9]{5,12}$' then raise exception 'could not read a student ID from the transcript' using errcode = '22023'; end if;

  -- One account per student ID, and an account's ID cannot be swapped by uploading a different transcript.
  if v_m.student_number is not null and v_m.student_number <> v_num then
    raise exception 'this transcript belongs to a different student ID than your account' using errcode = '42501';
  end if;
  if exists (select 1 from public.university_memberships
             where university_id = p_university and student_number = v_num and user_id <> v_uid) then
    raise exception 'this student ID is already linked to another account' using errcode = '23505';
  end if;

  select email into v_email from auth.users where id = v_uid;
  v_ver := case when lower(split_part(coalesce(v_email, ''), '@', 1)) = v_num then 'email_match' else 'self_reported' end;
  v_major := nullif(btrim(left(coalesce(p_payload ->> 'major', ''), 120)), '');

  begin
    delete from public.transcript_imports where university_id = p_university and student_id = v_uid;  -- re-upload replaces
    insert into public.transcript_imports (university_id, student_id, student_number, name_on_transcript, major, minor,
        reported_cgpa, reported_credits_earned, reported_credits_attempted, reported_grade_points, verification)
      values (p_university, v_uid, v_num, nullif(btrim(left(coalesce(p_payload ->> 'student_name', ''), 120)), ''), v_major,
        nullif(btrim(left(coalesce(p_payload ->> 'minor', ''), 120)), ''),
        nullif(p_payload ->> 'cgpa', '')::numeric, nullif(p_payload ->> 'total_credits_earned', '')::numeric,
        nullif(p_payload ->> 'total_credits_attempted', '')::numeric, nullif(p_payload ->> 'total_grade_points', '')::numeric, v_ver)
      returning id into v_import;

    insert into public.transcript_entries (import_id, university_id, student_id, position, course_code, course_title,
        course_type, grade, credit, credit_earned, grade_point, semester)
      select v_import, p_university, v_uid, (t.ord - 1)::int, upper(btrim(t.c ->> 'course_code')), btrim(t.c ->> 'course_title'),
             t.c ->> 'course_type', t.c ->> 'grade', (t.c ->> 'credit')::numeric, (t.c ->> 'credit_earned')::numeric,
             (t.c ->> 'grade_point')::numeric, btrim(t.c ->> 'semester')
      from jsonb_array_elements(p_payload -> 'courses') with ordinality as t(c, ord);
    get diagnostics v_n = row_count;
  exception when check_violation or invalid_text_representation or numeric_value_out_of_range or not_null_violation then
    raise exception 'transcript data failed validation (%)', sqlerrm using errcode = '22023';
  end;

  v_dept := app.department_for_major(p_university, v_major);
  update public.university_memberships
     set student_number = v_num, department_id = coalesce(v_dept, department_id)
   where id = v_m.id;

  perform app.audit(p_university, 'transcript.import', 'transcript_imports', v_import::text,
    jsonb_build_object('entries', v_n, 'verification', v_ver));
  return jsonb_build_object('entries', v_n, 'verification', v_ver,
    'department', (select name from public.departments where id = v_dept));
end $$;

create function public.delete_my_transcript(p_university uuid) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null then raise exception 'not authenticated' using errcode = '28000'; end if;
  delete from public.transcript_imports where university_id = p_university and student_id = auth.uid();
  perform app.audit(p_university, 'transcript.delete', 'transcript_imports', null, '{}');
end $$;

revoke execute on function public.import_transcript(uuid, jsonb), public.delete_my_transcript(uuid) from public, anon;
grant execute on function public.import_transcript(uuid, jsonb), public.delete_my_transcript(uuid) to authenticated;
