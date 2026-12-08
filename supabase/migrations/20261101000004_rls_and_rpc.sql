-- Row-Level Security, tenant-integrity triggers and privileged RPCs.
-- Tenant is always derived from university_memberships for auth.uid(); never from client input.

-- ---------- more helpers ----------
create function app.my_role(p_uni uuid) returns public.membership_role
language sql stable security definer set search_path = public, pg_temp as $$
  select m.role from public.university_memberships m
  where m.university_id = p_uni and m.user_id = auth.uid() and m.status = 'active' $$;
create function app.owns_enrollment(p_enrollment uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.student_enrollments e where e.id = p_enrollment and e.student_id = auth.uid()) $$;
create function app.enrollment_instructor(p_enrollment uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.student_enrollments e
    join public.course_sections s on s.id = e.section_id
    where e.id = p_enrollment and s.instructor_id = auth.uid()) $$;
create function app.can_see_post(p_post uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.posts p where p.id = p_post and app.can_see_community(p.community_id)) $$;
create function app.can_join_community(p_community uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.communities c where c.id = p_community and not c.is_private and app.is_member(c.university_id)) $$;
create function app.petition_visible(p_petition uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.petitions p where p.id = p_petition
    and (p.student_id = auth.uid() or p.advisor_id = auth.uid() or app.is_admin(p.university_id))) $$;
create function app.conversation_owned(p_conv uuid) returns boolean
language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.ai_conversations c where c.id = p_conv and c.user_id = auth.uid()) $$;

-- ---------- cross-tenant reference guard (prevents linking rows across universities) ----------
create function app.enforce_same_tenant() returns trigger language plpgsql
security definer set search_path = public, pg_temp as $$
declare v_col text := tg_argv[0]; v_parent text := tg_argv[1]; v_ref uuid; v_uni uuid;
begin
  v_ref := nullif(to_jsonb(new) ->> v_col, '')::uuid;
  if v_ref is null then return new; end if;
  execute format('select university_id from public.%I where id = $1', v_parent) into v_uni using v_ref;
  if v_uni is distinct from (to_jsonb(new) ->> 'university_id')::uuid then
    raise exception 'cross-tenant reference rejected (% -> %)', v_col, v_parent using errcode = '23514';
  end if;
  return new;
end $$;

do $$
declare r record;
begin
  for r in select * from (values
    ('programs','department_id','departments'), ('courses','department_id','departments'),
    ('course_sections','course_id','courses'), ('course_sections','term_id','academic_terms'),
    ('student_enrollments','section_id','course_sections'), ('class_sessions','section_id','course_sections'),
    ('class_sessions','location_id','campus_locations'), ('course_materials','section_id','course_sections'),
    ('assignments','section_id','course_sections'), ('assignment_submissions','assignment_id','assignments'),
    ('grade_entries','enrollment_id','student_enrollments'), ('attendance_records','enrollment_id','student_enrollments'),
    ('posts','community_id','communities'), ('comments','post_id','posts'), ('reports','post_id','posts'),
    ('petitions','course_id','courses'), ('knowledge_chunks','document_id','knowledge_documents'),
    ('campus_events','location_id','campus_locations'), ('university_settings','default_grading_scheme_id','grading_schemes'),
    ('university_memberships','department_id','departments'), ('university_memberships','program_id','programs'),
    ('tasks','university_id','universities')
  ) as t(tbl, col, parent) loop
    if r.tbl = 'tasks' then continue; end if;
    execute format('create trigger tenant_guard_%s_%s before insert or update on public.%I
                    for each row execute function app.enforce_same_tenant(%L, %L)',
                   r.tbl, r.col, r.tbl, r.col, r.parent);
  end loop;
end $$;
-- university_settings uses university_id as PK (not "id") so the guard reads the column directly:
drop trigger tenant_guard_university_settings_default_grading_scheme_id on public.university_settings;
create function app.settings_scheme_guard() returns trigger language plpgsql
security definer set search_path = public, pg_temp as $$
begin
  if new.default_grading_scheme_id is not null and not exists
     (select 1 from public.grading_schemes g where g.id = new.default_grading_scheme_id and g.university_id = new.university_id)
  then raise exception 'grading scheme belongs to another university' using errcode = '23514'; end if;
  return new;
