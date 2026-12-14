-- ID iklan (Meta Pixel & Google tag), diisi dari /admin > Pengaturan. Jalankan di Supabase > SQL Editor (aman diulang).
alter table public.store_settings
  add column if not exists meta_pixel_id    text,
  add column if not exists google_tag_id    text,
  add column if not exists google_ads_label text;
