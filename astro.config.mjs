import { defineConfig } from 'astro/config';
import cloudflare from '@astrojs/cloudflare';

// Halaman dirender di server Cloudflare: produk baru langsung tampil
// tanpa build ulang, dan pratinjau link WA per produk tetap jalan.
// Penanda versi yang sedang terpasang; tampil di /status supaya mudah memastikan deploy sudah masuk.
const build = {
  commit: (process.env.WORKERS_CI_COMMIT_SHA || process.env.GITHUB_SHA || 'lokal').slice(0, 7),
  branch: process.env.WORKERS_CI_BRANCH || process.env.GITHUB_REF_NAME || null,
  time: new Date().toISOString(),
};

export default defineConfig({
  vite: { define: { __BUILD__: JSON.stringify(build) } },
  output: 'server',
  // Tidak memakai sesi Astro, jadi tidak perlu membuat KV di Cloudflare
  session: false,
  // Muat halaman tujuan lebih awal (saat disorot/disentuh) supaya pindah halaman terasa instan.
  // Tidak prefetchAll: hemat kuota Supabase. Tautan tertentu diatur lewat data-astro-prefetch.
  prefetch: { prefetchAll: false, defaultStrategy: 'hover' },
  adapter: cloudflare({
    // Foto langsung dari Supabase Storage, tanpa Cloudflare Images (berbayar)
    imageService: 'passthrough',
  }),
});
