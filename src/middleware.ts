import { defineMiddleware } from 'astro:middleware';
import { getCacheVersion } from './lib/cachever';
import { getCatalogVersion } from './lib/supabase';

// Cache halaman publik di edge Cloudflare (Cache API) supaya pengunjung berikutnya
// tidak memicu query ke Supabase lagi. Header Cache-Control "s-maxage" dari tiap halaman
// menentukan lamanya, sedangkan versi di kunci cache (lihat bawah) membuat halaman lama
// langsung tidak terpakai begitu data berubah. Catatan: Cache API hanya aktif di domain sendiri (bukan *.workers.dev);
// di workers.dev kode ini aman, hanya tidak ada efek cache.
const CACHEABLE = [/^\/$/, /^\/katalog\/?$/, /^\/produk\/[^/]+\/?$/, /^\/sitemap\.xml$/];

// Kunci cache dibuat dari parameter yang BENAR-BENAR mengubah isi halaman saja.
// Sebelumnya parameter tak dikenal (?x=1, ?source=pwa, ?fbclid=…) membuat kunci baru, sehingga
// setiap pengunjung dari iklan/bagikan-link/bot memicu query ke Supabase lagi dan halaman
// yang tersimpan bisa memuat parameter milik pengunjung pertama.
// Beranda, detail produk, dan sitemap: isi tidak bergantung pada query, jadi semua parameter dibuang.
// Katalog: hanya kategori, ukuran, q, urut, hal (nilai dirapikan persis seperti di katalog.astro).
function cacheKeyUrl(url: URL): URL | null {
  const path = url.pathname.replace(/\/+$/, '') || '/'; // /katalog/ dan /katalog satu kunci
  const key = new URL(url.origin + path);
  if (path !== '/katalog') return key;
  const p = url.searchParams;
  const kategori = p.get('kategori') ?? '';
  const ukuran = p.get('ukuran') ?? '';
  const q = (p.get('q') ?? '').trim().slice(0, 60);
  const urut = p.get('urut');
  const hal = Math.min(6, Math.max(1, parseInt(p.get('hal') ?? '1', 10) || 1));
  // Nilai aneh/terlalu panjang: layani langsung tanpa cache, jangan mengotori cache
  if (kategori.length > 60 || ukuran.length > 20) return null;
  if (kategori) key.searchParams.set('kategori', kategori);
  if (ukuran) key.searchParams.set('ukuran', ukuran);
  if (q) key.searchParams.set('q', q);
  if (urut === 'murah' || urut === 'mahal') key.searchParams.set('urut', urut);
  if (hal > 1) key.searchParams.set('hal', String(hal));
  return key;
}

export const onRequest = defineMiddleware(async (ctx, next) => {
  const { request } = ctx;
  const url = new URL(request.url);
  const cache: Cache | undefined = (globalThis as any).caches?.default;
  if (!cache || request.method !== 'GET' || !CACHEABLE.some((r) => r.test(url.pathname))) return next();
  // Permintaan dengan cookie/otorisasi tidak pernah disimpan di cache bersama
  if (request.headers.has('authorization') || request.headers.has('cookie')) return next();

  const key = cacheKeyUrl(url);
  if (!key) return next();
  // Versi cache = versi katalog di database (sama di semua lokasi edge; naik otomatis lewat trigger
  // saat produk/varian/foto/kategori/pengaturan berubah) + versi lokal dari /api/purge.
  // Cache API terpisah per data center, jadi versi lokal saja tidak cukup: lokasi lain tetap
  // menyajikan halaman lama. "x" = migrasi catalog_version belum dijalankan.
  const [dbVer, localVer] = await Promise.all([getCatalogVersion(), getCacheVersion(cache, url.origin)]);
  key.searchParams.set('_v', `${dbVer ?? 'x'}-${localVer}`);
  const keyReq = new Request(key.toString(), { method: 'GET' });

  const hit = await cache.match(keyReq);
  if (hit) {
    const res = new Response(hit.body, hit);
    res.headers.set('x-cache', 'HIT');
    return res;
  }

  const res = await next();
  const cc = res.headers.get('cache-control') ?? '';
  if (res.status === 200 && /s-maxage=\d+/.test(cc) && !res.headers.has('set-cookie')) {
    const store = cache.put(keyReq, res.clone());
    const wait = (ctx.locals as any).cfContext?.waitUntil;
    if (wait) wait.call((ctx.locals as any).cfContext, store.catch(() => {})); else await store.catch(() => {});
    res.headers.set('x-cache', 'MISS');
  }
  return res;
});
