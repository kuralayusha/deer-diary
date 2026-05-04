-- Onboarding tamamlandı işareti (nil = stepper göster).
-- Supabase SQL Editor'da 03 sonrası veya mevcut DB'ye: ALTER tek başına da çalışır.

alter table public.profile_settings
  add column if not exists onboarding_completed_at timestamptz null;
