-- Jalankan sekali di Supabase > SQL Editor (untuk database yang sudah dibuat).
-- Tab Stok di panel admin memakai fungsi ini supaya perubahan stok dari beberapa
-- admin/perangkat tidak saling menimpa. Sebelum fungsi ini dibuat, admin otomatis
-- memakai cara lama (menyimpan angka mutlak), jadi urutan deploy tidak masalah.
-- Ubah stok sebagai SELISIH (+/-) secara atomik. Dipakai tab Stok di panel admin:
-- dua admin yang menekan tombol bersamaan tidak saling menimpa, dan stok tidak
-- pernah di bawah 0. Berjalan dengan hak pemanggil (security invoker), jadi RLS
-- tetap berlaku: hanya admin yang bisa mengubah. Mengembalikan stok terbaru
-- (NULL kalau varian tidak ditemukan atau tidak boleh diubah).
create or replace function public.adjust_stock(p_variant uuid, p_delta integer)
returns integer
language sql
security invoker
set search_path = ''
as $$
  update public.product_variants
     set stock = greatest(0, least(99999, stock + greatest(-99999, least(99999, p_delta))))
   where id = p_variant
  returning stock;
$$;
revoke all on function public.adjust_stock(uuid, integer) from public, anon;
grant execute on function public.adjust_stock(uuid, integer) to authenticated;
