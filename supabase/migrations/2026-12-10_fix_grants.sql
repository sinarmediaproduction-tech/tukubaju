-- Memberi izin tabel (GRANT) untuk panel admin pada tabel pesanan dan modal.
-- Gejala kalau belum dijalankan: tab Pesanan di admin menampilkan
-- "permission denied for table orders", dan harga dasar (modal) tidak bisa dimuat/disimpan.
-- Penyebab: Supabase tidak otomatis memberi izin tabel baru ke role "authenticated"
-- (sama seperti admin.sql yang memberi izin tabel katalog secara eksplisit).
-- RLS tetap membatasi: hanya akun yang terdaftar di tabel admins yang lolos. Pembeli (anon) tidak diberi izin.
-- Aman diulang.

grant select, update, delete on public.orders, public.order_items to authenticated;
grant select, insert, update, delete on public.product_costs to authenticated;
