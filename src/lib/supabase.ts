import { createClient } from '@supabase/supabase-js';
import { env } from 'cloudflare:workers';

// Dibaca saat build (import.meta.env) atau saat berjalan di Cloudflare (env),
// jadi variabel cukup diisi di salah satu tempat.
const runtime = env as Record<string, string | undefined>;

// Buang spasi/kutip yang sering ikut tersalin saat paste di dashboard
const clean = (v?: string) => (v ?? '').trim().replace(/^["']+|["']+$/g, '');
const isHttpUrl = (u: string) => {
  try { const p = new URL(u).protocol; return p === 'https:' || p === 'http:'; } catch { return false; }
};

const rawUrl = clean(import.meta.env.PUBLIC_SUPABASE_URL || runtime.PUBLIC_SUPABASE_URL);
const key = clean(import.meta.env.PUBLIC_SUPABASE_ANON_KEY || runtime.PUBLIC_SUPABASE_ANON_KEY);
const url = isHttpUrl(rawUrl) ? rawUrl : '';

/** false kalau URL/anon key Supabase belum diisi atau URL-nya tidak valid */
export const supabaseConfigured = Boolean(url && key);

/** Dipakai panel /admin di browser. Anon key memang publik (dilindungi RLS). */
export const publicConfig = { url, key };

/** Untuk halaman /status: hanya info aman, tidak pernah menampilkan key */
export const configInfo = {
  urlSet: Boolean(rawUrl),
  urlValid: Boolean(url),
  host: url ? new URL(url).hostname : null,
  keySet: Boolean(key),
};

export const supabase = createClient(
  url || 'https://belum-diatur.supabase.co',
  key || 'belum-diatur',
  { auth: { persistSession: false } }
);

/** Ganti ke true untuk memaksa semua foto memakai gambar dummy (produk tanpa foto selalu dummy) */
export const USE_DUMMY_IMAGES: boolean = false;
export const DUMMY_IMG = '/dummy.svg';

export const imageUrl = (path?: string | null) =>
  USE_DUMMY_IMAGES || !path
    ? DUMMY_IMG
    : supabase.storage.from('product-images').getPublicUrl(path).data.publicUrl;

export type Settings = {
  store_name: string;
  whatsapp_number: string;
  wa_message_template: string;
  instagram_url: string | null;
};

/** Ubah 0812…, +62 812…, 62-812… menjadi 62812… (format wa.me) */
export const normalizeWa = (n: string) => {
  const d = (n ?? '').replace(/\D/g, '');
  return d.startsWith('0') ? '62' + d.slice(1) : d;
};

export async function getSettings(): Promise<Settings> {
  const { data } = await supabase.from('store_settings').select('*').eq('id', 1).single();
  if (data) return { ...data, whatsapp_number: normalizeWa(data.whatsapp_number) };
  return {
    store_name: 'Nama Toko',
    whatsapp_number: '628xxxxxxxxxx',
    wa_message_template: 'Halo kak, saya mau pesan:\n\n*{produk}*\nWarna: {warna}\nUkuran: {ukuran}\nHarga: {harga}\n\nLink produk:\n{link}\n\nMohon dicek ketersediaannya ya. Terima kasih!',
    instagram_url: null,
  };
}
