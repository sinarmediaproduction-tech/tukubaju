-- Jalankan sekali di Supabase > SQL Editor (aman diulang).
-- Mencatat pesanan dari tombol "Pesan via WhatsApp" dan keranjang. Stok BARU berkurang
-- saat admin menekan "Konfirmasi" di tab Pesanan (dibatalkan = stok dikembalikan).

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

  insert into public.order_items (order_id, variant_id, product_name, color, size, price, qty)
  select v_id, v.id, p.name, v.color, v.size, coalesce(v.price, p.base_price), least(x.q, v.stock)
  from (select (e->>'v')::uuid as vid,
               sum(least(greatest(coalesce((e->>'q')::int, 1), 1), 20))::int as q
        from jsonb_array_elements(p_items) e group by 1) x
  join public.product_variants v on v.id = x.vid and v.is_active
  join public.products p on p.id = v.product_id and p.is_published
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

-- Izin tabel untuk panel admin (tanpa ini tab Pesanan: "permission denied for table orders").
-- Pembeli (anon) tidak diberi izin; pesanan dibuat lewat fungsi create_order.
grant select, update, delete on public.orders, public.order_items to authenticated;
