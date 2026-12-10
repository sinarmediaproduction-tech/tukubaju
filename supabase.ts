import { createClient } from '@supabase/supabase-js';
import { env } from 'cloudflare:workers';

// Dibaca saat build (import.meta.env) atau saat berjalan di Cloudflare (env),
// jadi variabel cukup diisi di salah satu tempat.
const runtime = env as Record<string, string | undefined>;
const url = import.meta.env.PUBLIC_SUPABASE_URL || runtime.PUBLIC_SUPABASE_URL;
const key = import.meta.env.PUBLIC_SUPABASE_ANON_KEY || runtime.PUBLIC_SUPABASE_ANON_KEY;

/** false kalau URL/anon key Supabase belum diisi di Cloudflare */
export const supabaseConfigured = Boolean(url && key);

export const supabase = createClient(
  url || 'https://belum-diatur.supabase.co',
  key || 'belum-diatur',
  { auth: { persistSession: false } }
);

export const imageUrl = (path?: string | null) =>
  path ? supabase.storage.from('product-images').getPublicUrl(path).data.publicUrl : null;

export type Settings = {
  store_name: string;
  whatsapp_number: string;
  wa_message_template: string;
  instagram_url: string | null;
};

export async function getSettings(): Promise<Settings> {
  const { data } = await supabase.from('store_settings').select('*').eq('id', 1).single();
  return data ?? {
    store_name: 'Nama Toko',
    whatsapp_number: '628xxxxxxxxxx',
    wa_message_template: 'Halo, saya mau pesan:\n{produk}\nUkuran: {ukuran}\nWarna: {warna}\n{link}',
    instagram_url: null,
  };
}
