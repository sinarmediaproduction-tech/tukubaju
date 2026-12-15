import type { APIRoute } from 'astro';

export const prerender = false;

// Mesin pencari diarahkan ke halaman yang berguna saja. Halaman keranjang, admin, dan API tidak perlu
// dirayapi; kombinasi filter/pencarian katalog juga dilewati agar crawler tidak menghabiskan query
// Supabase untuk ribuan URL yang isinya mirip (kategori tetap boleh, karena itu halaman yang berguna).
export const GET: APIRoute = ({ url }) => {
  const body = [
    'User-agent: *',
    'Disallow: /admin',
    'Disallow: /keranjang',
    'Disallow: /keranjang-data',
    'Disallow: /pesan',
    'Disallow: /kunjungan',
    'Disallow: /funnel',
    'Disallow: /status',
    'Disallow: /api/',
    'Disallow: /katalog?*q=',
    'Disallow: /katalog?*ukuran=',
    'Disallow: /katalog?*urut=',
    'Disallow: /katalog?*hal=',
    '',
    `Sitemap: ${url.origin}/sitemap.xml`,
    '',
  ].join('\n');
  return new Response(body, {
    headers: { 'content-type': 'text/plain; charset=utf-8', 'cache-control': 'public, max-age=3600' },
  });
};
