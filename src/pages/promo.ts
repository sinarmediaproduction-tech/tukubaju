import type { APIRoute } from 'astro';
import { supabase, supabaseConfigured } from '../lib/supabase';

export const prerender = false;

const headers = { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' };
const reply = (status: number, body: object) => new Response(JSON.stringify(body), { status, headers });

// Memeriksa kode promo untuk halaman keranjang. Database yang menghitung potongan (check_promo);
// halaman ini hanya meneruskan. Hasil hanya tampilan: potongan sebenarnya dihitung ulang saat pesanan dibuat.
export const GET: APIRoute = async ({ url }) => {
  if (!supabaseConfigured) return reply(503, { ok: false, message: 'Layanan sedang gangguan, coba lagi sebentar.' });
  const code = (url.searchParams.get('code') ?? '').trim().toUpperCase();
  const subtotal = Number(url.searchParams.get('subtotal'));
  if (!/^[A-Z0-9]{3,20}$/.test(code)) return reply(200, { ok: false, message: 'Kode promo tidak ditemukan.' });
  if (!Number.isInteger(subtotal) || subtotal < 0) return reply(400, { ok: false, message: 'Data tidak valid.' });
  const { data, error } = await supabase.rpc('check_promo', { p_code: code, p_subtotal: subtotal });
  if (error) {
    // Migrasi 2026-12-23_promo.sql belum dijalankan
    const belum = /check_promo|schema cache|Could not find the function/i.test(error.message ?? '');
    return reply(belum ? 200 : 503, { ok: false, message: belum ? 'Kode promo belum aktif di toko ini.' : 'Kode promo belum bisa diperiksa, coba lagi sebentar.' });
  }
  return reply(200, data ?? { ok: false, message: 'Kode promo tidak ditemukan.' });
};
