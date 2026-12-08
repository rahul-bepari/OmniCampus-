begin;
-- membership claim flow (users created by the auth system; here by the superuser)
insert into auth.users (id, aud, role, email, email_confirmed_at) values
  ('20000000-0000-4000-8000-000000000011','authenticated','authenticated','new.student@pacifictech.example', now()),
  ('20000000-0000-4000-8000-000000000012','authenticated','authenticated','outsider@gmail.example', now()),
  ('20000000-0000-4000-8000-000000000013','authenticated','authenticated','unconfirmed@pacifictech.example', null),
  ('20000000-0000-4000-8000-000000000014','authenticated','authenticated','auto@northfield.example', now());
set local role authenticated;
select test.login('20000000-0000-4000-8000-000000000011');
select test.ok((select status from claim_membership(test.pt())) = 'pending', 'domain-matching student gets a PENDING membership');
select test.ok(test.n('select 1 from announcements') = 0, 'pending member sees no tenant data');
select test.login('20000000-0000-4000-8000-000000000012');
select test.throws(format('select claim_membership(%L)', test.pt()), 'foreign email domain rejected');
select test.login('20000000-0000-4000-8000-000000000013');
select test.throws(format('select claim_membership(%L)', test.pt()), 'unconfirmed email rejected');
select test.login('20000000-0000-4000-8000-000000000014');
select test.ok((select status from claim_membership(test.nc())) = 'active', 'tenant with auto-verify activates immediately');
select test.login(test.uid('padm'));
select test.ok((select status from admin_set_membership(test.mid('20000000-0000-4000-8000-000000000011', test.pt()), 'student', 'active', 'PT-0002')) = 'active', 'admin approves membership');
select test.login('20000000-0000-4000-8000-000000000011');
select test.ok(test.n('select 1 from announcements') = 1, 'approved member now sees announcements');

-- announcements notify members (tenant-scoped) and are audited
select test.login(test.uid('padm'));
insert into announcements (university_id, title, body) values (test.pt(), 'Library closed Friday', 'Maintenance.');
select test.login(test.uid('maya'));
select test.ok(test.n($$select 1 from notifications where title = 'Library closed Friday'$$) = 1, 'member receives notification');
select test.ok(test.n('select 1 from notifications') >= 1 and test.n($$select 1 from notifications where user_id <> auth.uid()$$) = 0, 'only own notifications readable');
select test.throws($q$update notifications set title = 'edited'$q$, 'notification content immutable for users');
select test.ok(test.rows_changed($q$update notifications set read_at = now()$q$) >= 1, 'user can mark notifications read');
select test.login(test.uid('nora'));
select test.ok(test.n($$select 1 from notifications where title = 'Library closed Friday'$$) = 0, 'other tenant not notified');

-- petition workflow: student -> advisor -> registrar
select test.login(test.uid('maya'));
select test.throws(format($q$insert into petitions (university_id, course_id, justification, status) select %L, id, 'Strong results in prerequisite coursework and instructor support.', 'approved' from courses where code = 'CS 230'$q$, test.pt()), 'student cannot create an already-approved petition');
insert into petitions (university_id, course_id, justification) select test.pt(), id, 'Strong results in prerequisite coursework and instructor support.' from courses where code = 'CS 230';
select test.ok((select advisor_id from petitions) = test.uid('elena'), 'advisor assigned from advisor_assignments, not client input');
select test.throws($q$select advance_petition(id, 'advisor_approve') from petitions$q$, 'student cannot approve own petition');
select test.login(test.uid('dan'));
select test.ok(test.n('select 1 from petitions') = 0, 'unrelated faculty cannot see petition');
select test.login(test.uid('elena'));
select test.ok((select status from advance_petition((select id from petitions), 'advisor_approve', 'Qualified.')) = 'registrar_review', 'advisor forwards petition');
select test.throws($q$select advance_petition(id, 'registrar_approve') from petitions$q$, 'advisor cannot give registrar approval');
select test.login(test.uid('padm'));
select test.ok((select status from advance_petition((select id from petitions), 'registrar_approve')) = 'approved', 'registrar approves');
select test.throws($q$select advance_petition(id, 'registrar_reject') from petitions$q$, 'finished petitions cannot be changed');
select test.ok(test.n('select 1 from petition_events') = 2, 'every step recorded in event log');
select test.ok(test.n($$select 1 from audit_events where action like 'petition.%'$$) = 2, 'petition steps audited');
select test.login(test.uid('nora'));
select test.ok(test.n('select 1 from petitions') = 0, 'other tenant cannot see petitions');

-- imports: staged, validated, atomic, never overwrites
select test.login(test.uid('maya'));
select test.throws(format($q$insert into data_import_jobs (university_id, kind) values (%L,'departments')$q$, test.pt()), 'students cannot create import jobs');
select test.login(test.uid('padm'));
insert into data_import_jobs (id, university_id, kind) values ('40000000-0000-4000-8000-000000000001', test.pt(), 'departments');
select test.ok((import_stage('40000000-0000-4000-8000-000000000001', '[{"code":"CS","name":"Dup"},{"code":"PHYS","name":"Physics"},{"code":"PHYS","name":"Again"}]'))->>'rows_with_errors' = '2', 'stage reports duplicate + existing rows');
select test.throws($q$select import_commit('40000000-0000-4000-8000-000000000001')$q$, 'commit blocked while errors remain');
select test.ok(test.n('select 1 from departments') = 3, 'failed import left no partial data');
select test.ok((import_stage('40000000-0000-4000-8000-000000000001', '[{"code":"PHYS","name":"Physics"},{"code":"BIO","name":"Biology"}]'))->>'rows_with_errors' = '0', 're-stage after fixing file');
select test.ok((import_commit('40000000-0000-4000-8000-000000000001'))->>'inserted' = '2', 'commit inserts staged rows');
select test.throws($q$select import_commit('40000000-0000-4000-8000-000000000001')$q$, 'commit is not repeatable');
select test.ok(test.n('select 1 from departments') = 5, 'departments imported');
insert into data_import_jobs (id, university_id, kind) values ('40000000-0000-4000-8000-000000000002', test.pt(), 'courses');
select test.ok((import_stage('40000000-0000-4000-8000-000000000002', '[{"code":"CS 300","title":"Compilers","credits":"4","department_code":"CS"},{"code":"X 1","title":"Bad","credits":"99","department_code":"NOPE"}]'))->>'rows_with_errors' = '1', 'course validation catches bad credits and unknown department');
select test.login(test.uid('nadm'));
select test.throws($q$select import_stage('40000000-0000-4000-8000-000000000002', '[]')$q$, 'another tenant admin cannot stage the job');
select test.ok(test.n('select 1 from data_import_jobs') = 0, 'import jobs are tenant-scoped');

-- community moderation
select test.login(test.uid('maya'));
select test.ok(test.rows_changed($q$insert into reports (university_id, post_id, reason) select university_id, id, 'spam content' from posts limit 1$q$) = 1, 'member reports a post');
select test.login(test.uid('dan'));
select test.throws($q$update reports set status = 'actioned'$q$ || ' returning 1/0', 'faculty (non-moderator) cannot resolve reports');
rollback;
