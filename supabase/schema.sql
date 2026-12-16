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
  store_address       text,                         -- tampil di footer; diatur di Admin > Pengaturan
  updated_at          timestamptz not null default now()
);
-- Warna aksen situs (#rrggbb); null = warna bawaan. Diatur di Admin > Pengaturan.
alter table public.store_settings add column if not exists accent_color text
  check (accent_color ~ '^#[0-9a-fA-F]{6}$');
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

-- ---------------------------------------------------------------------
-- 8. PESANAN (stok berkurang saat admin mengonfirmasi)
-- ---------------------------------------------------------------------

create table if not exists public.orders (
  id              uuid primary key default gen_random_uuid(),
  code            text not null unique,                        -- kode yang tampil di chat WhatsApp, mis. TK-7K2PQA
  status          text not null default 'menunggu'
                  check (status in ('menunggu','dikonfirmasi','selesai','batal')),
  note            text,                                        -- alamat dari keranjang (opsional)
  source          text not null default 'produk' check (source in ('produk','keranjang')),
  stock_deducted  boolean not null default false,
  created_at      timestamptz not null default now(),
  confirmed_at    timestamptz
);
create table if not exists public.order_items (
  id            uuid primary key default gen_random_uuid(),
  order_id      uuid not null references public.orders(id) on delete cascade,
  variant_id    uuid references public.product_variants(id) on delete set null,
  product_name  text not null,
  color         text not null,
  size          text not null,
  price         integer not null check (price >= 0),
  cost_price    integer check (cost_price >= 0),            -- modal per pcs saat pesanan dibuat (NULL = belum diisi)
  qty           integer not null check (qty between 1 and 99)
);
create index if not exists orders_status_idx      on public.orders (status, created_at desc);
create index if not exists order_items_order_idx  on public.order_items (order_id);

alter table public.orders      enable row level security;
alter table public.order_items enable row level security;

-- Hanya admin yang boleh melihat/mengubah/menghapus. Pembeli tidak punya akses langsung ke tabel;
-- pesanan dibuat lewat fungsi create_order di bawah.
do $$
declare t text;
begin
  foreach t in array array['orders','order_items'] loop
    execute format('drop policy if exists %1$I on public.%2$I', t || '_admin_select', t);
    execute format('drop policy if exists %1$I on public.%2$I', t || '_admin_update', t);
    execute format('drop policy if exists %1$I on public.%2$I', t || '_admin_delete', t);
    execute format('create policy %1$I on public.%2$I for select to authenticated using ((select public.is_admin()))', t || '_admin_select', t);
    execute format('create policy %1$I on public.%2$I for update to authenticated using ((select public.is_admin())) with check ((select public.is_admin()))', t || '_admin_update', t);
    execute format('create policy %1$I on public.%2$I for delete to authenticated using ((select public.is_admin()))', t || '_admin_delete', t);
  end loop;
end $$;

-- Dipanggil situs saat pembeli menekan tombol WhatsApp. Nama, harga, dan jumlah diambil dari
-- database (bukan dari kiriman pembeli), barang yang tidak tayang/habis dilewati, dan kode yang
-- sama dikirim dua kali tidak membuat pesanan ganda.
create or replace function public.create_order(p_code text, p_items jsonb, p_note text default null, p_source text default 'produk')
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_n  int;
begin
  if p_code is null or p_code !~ '^TK-[A-HJ-NP-Z2-9]{6}$' then
    raise exception 'Kode pesanan tidak valid';
  end if;
  if exists (select 1 from public.orders where code = p_code) then return p_code; end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) not between 1 and 15 then
    raise exception 'Isi pesanan tidak valid';
  end if;
  -- Pengaman sederhana terhadap banjir pesanan palsu
  if (select count(*) from public.orders where created_at > now() - interval '1 hour') >= 200 then
    raise exception 'Terlalu banyak pesanan, coba lagi nanti';
  end if;

  insert into public.orders (code, note, source)
  values (p_code, nullif(left(btrim(coalesce(p_note, '')), 300), ''),
          case when p_source = 'keranjang' then 'keranjang' else 'produk' end)
  returning id into v_id;

  insert into public.order_items (order_id, variant_id, product_name, color, size, price, cost_price, qty)
  select v_id, v.id, p.name, v.color, v.size, coalesce(v.price, p.base_price), pc.cost_price, least(x.q, v.stock)
  from (select (e->>'v')::uuid as vid,
               sum(least(greatest(coalesce((e->>'q')::int, 1), 1), 20))::int as q
        from jsonb_array_elements(p_items) e group by 1) x
  join public.product_variants v on v.id = x.vid and v.is_active
  join public.products p on p.id = v.product_id and p.is_published
  left join public.product_costs pc on pc.product_id = p.id
  where v.stock > 0;
  get diagnostics v_n = row_count;
  if v_n = 0 then raise exception 'Barang tidak tersedia'; end if;  -- membatalkan pesanan yang baru dibuat
  return p_code;
