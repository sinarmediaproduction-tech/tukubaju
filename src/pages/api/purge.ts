import type { APIRoute } from 'astro';
import { createClient } from '@supabase/supabase-js';
import { publicConfig, clearSettingsCache } from '../../lib/supabase';
import { bumpCacheVersion } from '../../lib/cachever';

export const prerender = false;

const headers = { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' };
const reply = (status: number, body: object) => new Response(JSON.stringify(body), { status, headers });

// Dipanggil panel admin setelah menyimpan perubahan. Hanya admin yang sah yang boleh:
// token Supabase diverifikasi, lalu dicek ada di tabel admins.
export const POST: APIRoute = async ({ request }) => {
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

  clearSettingsCache();
  const cache: Cache | undefined = (globalThis as any).caches?.default;
  if (!cache) return reply(200, { ok: true, purged: false }); // mis. *.workers.dev: memang tidak ada cache edge
  const version = await bumpCacheVersion(cache, new URL(request.url).origin);
  return reply(200, { ok: true, purged: true, version });
};
