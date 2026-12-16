import type { APIRoute } from 'astro';
import { createClient } from '@supabase/supabase-js';
import { publicConfig, getSettings } from '../../lib/supabase';
import { capiEnabled, sendMeta } from '../../lib/meta';

export const prerender = false;

const headers = { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' };
const reply = (status: number, body: object) => new Response(JSON.stringify(body), { status, headers });
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// Dipanggil panel admin setelah menekan "Konfirmasi" pada pesanan: mengirim event Purchase (nilai
// pesanan yang sebenarnya) ke Meta. Hanya admin yang sah yang boleh (token Supabase diverifikasi),
// dan tiap pesanan hanya dikirim sekali (kolom meta_purchase_sent_at).
export const POST: APIRoute = async ({ request, url }) => {
  const token = (request.headers.get('authorization') ?? '').replace(/^Bearer\s+/i, '').trim();
  if (!token || !publicConfig.url || !publicConfig.key) return reply(401, { error: 'auth' });
  const sb = createClient(publicConfig.url, publicConfig.key, {
    global: { headers: { Authorization: `Bearer ${token}` } },
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
  });
  const { data: u, error: ue } = await sb.auth.getUser(token);
  if (ue || !u?.user) return reply(401, { error: 'auth' });
  const { data: adm } = await sb.from('admins').select('user_id').eq('user_id', u.user.id).maybeSingle();
  if (!adm) return reply(403, { error: 'bukan admin' });

  if (!capiEnabled) return reply(200, { ok: true, skipped: 'token' });
  const s = await getSettings();
  if (!s.meta_pixel_id) return reply(200, { ok: true, skipped: 'pixel' });

  let body: any;
  try { body = await request.json(); } catch { return reply(400, { error: 'format' }); }
  const id = String(body?.order ?? '');
  if (!UUID.test(id)) return reply(400, { error: 'data' });

  const cols = 'id, code, status, meta_fbp, meta_fbc, meta_ua, meta_url, meta_purchase_sent_at, order_items(variant_id, product_name, price, qty)';
  let { data: o, error } = await sb.from('orders').select(cols + ', discount_amount').eq('id', id).maybeSingle();
  // Kolom discount_amount belum ada (migrasi 2026-12-23_promo.sql belum dijalankan): ambil tanpa potongan promo
  if (error && /discount_amount/i.test(error.message ?? '')) ({ data: o, error } = await sb.from('orders').select(cols).eq('id', id).maybeSingle());
  // Kolom meta_* belum ada: migrasi 2026-12-20_meta_capi.sql belum dijalankan
  if (error) return reply(200, { ok: false, skipped: 'migrasi' });
  if (!o) return reply(404, { error: 'tidak ada' });
  if (o.status !== 'dikonfirmasi' && o.status !== 'selesai') return reply(200, { ok: true, skipped: 'status' });
  if (o.meta_purchase_sent_at) return reply(200, { ok: true, skipped: 'sudah' });

  const items = (o.order_items ?? []) as { variant_id: string | null; product_name: string; price: number; qty: number }[];
  const value = items.reduce((t, i) => t + i.price * i.qty, 0) - Math.max(0, Number((o as any).discount_amount) || 0);
  if (!(value > 0)) return reply(200, { ok: true, skipped: 'nilai' });

  const r = await sendMeta(s.meta_pixel_id, {
    name: 'Purchase',
    id: `purchase-${o.code}`,
    url: o.meta_url ?? `${url.origin}/`,
    source: o.meta_ua ? 'website' : 'system_generated',
    user: { fbp: o.meta_fbp ?? undefined, fbc: o.meta_fbc ?? undefined, ua: o.meta_ua ?? undefined },
    custom: {
      currency: 'IDR',
      value,
      content_type: 'product',
      num_items: items.reduce((t, i) => t + i.qty, 0),
      order_id: o.code,
      contents: items.map((i) => ({ id: i.variant_id ?? i.product_name, quantity: i.qty, item_price: i.price })),
    },
  });
  if (!r.ok) return reply(200, { ok: false, skipped: r.skipped ?? `meta-${r.status ?? 0}` });
  await sb.from('orders').update({ meta_purchase_sent_at: new Date().toISOString() }).eq('id', id);
  return reply(200, { ok: true, sent: true });
};