end $$;
create trigger settings_scheme_guard before insert or update on public.university_settings
  for each row execute function app.settings_scheme_guard();

-- Enrolments: the student must be an active member; instructors must be faculty of the same tenant.
create function app.enrollment_member_guard() returns trigger language plpgsql
security definer set search_path = public, pg_temp as $$
begin
  if not exists (select 1 from public.university_memberships m where m.university_id = new.university_id
       and m.user_id = new.student_id and m.status = 'active' and m.role = 'student') then
    raise exception 'student is not an active student member of this university' using errcode = '23514';
  end if;
  return new;
end $$;
create trigger enrollment_member_guard before insert or update on public.student_enrollments
  for each row execute function app.enrollment_member_guard();
create function app.instructor_guard() returns trigger language plpgsql
security definer set search_path = public, pg_temp as $$
begin
  if new.instructor_id is not null and not exists (select 1 from public.university_memberships m
      where m.university_id = new.university_id and m.user_id = new.instructor_id
        and m.status = 'active' and m.role in ('faculty','university_admin')) then
    raise exception 'instructor is not faculty of this university' using errcode = '23514';
  end if;
  return new;
end $$;
create trigger instructor_guard before insert or update on public.course_sections
  for each row execute function app.instructor_guard();

-- ---------- enable RLS everywhere ----------
do $$ declare t text; begin
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('alter table public.%I enable row level security', t);
  end loop;
end $$;

-- ---------- generic tenant-content policies: members read, university admins write ----------
do $$ declare t text; begin
  foreach t in array array['campuses','departments','programs','academic_terms','grading_schemes','campus_locations',
    'courses','course_sections','class_sessions','campus_events','library_items','career_opportunities',
    'announcements','feature_flags'] loop
    execute format('create policy member_read on public.%I for select to authenticated using (app.is_member(university_id))', t);
    execute format('create policy admin_write on public.%I for all to authenticated using (app.is_admin(university_id)) with check (app.is_admin(university_id))', t);
  end loop;
end $$;
create policy member_read on public.grading_scheme_rules for select to authenticated
  using (exists (select 1 from public.grading_schemes g where g.id = scheme_id));
create policy admin_write on public.grading_scheme_rules for all to authenticated
  using (exists (select 1 from public.grading_schemes g where g.id = scheme_id and app.is_admin(g.university_id)))
  with check (exists (select 1 from public.grading_schemes g where g.id = scheme_id and app.is_admin(g.university_id)));

-- universities: visible to members (the public list goes through list_public_universities()).
create policy member_read on public.universities for select to authenticated
  using (app.is_member(id) or app.is_platform_admin());
create policy admin_profile_update on public.universities for update to authenticated
  using (app.is_admin(id)) with check (app.is_admin(id));
revoke update on public.universities from authenticated;
grant update (name, short_name, timezone) on public.universities to authenticated;

create policy member_read on public.university_settings for select to authenticated using (app.is_member(university_id));
create policy admin_update on public.university_settings for update to authenticated
  using (app.is_admin(university_id)) with check (app.is_admin(university_id));
revoke update on public.university_settings from authenticated;
grant update (branding, config, default_grading_scheme_id) on public.university_settings to authenticated;
create policy admin_read on public.university_setting_versions for select to authenticated using (app.is_admin(university_id));

-- identity
create policy read_visible on public.user_profiles for select to authenticated
  using (user_id = auth.uid() or app.shares_university(user_id));
create policy insert_own on public.user_profiles for insert to authenticated with check (user_id = auth.uid());
create policy update_own on public.user_profiles for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy read_own_or_admin on public.university_memberships for select to authenticated
  using (user_id = auth.uid() or app.is_admin(university_id));      -- no client write policies at all
create policy read_advising on public.advisor_assignments for select to authenticated
  using (student_id = auth.uid() or advisor_id = auth.uid() or app.is_admin(university_id));
create policy admin_write on public.advisor_assignments for all to authenticated
  using (app.is_admin(university_id)) with check (app.is_admin(university_id));
create policy audit_read on public.audit_events for select to authenticated
  using (app.is_admin(university_id) or app.is_platform_admin());

