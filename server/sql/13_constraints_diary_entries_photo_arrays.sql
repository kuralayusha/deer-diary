-- diary_entries: daily/food/outfit foto dizileri opsiyoneldir; boş dizi olabilir.

alter table public.diary_entries
  drop constraint if exists diary_entries_photo_daily_urls_min_chk;
