# CLAUDE.md: TukuBaju

Panduan untuk Claude (dan siapa pun) yang mengerjakan repo ini. Bahasa kerja: **Bahasa Indonesia** (teks UI, komentar kode, pesan commit, dokumentasi).

## Apa ini

TukuBaju adalah katalog/toko baju online. Pembeli memilih model, warna, ukuran, memasukkannya ke keranjang, lalu **memesan lewat WhatsApp**. Pesanan juga dicatat di database; pemilik toko mengelola produk, stok, pesanan, dan laporan untung lewat panel `/admin`, yang dibuka di tab **Ringkasan** (omzet & untung hari ini, pesanan menunggu, stok habis/menipis, produk terlaris).

Rencana pengembangan (belum dikerjakan): Midtrans + ongkir/pengiriman otomatis. Lihat `docs/ARSITEKTUR-PEMBAYARAN-PENGIRIMAN.md`. Kebutuhan produk lengkap ada di `docs/PRD.md`.

## Stack

- **Astro 7** `output: 'server'` (SSR), adapter `@astrojs/cloudflare`, deploy ke **Cloudflare Workers**
- **Supabase** (Postgres + Auth + Storage), klien `@supabase/supabase-js` dengan **anon key**
- JavaScript/TypeScript tanpa framework UI; gaya di `src/styles/global.css` dan `src/styles/store.css`
- Tidak ada test otomatis dan tidak ada linter di `package.json`
- Butuh Node 22.23.4 atau lebih baru (syarat Astro 7)

## Perintah

```bash
npm install
npm run dev       # http://localhost:4321 (butuh .env: PUBLIC_SUPABASE_URL, PUBLIC_SUPABASE_ANON_KEY)
npm run build
npm run preview
```

Deploy: push ke `main` → Cloudflare membangun otomatis.
Build command `npm run build`; deploy command `npx wrangler deploy --config dist/server/wrangler.json`.
Variabel `PUBLIC_SUPABASE_URL` dan `PUBLIC_SUPABASE_ANON_KEY` harus diisi untuk **build dan runtime**. Setelah mengubah variabel, deploy ulang.

## Struktur (yang dipakai)

> **Hanya isi `src/`, `public/`, dan `supabase/` yang dipakai.** File di root repo (`Base.astro`, `global.css`, `supabase.ts`, `lib/`, `pages/`) dan `src/src/layouts/Base.astro` adalah salinan lama yang diabaikan Astro. Jangan mengedit salinan itu; kalau menyentuhnya, perubahan tidak akan muncul di situs.

```
src/layouts/Base.astro        kerangka halaman, meta/OG, header, footer, tab bar, skrip keranjang & pesanan
src/pages/index.astro         beranda (teks hero berganti, kategori, koleksi pilihan)
src/pages/katalog.astro       daftar produk: filter kategori & ukuran, cari, urut harga, halaman
src/pages/produk/[slug].astro detail produk, galeri, pilih warna/ukuran, WhatsApp, "Share"
src/pages/keranjang.astro     keranjang, alamat, metode bayar, kirim pesan WhatsApp
src/pages/keranjang-data.ts   GET harga/stok/foto terbaru untuk isi keranjang
src/pages/pesan.ts            POST: catat pesanan (RPC create_order, termasuk kode promo)
src/pages/promo.ts            GET: periksa kode promo untuk keranjang (RPC check_promo; hanya tampilan)
src/pages/kunjungan.ts        POST: catat tayangan halaman (RPC log_visit) untuk tab Pengunjung
src/pages/admin.astro         seluruh panel admin (satu file besar, skrip sisi klien); tab: Ringkasan (halaman awal), Pesanan, Promo, Pengunjung, Produk, Stok, Kategori, Pengaturan
src/pages/api/purge.ts        POST (admin): bersihkan cache halaman publik + cache pengaturan
src/pages/status.ts           diagnosis sementara (/status); README menyarankan dihapus kalau situs sudah stabil
src/pages/{sitemap.xml,robots.txt,manifest.webmanifest}.ts
src/middleware.ts             cache edge (Cache API) untuk halaman publik GET
src/lib/supabase.ts           klien Supabase, getSettings() (cache 3 menit), tipe Settings, URL foto
src/lib/format.ts             rupiah(), afterDisc() (pembulatan sama dengan database)
src/lib/cachever.ts           versi cache untuk middleware
src/components/ProductCard.astro
public/sw.js                  service worker (naikkan VERSI kalau isi PRECACHE berubah)
supabase/schema.sql           skema lengkap, aman dijalankan ulang
supabase/migrations/*.sql     perubahan bertahap, bertanggal, aman diulang
docs/                         PRD dan rancangan arsitektur
```

## Aturan yang harus dijaga