-- academics
create policy read_enrol on public.student_enrollments for select to authenticated
  using (student_id = auth.uid() or app.is_section_instructor(section_id) or app.is_admin(university_id));
create policy admin_write on public.student_enrollments for all to authenticated
  using (app.is_admin(university_id)) with check (app.is_admin(university_id));

create policy read_assign on public.assignments for select to authenticated
  using (app.is_admin(university_id) or app.is_section_instructor(section_id) or (published and app.is_enrolled(section_id)));
create policy staff_write on public.assignments for all to authenticated
  using (app.is_admin(university_id) or app.is_section_instructor(section_id))
  with check ((app.is_admin(university_id) or app.is_section_instructor(section_id)) and app.is_member(university_id));

create policy read_mat on public.course_materials for select to authenticated
  using (app.is_admin(university_id) or app.is_section_instructor(section_id) or app.is_enrolled(section_id));
create policy staff_write on public.course_materials for all to authenticated
  using (app.is_admin(university_id) or app.is_section_instructor(section_id))
  with check (app.is_admin(university_id) or app.is_section_instructor(section_id));

create policy read_sub on public.assignment_submissions for select to authenticated
  using (student_id = auth.uid() or app.is_admin(university_id)
         or exists (select 1 from public.assignments a where a.id = assignment_id and app.is_section_instructor(a.section_id)));
create policy submit_own on public.assignment_submissions for insert to authenticated
  with check (student_id = auth.uid() and exists (select 1 from public.assignments a
     where a.id = assignment_id and a.university_id = assignment_submissions.university_id and app.is_enrolled(a.section_id)));

create policy read_grade on public.grade_entries for select to authenticated
  using ((published_at is not null and app.owns_enrollment(enrollment_id))
         or app.enrollment_instructor(enrollment_id) or app.is_admin(university_id));
create policy write_grade on public.grade_entries for all to authenticated
  using ((app.enrollment_instructor(enrollment_id) and status = 'provisional') or app.is_admin(university_id))
  with check ((app.enrollment_instructor(enrollment_id) and status = 'provisional') or app.is_admin(university_id));

create policy read_att on public.attendance_records for select to authenticated
  using ((verified and app.owns_enrollment(enrollment_id)) or app.enrollment_instructor(enrollment_id) or app.is_admin(university_id));
create policy write_att on public.attendance_records for all to authenticated
  using (app.enrollment_instructor(enrollment_id) or app.is_admin(university_id))
  with check (app.enrollment_instructor(enrollment_id) or app.is_admin(university_id));

-- productivity (strictly personal)
create policy own on public.tasks for all to authenticated
  using (user_id = auth.uid() and app.is_member(university_id))
  with check (user_id = auth.uid() and app.is_member(university_id));
create policy own on public.study_sessions for all to authenticated
  using (user_id = auth.uid() and app.is_member(university_id))
  with check (user_id = auth.uid() and app.is_member(university_id));

-- services / payments
create policy own_or_admin_read on public.service_requests for select to authenticated
  using (user_id = auth.uid() or app.is_admin(university_id));
create policy create_own on public.service_requests for insert to authenticated
  with check (user_id = auth.uid() and status = 'open' and app.is_member(university_id));
create policy admin_update on public.service_requests for update to authenticated
  using (app.is_admin(university_id)) with check (app.is_admin(university_id));
create policy own_read on public.payment_records for select to authenticated using (student_id = auth.uid());

create policy own on public.saved_opportunities for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- community
create policy visible on public.communities for select to authenticated using (app.can_see_community(id));
create policy create_in_my_university on public.communities for insert to authenticated
  with check (created_by = auth.uid() and app.is_member(university_id));
create policy mod_update on public.communities for update to authenticated
  using (app.is_community_mod(id)) with check (app.is_community_mod(id));
create policy read_members on public.community_memberships for select to authenticated
  using (user_id = auth.uid() or app.is_community_mod(community_id));
