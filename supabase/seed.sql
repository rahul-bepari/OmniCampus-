-- DEMO DATA ONLY. Fictional universities and people; never load into production.
-- Local demo password for every demo user: demo-password-change-me
do $$
declare
  pt uuid := '10000000-0000-4000-8000-000000000001';
  nc uuid := '10000000-0000-4000-8000-000000000002';
  u_maya  uuid := '20000000-0000-4000-8000-000000000001';
  u_dan   uuid := '20000000-0000-4000-8000-000000000002';
  u_elena uuid := '20000000-0000-4000-8000-000000000003';
  u_padm  uuid := '20000000-0000-4000-8000-000000000004';
  u_nora  uuid := '20000000-0000-4000-8000-000000000005';
  u_nadm  uuid := '20000000-0000-4000-8000-000000000006';
  u_plat  uuid := '20000000-0000-4000-8000-000000000007';
  gs_pt uuid; gs_nc uuid; t_fall uuid; t_spring uuid; t_nfall uuid;
  d_cs uuid; d_math uuid; d_cog uuid; prog uuid; loc_hall uuid; loc_lib uuid;
  c_nlp uuid; c_la uuid; c_dl uuid; c_cog uuid; c_cs101 uuid; c_m101 uuid;
  s_nlp uuid; s_la uuid; s_dl uuid; s_cs101 uuid; s_m101 uuid; e_nlp uuid; e_cs101 uuid; e_m101 uuid; e_la uuid;
  doc uuid; comm uuid; pod uuid; c_nc uuid; s_nc uuid; e_nc uuid; a_nlp uuid;
  r record;
