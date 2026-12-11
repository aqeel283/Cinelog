create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  username text not null unique,
  name text not null,
  email text not null default '',
  bio text not null default '',
  avatar text not null default '',
  is_verified boolean not null default false,
  is_admin boolean not null default false,
  followers text[] not null default '{}',
  following text[] not null default '{}',
  favorites text[] not null default '{}'
);

create table if not exists public.user_state (
  user_id uuid primary key references auth.users (id) on delete cascade,
  user_logs jsonb not null default '{}',
  watchlist text[] not null default '{}',
  custom_lists jsonb not null default '[]',
  updated_at timestamptz not null default now()
);

create table if not exists public.reviews (
  id text primary key,
  movie_id text not null,
  user_id text not null,
  user_name text not null,
  user_handle text not null,
  user_avatar text not null default '',
  rating numeric not null check (rating >= 0 and rating <= 5),
  text text not null,
  watched_date date not null default current_date,
  rewatch boolean not null default false,
  likes text[] not null default '{}',
  comments jsonb not null default '[]',
  reported boolean not null default false,
  created_at timestamptz not null default now()
);

alter table public.profiles enable row level security;
alter table public.user_state enable row level security;
alter table public.reviews enable row level security;

drop policy if exists "Profiles are publicly readable" on public.profiles;
create policy "Profiles are publicly readable"
  on public.profiles for select using (true);
drop policy if exists "Users create their own profile" on public.profiles;
create policy "Users create their own profile"
  on public.profiles for insert to authenticated
  with check (id = (select auth.uid()));
drop policy if exists "Users update their own profile" on public.profiles;
create policy "Users update their own profile"
  on public.profiles for update to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

drop policy if exists "Users read their own state" on public.user_state;
create policy "Users read their own state"
  on public.user_state for select to authenticated
  using (user_id = (select auth.uid()));
drop policy if exists "Users create their own state" on public.user_state;
create policy "Users create their own state"
  on public.user_state for insert to authenticated
  with check (user_id = (select auth.uid()));
drop policy if exists "Users update their own state" on public.user_state;
create policy "Users update their own state"
  on public.user_state for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop policy if exists "Reviews are publicly readable" on public.reviews;
create policy "Reviews are publicly readable"
  on public.reviews for select using (true);
drop policy if exists "Authenticated users publish reviews as themselves" on public.reviews;
create policy "Authenticated users publish reviews as themselves"
  on public.reviews for insert to authenticated
  with check (user_id = (select auth.uid())::text);
drop policy if exists "Review authors update their own reviews" on public.reviews;
create policy "Review authors update their own reviews"
  on public.reviews for update to authenticated
  using (user_id = (select auth.uid())::text)
  with check (user_id = (select auth.uid())::text);

create or replace function public.toggle_review_like(review_id text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  update public.reviews
  set likes = case
    when (auth.uid())::text = any(likes)
      then array_remove(likes, (auth.uid())::text)
    else array_append(likes, (auth.uid())::text)
  end
  where id = review_id;
  if not found then
    raise exception 'Review not found';
  end if;
end;
$$;

create or replace function public.add_review_comment(review_id text, new_comment jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  update public.reviews
  set comments = comments || jsonb_build_array(new_comment)
  where id = review_id;
  if not found then
    raise exception 'Review not found';
  end if;
end;
$$;

create or replace function public.report_review(review_id text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  update public.reviews set reported = true where id = review_id;
  if not found then
    raise exception 'Review not found';
  end if;
end;
$$;

revoke all on function public.toggle_review_like(text) from public;
revoke all on function public.add_review_comment(text, jsonb) from public;
revoke all on function public.report_review(text) from public;
grant execute on function public.toggle_review_like(text) to authenticated;
grant execute on function public.add_review_comment(text, jsonb) to authenticated;
grant execute on function public.report_review(text) to authenticated;

grant select on public.profiles, public.reviews to anon, authenticated;
revoke insert, update on public.profiles from authenticated;
grant insert (id, username, name, email, bio, avatar, followers, following, favorites)
  on public.profiles to authenticated;
grant update (username, name, email, bio, avatar, followers, following, favorites)
  on public.profiles to authenticated;
grant insert, update on public.user_state, public.reviews to authenticated;
grant select on public.user_state to authenticated;

do $$
begin
  alter publication supabase_realtime add table public.user_state;
exception
  when duplicate_object then null;
end;
$$;

do $$
begin
  alter publication supabase_realtime add table public.reviews;
exception
  when duplicate_object then null;
end;
$$;
