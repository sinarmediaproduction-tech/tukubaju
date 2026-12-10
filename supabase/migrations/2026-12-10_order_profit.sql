-- Catat modal per barang saat pesanan dibuat, supaya untung per pesanan & laporan bulanan bisa dihitung.
-- Jalankan SETELAH 2026-12-10_product_cost.sql (butuh tabel product_costs). Aman diulang.
-- Modal disalin ke order_items (hanya admin yang bisa membaca tabel ini), jadi untung pesanan lama
-- tidak ikut berubah kalau modal produk diubah kemudian.

alter table public.order_items add column if not exists cost_price integer check (cost_price >= 0);  -- modal per pcs; NULL = modal belum diisi

-- Pesanan yang sudah ada: isi dengan modal produk SAAT INI (perkiraan, karena modal lama tidak tercatat).
update public.order_items oi
   set cost_price = pc.cost_price
  from public.product_variants v
  join public.product_costs pc on pc.product_id = v.product_id
 where oi.variant_id = v.id and oi.cost_price is null;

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
