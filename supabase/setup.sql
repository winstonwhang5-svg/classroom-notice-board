-- Classroom Noticeboard: run once in the Supabase SQL Editor for the new project.
-- Uses Supabase Auth, Row Level Security and Realtime. Never put a service-role key in the browser.

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text not null unique check (username ~ '^[a-z0-9_]{3,20}$'),
  display_name text not null check (char_length(display_name) between 2 and 35),
  role text not null default 'student' check (role in ('admin','student')),
  created_at timestamptz not null default now()
);

create table if not exists public.posts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 1500),
  created_at timestamptz not null default now()
);
create index if not exists posts_created_at_idx on public.posts(created_at desc);

create table if not exists public.comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 500),
  created_at timestamptz not null default now()
);
create index if not exists comments_post_created_idx on public.comments(post_id, created_at);

create table if not exists public.reactions (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  emoji text not null check (emoji in ('❤️','😂','👍','🔥','🎉')),
  created_at timestamptz not null default now(),
  unique(post_id, user_id, emoji)
);

create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  post_id uuid references public.posts(id) on delete set null,
  reporter_id uuid not null references public.profiles(id) on delete cascade,
  reason text not null check (char_length(reason) between 1 and 500),
  status text not null default 'open' check (status in ('open','reviewed')),
  created_at timestamptz not null default now()
);
create index if not exists reports_status_created_idx on public.reports(status, created_at desc);

create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  recipient_id uuid not null references public.profiles(id) on delete cascade,
  actor_id uuid references public.profiles(id) on delete set null,
  message text not null check (char_length(message) between 1 and 240),
  post_id uuid references public.posts(id) on delete cascade,
  read boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists notifications_recipient_created_idx on public.notifications(recipient_id, created_at desc);

-- First account is promoted to admin while a transaction-scoped advisory lock
-- ensures two simultaneous sign-ups cannot both become the first account.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  chosen_username text;
  chosen_name text;
  chosen_role text;
begin
  perform pg_advisory_xact_lock(78123, 45678);
  chosen_username := lower(coalesce(new.raw_user_meta_data ->> 'username', ''));
  chosen_name := trim(coalesce(new.raw_user_meta_data ->> 'display_name', ''));
  if chosen_username !~ '^[a-z0-9_]{3,20}$' then
    raise exception 'Username must be 3–20 characters using letters, numbers or underscores.';
  end if;
  if char_length(chosen_name) < 2 or char_length(chosen_name) > 35 then
    raise exception 'Display name must be 2–35 characters.';
  end if;
  chosen_role := case when not exists (select 1 from public.profiles) then 'admin' else 'student' end;
  insert into public.profiles(id, username, display_name, role)
  values (new.id, chosen_username, chosen_name, chosen_role);
  return new;
end;
$$;

drop trigger if exists on_auth_user_created_profile on auth.users;
create trigger on_auth_user_created_profile
after insert on auth.users
for each row execute function public.handle_new_user();
revoke all on function public.handle_new_user() from public, anon, authenticated;

-- Notify tagged classmates in posts.
create or replace function public.notify_post_mentions()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  mentioned_username text;
  mentioned_profile public.profiles%rowtype;
begin
  for mentioned_username in
    select distinct lower(match_parts[1])
    from regexp_matches(new.body, '@([A-Za-z0-9_]{3,20})', 'g') as matches(match_parts)
  loop
    select * into mentioned_profile from public.profiles where username = mentioned_username;
    if found and mentioned_profile.id <> new.user_id then
      insert into public.notifications(recipient_id, actor_id, message, post_id)
      values (mentioned_profile.id, new.user_id, 'mentioned you in a post.', new.id);
    end if;
  end loop;
  return new;
end;
$$;
drop trigger if exists on_post_mentions on public.posts;
create trigger on_post_mentions after insert on public.posts
for each row execute function public.notify_post_mentions();
revoke all on function public.notify_post_mentions() from public, anon, authenticated;

-- Notify the post author when a classmate comments.
create or replace function public.notify_post_comment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner_id uuid;
begin
  select user_id into owner_id from public.posts where id = new.post_id;
  if owner_id is not null and owner_id <> new.user_id then
    insert into public.notifications(recipient_id, actor_id, message, post_id)
    values (owner_id, new.user_id, 'commented on your post.', new.post_id);
  end if;
  return new;
end;
$$;
drop trigger if exists on_comment_notify_author on public.comments;
create trigger on_comment_notify_author after insert on public.comments
for each row execute function public.notify_post_comment();
revoke all on function public.notify_post_comment() from public, anon, authenticated;

-- Admin-only role changes. Authorization runs through a non-exposed schema.
create schema if not exists private;