create policy join_public on public.community_memberships for insert to authenticated
  with check ((user_id = auth.uid() and role = 'member' and app.can_join_community(community_id))
              or (role = 'member' and app.is_community_mod(community_id)
                  and exists (select 1 from public.communities c join public.university_memberships m
                              on m.university_id = c.university_id and m.user_id = community_memberships.user_id and m.status = 'active'
                              where c.id = community_id)));
create policy leave_or_remove on public.community_memberships for delete to authenticated
  using (user_id = auth.uid() or app.is_community_mod(community_id));

create policy read_posts on public.posts for select to authenticated
  using (app.can_see_community(community_id) and (deleted_at is null or author_id = auth.uid() or app.is_community_mod(community_id)));
create policy write_posts on public.posts for insert to authenticated
  with check (author_id = auth.uid() and app.can_see_community(community_id)
    and exists (select 1 from public.community_memberships m where m.community_id = posts.community_id and m.user_id = auth.uid()));
create policy edit_posts on public.posts for update to authenticated
  using (author_id = auth.uid() or app.is_community_mod(community_id))
  with check (author_id = auth.uid() or app.is_community_mod(community_id));
create policy read_comments on public.comments for select to authenticated using (app.can_see_post(post_id));
create policy write_comments on public.comments for insert to authenticated
  with check (author_id = auth.uid() and app.can_see_post(post_id));
create policy read_reactions on public.reactions for select to authenticated using (app.can_see_post(post_id));
create policy own_reactions on public.reactions for insert to authenticated
  with check (user_id = auth.uid() and app.can_see_post(post_id));
create policy del_reactions on public.reactions for delete to authenticated using (user_id = auth.uid());
create policy own on public.saved_posts for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid() and app.can_see_post(post_id));
create policy report_post on public.reports for insert to authenticated
  with check (reporter_id = auth.uid() and app.can_see_post(post_id));
create policy read_reports on public.reports for select to authenticated
  using (reporter_id = auth.uid() or app.is_admin(university_id)
         or exists (select 1 from public.posts p where p.id = post_id and app.is_community_mod(p.community_id)));
create policy resolve_reports on public.reports for update to authenticated
  using (app.is_admin(university_id)
         or exists (select 1 from public.posts p where p.id = post_id and app.is_community_mod(p.community_id)))
  with check (true);

-- notifications (rows are created by trusted functions only)
create policy own_read on public.notifications for select to authenticated using (user_id = auth.uid());
create policy own_mark on public.notifications for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
revoke update on public.notifications from authenticated;
grant update (read_at) on public.notifications to authenticated;
create policy own on public.notification_preferences for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy own on public.device_tokens for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- AI
create policy read_doc on public.knowledge_documents for select to authenticated
  using (app.my_role(university_id) = any (audience));
create policy admin_write on public.knowledge_documents for all to authenticated
  using (app.is_admin(university_id)) with check (app.is_admin(university_id));
create policy read_chunk on public.knowledge_chunks for select to authenticated
  using (exists (select 1 from public.knowledge_documents d where d.id = document_id));
create policy admin_write on public.knowledge_chunks for all to authenticated
  using (app.is_admin(university_id)) with check (app.is_admin(university_id));
create policy own on public.ai_conversations for all to authenticated
  using (user_id = auth.uid() and app.is_member(university_id))
  with check (user_id = auth.uid() and app.is_member(university_id));
create policy own on public.ai_messages for all to authenticated
  using (app.conversation_owned(conversation_id)) with check (app.conversation_owned(conversation_id));
create policy own_read on public.ai_usage for select to authenticated using (user_id = auth.uid());

-- petitions
create policy read_petition on public.petitions for select to authenticated
  using (student_id = auth.uid() or advisor_id = auth.uid() or app.is_admin(university_id));
create policy create_petition on public.petitions for insert to authenticated
  with check (student_id = auth.uid() and status = 'advisor_review' and app.has_role(university_id, 'student'));
create policy read_events on public.petition_events for select to authenticated using (app.petition_visible(petition_id));

-- imports / integrations (admin only)
create policy admin_all on public.data_import_jobs for all to authenticated
  using (app.is_admin(university_id)) with check (app.is_admin(university_id) and created_by = auth.uid());
create policy admin_read on public.data_import_rows for select to authenticated
  using (exists (select 1 from public.data_import_jobs j where j.id = job_id and app.is_admin(j.university_id)));
