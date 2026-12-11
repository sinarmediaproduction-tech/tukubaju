-- Jalankan sekali di Supabase > SQL Editor (aman diulang).
-- Warna aksen situs (#rrggbb); null = warna bawaan. Diatur di Admin > Pengaturan > Tampilan.

alter table public.store_settings
  add column if not exists accent_color text
  check (accent_color ~ '^#[0-9a-fA-F]{6}$');
