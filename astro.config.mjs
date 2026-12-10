import { defineConfig } from 'astro/config';
import cloudflare from '@astrojs/cloudflare';

// Halaman dirender di server Cloudflare: produk baru langsung tampil
// tanpa build ulang, dan pratinjau link WA per produk tetap jalan.
export default defineConfig({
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
