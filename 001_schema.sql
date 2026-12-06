-- Social Connect: full schema, RLS, triggers, storage. Run once in Supabase SQL Editor.
create extension if not exists pg_trgm;

create table profiles (
  id uuid primary key references auth.users on delete cascade,
  username text unique not null check (char_length(username) between 3 and 30),
  full_name text,
  bio text check (char_length(bio) <= 300),
  avatar_url text,
  cover_url text,
  role text not null default 'user' check (role in ('user','admin')),
  is_premium boolean not null default false,
  premium_until timestamptz,
  last_seen timestamptz default now(),
  is_banned boolean not null default false,
  created_at timestamptz default now()
);

create table posts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references profiles on delete cascade,
  content text check (char_length(content) <= 2000),
  media_url text,
  media_type text check (media_type in ('image','video')),
  created_at timestamptz default now(),
  check (content is not null or media_url is not null)
);
create index posts_created_idx on posts (created_at desc);
create index posts_user_idx on posts (user_id, created_at desc);
create index posts_content_trgm on posts using gin (content gin_trgm_ops);

create table likes (
  user_id uuid references profiles on delete cascade,
  post_id uuid references posts on delete cascade,
  primary key (user_id, post_id)
);

create table comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references posts on delete cascade,
  user_id uuid not null references profiles on delete cascade,
  content text not null check (char_length(content) between 1 and 1000),
  created_at timestamptz default now()
);
create index comments_post_idx on comments (post_id, created_at);

create table follows (
  follower_id uuid references profiles on delete cascade,
  following_id uuid references profiles on delete cascade,
  created_at timestamptz default now(),
  primary key (follower_id, following_id),
  check (follower_id <> following_id)
);

create table stories (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references profiles on delete cascade,
  media_url text not null,
  media_type text not null check (media_type in ('image','video')),
  expires_at timestamptz not null default (now() + interval '24 hours'),
  created_at timestamptz default now()
);
create index stories_exp_idx on stories (expires_at);

create table story_views (
  story_id uuid references stories on delete cascade,
  viewer_id uuid references profiles on delete cascade,
  viewed_at timestamptz default now(),
  primary key (story_id, viewer_id)
);

create table messages (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references profiles on delete cascade,
  receiver_id uuid not null references profiles on delete cascade,
  content text check (char_length(content) <= 2000),
  media_url text,
  media_type text check (media_type in ('image','video')),
  read_at timestamptz,
  created_at timestamptz default now(),
  check (sender_id <> receiver_id),
  check (content is not null or media_url is not null)
);
create index messages_sender_idx on messages (sender_id, created_at desc);
create index messages_receiver_idx on messages (receiver_id, created_at desc);

create table notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references profiles on delete cascade,
  actor_id uuid references profiles on delete cascade,
  type text not null check (type in ('like','comment','follow','message','story_view')),
  post_id uuid references posts on delete cascade,
  read boolean not null default false,
  created_at timestamptz default now()
);
create index notif_user_idx on notifications (user_id, created_at desc);

create table ads (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  image_url text,
  link_url text,
  placement text not null default 'feed' check (placement in ('feed','stories','search')),
  active boolean not null default true,
  created_at timestamptz default now()
);

create table reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references profiles on delete cascade,
  post_id uuid references posts on delete cascade,
  reported_user_id uuid references profiles on delete cascade,
  reason text not null check (char_length(reason) between 3 and 300),
  status text not null default 'open' check (status in ('open','resolved','dismissed')),
  created_at timestamptz default now()
);

create table premium_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references profiles on delete cascade,
  plan text not null default 'monthly' check (plan in ('monthly','yearly')),
  reference text not null check (char_length(reference) between 3 and 120),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at timestamptz default now()
);

-- helpers
create or replace function is_admin() returns boolean
language sql security definer stable set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and role = 'admin');
$$;
create or replace function is_active() returns boolean
language sql security definer stable set search_path = public as $$
  select not exists (select 1 from profiles where id = auth.uid() and is_banned);
$$;

-- profile auto-create on signup
create or replace function handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into profiles (id, username, full_name)
  values (new.id,
          lower(coalesce(new.raw_user_meta_data->>'username', 'user' || substr(new.id::text,1,8))),
          new.raw_user_meta_data->>'full_name');
  return new;
end; $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function handle_new_user();

-- users cannot change role / premium / ban fields
create or replace function protect_profile_fields() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() and coalesce(auth.role(),'') <> 'service_role' then
    new.role := old.role;
    new.is_premium := old.is_premium;
    new.premium_until := old.premium_until;
    new.is_banned := old.is_banned;
    new.username := old.username;
  end if;
  return new;
end; $$;
create trigger protect_profile before update on profiles
  for each row execute function protect_profile_fields();

-- notification triggers
create or replace function notify_like() returns trigger language plpgsql security definer set search_path = public as $$
declare owner uuid;
begin
  select user_id into owner from posts where id = new.post_id;
  if owner is not null and owner <> new.user_id then
    insert into notifications (user_id, actor_id, type, post_id) values (owner, new.user_id, 'like', new.post_id);
  end if;
  return new;
end; $$;
create trigger t_like after insert on likes for each row execute function notify_like();

