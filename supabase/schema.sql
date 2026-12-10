-- =====================================================================
-- KATALOG BAJU — Skema Supabase (Tahap 1)
-- Jalankan di Supabase SQL Editor. Aman diulang: tabel & data yang ada tidak dihapus,
-- fungsi, policy, trigger, dan view diperbarui ke versi terbaru.
-- Dirancang supaya nanti bisa naik jadi toko online tanpa migrasi besar.
-- =====================================================================

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------
-- 1. TABEL
-- ---------------------------------------------------------------------

create table if not exists public.categories (
  id          uuid primary key default gen_random_uuid(),
  name        text not null,
  slug        text not null unique,
  sort_order  int  not null default 0,
  created_at  timestamptz not null default now()
);

create table if not exists public.products (
  id           uuid primary key default gen_random_uuid(),
  category_id  uuid references public.categories(id) on delete set null,
  name         text not null,
  slug         text not null unique,
  description  text,
  base_price   integer not null check (base_price >= 0),   -- rupiah, tanpa desimal
  is_published boolean not null default false,             -- draft dulu, tayang saat siap
  is_featured  boolean not null default false,             -- tampil di beranda
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

-- Satu baris = satu kombinasi ukuran × warna. Harga & stok per varian.
create table if not exists public.product_variants (
  id          uuid primary key default gen_random_uuid(),
  product_id  uuid not null references public.products(id) on delete cascade,
  size        text not null,                 -- S, M, L, XL, All Size, ...
  color       text not null,                 -- Hitam, Navy, Sage, ...
  color_hex   text,                          -- #1f2937 untuk bulatan warna
  sku         text unique,
  price       integer check (price >= 0),    -- NULL = ikut base_price produk
  stock       integer not null default 0 check (stock >= 0),
  is_active   boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  unique (product_id, size, color)
);

create table if not exists public.product_images (
  id           uuid primary key default gen_random_uuid(),
  product_id   uuid not null references public.products(id) on delete cascade,
  storage_path text not null,                -- path di bucket product-images
  alt          text,
  color        text,                         -- opsional: foto khusus warna tertentu
  sort_order   int not null default 0,       -- 0 = foto utama
  created_at   timestamptz not null default now()
);

-- Pengaturan toko: selalu tepat satu baris (id = 1).
create table if not exists public.store_settings (
  id                  smallint primary key default 1 check (id = 1),
  store_name          text not null default 'Nama Toko',
  whatsapp_number     text not null default '628xxxxxxxxxx',  -- format 62..., tanpa + dan spasi
  wa_message_template text not null default
    E'Halo kak, saya mau pesan:\n\n*{produk}*\nWarna: {warna}\nUkuran: {ukuran}\nHarga: {harga}\n\nLink produk:\n{link}\n\nMohon dicek ketersediaannya ya. Terima kasih!',
  instagram_url       text,
  updated_at          timestamptz not null default now()
);
insert into public.store_settings default values on conflict do nothing;

-- Daftar admin. Diisi manual lewat SQL Editor (lihat bagian akhir).
create table if not exists public.admins (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- 2. INDEKS
-- ---------------------------------------------------------------------

create index if not exists products_category_idx   on public.products (category_id);
create index if not exists products_published_idx  on public.products (is_published, created_at desc);
create index if not exists variants_product_idx    on public.product_variants (product_id);
create index if not exists images_product_idx      on public.product_images (product_id, sort_order);

-- ---------------------------------------------------------------------
-- 3. FUNGSI
-- ---------------------------------------------------------------------

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.admins a where a.user_id = (select auth.uid()));
$$;

create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create or replace trigger products_updated_at       before update on public.products
  for each row execute function public.set_updated_at();
create or replace trigger variants_updated_at       before update on public.product_variants
  for each row execute function public.set_updated_at();
create or replace trigger store_settings_updated_at before update on public.store_settings
  for each row execute function public.set_updated_at();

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

-- ---------------------------------------------------------------------
-- 4. VIEW KATALOG (untuk grid & filter; ikut RLS tabel asalnya)
-- ---------------------------------------------------------------------

create or replace view public.catalog_products
with (security_invoker = true) as
select
  p.id, p.slug, p.name, p.base_price, p.is_featured, p.created_at,
  c.slug as category_slug,
  c.name as category_name,
  coalesce(min(coalesce(v.price, p.base_price)), p.base_price) as min_price,
  coalesce(sum(v.stock), 0)::int                               as total_stock,
  coalesce(array_agg(distinct v.size) filter (where v.stock > 0), '{}') as sizes,
  array_remove(array_agg(distinct v.color), null)              as colors,
  (select i.storage_path from public.product_images i
     where i.product_id = p.id
     order by i.sort_order limit 1)                            as cover_path
from public.products p
left join public.categories c        on c.id = p.category_id
left join public.product_variants v  on v.product_id = p.id and v.is_active
group by p.id, c.slug, c.name;

-- ---------------------------------------------------------------------
-- 5. ROW LEVEL SECURITY
--    Publik hanya bisa MEMBACA yang sudah tayang. Hanya admin yang menulis.
--    Satu policy per aksi supaya tidak kena warning "multiple permissive".
-- ---------------------------------------------------------------------

alter table public.categories       enable row level security;
alter table public.products         enable row level security;
alter table public.product_variants enable row level security;
alter table public.product_images   enable row level security;
alter table public.store_settings   enable row level security;
alter table public.admins           enable row level security;

drop policy if exists categories_read on public.categories;
create policy categories_read on public.categories
  for select to anon, authenticated using (true);

drop policy if exists products_read on public.products;
create policy products_read on public.products
  for select to anon, authenticated
  using (is_published or (select public.is_admin()));

drop policy if exists variants_read on public.product_variants;
create policy variants_read on public.product_variants
  for select to anon, authenticated
  using (
    (is_active and exists (select 1 from public.products p
                           where p.id = product_id and p.is_published))
    or (select public.is_admin())
  );

drop policy if exists images_read on public.product_images;
create policy images_read on public.product_images
  for select to anon, authenticated
  using (
    exists (select 1 from public.products p
            where p.id = product_id and p.is_published)
    or (select public.is_admin())
  );

-- Tulis (insert/update/delete) khusus admin, untuk 4 tabel katalog
do $$
declare t text;
begin
  foreach t in array array['categories','products','product_variants','product_images'] loop
    execute format('drop policy if exists %1$I on public.%2$I', t || '_admin_insert', t);
    execute format('drop policy if exists %1$I on public.%2$I', t || '_admin_update', t);
    execute format('drop policy if exists %1$I on public.%2$I', t || '_admin_delete', t);
    execute format(
      'create policy %1$I on public.%2$I for insert to authenticated with check ((select public.is_admin()))',
      t || '_admin_insert', t);
    execute format(
      'create policy %1$I on public.%2$I for update to authenticated using ((select public.is_admin())) with check ((select public.is_admin()))',
      t || '_admin_update', t);
    execute format(
      'create policy %1$I on public.%2$I for delete to authenticated using ((select public.is_admin()))',
      t || '_admin_delete', t);
  end loop;
end $$;

drop policy if exists settings_read on public.store_settings;
create policy settings_read on public.store_settings
  for select to anon, authenticated using (true);
drop policy if exists settings_admin_update on public.store_settings;
create policy settings_admin_update on public.store_settings
  for update to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));

