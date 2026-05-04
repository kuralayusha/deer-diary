-- Yeni auth.users satırı için public.profiles + public.profile_settings otomatik oluşturur.
-- security definer: RLS olsa bile tetikleyici çalışır.
-- Uygulama: Supabase SQL Editor’da 01–04’ten sonra bir kez çalıştır.

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  prov text;
  provider_raw text;
  disp text;
  avatar text;
begin
  -- Google > Apple > email: ilk oluşturulan kimlik her zaman doğru değil (önce email gelebilir).
  select lower(i.provider)
  into provider_raw
  from auth.identities i
  where i.user_id = new.id
  order by
    case lower(i.provider)
      when 'google' then 1
      when 'apple' then 2
      when 'email' then 3
      else 4
    end,
    i.created_at asc nulls last,
    i.id asc
  limit 1;

  if provider_raw is null then
    provider_raw := lower(coalesce(new.raw_app_meta_data ->> 'provider', 'email'));
  end if;

  prov := case provider_raw
    when 'google' then 'google'
    when 'apple' then 'apple'
    when 'email' then 'email'
    else 'email'
  end;

  disp := coalesce(
    nullif(trim(new.raw_user_meta_data ->> 'full_name'), ''),
    nullif(trim(new.raw_user_meta_data ->> 'name'), ''),
    nullif(split_part(coalesce(new.email, ''), '@', 1), ''),
    'Member'
  );

  avatar := coalesce(
    nullif(trim(new.raw_user_meta_data ->> 'picture'), ''),
    nullif(trim(new.raw_user_meta_data ->> 'avatar_url'), ''),
    (
      select nullif(trim(i.identity_data ->> 'picture'), '')
      from auth.identities i
      where i.user_id = new.id
        and lower(i.provider) = 'google'
      order by i.created_at asc nulls last
      limit 1
    ),
    (
      select nullif(trim(i.identity_data ->> 'avatar_url'), '')
      from auth.identities i
      where i.user_id = new.id
        and lower(i.provider) = 'google'
      order by i.created_at asc nulls last
      limit 1
    )
  );

  insert into public.profiles (id, email, email_verified, primary_auth_provider)
  values (
    new.id,
    coalesce(new.email, ''),
    new.email_confirmed_at is not null,
    prov
  )
  on conflict (id) do nothing;

  -- iana_timezone: gerçek IANA adı uygulama açılışında cihazdan güncellenir (UTC yalnızca başlangıç).
  insert into public.profile_settings (user_id, display_name, language, iana_timezone, avatar_url)
  values (new.id, disp, 'en', 'UTC', avatar)
  on conflict (user_id) do nothing;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;

create trigger on_auth_user_created
  after insert on auth.users
  for each row
  execute function public.handle_new_user();

-- Eski hesaplar (trigger uygulanmadan oluşan): örnek geri doldurma — ihtiyaca göre
-- Supabase SQL Editor’da çalıştır:
--
-- insert into public.profiles (id, email, email_verified, primary_auth_provider)
-- select
--   u.id,
--   coalesce(u.email, ''),
--   u.email_confirmed_at is not null,
--   coalesce(
--     (select case lower(i.provider) when 'google' then 'google' when 'apple' then 'apple' else 'email' end
--      from auth.identities i where i.user_id = u.id order by i.created_at asc nulls last limit 1),
--     'email'
--   )
-- from auth.users u
-- where not exists (select 1 from public.profiles p where p.id = u.id);
--
-- insert into public.profile_settings (user_id, display_name, language, iana_timezone)
-- select
--   u.id,
--   coalesce(
--     nullif(trim(u.raw_user_meta_data ->> 'full_name'), ''),
--     nullif(trim(u.raw_user_meta_data ->> 'name'), ''),
--     nullif(split_part(coalesce(u.email, ''), '@', 1), ''),
--     'Member'
--   ),
--   'en',
--   'UTC'
-- from auth.users u
-- where not exists (select 1 from public.profile_settings s where s.user_id = u.id);
