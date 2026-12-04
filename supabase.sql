-- MUSICA / Supabase SQL setup
-- Запусти весь файл в Supabase Dashboard -> SQL Editor -> New query -> Run.
-- Включает RLS: публичные профили/проекты доступны для чтения, редактирование только владельцу.
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null,
  city text not null,
  instrument text not null,
  education text,
  school text,
  experience text,
  goal text,
  genres text,
  bio text,
  contact text,
  portfolio_url text,
  avatar_url text,
  is_verified boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.projects (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  title text not null,
  city text not null,
  format text,
  genre text,
  looking_for text,
  description text not null,
  status text not null default 'open' check (status in ('open','closed')),
  created_at timestamptz not null default now()
);

create table if not exists public.favorites (
  user_id uuid not null references auth.users(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key(user_id, profile_id),
  check (user_id <> profile_id)
);

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references auth.users(id) on delete cascade,
  receiver_id uuid not null references auth.users(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 2000),
  created_at timestamptz not null default now(),
  read_at timestamptz,
  check (sender_id <> receiver_id)
);

create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references auth.users(id) on delete cascade,
  reported_profile_id uuid references public.profiles(id) on delete set null,
  project_id uuid references public.projects(id) on delete set null,
  reason text not null,
  details text,
  status text not null default 'new' check (status in ('new','reviewing','resolved')),
  created_at timestamptz not null default now()
);

create index if not exists profiles_city_idx on public.profiles(city);
create index if not exists profiles_instrument_idx on public.profiles(instrument);
create index if not exists projects_city_idx on public.projects(city);
create index if not exists messages_pair_time_idx on public.messages(sender_id, receiver_id, created_at desc);

alter table public.profiles enable row level security;
alter table public.projects enable row level security;
alter table public.favorites enable row level security;
alter table public.messages enable row level security;
alter table public.reports enable row level security;

drop policy if exists "Profiles are public to read" on public.profiles;
create policy "Profiles are public to read" on public.profiles for select using (true);
drop policy if exists "Users create own profile" on public.profiles;
create policy "Users create own profile" on public.profiles for insert to authenticated with check (auth.uid() = id);
drop policy if exists "Users update own profile" on public.profiles;
create policy "Users update own profile" on public.profiles for update to authenticated using (auth.uid() = id) with check (auth.uid() = id);
drop policy if exists "Users delete own profile" on public.profiles;
create policy "Users delete own profile" on public.profiles for delete to authenticated using (auth.uid() = id);

drop policy if exists "Open projects are public" on public.projects;
create policy "Open projects are public" on public.projects for select using (status = 'open' or auth.uid() = owner_id);
drop policy if exists "Users create projects" on public.projects;
create policy "Users create projects" on public.projects for insert to authenticated with check (auth.uid() = owner_id);
drop policy if exists "Owners update projects" on public.projects;
create policy "Owners update projects" on public.projects for update to authenticated using (auth.uid() = owner_id) with check (auth.uid() = owner_id);
drop policy if exists "Owners delete projects" on public.projects;
create policy "Owners delete projects" on public.projects for delete to authenticated using (auth.uid() = owner_id);

drop policy if exists "Users read own favorites" on public.favorites;
create policy "Users read own favorites" on public.favorites for select to authenticated using (auth.uid() = user_id);
drop policy if exists "Users add own favorites" on public.favorites;
create policy "Users add own favorites" on public.favorites for insert to authenticated with check (auth.uid() = user_id);
drop policy if exists "Users remove own favorites" on public.favorites;
create policy "Users remove own favorites" on public.favorites for delete to authenticated using (auth.uid() = user_id);

drop policy if exists "Chat participants read messages" on public.messages;
create policy "Chat participants read messages" on public.messages for select to authenticated using (auth.uid() = sender_id or auth.uid() = receiver_id);
drop policy if exists "Sender sends own messages" on public.messages;
create policy "Sender sends own messages" on public.messages for insert to authenticated with check (auth.uid() = sender_id);
drop policy if exists "Receiver marks messages read" on public.messages;
create policy "Receiver marks messages read" on public.messages for update to authenticated using (auth.uid() = receiver_id) with check (auth.uid() = receiver_id);

drop policy if exists "Users submit reports" on public.reports;
create policy "Users submit reports" on public.reports for insert to authenticated with check (auth.uid() = reporter_id);
drop policy if exists "Users see own reports" on public.reports;
create policy "Users see own reports" on public.reports for select to authenticated using (auth.uid() = reporter_id);

-- Avatar storage: public read; each user can upload only into own folder (folder name = auth.uid()).
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', true, 4194304, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = true, file_size_limit = 4194304,
allowed_mime_types = array['image/jpeg','image/png','image/webp'];

drop policy if exists "Avatar images are public" on storage.objects;
create policy "Avatar images are public" on storage.objects for select using (bucket_id = 'avatars');
drop policy if exists "Users upload own avatar" on storage.objects;
create policy "Users upload own avatar" on storage.objects for insert to authenticated
with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "Users update own avatar" on storage.objects;
create policy "Users update own avatar" on storage.objects for update to authenticated
using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text)
with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "Users delete own avatar" on storage.objects;
create policy "Users delete own avatar" on storage.objects for delete to authenticated
using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

-- Enable realtime for direct chat messages (ignore duplicate if already enabled).
do $$ begin
  alter publication supabase_realtime add table public.messages;
exception when duplicate_object then null;
when undefined_object then null;
end $$;


create table if not exists public.events (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  title text not null,
  city text not null,
  starts_at timestamptz not null,
  venue text,
  kind text,
  description text not null,
  created_at timestamptz not null default now()
);
create index if not exists events_starts_at_idx on public.events(starts_at);

alter table public.events enable row level security;
drop policy if exists "Events are public to read" on public.events;
create policy "Events are public to read" on public.events for select using (true);
drop policy if exists "Users create events" on public.events;
create policy "Users create events" on public.events for insert to authenticated with check (auth.uid() = owner_id);
drop policy if exists "Owners update events" on public.events;
create policy "Owners update events" on public.events for update to authenticated using (auth.uid() = owner_id) with check (auth.uid() = owner_id);
drop policy if exists "Owners delete events" on public.events;
create policy "Owners delete events" on public.events for delete to authenticated using (auth.uid() = owner_id);
