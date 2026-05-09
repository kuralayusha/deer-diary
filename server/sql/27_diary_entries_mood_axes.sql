-- Three bidirectional mood axes: 0–10, neutral center 5 (replaces mood_score).
-- İndirgenmiş şema ile sıfırdan kurulumda `sql/11_table_diary_entries.sql` zaten günceldir;
-- bu dosya yalnızca eski `mood_score` sütunu olan veritabanlarında çalışır.

do $$
begin
  if exists (
    select 1
    from information_schema.columns
    where table_schema = 'public'
      and table_name = 'diary_entries'
      and column_name = 'mood_score'
  ) then
    alter table public.diary_entries
      add column if not exists mood_stressed_relaxed smallint,
      add column if not exists mood_sad_happy smallint,
      add column if not exists mood_tired_energetic smallint;

    update public.diary_entries
    set
      mood_stressed_relaxed = greatest(0, least(10, coalesce(mood_score, 5))),
      mood_sad_happy = greatest(0, least(10, coalesce(mood_score, 5))),
      mood_tired_energetic = greatest(0, least(10, coalesce(mood_score, 5)));

    alter table public.diary_entries
      alter column mood_stressed_relaxed set not null,
      alter column mood_stressed_relaxed set default 5,
      alter column mood_sad_happy set not null,
      alter column mood_sad_happy set default 5,
      alter column mood_tired_energetic set not null,
      alter column mood_tired_energetic set default 5;

    alter table public.diary_entries
      drop constraint if exists diary_entries_mood_stressed_relaxed_range,
      drop constraint if exists diary_entries_mood_sad_happy_range,
      drop constraint if exists diary_entries_mood_tired_energetic_range;

    alter table public.diary_entries
      add constraint diary_entries_mood_stressed_relaxed_range check (mood_stressed_relaxed between 0 and 10),
      add constraint diary_entries_mood_sad_happy_range check (mood_sad_happy between 0 and 10),
      add constraint diary_entries_mood_tired_energetic_range check (mood_tired_energetic between 0 and 10);

    alter table public.diary_entries
      drop column mood_score;
  end if;
end $$;
