-- =====================================================================
-- Panel admin (/admin): izin tabel + akun admin.
-- Jalankan di Supabase > SQL Editor SETELAH schema.sql. Aman diulang.
-- =====================================================================

-- 1. Izin tabel (RLS di schema.sql tetap membatasi siapa yang boleh apa)
grant usage on schema public to anon, authenticated;

grant select on public.categories, public.products, public.product_variants,
                public.product_images, public.store_settings, public.catalog_products
  to anon, authenticated;

grant select on public.admins to authenticated;

grant insert, update, delete on public.categories, public.products,
                public.product_variants, public.product_images
  to authenticated;

grant update on public.store_settings to authenticated;

-- 2. Jadikan akun Anda admin
--    a) Supabase > Authentication > Users > Add user (email + password,
--       centang "Auto Confirm User")
--    b) Ganti email di bawah, lalu jalankan:
insert into public.admins (user_id)
select id from auth.users where email = 'GANTI-DENGAN-EMAIL-ANDA@contoh.com'
on conflict do nothing;

-- Cek: harus keluar 1 baris
-- select a.user_id, u.email from public.admins a join auth.users u on u.id = a.user_id;
