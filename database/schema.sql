-- InterviewMirror: schema + security. Supabase SQL Editor mein sab se pehle chalao (sirf 1 dafa).

-- 1. PROFILES (Users). Email/password Supabase ke auth.users mein hashed rehta hai.
create table public.profiles (
  id         uuid primary key references auth.users(id) on delete cascade,
  name       text not null check (length(trim(name)) >= 2),
  email      text not null unique,
  role       text not null default 'student' check (role in ('student','admin')),
  created_at timestamptz not null default now()
);

-- 2. JOB ROLES
create table public.job_roles (
  id   int generated always as identity primary key,
  name text not null unique
);

-- 3. QUESTION BANK
create table public.questions (
  id         bigint generated always as identity primary key,
  role_id    int not null references public.job_roles(id),
  level      text not null check (level in ('beginner','intermediate','advanced')),
  type       text not null check (type in ('technical','behavioral')),
  text       text not null check (length(trim(text)) >= 10),
  created_by uuid default auth.uid() references public.profiles(id) on delete cascade,
  is_public  boolean not null default false,
  created_at timestamptz not null default now()
);

-- 4. INTERVIEWS
create table public.interviews (
  id         bigint generated always as identity primary key,
  user_id    uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  role_id    int not null references public.job_roles(id),
  level      text not null check (level in ('beginner','intermediate','advanced')),
  type       text not null check (type in ('technical','behavioral')),
  duration   int not null check (duration between 5 and 60),
  status     text not null default 'in_progress' check (status in ('in_progress','completed')),
  score      numeric(5,2) check (score between 0 and 100),
  started_at timestamptz not null default now()
);

-- 5. QUESTIONS ASKED IN AN INTERVIEW
create table public.interview_questions (
  id           bigint generated always as identity primary key,
  interview_id bigint not null references public.interviews(id) on delete cascade,
  question_id  bigint references public.questions(id) on delete set null,
  order_no     int not null check (order_no > 0),
  text         text not null,
  unique (interview_id, order_no)
);

-- 6. ANSWERS
create table public.answers (
  id                    bigint generated always as identity primary key,
  interview_question_id bigint not null unique references public.interview_questions(id) on delete cascade,
  transcript            text not null check (length(trim(transcript)) > 0),
  filler_count          int not null default 0 check (filler_count >= 0),
  created_at            timestamptz not null default now()
);

-- 7. EVALUATIONS
create table public.evaluations (
  answer_id    bigint primary key references public.answers(id) on delete cascade,
  relevance    int not null check (relevance between 0 and 10),
  correctness  int not null check (correctness between 0 and 10),
  clarity      int not null check (clarity between 0 and 10),
  completeness int not null check (completeness between 0 and 10),
  feedback     text not null
);

-- Naya signup hote hi profile khud ban jaye
create function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, name, email)
  values (new.id, coalesce(nullif(trim(new.raw_user_meta_data->>'name'),''), 'Student'), new.email);
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
for each row execute function public.handle_new_user();

create function public.is_admin() returns boolean
language sql security definer stable set search_path = '' as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin');
$$;

-- Student apna role khud admin na bana sake
create function public.protect_role() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.role <> old.role and auth.uid() is not null and not public.is_admin() then
    raise exception 'Only an admin can change roles';
  end if;
  return new;
end $$;

create trigger protect_profile_role before update on public.profiles
for each row execute function public.protect_role();

-- ROW LEVEL SECURITY: har user sirf apna data dekhe
alter table public.profiles            enable row level security;
alter table public.job_roles           enable row level security;
alter table public.questions           enable row level security;
alter table public.interviews          enable row level security;
alter table public.interview_questions enable row level security;
alter table public.answers             enable row level security;
alter table public.evaluations         enable row level security;

create policy profiles_select on public.profiles for select to authenticated
  using (id = auth.uid() or public.is_admin());
create policy profiles_update on public.profiles for update to authenticated
  using (id = auth.uid() or public.is_admin())
  with check (id = auth.uid() or public.is_admin());

create policy roles_select on public.job_roles for select to authenticated using (true);
create policy roles_admin on public.job_roles for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy questions_select on public.questions for select to authenticated
  using (is_public or created_by = auth.uid() or public.is_admin());
create policy questions_insert on public.questions for insert to authenticated
  with check (public.is_admin() or (created_by = auth.uid() and not is_public));
create policy questions_update on public.questions for update to authenticated
  using (public.is_admin() or created_by = auth.uid())
  with check (public.is_admin() or (created_by = auth.uid() and not is_public));
create policy questions_delete on public.questions for delete to authenticated
  using (public.is_admin() or created_by = auth.uid());

create policy interviews_own on public.interviews for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy interviews_admin_read on public.interviews for select to authenticated
  using (public.is_admin());

create policy iq_own on public.interview_questions for all to authenticated
  using (exists (select 1 from public.interviews i where i.id = interview_id and i.user_id = auth.uid()))
  with check (exists (select 1 from public.interviews i where i.id = interview_id and i.user_id = auth.uid()));
create policy iq_admin_read on public.interview_questions for select to authenticated
  using (public.is_admin());

create policy answers_own on public.answers for all to authenticated
  using (exists (select 1 from public.interview_questions q join public.interviews i on i.id = q.interview_id
                 where q.id = interview_question_id and i.user_id = auth.uid()))
  with check (exists (select 1 from public.interview_questions q join public.interviews i on i.id = q.interview_id
                 where q.id = interview_question_id and i.user_id = auth.uid()));
create policy answers_admin_read on public.answers for select to authenticated
  using (public.is_admin());

-- Evaluations: student sirf parh sakta hai. Insert/update backend service_role key se karega.
create policy eval_select on public.evaluations for select to authenticated
  using (public.is_admin() or exists (
    select 1 from public.answers a
    join public.interview_questions q on q.id = a.interview_question_id
    join public.interviews i on i.id = q.interview_id
    where a.id = answer_id and i.user_id = auth.uid()));

-- DASHBOARD (RLS lagu rehta hai: student ko apne numbers, admin ko sab ke)
create view public.dashboard_stats with (security_invoker = true) as
select count(*)                                        as total_interviews,
       count(*) filter (where status = 'completed')    as completed_interviews,
       round(avg(score), 1)                            as average_score,
       max(score)                                      as best_score
from public.interviews;

-- Table access sirf logged-in users aur backend ko
revoke all on all tables in schema public from anon;
grant select, insert, update, delete on all tables in schema public to authenticated, service_role;
grant usage, select on all sequences in schema public to authenticated, service_role;