end $$;
revoke all on function public.create_order(text, jsonb, text, text) from public;
grant execute on function public.create_order(text, jsonb, text, text) to anon, authenticated;

-- Ubah status pesanan + atur stok secara atomik (semua berhasil atau tidak sama sekali).
--   menunggu     -> dikonfirmasi : stok dikurangi (gagal kalau ada yang tidak cukup)
--   dikonfirmasi -> selesai
--   menunggu/dikonfirmasi -> batal : kalau stok sudah dikurangi, dikembalikan
-- Berjalan dengan hak pemanggil (security invoker): hanya admin yang lolos RLS.
create or replace function public.set_order_status(p_order uuid, p_status text)
returns text
language plpgsql
security invoker
set search_path = ''
as $$
declare
  o  public.orders%rowtype;
  it record;
begin
  select * into o from public.orders where id = p_order for update;
  if not found then raise exception 'Pesanan tidak ditemukan'; end if;

  if p_status = 'dikonfirmasi' then
    if o.status <> 'menunggu' then raise exception 'Hanya pesanan "menunggu" yang bisa dikonfirmasi'; end if;
    for it in select * from public.order_items where order_id = p_order and variant_id is not null order by variant_id loop
      update public.product_variants set stock = stock - it.qty where id = it.variant_id and stock >= it.qty;
      if not found then
        raise exception 'Stok % (% / %) tidak cukup untuk % pcs', it.product_name, it.color, it.size, it.qty;
      end if;
    end loop;
    update public.orders set status = 'dikonfirmasi', confirmed_at = now(), stock_deducted = true where id = p_order;

  elsif p_status = 'selesai' then
    if o.status <> 'dikonfirmasi' then raise exception 'Hanya pesanan "dikonfirmasi" yang bisa diselesaikan'; end if;
    update public.orders set status = 'selesai' where id = p_order;

  elsif p_status = 'batal' then
    if o.status in ('selesai', 'batal') then raise exception 'Pesanan ini sudah %', o.status; end if;
    if o.stock_deducted then
      for it in select * from public.order_items where order_id = p_order and variant_id is not null order by variant_id loop
        update public.product_variants set stock = least(99999, stock + it.qty) where id = it.variant_id;
      end loop;
    end if;
    update public.orders set status = 'batal', stock_deducted = false where id = p_order;

  else
    raise exception 'Status tidak dikenal';
  end if;
  return p_status;
end $$;
revoke all on function public.set_order_status(uuid, text) from public, anon;
grant execute on function public.set_order_status(uuid, text) to authenticated;

-- ---------------------------------------------------------------------
-- 9. HARGA DASAR / MODAL (khusus admin; lihat migrations/2026-12-10_product_cost.sql)
-- ---------------------------------------------------------------------


create table if not exists public.product_costs (
  product_id  uuid primary key references public.products(id) on delete cascade,
  cost_price  integer not null check (cost_price >= 0),   -- rupiah, harga dasar / modal
  updated_at  timestamptz not null default now()
);

alter table public.product_costs enable row level security;
revoke all on public.product_costs from anon;

drop policy if exists product_costs_admin_select on public.product_costs;
drop policy if exists product_costs_admin_insert on public.product_costs;
drop policy if exists product_costs_admin_update on public.product_costs;
drop policy if exists product_costs_admin_delete on public.product_costs;
create policy product_costs_admin_select on public.product_costs
  for select to authenticated using ((select public.is_admin()));
create policy product_costs_admin_insert on public.product_costs
  for insert to authenticated with check ((select public.is_admin()));
create policy product_costs_admin_update on public.product_costs
  for update to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
create policy product_costs_admin_delete on public.product_costs
  for delete to authenticated using ((select public.is_admin()));

