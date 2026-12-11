import type { APIRoute } from 'astro';
import { supabase } from '../lib/supabase';

export const prerender = false;

const esc = (v: string) => v.replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&apos;' }[c]!));

// Daftar halaman untuk Google: beranda, katalog, tiap kategori, dan tiap produk yang tayang.
// Dicache di edge (lihat middleware.ts) jadi crawler tidak memicu query Supabase tiap kali datang.
export const GET: APIRoute = async ({ url }) => {
  const [prods, cats] = await Promise.all([
    supabase.from('catalog_products').select('slug').order('created_at', { ascending: false }).limit(5000),
    supabase.from('categories').select('slug').order('sort_order'),
  ]);
  // Database gagal: jangan kirim sitemap kosong yang bisa tersimpan di cache, biarkan crawler mencoba lagi nanti
  if (prods.error || cats.error) {
    return new Response('Layanan sedang gangguan.', { status: 503, headers: { 'cache-control': 'no-store' } });
  }
  const paths = [
    '/',
    '/katalog',
    ...(cats.data ?? []).map((c) => `/katalog?kategori=${encodeURIComponent(c.slug)}`),
    ...(prods.data ?? []).map((p) => `/produk/${encodeURIComponent(p.slug)}`),
  ];
  const xml =
    '<?xml version="1.0" encoding="UTF-8"?>\n' +
    '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n' +
    paths.map((p) => `  <url><loc>${esc(url.origin + p)}</loc></url>`).join('\n') +
    '\n</urlset>\n';
  return new Response(xml, {
    headers: {
      'content-type': 'application/xml; charset=utf-8',
      'cache-control': 'public, max-age=600, s-maxage=3600',
    },
  });
};
