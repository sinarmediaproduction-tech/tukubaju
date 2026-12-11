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
  { auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false } }
);

/** Ganti ke true untuk memaksa semua foto memakai gambar dummy (produk tanpa foto selalu dummy) */
export const USE_DUMMY_IMAGES: boolean = false;
export const DUMMY_IMG = '/dummy.svg';

export const imageUrl = (path?: string | null) =>
  USE_DUMMY_IMAGES || !path
    ? DUMMY_IMG
    : supabase.storage.from('product-images').getPublicUrl(path).data.publicUrl;

/** Foto kecil (±480px) untuk kartu katalog. Dibuat otomatis oleh admin saat upload;
 *  foto lama yang belum punya versi kecil otomatis jatuh ke foto penuh (lihat onerror di kartu). */
export const thumbPath = (path: string) => `thumbs/${path}`;
export const thumbUrl = (path?: string | null) =>
  USE_DUMMY_IMAGES || !path
    ? DUMMY_IMG
    : supabase.storage.from('product-images').getPublicUrl(thumbPath(path)).data.publicUrl;

export type Settings = {
  store_name: string;
  whatsapp_number: string;
  wa_message_template: string;
  instagram_url: string | null;
  store_address: string | null;
  cod_enabled: boolean;
  transfer_enabled: boolean;
  bank_accounts: BankAccount[];
  payment_note: string | null;
  hero_slides: HeroSlide[];
  hero_interval: number;
};
export type HeroSlide = { title: string; subtitle: string };
export const DEFAULT_HERO_SLIDES: HeroSlide[] = [
  { title: 'Pilih modelnya, tentukan ukuran, pesan lewat WhatsApp.', subtitle: 'Semua koleksi lengkap dengan stok tiap ukuran dan warna.' },
];
export type BankAccount = { bank: string; number: string; holder: string };

/** Rapikan daftar rekening dari database (jsonb): buang yang kosong, batasi panjang & jumlah */
const cleanBanks = (v: unknown): BankAccount[] =>
  (Array.isArray(v) ? v : [])
    .map((b: any) => ({
      bank: String(b?.bank ?? '').trim().slice(0, 40),
      number: String(b?.number ?? '').trim().slice(0, 40),
      holder: String(b?.holder ?? '').trim().slice(0, 60),
    }))
    .filter((b) => b.bank && b.number)
    .slice(0, 5);

/** Rapikan teks beranda dari database (jsonb): buang yang kosong, batasi panjang & jumlah */
const cleanHero = (v: unknown): HeroSlide[] => {
  const list = (Array.isArray(v) ? v : [])
    .map((h: any) => ({
      title: String(h?.title ?? '').trim().slice(0, 90),
      subtitle: String(h?.subtitle ?? '').trim().slice(0, 160),
    }))
    .filter((h) => h.title)
    .slice(0, 6);
  return list.length ? list : DEFAULT_HERO_SLIDES;
};

/** Ubah 0812…, +62 812…, 62-812… menjadi 62812… (format wa.me) */
export const normalizeWa = (n: string) => {
  const d = (n ?? '').replace(/\D/g, '');
  return d.startsWith('0') ? '62' + d.slice(1) : d;
};

// Pengaturan toko jarang berubah. Simpan sebentar di memori Worker supaya tiap halaman
// tidak menunggu satu round trip ke Supabase lagi (perubahan di admin tampil <= 3 menit).
const SETTINGS_TTL = 180_000;
let settingsCache: { at: number; value: Settings } | null = null;
let settingsInflight: Promise<Settings> | null = null;

/** Dipanggil setelah admin menyimpan, supaya pengaturan baru langsung terbaca (di instance Worker ini) */
export const clearSettingsCache = () => { settingsCache = null; };

export function getSettings(): Promise<Settings> {
  if (settingsCache && Date.now() - settingsCache.at < SETTINGS_TTL) return Promise.resolve(settingsCache.value);
  settingsInflight ??= loadSettings().finally(() => { settingsInflight = null; });
  return settingsInflight;
}

async function loadSettings(): Promise<Settings> {
  const { data } = await supabase.from('store_settings').select('*').eq('id', 1).single();
  if (data) {
    // Kolom pembayaran baru bisa belum ada kalau migrasi 2026-12-12_payment.sql belum dijalankan
    const value = {
      ...data,
      whatsapp_number: normalizeWa(data.whatsapp_number),
      // Kolom alamat bisa belum ada kalau migrasi 2026-12-14_store_address.sql belum dijalankan
      store_address: String(data.store_address ?? '').trim() || null,
      cod_enabled: data.cod_enabled ?? true,
      transfer_enabled: data.transfer_enabled ?? false,
      bank_accounts: cleanBanks(data.bank_accounts),
      payment_note: data.payment_note ?? null,
      // Kolom teks beranda bisa belum ada kalau migrasi 2026-12-13_hero_slides.sql belum dijalankan
      hero_slides: cleanHero(data.hero_slides),
      hero_interval: Math.min(15, Math.max(3, Number(data.hero_interval) || 5)),
    } as Settings;
    settingsCache = { at: Date.now(), value };
    return value;
  }
  if (settingsCache) return settingsCache.value; // Supabase sempat gagal: pakai data terakhir
  return {
    store_name: 'Nama Toko',
    whatsapp_number: '628xxxxxxxxxx',
    wa_message_template: 'Halo kak, saya mau pesan:\n\n*{produk}*\nWarna: {warna}\nUkuran: {ukuran}\nHarga: {harga}\n\nLink produk:\n{link}\n\nMohon dicek ketersediaannya ya. Terima kasih!',
    instagram_url: null,
    store_address: null,
    cod_enabled: true,
    transfer_enabled: false,
    bank_accounts: [],
    payment_note: null,
    hero_slides: DEFAULT_HERO_SLIDES,
    hero_interval: 5,
  };
}
