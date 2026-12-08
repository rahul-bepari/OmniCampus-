begin;
-- A throwaway IUB-like tenant (the real one comes from iub_bootstrap.sql).
insert into universities (id, slug, name, short_name, country, email_domains)
  values ('10000000-0000-4000-8000-0000000000a1','iub-test','IUB Test','IUBT','BD','{iub.test}');
insert into auth.users (id, aud, role, email, email_confirmed_at) values
  ('20000000-0000-4000-8000-0000000000b1','authenticated','authenticated','2012345@iub.test', now()),   -- id matches email
  ('20000000-0000-4000-8000-0000000000b2','authenticated','authenticated','somebody@iub.test', now()),   -- id will not match email
  ('20000000-0000-4000-8000-0000000000b3','authenticated','authenticated','outsider@iub.test', now()),   -- not a member
  ('20000000-0000-4000-8000-0000000000b4','authenticated','authenticated','registrar@iub.test', now());  -- admin
insert into university_memberships (university_id, user_id, role, status) values
  ('10000000-0000-4000-8000-0000000000a1','20000000-0000-4000-8000-0000000000b1','student','active'),
  ('10000000-0000-4000-8000-0000000000a1','20000000-0000-4000-8000-0000000000b2','student','pending'),
  ('10000000-0000-4000-8000-0000000000a1','20000000-0000-4000-8000-0000000000b4','university_admin','active');

create function pg_temp.payload(p_num text, p_courses jsonb default null) returns jsonb language sql as $$
  select jsonb_build_object('student_number', p_num, 'student_name','Test Student','major','Computer Science and Engineering',
    'cgpa',3.35,'total_credits_earned',9,'total_credits_attempted',12,'total_grade_points',30,
    'courses', coalesce(p_courses, jsonb_build_array(
      jsonb_build_object('course_code','CSE101','course_title','Intro to Computing','course_type','regular','grade','A','credit',3,'credit_earned',3,'grade_point',12,'semester','SPRING 2023'),
      jsonb_build_object('course_code','CSE101L','course_title','Lab for Intro','course_type','regular','grade','A-','credit',1,'credit_earned',1,'grade_point',3.7,'semester','SPRING 2023'),
      jsonb_build_object('course_code','MAT110','course_title','Calculus','course_type','regular','grade','F','credit',3,'credit_earned',0,'grade_point',0,'semester','SUMMER 2023'),
      jsonb_build_object('course_code','MAT110','course_title','Calculus','course_type','retake','grade','B','credit',3,'credit_earned',3,'grade_point',9,'semester','AUTUMN 2023')))) $$;

set local role authenticated;
select test.login('20000000-0000-4000-8000-0000000000b1');
select test.ok((import_transcript('10000000-0000-4000-8000-0000000000a1', pg_temp.payload('2012345')) ->> 'entries')::int = 4, 'import stores all 4 rows');
select test.ok((select verification from transcript_imports) = 'email_match', 'ID equal to confirmed email local part => email_match');
select test.ok((select student_number from university_memberships where user_id = auth.uid()) = '2012345', 'membership student_number filled from transcript');
select test.ok((select d.name from university_memberships m join departments d on d.id = m.department_id where m.user_id = auth.uid()) = 'Computer Science and Engineering', 'department auto-created from major and linked');
select test.ok(test.n('select 1 from transcript_entries') = 4, 'owner reads own entries');
select test.ok((select string_agg(course_code || ':' || position, ',' order by position) from transcript_entries) = 'CSE101:0,CSE101L:1,MAT110:2,MAT110:3', 'row order preserved');

-- re-upload replaces instead of duplicating
select import_transcript('10000000-0000-4000-8000-0000000000a1', pg_temp.payload('2012345'));
select test.ok(test.n('select 1 from transcript_entries') = 4 and test.n('select 1 from transcript_imports') = 1, 're-upload replaces previous import');

-- identity safety
select test.throws(format('select import_transcript(%L, %L)', '10000000-0000-4000-8000-0000000000a1', pg_temp.payload('2099999')), 'cannot swap to a different student ID');
select test.login('20000000-0000-4000-8000-0000000000b2');
select test.throws(format('select import_transcript(%L, %L)', '10000000-0000-4000-8000-0000000000a1', pg_temp.payload('2012345')), 'student ID already linked to another account is rejected');
select test.ok((import_transcript('10000000-0000-4000-8000-0000000000a1', pg_temp.payload('2055555')) ->> 'verification') = 'self_reported', 'ID not matching email => self_reported (pending member allowed)');
reset role;   -- a pending member cannot read departments (RLS), so verify as superuser
select test.ok((select count(distinct department_id) from university_memberships where user_id in ('20000000-0000-4000-8000-0000000000b1','20000000-0000-4000-8000-0000000000b2')) = 1
  and (select count(*) from departments where university_id = '10000000-0000-4000-8000-0000000000a1') = 1, 'same major reuses the existing department');
