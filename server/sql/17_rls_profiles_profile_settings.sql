-- Oturum açmış kullanıcıların kendi profiles / profile_settings satırlarını okuyup güncellemesi.
-- Tetikleyici (security definer) ve service_role RLS'i bypass eder.
-- Supabase SQL Editor'da bir kez çalıştır.

alter table public.profiles enable row level security;
alter table public.profile_settings enable row level security;

drop policy if exists "profiles_select_own" on public.profiles;
drop policy if exists "profiles_insert_own" on public.profiles;
drop policy if exists "profiles_update_own" on public.profiles;

create policy "profiles_select_own"
  on public.profiles for select
  using ((select auth.uid()) = id);

create policy "profiles_insert_own"
  on public.profiles for insert
  with check ((select auth.uid()) = id);

create policy "profiles_update_own"
  on public.profiles for update
  using ((select auth.uid()) = id)
  with check ((select auth.uid()) = id);

drop policy if exists "profile_settings_select_own" on public.profile_settings;
drop policy if exists "profile_settings_insert_own" on public.profile_settings;
drop policy if exists "profile_settings_update_own" on public.profile_settings;

create policy "profile_settings_select_own"
  on public.profile_settings for select
  using ((select auth.uid()) = user_id);

create policy "profile_settings_insert_own"
  on public.profile_settings for insert
  with check ((select auth.uid()) = user_id);

create policy "profile_settings_update_own"
  on public.profile_settings for update
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
