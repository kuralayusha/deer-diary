-- Günlük girişine genel günlük metni (highlight/lowlight’tan bağımsız serbest yazı).
-- Uygulama: migration sırasında veya Supabase SQL Editor.

alter table public.diary_entries
  add column if not exists journal_daily text;

comment on column public.diary_entries.journal_daily is
  'Serbest günlük metni — günün genel özeti / yazısı.';