create policy admin_all on public.integration_configs for all to authenticated
  using (app.is_admin(university_id)) with check (app.is_admin(university_id));
-- platform_admins: RLS enabled, no policy => unreachable from clients.

-- ---------- triggers ----------
create function app.handle_new_user() returns trigger language plpgsql
security definer set search_path = public, pg_temp as $$
begin
  insert into public.user_profiles (user_id, display_name)
  values (new.id, left(coalesce(nullif(new.raw_user_meta_data ->> 'display_name',''), split_part(new.email,'@',1), 'Student'), 80))
  on conflict do nothing;
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users for each row execute function app.handle_new_user();

create function app.community_owner() returns trigger language plpgsql
security definer set search_path = public, pg_temp as $$
begin
  insert into public.community_memberships (community_id, user_id, role) values (new.id, new.created_by, 'owner');
  return new;
end $$;
create trigger community_owner after insert on public.communities for each row execute function app.community_owner();

create function app.announcement_side_effects() returns trigger language plpgsql
security definer set search_path = public, pg_temp as $$
begin
  perform app.audit(new.university_id, 'announcement.publish', 'announcements', new.id::text, jsonb_build_object('title', new.title));
  insert into public.notifications (university_id, user_id, category, title, deep_link, dedupe_key)
  select new.university_id, m.user_id, 'announcement', new.title, '/announcements/'||new.id, 'ann:'||new.id
  from public.university_memberships m
  where m.university_id = new.university_id and m.status = 'active'
    and coalesce((select np.enabled from public.notification_preferences np
                  where np.user_id = m.user_id and np.category = 'announcement'), true)
  on conflict do nothing;
  return new;
end $$;
create trigger announcement_side_effects after insert on public.announcements
  for each row execute function app.announcement_side_effects();

create function app.grade_audit() returns trigger language plpgsql
security definer set search_path = public, pg_temp as $$
begin
  perform app.audit(new.university_id, 'grade.'||lower(tg_op), 'grade_entries', new.id::text,
    jsonb_build_object('status', new.status, 'published', new.published_at is not null));
  return new;
end $$;
create trigger grade_audit after insert or update on public.grade_entries
  for each row execute function app.grade_audit();

create function app.petition_defaults() returns trigger language plpgsql
security definer set search_path = public, pg_temp as $$
begin
  select a.advisor_id into new.advisor_id from public.advisor_assignments a
    where a.university_id = new.university_id and a.student_id = new.student_id;
  if new.advisor_id is null then raise exception 'no advisor assigned; contact the registrar' using errcode = '23514'; end if;
  return new;
end $$;
create trigger petition_defaults before insert on public.petitions
  for each row execute function app.petition_defaults();

-- ---------- RPCs ----------
create function public.list_public_universities()
returns table (id uuid, slug text, name text, short_name text, accent text, is_demo boolean, sso_domain text)
language sql stable security definer set search_path = public, pg_temp as $$
  select u.id, u.slug, u.name, u.short_name, coalesce(s.branding ->> 'accent', '#4F46E5'), u.is_demo, s.sso_domain
  from public.universities u left join public.university_settings s on s.university_id = u.id
  where u.status = 'active' order by u.name $$;

-- Students request membership; email domain must be accepted and confirmed.
-- Membership stays 'pending' until the university verifies, unless it opted in to domain auto-verification.
create function public.claim_membership(p_university uuid)
returns public.university_memberships language plpgsql security definer set search_path = public, pg_temp as $$
declare v_email text; v_confirmed timestamptz; v_dom text; v_u public.universities;
        v_auto boolean; v_row public.university_memberships;
