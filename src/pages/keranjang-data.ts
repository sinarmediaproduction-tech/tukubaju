import { afterDisc } from '../lib/format';
import type { APIRoute } from 'astro';
import { supabase, imageUrl } from '../lib/supabase';

export const prerender = false;

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const headers = { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'private, max-age=20' };

// Keranjang disimpan di HP pembeli (hanya id varian + jumlah). Halaman keranjang menanyakan
// nama, harga, stok, dan foto TERBARU ke sini, jadi harga/stok di keranjang tidak pernah basi.
// Varian yang sudah dihapus/nonaktif/tidak tayang tidak ikut dikembalikan.
export const GET: APIRoute = async ({ url }) => {
  const ids = [...new Set((url.searchParams.get('ids') ?? '').split(',').filter((id) => UUID.test(id)))].slice(0, 20);
  if (!ids.length) return new Response('[]', { headers });

  const { data, error } = await supabase
    .from('product_variants')
    .select('id, size, color, price, stock, products!inner(name, slug, base_price, discount_percent, is_published, product_images(storage_path, color, sort_order))')
    .in('id', ids)
    .eq('is_active', true)
    .eq('products.is_published', true);
  if (error) return new Response(JSON.stringify({ error: 'gangguan' }), { status: 503, headers });

  const rows = (data ?? []).map((v: any) => {
    const p = Array.isArray(v.products) ? v.products[0] : v.products;
    const imgs = [...(p.product_images ?? [])].sort((a: any, b: any) => a.sort_order - b.sort_order);
    const im = imgs.find((i: any) => i.color === v.color) ?? imgs[0];
    return {
      id: v.id,
      slug: p.slug,
      name: p.name,
      color: v.color,
      size: v.size,
      price: afterDisc(v.price ?? p.base_price, p.discount_percent),
      was: v.price ?? p.base_price,
      stock: v.stock,
      image: imageUrl(im?.storage_path),
    };
  });
  return new Response(JSON.stringify(rows), { headers });
};