-- Admin hanya bisa melihat barisnya sendiri; tidak ada policy tulis
-- (penambahan admin dilakukan lewat SQL Editor).
drop policy if exists admins_self_read on public.admins;
create policy admins_self_read on public.admins
  for select to authenticated using (user_id = (select auth.uid()));

-- ---------------------------------------------------------------------
-- 6. STORAGE: bucket foto produk
--    Publik (dibaca lewat URL publik), hanya admin yang upload/ubah/hapus.
-- ---------------------------------------------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('product-images', 'product-images', true, 2097152,          -- maks 2 MB
        array['image/webp','image/jpeg','image/png','image/avif'])
on conflict (id) do nothing;

drop policy if exists product_images_admin_insert on storage.objects;
create policy product_images_admin_insert on storage.objects
  for insert to authenticated
  with check (bucket_id = 'product-images' and (select public.is_admin()));
drop policy if exists product_images_admin_update on storage.objects;
create policy product_images_admin_update on storage.objects
  for update to authenticated
  using (bucket_id = 'product-images' and (select public.is_admin()));
drop policy if exists product_images_admin_delete on storage.objects;
create policy product_images_admin_delete on storage.objects
  for delete to authenticated
  using (bucket_id = 'product-images' and (select public.is_admin()));

-- ---------------------------------------------------------------------
-- 7. SETELAH SCRIPT INI: jadikan akun Anda admin
--    1) Buat user di Supabase > Authentication > Users (email + password)
--    2) Jalankan (ganti email):
--
-- insert into public.admins (user_id)
-- select id from auth.users where email = 'email-anda@contoh.com';
-- =====================================================================
