import type { APIRoute } from 'astro';
import { supabase, supabaseConfigured, configInfo } from '../lib/supabase';
import { capiEnabled } from '../lib/meta';

export const prerender = false;

declare const __BUILD__: { commit: string; branch: string | null; time: string };

// Halaman diagnosis sementara: buka /status untuk melihat apa yang kurang.
// Aman: tidak menampilkan key. Hapus file ini kalau situs sudah jalan.
export const GET: APIRoute = async () => {
  let db: { ok: boolean; message: string } = { ok: false, message: 'dilewati: konfigurasi belum lengkap' };
  if (supabaseConfigured) {
    try {
      const { error } = await supabase.from('store_settings').select('id').eq('id', 1).single();
      db = error ? { ok: false, message: error.message } : { ok: true, message: 'terhubung' };
    } catch (e) {
      db = { ok: false, message: String(e) };
    }
  }
  return new Response(JSON.stringify({ worker: 'hidup', build: __BUILD__, config: configInfo, supabaseConfigured, metaCapiToken: capiEnabled, db }, null, 2), {
    headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'private, max-age=30' },
  });
};
