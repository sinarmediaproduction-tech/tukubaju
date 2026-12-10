-- Jalankan sekali di Supabase > SQL Editor (untuk database yang sudah dibuat).
-- Filter & kartu produk hanya menampilkan ukuran yang masih ada stok.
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
