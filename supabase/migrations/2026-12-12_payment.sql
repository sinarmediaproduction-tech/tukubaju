-- Jalankan sekali di Supabase > SQL Editor (aman diulang).
-- Menambah pilihan pembayaran (COD / transfer bank) di checkout.
-- Rekening bisa diatur di Admin > Pengaturan > Metode pembayaran.

-- 1. Pengaturan pembayaran toko
alter table public.store_settings
  add column if not exists cod_enabled      boolean not null default true,
  add column if not exists transfer_enabled boolean not null default false,
  add column if not exists bank_accounts    jsonb   not null default '[]'::jsonb,   -- [{bank, number, holder}, ...] maks 5
  add column if not exists payment_note     text;

alter table public.store_settings drop constraint if exists store_settings_bank_accounts_chk;
alter table public.store_settings add constraint store_settings_bank_accounts_chk
  check (jsonb_typeof(bank_accounts) = 'array' and jsonb_array_length(bank_accounts) <= 5);

-- 2. Metode pembayaran yang dipilih pembeli, dicatat di pesanan
alter table public.orders
  add column if not exists payment_method text check (payment_method in ('cod', 'transfer'));

-- 3. create_order menerima metode pembayaran (parameter ke-5, opsional).
--    Versi lama (4 parameter) dihapus supaya pemanggilan tidak ambigu.
drop function if exists public.create_order(text, jsonb, text, text);

create or replace function public.create_order(p_code text, p_items jsonb, p_note text default null, p_source text default 'produk', p_payment text default null)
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
  if (select count(*) from public.orders where created_at > now() - interval '1 hour') >= 200 then
    raise exception 'Terlalu banyak pesanan, coba lagi nanti';
  end if;

  insert into public.orders (code, note, source, payment_method)
  values (p_code, nullif(left(btrim(coalesce(p_note, '')), 300), ''),
          case when p_source = 'keranjang' then 'keranjang' else 'produk' end,
          case when p_payment in ('cod', 'transfer') then p_payment else null end)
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
  if v_n = 0 then raise exception 'Barang tidak tersedia'; end if;
  return p_code;
end $$;
revoke all on function public.create_order(text, jsonb, text, text, text) from public;
grant execute on function public.create_order(text, jsonb, text, text, text) to anon, authenticated;
