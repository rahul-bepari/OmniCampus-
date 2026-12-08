-- REAL tenant: Independent University, Bangladesh (IUB). Safe to run more than once.
-- Run AFTER the migrations. Unlike seed.sql this is not demo data.
-- VERIFY before production: email_domains (assumed iub.edu.bd) and the percent cut-offs below
-- (A 90-100, D+ 50-54, D 45-49, F 0-44 are confirmed; the 5-point steps in between are assumed).
do $$
declare v_uni uuid; v_gs uuid;
begin
  insert into public.universities (slug, name, short_name, country, timezone, email_domains, is_demo)
  values ('iub', 'Independent University, Bangladesh', 'IUB', 'BD', 'Asia/Dhaka', '{iub.edu.bd}', false)
  on conflict (slug) do nothing;
  select id into v_uni from public.universities where slug = 'iub';

  insert into public.grading_schemes (university_id, name, scale_max, rounding_decimals, pass_min_points)
  values (v_uni, 'IUB 4.0 scale', 4.00, 2, 1.00) on conflict (university_id, name) do nothing;
  select id into v_gs from public.grading_schemes where university_id = v_uni and name = 'IUB 4.0 scale';

  insert into public.grading_scheme_rules (scheme_id, letter, min_percent, grade_points) values
    (v_gs,'A',90,4.00),(v_gs,'A-',85,3.70),(v_gs,'B+',80,3.30),(v_gs,'B',75,3.00),(v_gs,'B-',70,2.70),
    (v_gs,'C+',65,2.30),(v_gs,'C',60,2.00),(v_gs,'C-',55,1.70),(v_gs,'D+',50,1.30),(v_gs,'D',45,1.00),(v_gs,'F',0,0.00)
  on conflict do nothing;

  -- (a BEFORE INSERT trigger writes a version row, so guard instead of relying on ON CONFLICT)
  if not exists (select 1 from public.university_settings where university_id = v_uni) then
    insert into public.university_settings (university_id, default_grading_scheme_id, branding, config, sso_domain)
    values (v_uni, v_gs, '{"accent":"#4F46E5"}', '{"ai_daily_limit":20,"auto_verify_email_domain":true}', 'iub.edu.bd');
  end if;

  insert into public.campuses (university_id, name, city) values (v_uni, 'Bashundhara R/A Campus', 'Dhaka')
  on conflict (university_id, name) do nothing;
  insert into public.feature_flags (university_id, key, enabled) values
    (v_uni,'ai_assistant',true),(v_uni,'transcript_import',true),(v_uni,'messaging',false)
  on conflict do nothing;
end $$;
