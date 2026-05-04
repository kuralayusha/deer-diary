-- profile_settings.user_id -> profiles.id

alter table public.profile_settings
  drop constraint if exists profile_settings_user_id_fkey;

alter table public.profile_settings
  add constraint profile_settings_user_id_fkey
  foreign key (user_id) references public.profiles (id) on delete cascade;
