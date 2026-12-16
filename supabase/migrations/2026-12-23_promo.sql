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
