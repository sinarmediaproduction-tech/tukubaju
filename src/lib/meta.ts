import { env } from 'cloudflare:workers';

// Meta Conversion API (CAPI): salinan event dari server, melengkapi Meta Pixel di browser.
// Token TIDAK boleh disimpan di tabel store_settings (tabel itu bisa dibaca publik lewat anon key);
// isi sebagai secret Worker di Cloudflare: META_CAPI_TOKEN. Opsional: META_TEST_EVENT_CODE, META_API_VERSION.
const rt = env as Record<string, string | undefined>;
const clean = (v?: string) => (v ?? '').trim().replace(/^["']+|["']+$/g, '');

const token = clean(rt.META_CAPI_TOKEN);
const testCode = clean(rt.META_TEST_EVENT_CODE);
const version = /^v\d{1,2}\.\d$/.test(clean(rt.META_API_VERSION)) ? clean(rt.META_API_VERSION) : 'v23.0';

/** true kalau secret META_CAPI_TOKEN sudah diisi */
export const capiEnabled = Boolean(token);

export type Visitor = { fbp?: string; fbc?: string; ua?: string; ip?: string };

const FBP = /^fb\.[0-2]\.\d{10,13}\.\d{4,20}$/;
const FBC = /^fb\.[0-2]\.\d{10,13}\.[A-Za-z0-9_-]{8,300}$/;
const IP = /^[0-9a-fA-F:.]{3,45}$/;

const cookieOf = (header: string, name: string) => {
  const m = header.match(new RegExp('(?:^|;\\s*)' + name + '=([^;]*)'));
  try { return m ? decodeURIComponent(m[1]) : ''; } catch { return ''; }
};

/** Ambil penanda pengunjung (cookie _fbp/_fbc milik Meta Pixel, user agent, IP) dari permintaan */
export function readVisitor(request: Request): Visitor {
  const cookies = request.headers.get('cookie') ?? '';
  const fbp = cookieOf(cookies, '_fbp');
  const fbc = cookieOf(cookies, '_fbc');
  const ip = (request.headers.get('cf-connecting-ip') ?? '').trim();
  const ua = (request.headers.get('user-agent') ?? '').trim().slice(0, 400);
  return {
    fbp: FBP.test(fbp) ? fbp : undefined,
    fbc: FBC.test(fbc) ? fbc : undefined,
    ip: IP.test(ip) ? ip : undefined,
    ua: ua || undefined,
  };
}

export type MetaEvent = {
  name: string;
  id: string; // sama persis dengan eventID di browser supaya Meta membuang yang dobel
  url?: string;
  source?: 'website' | 'system_generated';
  user: Visitor;
  custom?: Record<string, unknown>;
};

/** Kirim satu event ke Meta. Tidak pernah melempar error; hasilnya dikembalikan sebagai objek. */
export async function sendMeta(pixelId: string, ev: MetaEvent): Promise<{ ok: boolean; skipped?: string; status?: number }> {
  if (!token) return { ok: false, skipped: 'token' };
  if (!/^\d{8,20}$/.test(pixelId)) return { ok: false, skipped: 'pixel' };
  const u: Record<string, string> = {};
  if (ev.user.fbp) u.fbp = ev.user.fbp;
  if (ev.user.fbc) u.fbc = ev.user.fbc;
  if (ev.user.ip) u.client_ip_address = ev.user.ip;
  if (ev.user.ua) u.client_user_agent = ev.user.ua;
  if (!Object.keys(u).length) return { ok: false, skipped: 'tanpa-data' };
  const body = {
    data: [{
      event_name: ev.name,
      event_time: Math.floor(Date.now() / 1000),
      event_id: ev.id,
      action_source: ev.source ?? 'website',
      ...(ev.url ? { event_source_url: ev.url } : {}),
      user_data: u,
      ...(ev.custom ? { custom_data: ev.custom } : {}),
    }],
    ...(testCode ? { test_event_code: testCode } : {}),
    access_token: token,
  };
  try {
    const res = await fetch(`https://graph.facebook.com/${version}/${pixelId}/events`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(3500),
    });
    return { ok: res.ok, status: res.status };
  } catch {
    return { ok: false, skipped: 'jaringan' };
  }
}
