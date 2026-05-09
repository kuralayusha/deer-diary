-- Gammy-Diary: yalnızca veriyi temizle (tablolar, RLS, trigger, fonksiyonlar kalır)
-- Hiyerarşi: FK’li tablolar tek TRUNCATE listesinde; PostgreSQL CASCADE ile güvenli sıra.
--
--   auth.users
--        ↑ profiles
--        ├── profile_settings
--        ├── pair_invites
--        ├── pairs → diary_settings, diary_entries, pair_milestones
--        └── diary_entries.author_user_id

begin;

truncate table
  public.pair_spotify_playlists,
  public.pair_milestones,
  public.diary_entries,
  public.diary_settings,
  public.pairs,
  public.pair_invites,
  public.profile_settings,
  public.profiles
restart identity cascade;

commit;

-- Aşağı: test hesaplarını da silmek istersen (yeni kayıt = yeni auth + trigger ile profil)
-- Önkoşul: yukarıdaki TRUNCATE çalışmış olmalı (profiles boş).
-- begin;
-- delete from auth.users;
-- commit;
-- Not: Supabase Storage’daki dosyalar bu script’e dahil değil.
