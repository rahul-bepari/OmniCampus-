begin;
set local role authenticated;
select test.login(test.uid('maya'));
select test.ok(test.n('select 1 from announcements') = 1, 'student sees only own-university announcements');
select test.ok(test.n('select 1 from universities') = 1, 'student sees only own university row');
select test.ok(test.n($$select 1 from announcements where title like 'Northfield%'$$) = 0, 'other tenant announcement invisible even by direct filter');
select test.ok(test.n('select 1 from student_enrollments') = 5, 'student sees only own enrolments');
select test.ok(test.n('select 1 from grade_entries') = 2, 'unpublished/provisional grade is hidden from student');
select test.ok(test.n('select 1 from tasks') = 1, 'student sees only own tasks');
select test.ok(test.n(format('select 1 from tasks where user_id = %L', test.uid('nora'))) = 0, 'cannot read another user''s tasks by identifier');
select test.ok(test.n('select 1 from payment_records') = 1, 'student sees own payment record');
select test.ok(test.n('select 1 from platform_admins') = 0, 'platform_admins unreadable');
select test.ok(test.n('select 1 from audit_events') = 0, 'students cannot read audit events');
select test.ok(test.n('select 1 from data_import_jobs') = 0, 'students cannot read import jobs');

-- write attacks
select test.throws(format($q$insert into announcements (university_id,title,body) values (%L,'x','y')$q$, test.pt()), 'student cannot publish announcements');
select test.throws(format($q$insert into announcements (university_id,title,body) values (%L,'x','y')$q$, test.nc()), 'student cannot publish in another tenant');
select test.throws(format($q$insert into tasks (university_id,title) values (%L,'sneaky')$q$, test.nc()), 'cannot create task in a university where not a member');
select test.throws(format($q$insert into tasks (university_id,user_id,title) values (%L,%L,'forged')$q$, test.pt(), test.uid('nora')), 'cannot create task for another user');
select test.ok(test.rows_changed($q$update university_memberships set role = 'university_admin'$q$) = 0, 'role self-escalation updates zero rows');
select test.throws(format($q$insert into university_memberships (university_id,user_id,role,status) values (%L,%L,'university_admin','active')$q$, test.nc(), test.uid('maya')), 'cannot insert own membership');
select test.throws(format($q$insert into platform_admins (user_id) values (%L)$q$, test.uid('maya')), 'cannot grant self platform admin');
select test.ok(test.rows_changed($q$update grade_entries set grade_points = 4.0, letter='A'$q$) = 0, 'student cannot edit grades');
select test.throws($q$update universities set email_domains = '{evil.example}'$q$, 'student cannot edit university domains');
select test.ok(test.rows_changed(format($q$update tasks set title = 'hijack' where user_id = %L$q$, test.uid('nora'))) = 0, 'cannot update another user''s task');

-- community privacy
select test.ok(test.n('select 1 from posts') = 2, 'member of private pod sees both posts');
select test.login(test.uid('elena'));
select test.ok(test.n('select 1 from posts') = 1, 'non-member cannot see private pod posts');
select test.ok(test.n('select 1 from communities') = 1, 'private community hidden from non-members');

-- other tenant
select test.login(test.uid('nora'));
select test.ok(test.n('select 1 from announcements') = 1, 'tenant B sees only tenant B announcements');
select test.ok(test.n('select 1 from posts') = 0, 'tenant B cannot see tenant A posts');
select test.ok(test.n('select 1 from courses where university_id = ' || quote_literal(test.pt())) = 0, 'tenant B cannot read tenant A catalog');
select test.ok(test.n('select 1 from search_knowledge(' || quote_literal(test.pt()) || ', ''late days'')') = 0, 'knowledge retrieval cannot cross tenants');
select test.ok((select gpa from student_gpa(test.pt())) is null, 'GPA for foreign tenant is empty');
select test.ok((select gpa from student_gpa(test.nc())) = 10.0, 'GPA honours the 10-point scale and rounding of the tenant');

-- admins are tenant-scoped
select test.login(test.uid('padm'));
select test.ok(test.n('select 1 from grade_entries') = 3, 'university admin sees all grades of own university only');
select test.ok(test.n('select 1 from announcements') = 1, 'admin sees only own announcements');
select test.throws(format($q$insert into announcements (university_id,title,body) values (%L,'x','y')$q$, test.nc()), 'admin cannot publish into another tenant');
select test.ok(test.rows_changed(format($q$update university_settings set branding = '{"accent":"#000000"}' where university_id = %L$q$, test.nc())) = 0, 'admin cannot edit another tenant settings');
select test.throws(format($q$select admin_set_membership(%L,'university_admin','active')$q$, test.mid(test.uid('nora'), test.nc())), 'admin cannot manage other tenant members');
select test.throws(format($q$select admin_set_membership(%L,'student','suspended')$q$, test.mid(test.uid('padm'), test.pt())), 'admin cannot change own membership');
select test.throws(format($q$insert into course_sections (university_id,course_id,term_id) select %L, %L, t.id from academic_terms t where t.university_id = %L limit 1$q$, test.pt(), test.any_course(test.nc()), test.pt()), 'cross-tenant foreign keys are rejected');
select test.ok(test.n('select 1 from audit_events') > 0, 'admin can read audit trail');
select test.ok(test.n(format('select 1 from audit_events where university_id = %L', test.nc())) = 0, 'audit trail is tenant-scoped');

-- anonymous
reset role; set local role anon;
select test.throws('select 1 from tasks', 'anon cannot read tenant tables');
select test.throws('select 1 from universities', 'anon cannot read universities table directly');
select test.ok((select count(*) from list_public_universities()) = 2, 'anon can list public university cards');
rollback;
