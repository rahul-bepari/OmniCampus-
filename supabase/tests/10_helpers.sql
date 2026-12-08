create schema test;
grant usage on schema test to anon, authenticated;
create function test.uid(n text) returns uuid language sql immutable as $$
  select case n when 'maya' then '20000000-0000-4000-8000-000000000001' when 'dan' then '20000000-0000-4000-8000-000000000002'
   when 'elena' then '20000000-0000-4000-8000-000000000003' when 'padm' then '20000000-0000-4000-8000-000000000004'
   when 'nora' then '20000000-0000-4000-8000-000000000005' when 'nadm' then '20000000-0000-4000-8000-000000000006'
   when 'plat' then '20000000-0000-4000-8000-000000000007' end::uuid $$;
create function test.pt() returns uuid language sql immutable as $$ select '10000000-0000-4000-8000-000000000001'::uuid $$;
create function test.nc() returns uuid language sql immutable as $$ select '10000000-0000-4000-8000-000000000002'::uuid $$;
create function test.login(p_user uuid) returns void language plpgsql as $$
begin perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated')::text, true); end $$;
create function test.ok(p_cond boolean, p_msg text) returns void language plpgsql as $$
begin
  if p_cond is not true then raise exception 'TEST FAILED: %', p_msg; end if;
  raise notice 'ok - %', p_msg;
end $$;
-- Passes only if the statement raises an error (RLS violation, permission denied, check failure...).
create function test.throws(p_sql text, p_msg text) returns void language plpgsql as $$
begin
  begin execute p_sql; exception when others then raise notice 'ok - % (%)', p_msg, sqlerrm; return; end;
  raise exception 'TEST FAILED (statement succeeded but must be rejected): %', p_msg;
end $$;
create function test.rows_changed(p_sql text) returns bigint language plpgsql as $$
declare n bigint; begin execute p_sql; get diagnostics n = row_count; return n; end $$;
create function test.n(p_sql text) returns bigint language plpgsql as $$
declare n bigint; begin execute 'select count(*) from (' || p_sql || ') q' into n; return n; end $$;
create function test.mid(p_user uuid, p_uni uuid) returns uuid language sql security definer as $$
  select id from public.university_memberships where user_id = p_user and university_id = p_uni $$;
create function test.any_course(p_uni uuid) returns uuid language sql security definer as $$
  select id from public.courses where university_id = p_uni limit 1 $$;
grant execute on all functions in schema test to anon, authenticated;
