begin;
insert into universities (id, slug, name, short_name, country, email_domains)
  values ('10000000-0000-4000-8000-0000000000e1','pc-test','PC Test','PCT','BD','{pc.test}');
insert into auth.users (id, aud, role, email, email_confirmed_at) values
  ('20000000-0000-4000-8000-0000000000f1','authenticated','authenticated','a@pc.test', now()),
  ('20000000-0000-4000-8000-0000000000f2','authenticated','authenticated','b@pc.test', now()),
  ('20000000-0000-4000-8000-0000000000f3','authenticated','authenticated','outsider@pc.test', now());
insert into university_memberships (university_id, user_id, role, status) values
  ('10000000-0000-4000-8000-0000000000e1','20000000-0000-4000-8000-0000000000f1','student','active'),
  ('10000000-0000-4000-8000-0000000000e1','20000000-0000-4000-8000-0000000000f2','student','active');

set local role authenticated;
select test.login('20000000-0000-4000-8000-0000000000f1');
insert into personal_classes (university_id, code, title, weekday, starts_at, ends_at, room)
  select '10000000-0000-4000-8000-0000000000e1', 'CSE204', 'Digital Logic Design', d, '09:30', '11:00', 'Room 301' from unnest(array[1,3]) d;
select test.ok(test.n('select 1 from personal_classes') = 2, 'student adds one class on two days (user_id defaults to the caller)');
select test.ok((select string_agg(user_id::text, ',') from personal_classes) = '20000000-0000-4000-8000-0000000000f1' || ',' || '20000000-0000-4000-8000-0000000000f1', 'rows belong to the caller');
select test.throws($q$insert into personal_classes (university_id, code, weekday, starts_at, ends_at) values ('10000000-0000-4000-8000-0000000000e1','X1',2,'11:00','10:00')$q$, 'end must be after start');
select test.throws($q$insert into personal_classes (university_id, code, weekday, starts_at, ends_at) values ('10000000-0000-4000-8000-0000000000e1','X1',8,'10:00','11:00')$q$, 'weekday must be 1-7');
select test.throws($q$insert into personal_classes (university_id, user_id, code, weekday, starts_at, ends_at) values ('10000000-0000-4000-8000-0000000000e1','20000000-0000-4000-8000-0000000000f2','X1',2,'10:00','11:00')$q$, 'cannot add a class for someone else');

select test.login('20000000-0000-4000-8000-0000000000f2');
select test.ok(test.n('select 1 from personal_classes') = 0, 'another student cannot see them');
delete from personal_classes;
select test.login('20000000-0000-4000-8000-0000000000f1');
select test.ok(test.n('select 1 from personal_classes') = 2, 'another student cannot delete them');

select test.login('20000000-0000-4000-8000-0000000000f3');
select test.throws($q$insert into personal_classes (university_id, code, weekday, starts_at, ends_at) values ('10000000-0000-4000-8000-0000000000e1','X1',2,'10:00','11:00')$q$, 'non-member cannot add classes');

select test.login('20000000-0000-4000-8000-0000000000f1');
delete from personal_classes where weekday = 3;
select test.ok(test.n('select 1 from personal_classes') = 1, 'owner can delete a class');
reset role;
set local role anon;
select test.throws('select * from personal_classes', 'anonymous has no access');
rollback;