create or replace function notify_comment() returns trigger language plpgsql security definer set search_path = public as $$
declare owner uuid;
begin
  select user_id into owner from posts where id = new.post_id;
  if owner is not null and owner <> new.user_id then
    insert into notifications (user_id, actor_id, type, post_id) values (owner, new.user_id, 'comment', new.post_id);
  end if;
  return new;
end; $$;
create trigger t_comment after insert on comments for each row execute function notify_comment();

create or replace function notify_follow() returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into notifications (user_id, actor_id, type) values (new.following_id, new.follower_id, 'follow');
  return new;
end; $$;
create trigger t_follow after insert on follows for each row execute function notify_follow();

create or replace function notify_message() returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into notifications (user_id, actor_id, type) values (new.receiver_id, new.sender_id, 'message');
  return new;
end; $$;
create trigger t_message after insert on messages for each row execute function notify_message();

create or replace function notify_story_view() returns trigger language plpgsql security definer set search_path = public as $$
declare owner uuid;
begin
  select user_id into owner from stories where id = new.story_id;
  if owner is not null and owner <> new.viewer_id then
    insert into notifications (user_id, actor_id, type) values (owner, new.viewer_id, 'story_view');
  end if;
  return new;
end; $$;
create trigger t_story_view after insert on story_views for each row execute function notify_story_view();

-- trending posts (last 7 days, most liked first)
create or replace function trending_post_ids(lim int default 20)
returns table(id uuid) language sql stable set search_path = public as $$
  select p.id from posts p left join likes l on l.post_id = p.id
  where p.created_at > now() - interval '7 days'
  group by p.id order by count(l.*) desc, p.created_at desc limit lim;
$$;

-- Row Level Security
alter table profiles enable row level security;
alter table posts enable row level security;
alter table likes enable row level security;
alter table comments enable row level security;
alter table follows enable row level security;
alter table stories enable row level security;
alter table story_views enable row level security;
alter table messages enable row level security;
alter table notifications enable row level security;
alter table ads enable row level security;
alter table reports enable row level security;
alter table premium_requests enable row level security;

create policy profiles_read on profiles for select using (true);
create policy profiles_update on profiles for update using (auth.uid() = id or is_admin());

create policy posts_read on posts for select using (true);
create policy posts_insert on posts for insert with check (auth.uid() = user_id and is_active());
create policy posts_delete on posts for delete using (auth.uid() = user_id or is_admin());

create policy likes_read on likes for select using (true);
create policy likes_insert on likes for insert with check (auth.uid() = user_id and is_active());
create policy likes_delete on likes for delete using (auth.uid() = user_id);

create policy comments_read on comments for select using (true);
create policy comments_insert on comments for insert with check (auth.uid() = user_id and is_active());
create policy comments_delete on comments for delete using (auth.uid() = user_id or is_admin());

create policy follows_read on follows for select using (true);
create policy follows_insert on follows for insert with check (auth.uid() = follower_id and is_active());
create policy follows_delete on follows for delete using (auth.uid() = follower_id);

create policy stories_read on stories for select using (expires_at > now() or auth.uid() = user_id or is_admin());
create policy stories_insert on stories for insert with check (auth.uid() = user_id and is_active());
create policy stories_delete on stories for delete using (auth.uid() = user_id or is_admin());

create policy sv_insert on story_views for insert with check (auth.uid() = viewer_id);
create policy sv_read on story_views for select using (
  auth.uid() = viewer_id or exists (select 1 from stories s where s.id = story_id and s.user_id = auth.uid())
);

create policy msg_read on messages for select using (auth.uid() in (sender_id, receiver_id));
create policy msg_insert on messages for insert with check (auth.uid() = sender_id and is_active());
create policy msg_update on messages for update using (auth.uid() = receiver_id);

create policy notif_read on notifications for select using (auth.uid() = user_id);
create policy notif_update on notifications for update using (auth.uid() = user_id);

create policy ads_read on ads for select using (active = true or is_admin());
create policy ads_admin_write on ads for all using (is_admin()) with check (is_admin());

create policy reports_insert on reports for insert with check (auth.uid() = reporter_id);
create policy reports_admin_read on reports for select using (is_admin());
create policy reports_admin_update on reports for update using (is_admin());

create policy pr_insert on premium_requests for insert with check (auth.uid() = user_id and status = 'pending');
create policy pr_read on premium_requests for select using (auth.uid() = user_id or is_admin());
create policy pr_admin_update on premium_requests for update using (is_admin());

-- Realtime
alter publication supabase_realtime add table messages, notifications;

-- Storage buckets (public read, upload only into your own folder)
insert into storage.buckets (id, name, public) values
  ('avatars','avatars',true),('covers','covers',true),('posts','posts',true),
  ('stories','stories',true),('chat','chat',true)
on conflict (id) do nothing;

create policy storage_read on storage.objects for select
  using (bucket_id in ('avatars','covers','posts','stories','chat'));
create policy storage_upload on storage.objects for insert to authenticated
  with check (bucket_id in ('avatars','covers','posts','stories','chat') and (storage.foldername(name))[1] = auth.uid()::text);
create policy storage_delete on storage.objects for delete to authenticated
  using ((storage.foldername(name))[1] = auth.uid()::text);
