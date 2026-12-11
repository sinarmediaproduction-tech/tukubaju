-- Versi katalog untuk cache halaman. Jalankan di Supabase > SQL Editor SEBELUM/SESUDAH deploy (aman diulang,
-- dan situs tetap jalan kalau migrasi ini belum dijalankan; hanya cache lama yang dipakai).
--
-- Masalah: cache halaman di edge Cloudflare terpisah per data center, sedangkan /api/purge hanya
-- membersihkan satu lokasi, jadi produk baru "kadang muncul kadang hilang".
-- Solusi: satu angka versi di database yang naik otomatis setiap produk, varian, foto, kategori,
-- atau pengaturan toko berubah (dari admin maupun SQL Editor). Semua lokasi membaca angka yang sama
-- dan memakainya sebagai bagian kunci cache.

create table if not exists public.catalog_meta (
  id      int primary key check (id = 1),
  version bigint not null default 1
);
insert into public.catalog_meta (id, version) values (1, 1) on conflict (id) do nothing;

-- Publik hanya boleh membaca angkanya; yang menaikkan hanya trigger di bawah.
alter table public.catalog_meta enable row level security;
revoke all on public.catalog_meta from anon, authenticated;
grant select on public.catalog_meta to anon, authenticated;
drop policy if exists catalog_meta_read on public.catalog_meta;
create policy catalog_meta_read on public.catalog_meta
  for select to anon, authenticated using (true);

create or replace function public.bump_catalog_version()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.catalog_meta set version = version + 1 where id = 1;
  return null;
end $$;
revoke all on function public.bump_catalog_version() from public, anon, authenticated;

-- Satu kenaikan per perintah (bukan per baris), jadi simpan banyak varian sekaligus tetap murah.
do $$
declare t text;
begin
  foreach t in array array['products', 'product_variants', 'product_images', 'categories', 'store_settings'] loop
    execute format('drop trigger if exists catalog_version_bump on public.%I', t);
    execute format(
      'create trigger catalog_version_bump after insert or update or delete on public.%I
         for each statement execute function public.bump_catalog_version()', t);
  end loop;
end $$;
