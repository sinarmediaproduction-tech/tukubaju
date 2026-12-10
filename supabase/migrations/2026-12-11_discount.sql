-- Diskon per produk. Jalankan di Supabase > SQL Editor SEBELUM deploy. Aman diulang.
alter table public.products add column if not exists discount_percent smallint not null default 0
  check (discount_percent between 0 and 90);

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
     order by i.sort_order limit 1)                            as cover_path,
  p.discount_percent,
  (coalesce(min(coalesce(v.price, p.base_price)), p.base_price) * (100 - p.discount_percent) + 50) / 100 as final_price
from public.products p
left join public.categories c        on c.id = p.category_id
left join public.product_variants v  on v.product_id = p.id and v.is_active
group by p.id, c.slug, c.name;

-- Pesanan otomatis dicatat dengan harga setelah diskon
create or replace function public.apply_discount()
returns trigger language plpgsql set search_path = '' as $$
declare d int;
begin
  select p.discount_percent into d from public.product_variants v
    join public.products p on p.id = v.product_id where v.id = new.variant_id;
  new.price := (new.price * (100 - coalesce(d, 0)) + 50) / 100;
  return new;
end $$;
drop trigger if exists order_items_discount on public.order_items;
create trigger order_items_discount before insert on public.order_items
  for each row execute function public.apply_discount();
