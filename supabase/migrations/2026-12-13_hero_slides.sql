-- Jalankan sekali di Supabase > SQL Editor (aman diulang).
-- Teks di beranda yang berganti otomatis. Diatur di Admin > Pengaturan > Teks beranda.

alter table public.store_settings
  add column if not exists hero_slides   jsonb    not null default '[{"title":"Pilih modelnya, tentukan ukuran, pesan lewat WhatsApp.","subtitle":"Semua koleksi lengkap dengan stok tiap ukuran dan warna."}]'::jsonb,  -- [{title, subtitle}, ...] maks 6
  add column if not exists hero_interval smallint not null default 5;   -- detik antar pergantian (3-15)

alter table public.store_settings drop constraint if exists store_settings_hero_slides_chk;
alter table public.store_settings add constraint store_settings_hero_slides_chk
  check (jsonb_typeof(hero_slides) = 'array' and jsonb_array_length(hero_slides) <= 6);

alter table public.store_settings drop constraint if exists store_settings_hero_interval_chk;
alter table public.store_settings add constraint store_settings_hero_interval_chk
  check (hero_interval between 3 and 15);
