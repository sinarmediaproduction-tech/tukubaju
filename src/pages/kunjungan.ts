import type { APIRoute } from 'astro';
import { supabase, supabaseConfigured } from '../lib/supabase';

export const prerender = false;

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const PATH = /^\/($|katalog$|keranjang$|jasa-website$|produk\/[A-Za-z0-9_%-]{1,120}$)/;
const BOT = /bot|crawl|spider|slurp|preview|facebookexternalhit|headless|lighthouse/i;
const done = () => new Response(null, { status: 204, headers: { 'cache-control': 'no-store' } });

const device = (ua: string) =>
  /ipad|tablet|android(?!.*mobile)/i.test(ua) ? 'Tablet' : /mobi|iphone|android/i.test(ua) ? 'HP' : 'Komputer';
// Urutan penting: browser dalam aplikasi dan turunan Chrome diperiksa sebelum Chrome/Safari
const browser = (ua: string) =>
  /instagram/i.test(ua) ? 'Instagram' : /fban|fbav/i.test(ua) ? 'Facebook' : /tiktok|bytedance/i.test(ua) ? 'TikTok'
  : /samsungbrowser/i.test(ua) ? 'Samsung' : /edg/i.test(ua) ? 'Edge' : /opr\/|opera/i.test(ua) ? 'Opera'
  : /firefox|fxios/i.test(ua) ? 'Firefox' : /chrome|crios/i.test(ua) ? 'Chrome' : /safari/i.test(ua) ? 'Safari' : 'Lainnya';
const os = (ua: string) =>
  /android/i.test(ua) ? 'Android' : /iphone|ipad|ipod/i.test(ua) ? 'iOS' : /windows/i.test(ua) ? 'Windows'
  : /mac os/i.test(ua) ? 'macOS' : /linux/i.test(ua) ? 'Linux' : 'Lainnya';

/** Nama sumber yang mudah dibaca dari utm_source atau alamat situs asal */
const sourceName = (raw: string) => {
  const s = raw.toLowerCase().replace(/^www\./, '').slice(0, 60);
  if (/instagram|^ig$/.test(s)) return 'Instagram';
  if (/facebook|^fb$|fb\.com|fb\.me/.test(s)) return 'Facebook';
  if (/whatsapp|^wa$|wa\.me/.test(s)) return 'WhatsApp';
  if (/tiktok/.test(s)) return 'TikTok';
  if (/google/.test(s)) return 'Google';
  return s || 'Langsung';
};

// Mencatat satu tayangan halaman. Selalu dijawab 204: gagal mencatat tidak boleh mengganggu pembeli.
export const POST: APIRoute = async ({ request, url }) => {
  const ua = request.headers.get('user-agent') ?? '';
  const origin = request.headers.get('origin');
  if (!supabaseConfigured || !ua || BOT.test(ua) || (origin && origin !== url.origin)) return done();
  let body: any;
  try { body = await request.json(); } catch { return done(); }
  const visitor = String(body?.v ?? '');
  const path = String(body?.p ?? '').replace(/(.)\/+$/, '$1');
  if (!UUID.test(visitor) || !PATH.test(path)) return done();

  // Perkiraan lokasi dari Cloudflare (tanpa menyimpan IP). Kosong saat dijalankan di komputer sendiri.
  const cf = (request as any).cf ?? {};
  await supabase.rpc('log_visit', {
    p_visitor: visitor,
    p_path: path,
    p_source: typeof body.s === 'string' ? sourceName(body.s) : null,
    p_device: device(ua),
    p_browser: browser(ua),
    p_os: os(ua),
    p_city: cf.city ?? null,
    p_region: cf.region ?? null,
    p_country: cf.country ?? null,
  });
  return done();
};
