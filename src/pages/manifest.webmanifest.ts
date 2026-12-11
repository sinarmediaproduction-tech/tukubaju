import type { APIRoute } from 'astro';
import { getSettings } from '../lib/supabase';

export const prerender = false;

// Nama aplikasi mengikuti nama toko di pengaturan, jadi tidak perlu ubah kode saat ganti nama.
export const GET: APIRoute = async () => {
  const s = await getSettings();
  const manifest = {
    id: '/',
    name: s.store_name,
    short_name: s.store_name.length > 12 ? s.store_name.slice(0, 12).trim() : s.store_name,
    description: `Katalog baju ${s.store_name}. Pilih model, ukuran, dan warna, lalu pesan lewat WhatsApp.`,
    lang: 'id',
    start_url: '/?source=pwa',
    scope: '/',
    display: 'standalone',
    background_color: '#f6f7f9',
    theme_color: '#f6f7f9',
    icons: [
      { src: '/icon-192.png', sizes: '192x192', type: 'image/png', purpose: 'any' },
      { src: '/icon-512.png', sizes: '512x512', type: 'image/png', purpose: 'any' },
      { src: '/icon-maskable-512.png', sizes: '512x512', type: 'image/png', purpose: 'maskable' },
    ],
    shortcuts: [{ name: 'Katalog', short_name: 'Katalog', url: '/katalog' }],
  };
  return new Response(JSON.stringify(manifest), {
    headers: {
      'Content-Type': 'application/manifest+json; charset=utf-8',
      'Cache-Control': 'public, max-age=0, s-maxage=300',
    },
  });
};
