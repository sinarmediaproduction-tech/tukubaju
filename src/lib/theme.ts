// Warna aksen toko (diatur di Admin > Pengaturan). Dipakai di server dan di browser admin.
export const DEFAULT_ACCENT = '#2e3f73';

const rgb = (hex: string) => [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16));
const lum = (c: number[]) => {
  const [r, g, b] = c.map((v) => { const x = v / 255; return x <= 0.04045 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4; });
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
};

/** Warna yang aman dipakai: format #rrggbb, dan digelapkan seperlunya supaya teks putih di atasnya
 *  serta teks beraksen di latar terang tetap terbaca (kontras minimal 4,5:1). Tidak valid = null. */
export function safeAccent(v: unknown): string | null {
  const s = String(v ?? '').trim().toLowerCase();
  if (!/^#[0-9a-f]{6}$/.test(s)) return null;
  let c = rgb(s);
  while (1.05 / (lum(c) + 0.05) < 5) c = c.map((x) => Math.floor(x * 0.95));
  return '#' + c.map((x) => x.toString(16).padStart(2, '0')).join('');
}

/** CSS penimpa warna. "html:root" supaya menang atas :root bawaan, apa pun urutan stylesheet-nya. */
export const accentCss = (v: unknown) => {
  const c = safeAccent(v);
  return c ? `html:root{--indigo:${c}}` : '';
};
