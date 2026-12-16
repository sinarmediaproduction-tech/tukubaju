-- Panduan ukuran per produk. Jalankan di Supabase > SQL Editor (aman diulang).
-- Isi = teks tabel: satu baris per ukuran, kolom dipisah tanda |, baris pertama = judul kolom.
-- Contoh:
--   Ukuran | Lebar dada (cm) | Panjang (cm)
--   M | 52 | 70
alter table public.products add column if not exists size_guide text
  check (size_guide is null or char_length(size_guide) <= 1500);
