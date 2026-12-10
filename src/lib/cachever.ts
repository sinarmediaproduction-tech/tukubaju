// Versi cache halaman publik. Dibaca middleware untuk menyusun kunci cache;
// endpoint /api/purge menaikkan versinya supaya semua varian halaman
// (/, /katalog?..., /produk/...) langsung dianggap kedaluwarsa di lokasi edge ini.
const verReq = (origin: string) => new Request(origin + '/__cache-version', { method: 'GET' });

export async function getCacheVersion(cache: Cache, origin: string): Promise<string> {
  try {
    const hit = await cache.match(verReq(origin));
    return hit ? await hit.text() : '0';
  } catch {
    return '0';
  }
}

export async function bumpCacheVersion(cache: Cache, origin: string): Promise<string> {
  const v = Date.now().toString(36);
  await cache.put(
    verReq(origin),
    new Response(v, { headers: { 'cache-control': 'public, max-age=31536000' } })
  );
  return v;
}