begin
  insert into universities (id, slug, name, short_name, country, timezone, email_domains, is_demo) values
    (pt,'pacific-tech','Pacific Institute of Technology (Demo)','Pacific Tech','US','America/Los_Angeles','{pacifictech.example}', true),
    (nc,'northfield','Northfield College (Demo)','Northfield','US','America/Chicago','{northfield.example}', true);

  for r in select * from (values
    (u_maya,'maya.chen@pacifictech.example','Maya Chen'), (u_dan,'daniel.reyes@pacifictech.example','Prof. Daniel Reyes'),
    (u_elena,'elena.rostova@pacifictech.example','Dr. Elena Rostova'), (u_padm,'registrar@pacifictech.example','Pacific Tech Registrar'),
    (u_nora,'nora.hale@northfield.example','Nora Hale'), (u_nadm,'registrar@northfield.example','Northfield Registrar'),
    (u_plat,'platform@omnicampus.example','Platform Admin')) as t(id,email,name) loop
    -- Supabase Auth (GoTrue) fails with "Database error querying schema" if these token columns are NULL, so they are ''.
    insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
        created_at, updated_at, confirmation_token, recovery_token, email_change_token_new, email_change, email_change_token_current,
        phone_change, phone_change_token, reauthentication_token)
      values (r.id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', r.email,
              extensions.crypt('demo-password-change-me', extensions.gen_salt('bf')), now(),
              '{"provider":"email","providers":["email"]}'::jsonb, jsonb_build_object('display_name', r.name),
              now(), now(), '', '', '', '', '', '', '', '');
    insert into auth.identities (user_id, identity_data, provider, provider_id, last_sign_in_at, created_at, updated_at)
      values (r.id, jsonb_build_object('sub', r.id::text, 'email', r.email), 'email', r.id::text, now(), now(), now());
  end loop;
  insert into platform_admins (user_id) values (u_plat);

  insert into grading_schemes (university_id, name, scale_max, rounding_decimals, pass_min_points) values (pt,'4.0 scale',4.00,2,1.00) returning id into gs_pt;
  insert into grading_scheme_rules (scheme_id, letter, min_percent, grade_points) values
    (gs_pt,'A',93,4.0),(gs_pt,'A-',90,3.7),(gs_pt,'B+',87,3.3),(gs_pt,'B',83,3.0),(gs_pt,'B-',80,2.7),
    (gs_pt,'C+',77,2.3),(gs_pt,'C',73,2.0),(gs_pt,'D',60,1.0),(gs_pt,'F',0,0.0);
  insert into grading_schemes (university_id, name, scale_max, rounding_decimals, pass_min_points) values (nc,'10-point scale',10.00,1,5.00) returning id into gs_nc;
  insert into grading_scheme_rules (scheme_id, letter, min_percent, grade_points) values
    (gs_nc,'1',90,10),(gs_nc,'2',80,8),(gs_nc,'3',70,6),(gs_nc,'4',60,5),(gs_nc,'5',0,0);

  insert into university_settings (university_id, default_grading_scheme_id, branding, config, sso_domain) values
    (pt, gs_pt, '{"accent":"#4F46E5"}', '{"ai_daily_limit":30,"auto_verify_email_domain":false}', 'pacifictech.example'),
    (nc, gs_nc, '{"accent":"#10B981"}', '{"ai_daily_limit":2,"auto_verify_email_domain":true}', null);
  insert into feature_flags (university_id, key, enabled) values (pt,'messaging',false),(pt,'ai_assistant',true),(nc,'ai_assistant',true);

  insert into university_memberships (university_id, user_id, role, status, student_number, cohort_year) values
    (pt,u_dan,'faculty','active',null,null),(pt,u_elena,'faculty','active',null,null),(pt,u_padm,'university_admin','active',null,null),
    (nc,u_nadm,'university_admin','active',null,null),(nc,u_nora,'student','active','NF-1001',2027);
  insert into campuses (university_id,name,city) values (pt,'Main Campus','San Francisco'),(nc,'Main Campus','Northfield');
  insert into departments (university_id,code,name) values (pt,'CS','Computer Science') returning id into d_cs;
  insert into departments (university_id,code,name) values (pt,'MATH','Mathematics') returning id into d_math;
  insert into departments (university_id,code,name) values (pt,'COGSCI','Cognitive Science') returning id into d_cog;
  insert into programs (university_id,department_id,name,degree,total_credits) values (pt,d_cs,'Computer Science & AI','B.S.',120) returning id into prog;
  insert into university_memberships (university_id,user_id,role,status,student_number,program_id,cohort_year)
    values (pt,u_maya,'student','active','PT-0001',prog,2027);

  insert into academic_terms (university_id,name,starts_on,ends_on,is_current) values (pt,'Fall 2026','2026-08-24','2026-12-18',true) returning id into t_fall;
  insert into academic_terms (university_id,name,starts_on,ends_on) values (pt,'Spring 2026','2026-01-12','2026-05-08') returning id into t_spring;
  insert into academic_terms (university_id,name,starts_on,ends_on,is_current) values (nc,'Fall 2026','2026-09-01','2026-12-20',true) returning id into t_nfall;

  insert into campus_locations (university_id,name,category,step_free) values (pt,'Halsey Hall','building',true) returning id into loc_hall;
  insert into campus_locations (university_id,name,category,step_free) values (pt,'Green Library','library',true) returning id into loc_lib;
  insert into campus_locations (university_id,name,category) values (pt,'Quad Café','dining');

  insert into courses (university_id,department_id,code,title,credits) values (pt,d_cs,'CS 224','Natural Language Processing',4) returning id into c_nlp;
  insert into courses (university_id,department_id,code,title,credits) values (pt,d_math,'MATH 215','Linear Algebra',3) returning id into c_la;
  insert into courses (university_id,department_id,code,title,credits) values (pt,d_cs,'CS 230','Deep Learning Systems',4) returning id into c_dl;
  insert into courses (university_id,department_id,code,title,credits) values (pt,d_cog,'COGSCI 110','Computational Neuroscience',3) returning id into c_cog;
  insert into courses (university_id,department_id,code,title,credits) values (pt,d_cs,'CS 101','Intro to Programming',4) returning id into c_cs101;
  insert into courses (university_id,department_id,code,title,credits) values (pt,d_math,'MATH 101','Calculus I',3) returning id into c_m101;

  insert into course_sections (university_id,course_id,term_id,instructor_id) values (pt,c_nlp,t_fall,u_dan) returning id into s_nlp;
  insert into course_sections (university_id,course_id,term_id,instructor_id) values (pt,c_la,t_fall,u_dan) returning id into s_la;
  insert into course_sections (university_id,course_id,term_id,instructor_id) values (pt,c_dl,t_fall,u_elena) returning id into s_dl;
  insert into course_sections (university_id,course_id,term_id,instructor_id) values (pt,c_cs101,t_spring,u_elena) returning id into s_cs101;
  insert into course_sections (university_id,course_id,term_id,instructor_id) values (pt,c_m101,t_spring,u_dan) returning id into s_m101;

  insert into student_enrollments (university_id,section_id,student_id,status) values (pt,s_nlp,u_maya,'enrolled') returning id into e_nlp;
  insert into student_enrollments (university_id,section_id,student_id,status) values (pt,s_la,u_maya,'enrolled') returning id into e_la;
  insert into student_enrollments (university_id,section_id,student_id,status) values (pt,s_dl,u_maya,'enrolled');
  insert into student_enrollments (university_id,section_id,student_id,status) values (pt,s_cs101,u_maya,'completed') returning id into e_cs101;
  insert into student_enrollments (university_id,section_id,student_id,status) values (pt,s_m101,u_maya,'completed') returning id into e_m101;
  -- Official published results (expected GPA = (4.0*4 + 3.3*3)/7 = 3.7)
  insert into grade_entries (university_id,enrollment_id,score_percent,letter,grade_points,status,published_at,entered_by) values
    (pt,e_cs101,95,'A',4.0,'official',now(),u_padm),(pt,e_m101,88,'B+',3.3,'official',now(),u_padm);
  -- Provisional, unpublished: must stay invisible to the student
  insert into grade_entries (university_id,enrollment_id,score_percent,letter,grade_points,status,entered_by) values (pt,e_nlp,97,'A',4.0,'provisional',u_dan);
  insert into attendance_records (university_id,enrollment_id,session_date,status) values
    (pt,e_nlp,current_date-14,'present'),(pt,e_nlp,current_date-7,'present'),(pt,e_nlp,current_date-3,'late'),(pt,e_nlp,current_date,'absent');

  insert into class_sessions (university_id,section_id,weekday,starts_at,ends_at,location_id,room) values
    (pt,s_nlp,1,'10:30','11:50',loc_hall,'Halsey 104'),(pt,s_nlp,3,'10:30','11:50',loc_hall,'Halsey 104'),
    (pt,s_la,2,'11:30','12:45',loc_hall,'Halsey 210'),(pt,s_la,4,'11:30','12:45',loc_hall,'Halsey 210'),
    (pt,s_dl,5,'14:00','16:00',loc_hall,'Lab 4B');
  insert into assignments (university_id,section_id,title,kind,due_at,max_points) values
    (pt,s_nlp,'Problem Set 3','assignment',now()+interval '6 hours',100) returning id into a_nlp;
  insert into assignments (university_id,section_id,title,kind,due_at,location) values
    (pt,s_nlp,'Midterm Exam','exam',now()+interval '5 days','Halsey 104'),
    (pt,s_la,'Quiz 4','quiz',now()+interval '2 days',null);
  insert into course_materials (university_id,section_id,title,url,created_by) values (pt,s_nlp,'Lecture 7 slides','https://example.com/demo/slides7.pdf',u_dan);

  insert into advisor_assignments (university_id,student_id,advisor_id) values (pt,u_maya,u_elena);

  insert into announcements (university_id,title,body,published_by) values
    (pt,'Fall registration window opens Monday','Registration for Spring 2027 opens Monday at 08:00 Pacific. Check holds in advance.',u_padm),
    (nc,'Northfield: library hours extended','The library is open until midnight during finals week.',u_nadm);
  insert into campus_events (university_id,title,description,starts_at,location_id) values
    (pt,'Career Fair (Demo)','Demo event entry.',now()+interval '9 days',loc_hall);
  insert into library_items (university_id,title,author,available_copies) values (pt,'Speech and Language Processing','Jurafsky, Martin',2);
  insert into career_opportunities (university_id,title,organization,kind,deadline,eligibility,url) values
    (pt,'ML Engineering Intern','Example Labs (Demo)','internship',current_date+30,'Juniors and seniors','https://example.com/demo/ml-intern');

  insert into communities (university_id,name,kind,created_by) values (pt,'CS 224 Cohort','course',u_maya) returning id into comm;
  insert into communities (university_id,name,kind,is_private,created_by) values (pt,'Finals Cram Pod','study_group',true,u_maya) returning id into pod;
  insert into posts (university_id,community_id,author_id,body) values (pt,comm,u_maya,'Anyone want to compare notes on attention proofs before the midterm?');
  insert into posts (university_id,community_id,author_id,body) values (pt,pod,u_maya,'Private pod post: meeting at the library, 6pm.');

  insert into knowledge_documents (university_id,title,source_ref) values (pt,'CS 224 Syllabus (demo)','syllabus/cs224') returning id into doc;
  insert into knowledge_chunks (document_id,university_id,section_label,content) values
    (doc,pt,'Section 4.2 Late Submissions','Each student has three penalty-free late days for the term. One late day extends an assignment deadline by 24 hours.');
  insert into knowledge_documents (university_id,title,audience) values (pt,'Faculty grading handbook (demo)','{faculty,university_admin}') returning id into doc;
  insert into knowledge_chunks (document_id,university_id,section_label,content) values
    (doc,pt,'Grade appeals','Faculty must respond to grade appeals within ten business days.');

  insert into tasks (university_id,user_id,title,priority,due_at) values (pt,u_maya,'Finalize problem set 3',3,now()+interval '5 hours');
  insert into tasks (university_id,user_id,title) values (nc,u_nora,'Nora private task');

  -- Northfield grade for cross-tenant tests
  insert into courses (university_id,code,title,credits) values (nc,'NF 100','Intro Seminar',3) returning id into c_nc;
  insert into course_sections (university_id,course_id,term_id) values (nc,c_nc,t_nfall) returning id into s_nc;
  insert into student_enrollments (university_id,section_id,student_id) values (nc,s_nc,u_nora) returning id into e_nc;
  insert into grade_entries (university_id,enrollment_id,score_percent,letter,grade_points,status,published_at) values (nc,e_nc,91,'1',10,'official',now());
  insert into payment_records (university_id,student_id,description,amount_minor,currency,kind,occurred_on)
    values (pt,u_maya,'Tuition (demo)',1250000,'USD','charge',current_date-30);
end $$;