create or replace trigger product_costs_updated_at before update on public.product_costs
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------
-- 10. MODAL DI PESANAN (untuk untung per pesanan; lihat migrations/2026-12-10_order_profit.sql)
-- ---------------------------------------------------------------------
alter table public.order_items add column if not exists cost_price integer check (cost_price >= 0);

-- ---------------------------------------------------------------------
-- 11. IZIN TABEL untuk panel admin (lihat migrations/2026-12-10_fix_grants.sql)
--     Tanpa ini: "permission denied for table orders". RLS tetap membatasi ke admin.
-- ---------------------------------------------------------------------
grant select, update, delete on public.orders, public.order_items to authenticated;
grant select, insert, update, delete on public.product_costs to authenticated;

-- ---------------------------------------------------------------------
-- 12. VERSI KATALOG untuk cache halaman (lihat migrations/2026-12-15_catalog_version.sql)
--     Naik otomatis saat produk/varian/foto/kategori/pengaturan berubah.
-- ---------------------------------------------------------------------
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

-- Log pengunjung (tab "Pengunjung" di /admin). Jalankan di Supabase > SQL Editor (aman diulang).
-- Tidak menyimpan alamat IP. "visitor_id" hanya nomor acak yang dibuat di HP pengunjung.
-- Catatan disimpan 90 hari, yang lebih lama dihapus otomatis.

create table if not exists public.visits (
  id         bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  visitor_id uuid not null,
  path       text not null,
  source     text,          -- hanya diisi saat pertama membuka situs
  device     text,
  browser    text,
  os         text,
  city       text,
  region     text,
  country    text
);
create index if not exists visits_created_idx on public.visits (created_at desc);
create index if not exists visits_visitor_idx on public.visits (visitor_id, created_at desc);

-- Hanya admin yang boleh membaca. Penulisan hanya lewat fungsi log_visit di bawah.
alter table public.visits enable row level security;
revoke all on public.visits from anon, authenticated;
grant select on public.visits to authenticated;
drop policy if exists visits_admin_read on public.visits;
create policy visits_admin_read on public.visits
  for select to authenticated using ((select public.is_admin()));

