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