### Database dan keamanan
- **Harga tidak pernah dipercaya dari browser.** `create_order` (security definer) mengambil nama, harga, dan stok dari database. Total di keranjang hanya tampilan.
- **Harga dasar (modal) sengaja di tabel terpisah** `product_costs`, tanpa akses `anon`. Jangan memindahkannya ke `products` atau `catalog_products` (dibaca publik).
- Publik hanya membaca produk yang `is_published`. Penulisan hanya untuk admin (fungsi `is_admin()` + tabel `admins`). RLS aktif di semua tabel.
- Tabel `orders`/`order_items` tidak bisa diakses `anon`; pembeli hanya lewat RPC `create_order` (batas 200 pesanan/jam).
- Jangan memakai **service role key** di kode yang ikut ke browser. Saat ini aplikasi hanya memakai anon key. Service role baru direncanakan untuk webhook server (lihat dokumen arsitektur).
- Stok **berkurang saat admin menekan "Konfirmasi"** (`set_order_status`), bukan saat pesanan masuk. Dibatalkan setelah konfirmasi = stok kembali. Ubah stok manual lewat `adjust_stock` (selisih atomik), bukan angka mutlak.
- **Angka omzet/untung di admin satu definisi**: hanya pesanan `dikonfirmasi`/`selesai`, dihitung per `confirmed_at`, untung memakai `order_items.cost_price` (barang tanpa modal tidak dihitung). Dipakai bersama oleh "Laporan untung" (`loadReport`) dan tab Ringkasan (`renderDash`); kalau salah satu diubah, samakan yang lain. Batas "menipis" juga satu: konstanta `LOW` (dipakai tab Stok, kartu produk, dan Ringkasan).
- Rupiah selalu **integer** tanpa desimal. Diskon: `afterDisc()` di `src/lib/format.ts` harus tetap sama dengan rumus di trigger `apply_discount` (migrasi `2026-12-11_discount.sql`), yang menerapkan diskon pada harga di `order_items`.

### Promo dan pengingat
- Kode promo di tabel `promos` (hanya admin). Potongan dihitung `promo_eval()` di database, dipakai bersama `check_promo` (keranjang) dan `create_order` (pesanan), jadi angka di keranjang dan di pesanan sama. Browser hanya mengirim kode; `orders.discount_amount`/`promo_code`/`free_shipping` diisi server. Omzet/untung di admin (`loadReport`, `renderDash`) dan nota mengurangi `discount_amount`.
- `create_order` versi terbaru (6 parameter) juga mengisi `cost_price`; versi di `2026-12-12_payment.sql` tidak, jadi jangan dipakai sebagai acuan.
- Gratis ongkir otomatis: `store_settings.free_shipping_min`, dibandingkan dengan subtotal sebelum promo.
- Pengingat keranjang: skrip di `Base.astro`, hanya localStorage (`tk-cart-ts`, `tk-cart-sent`), tanpa server.

### Log pengunjung
- Skrip di akhir `Base.astro` mengirim satu catatan per halaman tampil ke `/kunjungan`. Tidak menyimpan IP; lokasi dari `request.cf`. Perangkat yang pernah login admin (`tk-no-visit`) dilewati. Data 90 hari di tabel `visits` (hanya admin yang bisa membaca).
- Kalau menambah halaman publik baru, tambahkan alamatnya di pola `PATH` (`kunjungan.ts`) dan di `log_visit` (migrasi), serta nama tampilannya di `PAGE_NAMES` (admin).

### Migrasi
- Satu file per perubahan di `supabase/migrations/`, nama `YYYY-MM-DD_nama.sql`, **idempoten** (`add column if not exists`, `create or replace`, `drop ... if exists`).
- Perubahan skema juga dicerminkan di `supabase/schema.sql`.
- Kode harus **tahan kalau migrasi belum dijalankan** (pola yang sudah ada: `'kolom' in s` di admin, fallback `create_order` tanpa `p_payment`, `withCost`/`withPay` di tab Pesanan, `withCost` juga di Ringkasan). Tampilkan pesan yang menyebut file migrasi yang perlu dijalankan.
- Migrasi dijalankan manual oleh pemilik di Supabase > SQL Editor. Sebutkan itu setiap kali menambah migrasi.

### Front-end
- Situs memakai **`ClientRouter`** (pindah halaman tanpa muat ulang). Konsekuensinya:
  - Skrip global memakai `is:inline` dengan penjaga sekali-jalan (`window.__tk`, `window.tkCart`, `window.tkOrder`).
  - Elemen header/footer diganti tiap pindah halaman; sinkronkan lewat `astro:page-load` / `astro:after-swap`.
  - Tautan ke `/admin` memakai `data-astro-reload`.
