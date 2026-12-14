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