begin
  if auth.uid() is null then raise exception 'not authenticated' using errcode = '28000'; end if;
  select email, email_confirmed_at into v_email, v_confirmed from auth.users where id = auth.uid();
  select * into v_u from public.universities where id = p_university and status = 'active';
  if not found then raise exception 'unknown university' using errcode = 'P0002'; end if;
  if v_confirmed is null then raise exception 'confirm your email first' using errcode = '42501'; end if;
  v_dom := lower(split_part(v_email, '@', 2));
  if not (v_dom = any (v_u.email_domains) or exists (select 1 from unnest(v_u.email_domains) d where v_dom like '%.' || d)) then
    raise exception 'email domain not accepted by this university' using errcode = '42501';
  end if;
  select coalesce((config ->> 'auto_verify_email_domain')::boolean, false) into v_auto
    from public.university_settings where university_id = p_university;
  insert into public.university_memberships (university_id, user_id, role, status)
  values (p_university, auth.uid(), 'student', (case when coalesce(v_auto,false) then 'active' else 'pending' end)::public.membership_status)
  on conflict (university_id, user_id) do nothing;
  select * into v_row from public.university_memberships where university_id = p_university and user_id = auth.uid();
  perform app.audit(p_university, 'membership.claim', 'university_memberships', v_row.id::text, jsonb_build_object('status', v_row.status));
  return v_row;
end $$;

create function public.admin_set_membership(p_membership uuid, p_role public.membership_role,
  p_status public.membership_status, p_student_number text default null)
returns public.university_memberships language plpgsql security definer set search_path = public, pg_temp as $$
declare v_m public.university_memberships;
begin
  select * into v_m from public.university_memberships where id = p_membership;
  if not found or not app.is_admin(v_m.university_id) then
    raise exception 'not authorised' using errcode = '42501'; end if;
  if v_m.user_id = auth.uid() then raise exception 'administrators cannot change their own membership' using errcode = '42501'; end if;
  update public.university_memberships set role = p_role, status = p_status,
      student_number = coalesce(p_student_number, student_number)
    where id = p_membership returning * into v_m;
  perform app.audit(v_m.university_id, 'membership.update', 'university_memberships', v_m.id::text,
                    jsonb_build_object('role', p_role, 'status', p_status));
  return v_m;
end $$;

create function public.advance_petition(p_petition uuid, p_action text, p_note text default null)
returns public.petitions language plpgsql security definer set search_path = public, pg_temp as $$
declare v_p public.petitions; v_new text;
begin
  select * into v_p from public.petitions where id = p_petition for update;
  if not found then raise exception 'petition not found' using errcode = 'P0002'; end if;
  if p_action in ('advisor_approve','advisor_reject') then
    if v_p.advisor_id is distinct from auth.uid() or v_p.status <> 'advisor_review' then
      raise exception 'not authorised for this step' using errcode = '42501'; end if;
    v_new := case p_action when 'advisor_approve' then 'registrar_review' else 'rejected' end;
  elsif p_action in ('registrar_approve','registrar_reject') then
    if not app.is_admin(v_p.university_id) or v_p.status <> 'registrar_review' then
      raise exception 'not authorised for this step' using errcode = '42501'; end if;
    v_new := case p_action when 'registrar_approve' then 'approved' else 'rejected' end;
  elsif p_action = 'withdraw' then
    if v_p.student_id <> auth.uid() or v_p.status not in ('advisor_review','registrar_review') then
      raise exception 'not authorised for this step' using errcode = '42501'; end if;
    v_new := 'withdrawn';
  else raise exception 'unknown action' using errcode = '22023'; end if;
  update public.petitions set status = v_new where id = p_petition returning * into v_p;
  insert into public.petition_events (petition_id, actor_id, action, note) values (p_petition, auth.uid(), p_action, p_note);
  perform app.audit(v_p.university_id, 'petition.'||p_action, 'petitions', v_p.id::text, jsonb_build_object('status', v_new));
  return v_p;
end $$;

