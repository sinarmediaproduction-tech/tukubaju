import type { APIRoute } from 'astro';
import { supabase, getSettings } from '../lib/supabase';
import { capiEnabled, readVisitor, sendMeta } from '../lib/meta';

export const prerender = false;

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const CODE = /^TK-[A-HJ-NP-Z2-9]{6}$/;
const headers = { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' };
const reply = (status: number, body: object) => new Response(JSON.stringify(body), { status, headers });

// Mencatat pesanan saat pembeli menekan tombol WhatsApp. Harga, nama, dan stok TIDAK dipercaya
// dari kiriman pembeli: fungsi create_order di database mengambilnya sendiri.
// Stok baru berkurang setelah admin menekan "Konfirmasi" di panel admin.
export const POST: APIRoute = async ({ request, url }) => {
  let body: any;
  try { body = await request.json(); } catch { return reply(400, { error: 'format' }); }
  const code = String(body?.code ?? '');
  const items = Array.isArray(body?.items) ? body.items : [];
  if (!CODE.test(code) || items.length < 1 || items.length > 15) return reply(400, { error: 'data' });
  const clean = items
    .filter((i: any) => i && UUID.test(i.v) && Number.isInteger(i.q) && i.q > 0)
    .map((i: any) => ({ v: i.v, q: Math.min(i.q, 20) }));
  if (!clean.length) return reply(400, { error: 'data' });

  const args = {
    p_code: code,
    p_items: clean,
    p_note: typeof body.note === 'string' ? body.note.slice(0, 300) : null,
    p_source: body.source === 'keranjang' ? 'keranjang' : 'produk',
  };
  const payment = body.payment === 'cod' || body.payment === 'transfer' ? body.payment : null;
  // Kode promo hanya dikirim sebagai permintaan: potongan dihitung ulang di database dari harga sebenarnya
  const promo = typeof body.promo === 'string' && /^[A-Za-z0-9]{3,20}$/.test(body.promo) ? body.promo.toUpperCase() : null;
  const fn = (e: any) => /p_payment|p_promo|schema cache|Could not find the function/i.test(e?.message ?? '');
  let { error } = await supabase.rpc('create_order', { ...args, p_payment: payment, ...(promo ? { p_promo: promo } : {}) });
  // Migrasi promo belum dijalankan (fungsi 6 parameter belum ada): pakai versi 5 parameter (tanpa promo)
  if (error && fn(error)) ({ error } = await supabase.rpc('create_order', { ...args, p_payment: payment }));
  // Migrasi pembayaran belum dijalankan (fungsi 5 parameter belum ada): catat tanpa metode pembayaran
  if (error && fn(error)) ({ error } = await supabase.rpc('create_order', args));
  if (error) return reply(503, { error: 'gagal' });

  // Meta Conversion API: event Lead dari server (event_id = kode pesanan, sama dengan eventID di browser
  // sehingga tidak terhitung dobel) + simpan penanda iklan untuk event Purchase saat admin konfirmasi.
  // Perangkat admin (nt = tk-no-visit) tidak dihitung. Gagal diam-diam: pesanan sudah tercatat.
  if (capiEnabled && !body.nt) {
    try {
      const s = await getSettings();
      if (s.meta_pixel_id) {
        const v = readVisitor(request);
        const ref = request.headers.get('referer') ?? '';
        const page = ref.startsWith(url.origin) ? ref.slice(0, 500) : `${url.origin}/`;
        await Promise.allSettled([
          sendMeta(s.meta_pixel_id, { name: 'Lead', id: code, url: page, user: v, custom: { content_category: args.p_source } }),
          supabase.rpc('set_order_meta', { p_code: code, p_fbp: v.fbp ?? null, p_fbc: v.fbc ?? null, p_ua: v.ua ?? null, p_url: page }),
        ]);
      }
    } catch {}
  }
  return reply(200, { ok: true });
};
