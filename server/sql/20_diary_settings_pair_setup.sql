-- Pair owner kurulumu (milestone wizard + diary prefs wizard) ve gecikmeli açılma.
-- FK değişmez; mevcut satırlar için yeni sütunlar null kalır.

alter table public.diary_settings
  add column if not exists owner_milestones_completed_at timestamptz,
  add column if not exists owner_diary_prefs_completed_at timestamptz,
  add column if not exists reveal_delay_days integer;

comment on column public.diary_settings.owner_milestones_completed_at is 'Davet sahibi milestone stepper tamamlanınca set edilir.';
comment on column public.diary_settings.owner_diary_prefs_completed_at is 'Davet sahibi diary settings stepper tamamlanınca set edilir; ikisi dolu → pair-diary modu.';
comment on column public.diary_settings.reveal_delay_days is 'Null veya 0: her iki taraf da girdikten sonra reveal_timing kuralları (instant vb.). >0: her iki taraf da girdikten sonra bu kadar tam gün sonra karşılıklı okuma; o zamana kadar yalnızca kendi girişi.';