-- ---------- data import: stage -> validate -> preview -> commit (atomic) ----------
create function public.import_stage(p_job uuid, p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare v_job public.data_import_jobs; r jsonb; n int := 0; v_err text[]; v_total int; v_bad int;
        v_seen text[] := '{}'; v_key text; v_credits numeric;
begin
  select * into v_job from public.data_import_jobs where id = p_job for update;
  if not found or not app.is_admin(v_job.university_id) then raise exception 'not authorised' using errcode = '42501'; end if;
  if v_job.status not in ('created','staged') then raise exception 'job already %', v_job.status using errcode = '55000'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 5000 then
    raise exception 'rows must be an array of at most 5000 items' using errcode = '22023'; end if;
  delete from public.data_import_rows where job_id = p_job;
  for r in select * from jsonb_array_elements(p_rows) loop
    n := n + 1; v_err := '{}';
    v_key := upper(trim(coalesce(r ->> 'code','')));
    if v_key !~ '^[A-Z0-9][A-Z0-9 -]{1,19}$' then v_err := array_append(v_err, 'invalid or missing code'); end if;
    if v_key = any (v_seen) then v_err := array_append(v_err, 'duplicate code in file'); end if;
    v_seen := array_append(v_seen, v_key);
    if v_job.kind = 'departments' then
      if trim(coalesce(r ->> 'name','')) = '' then v_err := array_append(v_err, 'name is required'); end if;
      if exists (select 1 from public.departments d where d.university_id = v_job.university_id and upper(d.code) = v_key) then
        v_err := array_append(v_err, 'department already exists (existing records are never overwritten)'); end if;
    else
      if trim(coalesce(r ->> 'title','')) = '' then v_err := array_append(v_err, 'title is required'); end if;
      begin v_credits := (r ->> 'credits')::numeric; exception when others then v_credits := null; end;
      if v_credits is null or v_credits < 0 or v_credits > 30 then v_err := array_append(v_err, 'credits must be a number from 0 to 30'); end if;
      if coalesce(r ->> 'department_code','') <> '' and not exists
         (select 1 from public.departments d where d.university_id = v_job.university_id and upper(d.code) = upper(r ->> 'department_code')) then
        v_err := array_append(v_err, 'unknown department_code'); end if;
      if exists (select 1 from public.courses c where c.university_id = v_job.university_id and upper(c.code) = v_key) then
        v_err := array_append(v_err, 'course already exists (existing records are never overwritten)'); end if;
    end if;
    insert into public.data_import_rows (job_id, row_no, data, errors) values (p_job, n, r, v_err);
  end loop;
  select count(*), count(*) filter (where cardinality(errors) > 0) into v_total, v_bad from public.data_import_rows where job_id = p_job;
  update public.data_import_jobs set status = 'staged', summary = jsonb_build_object('rows', v_total, 'rows_with_errors', v_bad) where id = p_job;
  return jsonb_build_object('rows', v_total, 'rows_with_errors', v_bad);
end $$;

create function public.import_commit(p_job uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare v_job public.data_import_jobs; v_n int;
begin
  select * into v_job from public.data_import_jobs where id = p_job for update;
  if not found or not app.is_admin(v_job.university_id) then raise exception 'not authorised' using errcode = '42501'; end if;
  if v_job.status <> 'staged' then raise exception 'job is % (must be staged)', v_job.status using errcode = '55000'; end if;
  if exists (select 1 from public.data_import_rows where job_id = p_job and cardinality(errors) > 0) then
    raise exception 'staged data still has errors; fix the file and re-stage' using errcode = '22023'; end if;
  if v_job.kind = 'departments' then
    insert into public.departments (university_id, code, name)
      select v_job.university_id, upper(trim(data ->> 'code')), trim(data ->> 'name') from public.data_import_rows where job_id = p_job;
  else
    insert into public.courses (university_id, department_id, code, title, credits, description)
      select v_job.university_id,
             (select d.id from public.departments d where d.university_id = v_job.university_id and upper(d.code) = upper(r.data ->> 'department_code')),
             upper(trim(r.data ->> 'code')), trim(r.data ->> 'title'), (r.data ->> 'credits')::numeric, r.data ->> 'description'
      from public.data_import_rows r where r.job_id = p_job;
  end if;
  get diagnostics v_n = row_count;
  update public.data_import_jobs set status = 'committed', summary = summary || jsonb_build_object('inserted', v_n) where id = p_job;
  perform app.audit(v_job.university_id, 'import.commit', 'data_import_jobs', p_job::text, jsonb_build_object('kind', v_job.kind, 'inserted', v_n));
  return jsonb_build_object('inserted', v_n);
end $$;

-- ---------- privilege hardening ----------
revoke all on all tables in schema public from anon;
revoke execute on all functions in schema public from anon;
grant execute on function public.list_public_universities() to anon, authenticated;
revoke usage on schema app from anon;
