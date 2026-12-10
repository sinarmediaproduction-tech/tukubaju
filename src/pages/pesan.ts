import type { APIRoute } from 'astro';
import { supabase } from '../lib/supabase';

export const prerender = false;

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const CODE = /^TK-[A-HJ-NP-Z2-9]{6}$/;
const headers = { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' };
const reply = (status: number, body: object) => new Response(JSON.stringify(body), { status, headers });

// Mencatat pesanan saat pembeli menekan tombol WhatsApp. Harga, nama, dan stok TIDAK dipercaya
// dari kiriman pembeli: fungsi create_order di database mengambilnya sendiri.
// Stok baru berkurang setelah admin menekan "Konfirmasi" di panel admin.
export const POST: APIRoute = async ({ request }) => {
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
  let { error } = await supabase.rpc('create_order', { ...args, p_payment: payment });
  // Migrasi pembayaran belum dijalankan (fungsi 5 parameter belum ada): catat tanpa metode pembayaran
  if (error && payment && /p_payment|schema cache|Could not find the function/i.test(error.message ?? '')) {
    ({ error } = await supabase.rpc('create_order', args));
  }
  if (error) return reply(503, { error: 'gagal' });
  return reply(200, { ok: true });
};
