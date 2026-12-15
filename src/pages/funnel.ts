import type { APIRoute } from 'astro';
import { supabase, supabaseConfigured } from '../lib/supabase';

export const prerender = false;

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const BOT = /bot|crawl|spider|slurp|preview|facebookexternalhit|headless|lighthouse/i;
const done = () => new Response(null, { status: 204, headers: { 'cache-control': 'no-store' } });

// Mencatat langkah corong penjualan (tambah keranjang, kirim pesanan). Selalu dijawab 204:
// gagal mencatat tidak boleh mengganggu pembeli.
export const POST: APIRoute = async ({ request, url }) => {
  const ua = request.headers.get('user-agent') ?? '';
  const origin = request.headers.get('origin');
  if (!supabaseConfigured || !ua || BOT.test(ua) || (origin && origin !== url.origin)) return done();
  let body: any;
  try { body = await request.json(); } catch { return done(); }
  const visitor = String(body?.v ?? '');
  const event = String(body?.e ?? '');
  if (!UUID.test(visitor) || (event !== 'add_to_cart' && event !== 'order')) return done();
  await supabase.rpc('log_funnel', { p_visitor: visitor, p_event: event });
  return done();
};