set local role authenticated;
select test.login('20000000-0000-4000-8000-0000000000b2');

-- privacy
select test.ok(test.n('select 1 from transcript_entries') = 4 and test.n('select 1 from transcript_entries where student_id <> auth.uid()') = 0, 'student sees only own entries');
select test.login('20000000-0000-4000-8000-0000000000b4');
select test.ok(test.n('select 1 from transcript_entries') = 0 and test.n('select 1 from transcript_imports') = 0, 'even a university admin cannot read student transcripts');
select test.throws($q$insert into transcript_entries (import_id, university_id, student_id, position, course_code, course_title, course_type, grade, credit, credit_earned, grade_point, semester)
  select id, university_id, student_id, 99, 'CSE999', 'x', 'regular', 'A', 3, 3, 12, 'SPRING 2023' from transcript_imports$q$, 'clients cannot write entries directly');
select test.login('20000000-0000-4000-8000-0000000000b3');
select test.throws(format('select import_transcript(%L, %L)', '10000000-0000-4000-8000-0000000000a1', pg_temp.payload('2077777')), 'non-member cannot import');
select test.ok(test.n('select 1 from transcript_entries') = 0, 'outsider sees nothing');

-- validation
select test.login('20000000-0000-4000-8000-0000000000b1');
select test.throws(format('select import_transcript(%L, %L)', '10000000-0000-4000-8000-0000000000a1', pg_temp.payload('2012345', '[]'::jsonb)), 'empty course list rejected');
select test.throws(format('select import_transcript(%L, %L)', '10000000-0000-4000-8000-0000000000a1', pg_temp.payload('2012345',
  '[{"course_code":"CSE101","course_title":"x","course_type":"regular","grade":"A+","credit":3,"credit_earned":3,"grade_point":12,"semester":"SPRING 2023"}]'::jsonb)), 'unknown grade rejected');
select test.throws(format('select import_transcript(%L, %L)', '10000000-0000-4000-8000-0000000000a1', pg_temp.payload('2012345',
  '[{"course_code":"cse-1","course_title":"x","course_type":"regular","grade":"A","credit":3,"credit_earned":3,"grade_point":12,"semester":"SPRING 2023"}]'::jsonb)), 'malformed course code rejected');
select test.throws(format('select import_transcript(%L, %L)', '10000000-0000-4000-8000-0000000000a1', pg_temp.payload('2012345',
  '[{"course_code":"CSE101","course_title":"x","course_type":"new","grade":"A","credit":3,"credit_earned":3,"grade_point":12,"semester":"SPRING 2023"}]'::jsonb)), 'what-if type "new" cannot be imported');
select test.throws(format('select import_transcript(%L, %L)', '10000000-0000-4000-8000-0000000000a1', pg_temp.payload('2012345',
  '[{"course_code":"CSE101","course_title":"x","course_type":"regular","grade":"A","credit":"lots","credit_earned":3,"grade_point":12,"semester":"SPRING 2023"}]'::jsonb)), 'non-numeric credit rejected');
select test.throws(format('select import_transcript(%L, %L)', '10000000-0000-4000-8000-0000000000a1', pg_temp.payload('abc')), 'unreadable student ID rejected');
select test.ok(test.n('select 1 from transcript_entries') = 4, 'failed imports leave the previous import intact');

-- imported data is NOT official: GPA from official grades is unaffected, and imports are audited
reset role;
select test.ok((select count(*) from grade_entries ge join student_enrollments e on e.id = ge.enrollment_id where e.student_id = '20000000-0000-4000-8000-0000000000b1') = 0, 'import does not create official grade_entries');
select test.ok((select count(*) from audit_events where action = 'transcript.import' and university_id = '10000000-0000-4000-8000-0000000000a1') = 3, 'imports are audited');

-- delete
set local role authenticated;
select test.login('20000000-0000-4000-8000-0000000000b1');
select delete_my_transcript('10000000-0000-4000-8000-0000000000a1');
select test.ok(test.n('select 1 from transcript_entries') = 0 and test.n('select 1 from transcript_imports') = 0, 'student can delete their transcript data');
reset role;
set local role anon;
select test.throws(format('select import_transcript(%L, %L)', '10000000-0000-4000-8000-0000000000a1', '{}'), 'anonymous cannot call import_transcript');
rollback;