create or replace function private.admin_set_role_impl(target_user uuid, new_role text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or not exists (
    select 1 from public.profiles where id = auth.uid() and role = 'admin'
  ) then
    raise exception 'Only an admin can change account roles.' using errcode = '42501';
  end if;
  if new_role not in ('admin','student') then
    raise exception 'Invalid role.';
  end if;
  if target_user = auth.uid() and new_role = 'student'
     and (select count(*) from public.profiles where role = 'admin') <= 1 then
    raise exception 'The last admin cannot be demoted.';
  end if;
  update public.profiles set role = new_role where id = target_user;
  if not found then raise exception 'Account not found.'; end if;
end;
$$;
revoke all on function private.admin_set_role_impl(uuid,text) from public, anon, authenticated;
grant usage on schema private to authenticated;
grant execute on function private.admin_set_role_impl(uuid,text) to authenticated;

-- Public RPC is invoker-only; privileged implementation remains outside exposed API schemas.
create or replace function public.admin_set_role(target_user uuid, new_role text)
returns void
language sql
security invoker
set search_path = ''
as $$
  select private.admin_set_role_impl(target_user, new_role);
$$;
revoke all on function public.admin_set_role(uuid,text) from public, anon;
grant execute on function public.admin_set_role(uuid,text) to authenticated;

-- Enable row-level security on every public table.
alter table public.profiles enable row level security;
alter table public.posts enable row level security;
alter table public.comments enable row level security;
alter table public.reactions enable row level security;
alter table public.reports enable row level security;
alter table public.notifications enable row level security;

drop policy if exists "Signed-in users can view class profiles" on public.profiles;
create policy "Signed-in users can view class profiles" on public.profiles
for select to authenticated using (true);

drop policy if exists "Signed-in users can read posts" on public.posts;
create policy "Signed-in users can read posts" on public.posts
for select to authenticated using (true);
drop policy if exists "Users can create own posts" on public.posts;
create policy "Users can create own posts" on public.posts
for insert to authenticated with check (user_id = (select auth.uid()));
drop policy if exists "Authors and admins can edit posts" on public.posts;
create policy "Authors and admins can edit posts" on public.posts
for update to authenticated using (
  user_id = (select auth.uid()) or exists(select 1 from public.profiles where id = (select auth.uid()) and role = 'admin')
) with check (
  user_id = (select auth.uid()) or exists(select 1 from public.profiles where id = (select auth.uid()) and role = 'admin')
);
drop policy if exists "Authors and admins can delete posts" on public.posts;
create policy "Authors and admins can delete posts" on public.posts
for delete to authenticated using (
  user_id = (select auth.uid()) or exists(select 1 from public.profiles where id = (select auth.uid()) and role = 'admin')
);

drop policy if exists "Signed-in users can read comments" on public.comments;
create policy "Signed-in users can read comments" on public.comments
for select to authenticated using (true);
drop policy if exists "Users can create own comments" on public.comments;
create policy "Users can create own comments" on public.comments
for insert to authenticated with check (user_id = (select auth.uid()));
drop policy if exists "Authors and admins can delete comments" on public.comments;
create policy "Authors and admins can delete comments" on public.comments
for delete to authenticated using (
  user_id = (select auth.uid()) or exists(select 1 from public.profiles where id = (select auth.uid()) and role = 'admin')
);

drop policy if exists "Signed-in users can read reactions" on public.reactions;
create policy "Signed-in users can read reactions" on public.reactions
for select to authenticated using (true);
drop policy if exists "Users can react as themselves" on public.reactions;
create policy "Users can react as themselves" on public.reactions
for insert to authenticated with check (user_id = (select auth.uid()));
drop policy if exists "Users can remove own reactions" on public.reactions;
create policy "Users can remove own reactions" on public.reactions
for delete to authenticated using (user_id = (select auth.uid()));

drop policy if exists "Users can submit reports" on public.reports;
create policy "Users can submit reports" on public.reports
for insert to authenticated with check (reporter_id = (select auth.uid()));
drop policy if exists "Admins can read reports" on public.reports;
create policy "Admins can read reports" on public.reports
for select to authenticated using (exists(select 1 from public.profiles where id = (select auth.uid()) and role = 'admin'));
drop policy if exists "Admins can review reports" on public.reports;
create policy "Admins can review reports" on public.reports
for update to authenticated using (exists(select 1 from public.profiles where id = (select auth.uid()) and role = 'admin'))
with check (exists(select 1 from public.profiles where id = (select auth.uid()) and role = 'admin'));

drop policy if exists "Users can read own notifications" on public.notifications;
create policy "Users can read own notifications" on public.notifications
for select to authenticated using (recipient_id = (select auth.uid()));
drop policy if exists "Users can mark own notifications read" on public.notifications;
create policy "Users can mark own notifications read" on public.notifications
for update to authenticated using (recipient_id = (select auth.uid()))
with check (recipient_id = (select auth.uid()));

-- Explicit Data API grants; RLS still governs every row.
grant usage on schema public to authenticated;
grant select on public.profiles to authenticated;
grant select, insert, update, delete on public.posts to authenticated;
grant select, insert, delete on public.comments to authenticated;
grant select, insert, delete on public.reactions to authenticated;
grant select, insert, update on public.reports to authenticated;
grant select on public.notifications to authenticated;
grant update (read) on public.notifications to authenticated;

-- Enable Realtime for the live feed, comments and reactions when publication exists.
do $$
declare
  table_name text;
begin
  if exists(select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach table_name in array array['posts','comments','reactions'] loop
      if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = table_name
      ) then
        execute format('alter publication supabase_realtime add table public.%I', table_name);
      end if;
    end loop;
  end if;
end $$;