- **Keranjang** di `localStorage` (`tk-cart-v1`): hanya `{v: id varian, q: jumlah}`, maks 15 baris, maks 20 per baris. Nama/harga/stok/foto selalu diambil ulang dari `/keranjang-data`.
- **Kode pesanan** `TK-XXXXXX` (alfabet tanpa I dan O) dibuat di browser dan ikut ditulis di pesan WhatsApp; pencatatan ke `/pesan` berjalan di belakang layar dan gagal diam-diam supaya WhatsApp tetap terbuka.
- **Footer disembunyikan di layar < 720px** (`global.css`). Perubahan footer hanya terlihat di tablet/desktop kecuali aturan itu diubah.
- Panel admin diberi `body.adm`; gaya toko memakai `body:not(.adm)`. Jaga pemisahan ini.
- Tab admin didaftarkan di tiga tempat: array `NAV` di `admin.astro` (satu sumber untuk sidebar desktop dan lembar "Lainnya" di HP; `main: true` = tampil di bar bawah HP, **maksimal 4**, sisanya otomatis masuk "Lainnya"), peta fungsi di `go()`, dan `state.tab` bawaan (sekarang `'dashboard'`). Bar bawah HP selalu 5 kolom (4 tab utama + "Lainnya"), jadi menambah tab tidak perlu mengubah CSS; tab baru cukup ditambah ke `NAV` tanpa `main`. Kalau tab baru punya badge, pertimbangkan penanda di tombol "Lainnya".
- Tab Ringkasan (`renderDash`) tidak butuh migrasi: omzet/untung/terlaris dari satu kueri `orders` + `order_items` (maks 1000 pesanan, periode terlaris 7/30/90 hari), pesanan menunggu dari kueri terpisah (hitungan + 5 terlama), stok dari `state.products` yang sudah dimuat. Tombol "Muat ulang" memanggil `loadAll()` dulu.
- Teks UI memakai bahasa santai-sopan ("Isi alamat pengiriman dulu ya"). Ikuti nada yang ada.
- HP-first: uji tampilan di lebar sempit, dan pastikan target sentuh cukup besar.

### Cache dan performa
- Halaman publik (`/`, `/katalog`, `/produk/*`, `/sitemap.xml`) di-cache di edge oleh `middleware.ts` (hanya di domain sendiri, bukan `*.workers.dev`). Kunci cache dirapikan supaya parameter pelacak tidak membuat entri baru.
- **Cache API Cloudflare terpisah per data center**, jadi `/api/purge` saja hanya membersihkan satu lokasi. Kunci cache karena itu memuat **versi katalog dari database** (`catalog_meta.version`, dinaikkan trigger `catalog_version_bump` pada `products`, `product_variants`, `product_images`, `categories`, `store_settings`; migrasi `2026-12-15_catalog_version.sql`). Versi dibaca lewat `getCatalogVersion()` (di `src/lib/supabase.ts`, di-cache 10 detik per instance Worker, tahan gagal/lambat). Kalau menambah tabel yang memengaruhi halaman publik, pasang trigger yang sama.
- `getSettings()` di-cache maks 3 menit di memori Worker, dan otomatis dibuang begitu versi katalog berubah. Panel admin tetap memanggil `POST /api/purge` setelah menyimpan (menambah pembersihan lokal; tidak lagi satu-satunya mekanisme).
- Data berubah tapi halaman lama masih muncul: periksa header `x-cache` dan `cf-ray` di DevTools, dan pastikan migrasi versi katalog sudah dijalankan (kunci cache berakhiran `_v=x-...` berarti belum).
- Hemat kuota Supabase: tidak ada `prefetchAll`; foto dari Supabase Storage (`imageService: 'passthrough'`), kartu katalog memakai thumbnail `thumbs/<path>`.
- Foto produk diunggah admin sudah dikecilkan dan diubah ke WebP di browser, lalu dibuatkan thumbnail 480px.

## Cara bekerja di repo ini

1. Baca dulu file yang akan diubah; `admin.astro` dan `[slug].astro` besar dan berisi skrip klien.
2. Ubah hanya yang diminta. Jangan merapikan atau memindahkan file di luar permintaan.
3. Kalau perubahan butuh kolom/fungsi database: tulis migrasi + perbarui `schema.sql` + beri fallback di kode.
4. Tidak ada test otomatis: setelah mengubah, jelaskan cara memeriksanya secara manual (halaman mana, langkah apa).
5. **Serahkan file yang berubah dalam zip dengan struktur folder sesuai repo** (path relatif dari root repo), misalnya `src/layouts/Base.astro`, bukan nama file saja.
6. Jangan menyimpan secret di repo atau di dokumen. Kunci hanya di Cloudflare Variables/Secrets.

## Pemecahan masalah singkat

- "Layanan sedang gangguan": buka `/status`, lihat `db.message` (biasanya GRANT/RLS, `schema.sql` belum dijalankan, atau key salah).
- Perubahan sudah di-push tapi tidak muncul: cocokkan `build.commit` di `/status` dengan commit terakhir; pastikan file ada di path aslinya (`src/...`); nama Worker di `wrangler.jsonc` (`tukubaju`) harus sama dengan di Cloudflare.
- Detail lengkap ada di `README_tukubaju.md`.
