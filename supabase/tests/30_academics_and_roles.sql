begin;
set local role authenticated;
select test.login(test.uid('maya'));
select test.ok((select gpa from student_gpa(test.pt())) = 3.70, 'official GPA = 3.70 from published grades only');
select test.ok((select credits_earned from student_gpa(test.pt())) = 7, 'credits earned = 7');
select test.ok(test.n('select 1 from my_timetable') = 5, 'timetable shows enrolled sessions');
select test.ok(test.n('select 1 from my_assignments') = 3, 'assignments + exams visible for enrolled sections');
select test.ok(test.n('select 1 from my_results') = 2, 'results view contains only published grades');
select test.ok((select attended from my_attendance where course_code = 'CS 224') = 3, 'attendance counts present + late');

-- submissions: idempotent, enrolment required
select test.ok(test.rows_changed(format($q$insert into assignment_submissions (university_id,assignment_id,student_id) select %L, id, %L from assignments where title='Problem Set 3'$q$, test.pt(), test.uid('maya'))) = 1, 'student submits assignment');
select test.throws(format($q$insert into assignment_submissions (university_id,assignment_id,student_id) select %L, id, %L from assignments where title='Problem Set 3'$q$, test.pt(), test.uid('maya')), 'duplicate submission rejected');
select test.ok((select submitted from my_assignments where title = 'Problem Set 3'), 'submission reflected in view');

-- tasks: idempotent create
insert into tasks (university_id, client_id, title) values (test.pt(), '30000000-0000-4000-8000-000000000001', 'Read ch. 7');
select test.ok(test.rows_changed($q$insert into tasks (university_id, client_id, title) values ('10000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001','Read ch. 7') on conflict (user_id, client_id) do nothing$q$) = 0, 'double-tap task creation is idempotent');
select test.ok(test.rows_changed($q$update tasks set status='done', completed_at=now() where title='Read ch. 7'$q$) = 1, 'task completion persists');

-- faculty authority
select test.login(test.uid('dan'));
select test.ok(test.n('select 1 from my_timetable where my_role = ''instructor''') = 4, 'instructor timetable');
select test.ok(test.n('select 1 from student_enrollments') = 3, 'instructor sees enrolments of own sections only');
select test.throws($q$update grade_entries set status = 'official'$q$, 'instructor cannot create official grades');
select test.ok(test.rows_changed($q$update grade_entries set score_percent = 98 where letter = 'A' and status = 'provisional'$q$) = 1, 'instructor edits provisional grade');
select test.ok(test.rows_changed($q$update grade_entries set score_percent = 1 where status = 'official'$q$) = 0, 'instructor cannot touch official grades');
select test.ok(test.n('select 1 from knowledge_chunks') = 2, 'faculty can read faculty-audience documents');
select test.ok(test.rows_changed($q$update grade_entries set published_at = now() where status = 'provisional'$q$) = 1, 'instructor publishes provisional grade');

select test.login(test.uid('maya'));
select test.ok((select gpa from student_gpa(test.pt())) = 3.81, 'GPA recomputed after publication (4.0*8 + 3.3*3)/11 = 3.81 within rounding');
select test.ok(test.n('select 1 from search_knowledge(test.pt(), ''late days'')') = 1, 'student retrieves syllabus chunk');
select test.ok(test.n('select 1 from search_knowledge(test.pt(), ''grade appeals'')') = 0, 'student cannot retrieve faculty-only handbook');

-- AI quota (limit 2 at Northfield)
select test.login(test.uid('nora'));
select test.ok(consume_ai_quota(test.nc()), 'AI quota request 1');
select test.ok(consume_ai_quota(test.nc()), 'AI quota request 2');
select test.ok(not consume_ai_quota(test.nc()), 'AI quota blocks request 3');
select test.throws(format('select consume_ai_quota(%L)', test.pt()), 'quota function refuses non-members');

-- admin: settings versioning and validation
select test.login(test.uid('padm'));
select test.throws(format($q$update university_settings set branding = '{"accent":"red"}' where university_id = %L$q$, test.pt()), 'invalid branding rejected');
select test.ok(test.rows_changed(format($q$update university_settings set branding = '{"accent":"#7C3AED"}' where university_id = %L$q$, test.pt())) = 1, 'valid branding saved');
select test.ok((select version from university_settings where university_id = test.pt()) = 2, 'settings version incremented');
select test.ok(test.n(format('select 1 from university_setting_versions where university_id = %L', test.pt())) = 2, 'previous version retained');
rollback;
