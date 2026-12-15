import type { APIRoute } from 'astro';
import { getSettings } from '../../lib/supabase';
import { capiEnabled, readVisitor, sendMeta } from '../../lib/meta';

export const prerender = false;

const headers = { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' };
const reply = (status: number, body: object) => new Response(JSON.stringify(body), { status, headers });

// Salinan server untuk event browser (ViewContent, AddToCart). Lead dikirim dari /pesan dan
// Purchase dari /api/meta-purchase. PageView sengaja tidak dikirim dari server (hemat kuota Worker).
// Hanya permintaan dari situs sendiri yang diterima; isi kiriman dirapikan dan dibatasi.
export const POST: APIRoute = async ({ request, url }) => {
  if (!capiEnabled) return new Response(null, { status: 204 });
  if (request.headers.get('origin') !== url.origin) return reply(403, { error: 'origin' });
  let b: any;
  try { b = await request.json(); } catch { return reply(400, { error: 'format' }); }
  const name = b?.e;
  if (name !== 'ViewContent' && name !== 'AddToCart') return reply(400, { error: 'event' });
  const id = String(b?.id ?? '');
  if (!/^[\w-]{8,64}$/.test(id)) return reply(400, { error: 'id' });

  const s = await getSettings();
  if (!s.meta_pixel_id) return new Response(null, { status: 204 });

  const d = b?.d && typeof b.d === 'object' ? b.d : {};
  const value = Number(d.value);
  const custom = {
    content_type: 'product',
    content_ids: Array.isArray(d.content_ids) ? d.content_ids.slice(0, 10).map((x: unknown) => String(x).slice(0, 80)) : [],
    content_name: String(d.content_name ?? '').slice(0, 150),
    currency: 'IDR',
    value: Number.isFinite(value) && value >= 0 && value <= 1e9 ? value : 0,
  };
  const page = typeof b.u === 'string' && b.u.startsWith(url.origin) ? b.u.slice(0, 500) : `${url.origin}/`;
  const r = await sendMeta(s.meta_pixel_id, { name, id, url: page, user: readVisitor(request), custom });
  return reply(r.ok ? 200 : 502, { ok: r.ok });
};
