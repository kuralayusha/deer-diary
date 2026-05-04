-- diary_entries: daily en az bir foto URL; food/outfit boş dizi olabilir.

alter table public.diary_entries
  drop constraint if exists diary_entries_photo_daily_urls_min_chk;

alter table public.diary_entries
  add constraint diary_entries_photo_daily_urls_min_chk
  check (coalesce(array_length(photo_daily_urls, 1), 0) >= 1);
