-- Jalankan sekali di Supabase > SQL Editor (aman diulang).
-- Alamat toko yang tampil di footer. Diatur di Admin > Pengaturan > Profil toko.

alter table public.store_settings
  add column if not exists store_address text;
