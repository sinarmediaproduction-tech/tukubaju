// Service worker katalog baju. Naikkan VERSI kalau isi PRECACHE berubah.
const VERSI = 'v3';
const PAGES = `pages-${VERSI}`;
const STATIC = `static-${VERSI}`;
const IMGS = `imgs-${VERSI}`;
const OFFLINE = '/offline.html';
const PRECACHE = [OFFLINE, '/favicon.svg', '/dummy.svg', '/icon-192.png'];

self.addEventListener('install', (e) => {
  e.waitUntil(caches.open(STATIC).then((c) => c.addAll(PRECACHE)).then(() => self.skipWaiting()));
});

self.addEventListener('activate', (e) => {
  e.waitUntil((async () => {
    for (const k of await caches.keys()) {
      if (![PAGES, STATIC, IMGS].includes(k)) await caches.delete(k);
    }
    await self.clients.claim();
  })());
});

async function trim(name, max) {
  const c = await caches.open(name);
  const keys = await c.keys();
  if (keys.length > max) await Promise.all(keys.slice(0, keys.length - max).map((k) => c.delete(k)));
}

// Halaman: utamakan jaringan (stok & harga selalu terbaru), cadangan dari cache
async function halaman(req) {
  const cache = await caches.open(PAGES);
  try {
    const res = await fetch(req);
    if (res.ok && res.type === 'basic') { cache.put(req, res.clone()); trim(PAGES, 40); }
    return res;
  } catch {
    return (await cache.match(req)) || (await caches.match(OFFLINE)) || Response.error();
  }
}

// File statis ber-hash: cache dulu
async function cacheDulu(req) {
  const hit = await caches.match(req);
  if (hit) return hit;
  const res = await fetch(req);
  if (res.ok) (await caches.open(STATIC)).put(req, res.clone());
  return res;
}

// Foto produk dari Supabase Storage: nama file unik & tidak pernah berubah, jadi cache dulu.
// Foto yang sudah pernah dilihat tidak diunduh lagi (hemat kuota unduh Supabase).
async function fotoSegar(req) {
  const cache = await caches.open(IMGS);
  const hit = await cache.match(req);
  if (hit) return hit;
  const res = await fetch(req);
  if (res.ok || res.type === 'opaque') { cache.put(req, res.clone()); trim(IMGS, 200); }
  return res;
}

self.addEventListener('fetch', (e) => {
  const req = e.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);

  if (url.origin === self.location.origin) {
    // Admin, diagnosis, dan sw.js tidak pernah di-cache
    if (url.pathname.startsWith('/admin') || url.pathname === '/status' || url.pathname === '/sw.js') return;
    if (req.mode === 'navigate') return e.respondWith(halaman(req));
    if (url.pathname.startsWith('/_astro/') || /\.(?:png|svg|ico|webp|woff2?)$/.test(url.pathname)) {
      return e.respondWith(cacheDulu(req));
    }
    return;
  }

  if (req.destination === 'image' && url.pathname.includes('/storage/v1/object/public/')) {
    e.respondWith(fotoSegar(req));
  }
});
