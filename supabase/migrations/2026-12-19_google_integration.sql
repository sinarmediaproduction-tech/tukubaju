-- Integrasi Google: ID Google Tag Manager & kode verifikasi Search Console.
-- Diisi dari /admin > Pengaturan > Iklan & Google. Jalankan sekali di Supabase > SQL Editor (aman diulang).
alter table public.store_settings
  add column if not exists gtm_id           text,
  add column if not exists gsc_verification text;
