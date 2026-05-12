-- Pair owner kurulumu (relationship milestone + diary prefs wizard).
-- FK değişmez; mevcut satırlar için yeni sütunlar null kalır.

alter table public.diary_settings
  add column if not exists owner_milestones_completed_at timestamptz,
  add column if not exists owner_diary_prefs_completed_at timestamptz;

comment on column public.diary_settings.owner_milestones_completed_at is 'Davet sahibi milestone stepper tamamlanınca set edilir.';
comment on column public.diary_settings.owner_diary_prefs_completed_at is 'Davet sahibi diary settings stepper tamamlanınca set edilir; ikisi dolu → pair-diary modu.';
