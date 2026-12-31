-- Demo data. schema.sql ke BAAD sirf 1 dafa chalao.
-- Demo password sab ka: Demo@12345   (admin@demo.com = admin)

insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
  confirmation_token, recovery_token, email_change_token_new, email_change)
select '00000000-0000-0000-0000-000000000000', gen_random_uuid(), 'authenticated', 'authenticated',
  email, extensions.crypt('Demo@12345', extensions.gen_salt('bf')), now(),
  '{"provider":"email","providers":["email"]}', jsonb_build_object('name', name), now(), now(), '', '', '', ''
from (values
  ('admin@demo.com','Admin User'), ('ali@demo.com','Ali Raza'), ('sara@demo.com','Sara Khan'),
  ('hamza@demo.com','Hamza Sheikh'), ('ayesha@demo.com','Ayesha Malik'), ('bilal@demo.com','Bilal Ahmed'),
  ('fatima@demo.com','Fatima Noor'), ('usman@demo.com','Usman Tariq'), ('zainab@demo.com','Zainab Iqbal'),
  ('hassan@demo.com','Hassan Javed'), ('maryam@demo.com','Maryam Aslam'), ('omar@demo.com','Omar Farooq')
) as v(email, name);

insert into auth.identities (id, user_id, identity_data, provider, provider_id, last_sign_in_at, created_at, updated_at)
select gen_random_uuid(), id, jsonb_build_object('sub', id::text, 'email', email), 'email', id::text, now(), now(), now()
from auth.users where email like '%@demo.com';

update public.profiles set role = 'admin' where email = 'admin@demo.com';

insert into public.job_roles (name) values
  ('Software Engineering'), ('AI/ML'), ('Backend'), ('Frontend'), ('HR');

insert into public.questions (role_id, level, type, text, created_by, is_public)
select r.id, v.level, v.type, v.text, (select id from public.profiles where role = 'admin' limit 1), true
from (values
  ('Software Engineering','beginner','technical','What is the difference between a process and a thread?'),
  ('Software Engineering','intermediate','technical','Explain the SOLID principles with one example.'),
  ('Software Engineering','advanced','technical','How would you detect and prevent a deadlock?'),
  ('AI/ML','beginner','technical','What is the difference between supervised and unsupervised learning?'),
  ('AI/ML','intermediate','technical','How do you detect and reduce overfitting?'),
  ('AI/ML','advanced','technical','Explain how attention works in a transformer model.'),
  ('Backend','beginner','technical','What is a REST API and which HTTP methods does it use?'),
  ('Backend','intermediate','technical','How does database indexing speed up a query?'),
  ('Backend','advanced','technical','How would you design rate limiting for an API?'),
  ('Frontend','beginner','technical','What is the difference between HTML, CSS and JavaScript?'),
  ('Frontend','intermediate','technical','How does the browser event loop work?'),
  ('Frontend','advanced','technical','How would you improve the loading time of a web page?'),
  ('HR','beginner','behavioral','Tell me about yourself and why you chose this field.'),
  ('HR','intermediate','behavioral','Describe a conflict in a team and how you handled it.'),
  ('HR','advanced','behavioral','Tell me about a time you failed and what you changed afterwards.')
) as v(role_name, level, type, text)
join public.job_roles r on r.name = v.role_name;

-- 12 completed interviews (students mein baante hue)
with students as (
  select id, row_number() over (order by email) as n from public.profiles where role = 'student'
)
insert into public.interviews (user_id, role_id, level, type, duration, status, started_at)
select s.id, r.id,
  (array['beginner','intermediate','advanced'])[1 + g % 3],
  case when r.name = 'HR' then 'behavioral' else 'technical' end,
  (array[10,15,20,30])[1 + g % 4], 'completed', now() - (g || ' days')::interval
from generate_series(1,12) g
join students s on s.n = 1 + (g - 1) % 11
join public.job_roles r on r.name = (array['Software Engineering','AI/ML','Backend','Frontend','HR'])[1 + g % 5];

-- Har interview ke 2 questions
insert into public.interview_questions (interview_id, question_id, order_no, text)
select i.id, q.id, q.rn, q.text
from public.interviews i
join lateral (
  select id, text, row_number() over (order by (level = i.level) desc, id)::int as rn
  from public.questions where role_id = i.role_id
  order by rn limit 2
) q on true;

insert into public.answers (interview_question_id, transcript, filler_count)
select id,
  (array[
    'I would start by defining the main idea and then give an example from my semester project.',
    'Um, I think the key point is to understand the problem first and then compare the options.',
    'In my experience the best approach is to break it into small steps and test each one.',
    'I am not fully sure, but I believe it depends on the size of the data and the users.'
  ])[1 + id % 4],
  id % 4
from public.interview_questions;

insert into public.evaluations (answer_id, relevance, correctness, clarity, completeness, feedback)
select id, 6 + id % 4, 5 + id % 5, 6 + id % 3, 5 + id % 4,
  (array['Good start, add a concrete example.','Reduce filler words and be more direct.',
         'Clear structure, explain the trade-offs too.','Revise the core concept and answer with more detail.'])[1 + id % 4]
from public.answers;

-- Har interview ka score (0-100) evaluations se
update public.interviews i set score = s.score
from (
  select q.interview_id, round(avg(e.relevance + e.correctness + e.clarity + e.completeness) * 2.5, 2) as score
  from public.interview_questions q
  join public.answers a on a.interview_question_id = q.id
  join public.evaluations e on e.answer_id = a.id
  group by q.interview_id
) s
where s.interview_id = i.id;
