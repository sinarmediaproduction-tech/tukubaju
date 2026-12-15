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