create or replace function public.log_visit(
  p_visitor uuid, p_path text, p_source text default null, p_device text default null,
  p_browser text default null, p_os text default null, p_city text default null,
  p_region text default null, p_country text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_visitor is null or p_path is null
     or p_path !~ '^/($|katalog$|keranjang$|jasa-website$|produk/[A-Za-z0-9_%-]{1,120}$)' then
    return;
  end if;
  -- Muat ulang halaman yang sama dalam 30 detik tidak dihitung lagi
  if exists (select 1 from public.visits v where v.visitor_id = p_visitor and v.path = p_path
             and v.created_at > now() - interval '30 seconds') then return; end if;
  -- Batas supaya tabel tidak bisa dibanjiri
  if (select count(*) from public.visits v where v.visitor_id = p_visitor
      and v.created_at > now() - interval '10 minutes') >= 60 then return; end if;
  if (select count(*) from public.visits v
      where v.created_at > now() - interval '1 hour') >= 5000 then return; end if;

  insert into public.visits (visitor_id, path, source, device, browser, os, city, region, country)
  values (p_visitor, p_path, left(p_source, 60), left(p_device, 20), left(p_browser, 30),
          left(p_os, 20), left(p_city, 80), left(p_region, 80), left(p_country, 2));

  if random() < 0.01 then
    delete from public.visits v where v.created_at < now() - interval '90 days';
  end if;
end $$;
revoke all on function public.log_visit(uuid, text, text, text, text, text, text, text, text) from public;
grant execute on function public.log_visit(uuid, text, text, text, text, text, text, text, text) to anon, authenticated;

-- Rekap untuk admin, dihitung di database supaya tidak terpotong batas 1000 baris.
-- security invoker: aturan RLS di atas tetap berlaku.
create or replace function public.visit_stats(p_since timestamptz, p_today timestamptz, p_tz text default 'Asia/Jakarta')
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  with v as (select * from public.visits where created_at >= p_since)
  select jsonb_build_object(
    'views',          (select count(*) from v),
    'visitors',       (select count(distinct visitor_id) from v),
    'today_views',    (select count(*) from v where created_at >= p_today),
    'today_visitors', (select count(distinct visitor_id) from v where created_at >= p_today),
    'days', (select coalesce(jsonb_agg(x order by x.day), '[]') from (
              select (created_at at time zone p_tz)::date as day,
                     count(distinct visitor_id) as visitors, count(*) as views
              from v group by 1) x),
    'pages', (select coalesce(jsonb_agg(x), '[]') from (
              select path as name, count(*) as n from v group by 1 order by 2 desc, 1 limit 8) x),
    'sources', (select coalesce(jsonb_agg(x), '[]') from (
              select source as name, count(*) as n from v where source is not null group by 1 order by 2 desc, 1 limit 6) x),
    'devices', (select coalesce(jsonb_agg(x), '[]') from (
              select coalesce(device, 'Lainnya') as name, count(distinct visitor_id) as n from v group by 1 order by 2 desc, 1) x),
    'cities', (select coalesce(jsonb_agg(x), '[]') from (
              select coalesce(city, 'Tidak diketahui') as name, count(distinct visitor_id) as n from v group by 1 order by 2 desc, 1 limit 6) x)
  )
$$;
revoke all on function public.visit_stats(timestamptz, timestamptz, text) from public, anon;
grant execute on function public.visit_stats(timestamptz, timestamptz, text) to authenticated;

-- ID iklan (Meta Pixel & Google tag), diisi dari /admin > Pengaturan. Jalankan di Supabase > SQL Editor (aman diulang).
alter table public.store_settings
  add column if not exists meta_pixel_id    text,
  add column if not exists google_tag_id    text,
  add column if not exists google_ads_label text;

-- Integrasi Google: ID Google Tag Manager & kode verifikasi Search Console (Admin > Pengaturan > Iklan & Google).
alter table public.store_settings
  add column if not exists gtm_id           text,
  add column if not exists gsc_verification text;

-- Meta Conversion API (CAPI): penanda iklan disimpan bersama pesanan supaya event Purchase
-- (saat admin menekan "Konfirmasi") bisa dicocokkan dengan iklan yang diklik pembeli.
-- Yang disimpan: cookie _fbp/_fbc milik Meta, user agent, dan alamat halaman. IP TIDAK disimpan.
-- Jalankan sekali di Supabase > SQL Editor (aman diulang).
alter table public.orders
  add column if not exists meta_fbp text,
  add column if not exists meta_fbc text,
  add column if not exists meta_ua  text,
  add column if not exists meta_url text,
  add column if not exists meta_purchase_sent_at timestamptz;

-- Dipanggil server (/pesan) tepat setelah pesanan dibuat. Hanya mengisi pesanan baru (<10 menit)
-- yang penandanya masih kosong; tidak bisa dipakai membaca apa pun.
create or replace function public.set_order_meta(p_code text, p_fbp text, p_fbc text, p_ua text, p_url text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_code is null or p_code !~ '^TK-[A-HJ-NP-Z2-9]{6}$' then return; end if;
  update public.orders
     set meta_fbp = left(nullif(btrim(coalesce(p_fbp, '')), ''), 100),
         meta_fbc = left(nullif(btrim(coalesce(p_fbc, '')), ''), 400),
         meta_ua  = left(nullif(btrim(coalesce(p_ua,  '')), ''), 400),
         meta_url = left(nullif(btrim(coalesce(p_url, '')), ''), 500)
   where code = p_code
     and created_at > now() - interval '10 minutes'
     and meta_fbp is null and meta_fbc is null and meta_ua is null;
end $$;
revoke all on function public.set_order_meta(text, text, text, text, text) from public;
grant execute on function public.set_order_meta(text, text, text, text, text) to anon, authenticated;

-- Funnel penjualan (bagian "Corong penjualan" di tab Pengunjung, /admin).
-- Jalankan sekali di Supabase > SQL Editor (aman diulang). Memerlukan 2026-12-17_visit_log.sql.
-- Mencatat dua langkah yang belum ada di log kunjungan: "tambah keranjang" dan "kirim pesanan".
-- Tanpa data pribadi: hanya nomor acak perangkat (sama dengan log kunjungan). Disimpan 90 hari.

create table if not exists public.funnel_events (
  id         bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  visitor_id uuid not null,
  event      text not null check (event in ('add_to_cart', 'order'))
);
create index if not exists funnel_events_created_idx on public.funnel_events (created_at desc);
create index if not exists funnel_events_visitor_idx on public.funnel_events (visitor_id, created_at desc);

alter table public.funnel_events enable row level security;
revoke all on public.funnel_events from anon, authenticated;
grant select on public.funnel_events to authenticated;
drop policy if exists funnel_events_admin_read on public.funnel_events;
create policy funnel_events_admin_read on public.funnel_events
  for select to authenticated using ((select public.is_admin()));

-- Penulisan hanya lewat fungsi ini, dengan batas supaya tabel tidak bisa dibanjiri
create or replace function public.log_funnel(p_visitor uuid, p_event text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_visitor is null or p_event is null or p_event not in ('add_to_cart', 'order') then return; end if;
  if exists (select 1 from public.funnel_events f where f.visitor_id = p_visitor and f.event = p_event
             and f.created_at > now() - interval '5 seconds') then return; end if;
  if (select count(*) from public.funnel_events f where f.visitor_id = p_visitor
      and f.created_at > now() - interval '10 minutes') >= 30 then return; end if;
  if (select count(*) from public.funnel_events f
      where f.created_at > now() - interval '1 hour') >= 3000 then return; end if;
  insert into public.funnel_events (visitor_id, event) values (p_visitor, p_event);
  if random() < 0.01 then
    delete from public.funnel_events f where f.created_at < now() - interval '90 days';
  end if;
end $$;
revoke all on function public.log_funnel(uuid, text) from public;
grant execute on function public.log_funnel(uuid, text) to anon, authenticated;

-- Rekap corong untuk admin. Semua langkah dihitung per perangkat (pengunjung unik), kecuali
-- pesanan (jumlah pesanan). security invoker: aturan RLS admin tetap berlaku.
create or replace function public.funnel_stats(p_since timestamptz)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  with
  v        as (select visitor_id, path, source from public.visits where created_at >= p_since),
  vis      as (select distinct visitor_id from v),
  e        as (select visitor_id, event from public.funnel_events
               where created_at >= p_since and visitor_id in (select visitor_id from vis)),
  prod     as (select distinct visitor_id from v where path like '/produk/%'),
  cartopen as (select distinct visitor_id from v where path = '/keranjang'),
  carted   as (select distinct visitor_id from e where event = 'add_to_cart'),
  ordered  as (select distinct visitor_id from e where event = 'order'),
  intent   as (select visitor_id from carted union select visitor_id from ordered),
  src      as (select visitor_id, coalesce(max(source), 'Langsung') as name from v group by visitor_id),
  o        as (select status from public.orders where created_at >= p_since)
  select jsonb_build_object(
    'visitors',  (select count(*) from vis),
    'viewed',    (select count(*) from prod),
    'intent',    (select count(*) from intent),
    'ordered',   (select count(*) from ordered),
    'cart_open', (select count(*) from cartopen),
    'carted',    (select count(*) from carted),
    'abandoned', (select count(*) from carted where visitor_id not in (select visitor_id from ordered)),
    'orders',    (select count(*) from o),
    'waiting',   (select count(*) from o where status = 'menunggu'),
    'confirmed', (select count(*) from o where status in ('dikonfirmasi', 'selesai')),
    'by_source', (select coalesce(jsonb_agg(x), '[]') from (
        select s.name,
               count(*) as visitors,
               count(*) filter (where s.visitor_id in (select visitor_id from prod))    as viewed,
               count(*) filter (where s.visitor_id in (select visitor_id from intent))  as intent,
               count(*) filter (where s.visitor_id in (select visitor_id from ordered)) as ordered
        from src s group by s.name order by 2 desc, 1 limit 6) x)
  )
$$;
revoke all on function public.funnel_stats(timestamptz) from public, anon;
grant execute on function public.funnel_stats(timestamptz) to authenticated;


-- =====================================================================
-- 2026-12-22: PANDUAN UKURAN (salinan migrations/2026-12-22_size_guide.sql)
-- =====================================================================
-- Panduan ukuran per produk. Jalankan di Supabase > SQL Editor (aman diulang).
-- Isi = teks tabel: satu baris per ukuran, kolom dipisah tanda |, baris pertama = judul kolom.
-- Contoh:
--   Ukuran | Lebar dada (cm) | Panjang (cm)
--   M | 52 | 70
alter table public.products add column if not exists size_guide text
  check (size_guide is null or char_length(size_guide) <= 1500);


-- =====================================================================
-- 2026-12-23: KODE PROMO + GRATIS ONGKIR (salinan migrations/2026-12-23_promo.sql)
-- Fungsi create_order di bawah menggantikan versi di atas (versi 4 parameter dihapus).
-- =====================================================================
-- Kode promo + gratis ongkir. Jalankan di Supabase > SQL Editor SEBELUM deploy (aman diulang).
--  * tabel promos: dikelola admin (tab Promo), tidak bisa dibaca publik
--  * check_promo(): dipakai halaman keranjang untuk memeriksa kode (hanya mengembalikan hasil hitung)
--  * create_order(): parameter ke-6 p_promo; potongan dihitung ULANG di database dari harga sebenarnya
--  * store_settings.free_shipping_min: belanja minimal ini otomatis gratis ongkir (null/0 = nonaktif)

create table if not exists public.promos (
  code         text primary key check (code ~ '^[A-Z0-9]{3,20}$'),
  kind         text not null check (kind in ('persen', 'nominal', 'ongkir')),
  value        integer not null default 0 check (value >= 0),   -- persen (1-100) atau rupiah; diabaikan untuk 'ongkir'
  min_subtotal integer not null default 0 check (min_subtotal >= 0),
  max_discount integer check (max_discount is null or max_discount >= 0),   -- batas potongan untuk 'persen'
  starts_at    timestamptz,
  ends_at      timestamptz,
  usage_limit  integer check (usage_limit is null or usage_limit > 0),
  used_count   integer not null default 0,
  is_active    boolean not null default true,
  note         text,
  created_at   timestamptz not null default now()
);
alter table public.promos enable row level security;
revoke all on public.promos from anon;
grant select, insert, update, delete on public.promos to authenticated;
drop policy if exists promos_admin_select on public.promos;
drop policy if exists promos_admin_insert on public.promos;
drop policy if exists promos_admin_update on public.promos;
drop policy if exists promos_admin_delete on public.promos;
create policy promos_admin_select on public.promos for select to authenticated using ((select public.is_admin()));
create policy promos_admin_insert on public.promos for insert to authenticated with check ((select public.is_admin()));
create policy promos_admin_update on public.promos for update to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
create policy promos_admin_delete on public.promos for delete to authenticated using ((select public.is_admin()));

alter table public.store_settings add column if not exists free_shipping_min integer
  check (free_shipping_min is null or free_shipping_min >= 0);

alter table public.orders
  add column if not exists promo_code      text,
  add column if not exists discount_amount integer not null default 0 check (discount_amount >= 0),
  add column if not exists free_shipping   boolean not null default false;

-- Hitung manfaat promo untuk subtotal tertentu. Dipakai bersama oleh check_promo dan create_order
-- supaya angka di keranjang dan di pesanan selalu sama.
-- Hasil: {ok, message, discount, free_shipping, label}
create or replace function public.promo_eval(p_code text, p_subtotal integer)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  r public.promos;
  d integer := 0;
  fs boolean := false;
begin
  select * into r from public.promos where code = upper(btrim(coalesce(p_code, '')));
  if not found or not r.is_active then
    return jsonb_build_object('ok', false, 'message', 'Kode promo tidak ditemukan.');
  end if;
  if r.starts_at is not null and now() < r.starts_at then
    return jsonb_build_object('ok', false, 'message', 'Promo ini belum dimulai.');
  end if;
  if r.ends_at is not null and now() > r.ends_at then
    return jsonb_build_object('ok', false, 'message', 'Promo ini sudah berakhir.');
  end if;
  if r.usage_limit is not null and r.used_count >= r.usage_limit then
    return jsonb_build_object('ok', false, 'message', 'Kuota promo ini sudah habis.');
  end if;
  if p_subtotal < r.min_subtotal then
    return jsonb_build_object('ok', false, 'message',
      'Belanja minimal Rp' || replace(to_char(r.min_subtotal, 'FM999,999,999'), ',', '.') || ' untuk memakai kode ini.');
  end if;
  if r.kind = 'persen' then
    d := (p_subtotal * least(r.value, 100) + 50) / 100;
    if r.max_discount is not null then d := least(d, r.max_discount); end if;
  elsif r.kind = 'nominal' then
    d := r.value;
  else
    fs := true;
  end if;
  d := greatest(0, least(d, p_subtotal));
  return jsonb_build_object('ok', true, 'code', r.code, 'discount', d, 'free_shipping', fs,
    'label', case r.kind when 'persen' then 'Diskon ' || r.value || '%' when 'nominal' then 'Potongan harga' else 'Gratis ongkir' end);
end $$;
revoke all on function public.promo_eval(text, integer) from public, anon, authenticated;

create or replace function public.check_promo(p_code text, p_subtotal integer)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select public.promo_eval(p_code, greatest(0, least(coalesce(p_subtotal, 0), 100000000)));
$$;
revoke all on function public.check_promo(text, integer) from public;
grant execute on function public.check_promo(text, integer) to anon, authenticated;

-- create_order: tambah parameter ke-6 p_promo. Versi 5 parameter dihapus supaya pemanggilan tidak ambigu.
drop function if exists public.create_order(text, jsonb, text, text, text);
drop function if exists public.create_order(text, jsonb, text, text);   -- sisa versi lama (kalau ada), supaya tidak ambigu
create or replace function public.create_order(p_code text, p_items jsonb, p_note text default null, p_source text default 'produk', p_payment text default null, p_promo text default null)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id   uuid;
  v_n    int;
  v_sub  int;
  v_min  int;
  v_pr   jsonb;
  v_disc int := 0;
  v_fs   boolean := false;
  v_pc   text;
begin
  if p_code is null or p_code !~ '^TK-[A-HJ-NP-Z2-9]{6}$' then
    raise exception 'Kode pesanan tidak valid';
  end if;
  if exists (select 1 from public.orders where code = p_code) then return p_code; end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) not between 1 and 15 then
    raise exception 'Isi pesanan tidak valid';
  end if;
  if (select count(*) from public.orders where created_at > now() - interval '1 hour') >= 200 then
    raise exception 'Terlalu banyak pesanan, coba lagi nanti';
  end if;

  insert into public.orders (code, note, source, payment_method)
  values (p_code, nullif(left(btrim(coalesce(p_note, '')), 300), ''),
          case when p_source = 'keranjang' then 'keranjang' else 'produk' end,
          case when p_payment in ('cod', 'transfer') then p_payment else null end)
  returning id into v_id;

  -- Modal (cost_price) ikut dicatat seperti di 2026-12-10_order_profit.sql. (Versi di 2026-12-12_payment.sql
  -- tidak mengisinya, jadi pesanan sejak migrasi itu tidak punya modal; fungsi ini memperbaikinya.)
  insert into public.order_items (order_id, variant_id, product_name, color, size, price, cost_price, qty)
  select v_id, v.id, p.name, v.color, v.size, coalesce(v.price, p.base_price), pc.cost_price, least(x.q, v.stock)
  from (select (e->>'v')::uuid as vid,
               sum(least(greatest(coalesce((e->>'q')::int, 1), 1), 20))::int as q
        from jsonb_array_elements(p_items) e group by 1) x
  join public.product_variants v on v.id = x.vid and v.is_active
  join public.products p on p.id = v.product_id and p.is_published
  left join public.product_costs pc on pc.product_id = p.id
  where v.stock > 0;
  get diagnostics v_n = row_count;
  if v_n = 0 then raise exception 'Barang tidak tersedia'; end if;

  -- Promo & gratis ongkir: dihitung dari harga di database (setelah diskon produk), bukan dari kiriman browser
  select coalesce(sum(price * qty), 0)::int into v_sub from public.order_items where order_id = v_id;
  select free_shipping_min into v_min from public.store_settings where id = 1;
  if v_min is not null and v_min > 0 and v_sub >= v_min then v_fs := true; end if;

  v_pc := nullif(upper(btrim(coalesce(p_promo, ''))), '');
  if v_pc is not null then
    v_pr := public.promo_eval(v_pc, v_sub);
    if (v_pr->>'ok')::boolean then
      v_disc := (v_pr->>'discount')::int;
      v_fs := v_fs or (v_pr->>'free_shipping')::boolean;
      update public.promos set used_count = used_count + 1 where code = v_pc;
    end if;
  end if;
  -- promo_code selalu menyimpan kode yang DIMINTA pembeli; discount_amount = 0 dan tanpa gratis ongkir
  -- berarti kode ditolak server (kadaluarsa/kuota habis/dsb), supaya admin bisa menindaklanjuti.
  update public.orders set promo_code = v_pc, discount_amount = v_disc, free_shipping = v_fs where id = v_id;
  return p_code;
end $$;
revoke all on function public.create_order(text, jsonb, text, text, text, text) from public;
grant execute on function public.create_order(text, jsonb, text, text, text, text) to anon, authenticated;
