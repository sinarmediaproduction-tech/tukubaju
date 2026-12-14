# Katalog Baju

Katalog baju dengan pemesanan lewat WhatsApp. Astro + Supabase, di-deploy ke Cloudflare Workers.

## Isi proyek

- `src/pages/index.astro`: beranda (kategori + koleksi pilihan)
- `src/pages/katalog.astro`: semua produk, filter kategori & ukuran, pencarian, urutan harga
- `src/pages/produk/[slug].astro`: detail produk, galeri foto, pilih warna & ukuran, tombol WhatsApp
- `src/layouts/Base.astro`: kerangka halaman, meta tag & pratinjau link
- `src/styles/global.css`: semua warna dan gaya dasar
- `supabase/schema.sql`: skema database (jalankan sekali di Supabase)

Nama toko, nomor WhatsApp, dan template pesan diambil dari tabel `store_settings`,
jadi tidak perlu mengubah kode untuk menggantinya.

## 1. Siapkan Supabase

1. Jalankan `supabase/schema.sql` di Supabase > SQL Editor.
2. Ubah nama toko dan nomor WA:
   ```sql
   update public.store_settings
   set store_name = 'Nama Toko Anda', whatsapp_number = '6281234567890'
   where id = 1;
   ```
3. Jalankan `supabase/admin.sql` (izin tabel + menjadikan akun Anda admin, lihat bagian Panel admin).
4. Tambahkan produk lewat panel admin di `/admin`.

> `schema.sql` aman dijalankan berulang kali (tabel dan data yang sudah ada tidak
> dihapus; policy, trigger, dan view diperbarui ke versi terbaru). Jadi kalau ada
> perubahan skema, cukup jalankan ulang file ini di SQL Editor.

## 2. Upload ke GitHub

Lewat terminal:
```bash
npm install
git init
git add .
git commit -m "Katalog baju: versi awal"
git branch -M main
git remote add origin https://github.com/USERNAME/katalog-baju.git
git push -u origin main
```
Atau lewat web: buat repo baru di github.com, klik "uploading an existing file",
lalu seret semua isi folder ini (kecuali `node_modules`, `dist`, dan `.env`).

## 3. Deploy ke Cloudflare

1. Cloudflare dashboard > Workers & Pages > Create > Import a repository > pilih repo ini.
2. Build command: `npm run build`
   Deploy command: `npx wrangler deploy --config dist/server/wrangler.json`
3. Settings > Variables and Secrets, isi untuk **build** dan runtime:
   - `PUBLIC_SUPABASE_URL`
   - `PUBLIC_SUPABASE_ANON_KEY`
4. Deploy. Setiap push ke `main` akan otomatis terdeploy ulang.

## Jalankan di komputer sendiri

```bash
cp .env.example .env   # isi URL dan anon key Supabase
npm install
npm run dev            # buka http://localhost:4321
```

## Pemecahan masalah (dicatat 2026-12-10)

### Muncul "Layanan sedang gangguan, coba lagi sebentar."
Artinya variabel sudah terbaca, tapi query ke Supabase gagal. Buka `/status` di alamat Worker
untuk melihat penyebab pastinya (`db.message`).

| Pesan di `/status` | Penyebab | Solusi |
|---|---|---|
| `permission denied for table ...` | Role `anon` belum punya izin SELECT (policy RLS ada, tapi GRANT belum) | Jalankan SQL GRANT di bawah |
| `Could not find the table ...` | `schema.sql` belum dijalankan | Jalankan `supabase/schema.sql` di SQL Editor |
| `Invalid API key` | Key salah / bukan anon key | Pakai anon (public) key, bukan service role |
| `urlValid: false` | URL salah | Harus `https://xxxx.supabase.co`, tanpa spasi/kutip/`/rest/v1` |

Setelah mengubah variabel di Cloudflare, **deploy ulang** (variabel perlu ada di Build dan runtime).

### SQL GRANT (jalankan sekali di Supabase > SQL Editor)
```sql
grant usage on schema public to anon, authenticated;

grant select on public.categories, public.products, public.product_variants,
               public.product_images, public.store_settings, public.catalog_products
  to anon, authenticated;

grant select on public.admins to authenticated;
grant insert, update, delete on public.categories, public.products,
               public.product_variants, public.product_images to authenticated;
grant update on public.store_settings to authenticated;
```

### Catatan lain
- `Base.astro`, `global.css`, `supabase.ts` di root zip adalah versi lama; yang dipakai ada di `src/`.
- Setelah situs jalan, hapus `src/pages/status.ts` (halaman diagnosis sementara).

## Panel admin (`/admin`)

Kelola produk, varian (ukuran × warna × stok), foto, kategori, dan pengaturan toko (nama, nomor WA, template pesan)
tanpa menyentuh SQL.

Halaman awal admin adalah tab **Ringkasan**: omzet dan untung hari ini, pesanan yang menunggu konfirmasi, varian yang stoknya habis atau menipis (sisa 1–3 pcs), dan produk terlaris (pilih 7/30/90 hari). Angkanya dihitung dari pesanan yang sudah dikonfirmasi/selesai (per tanggal konfirmasi), sama seperti Laporan untung di tab Pesanan. Tidak perlu migrasi tambahan; untung baru muncul kalau modal produk sudah diisi dan `supabase/migrations/2026-12-10_order_profit.sql` sudah dijalankan.

Tab **Pengunjung** berisi jumlah pengunjung, halaman terbanyak, asal kunjungan, kota, perangkat, dan log kunjungan. Aktifkan sekali: jalankan `supabase/migrations/2026-12-17_visit_log.sql` di Supabase > SQL Editor.

Pemasangan (sekali saja):
1. Supabase > Authentication > Users > **Add user** (email + password, centang *Auto Confirm User*).
2. Edit email di `supabase/admin.sql`, lalu jalankan seluruh isinya di SQL Editor.
3. Deploy, lalu buka `https://alamat-situs/admin` dan login.

Catatan:
- Foto otomatis dikecilkan (maks 1400px) dan diubah ke WebP sebelum diupload ke bucket `product-images`.
- Foto pertama menjadi sampul; geser dengan tombol panah. Isi kolom warna foto agar foto ikut berganti saat pembeli memilih warna itu.
- Produk tanpa foto memakai gambar dummy. Set `USE_DUMMY_IMAGES = true` di `src/lib/supabase.ts` kalau ingin semua foto dummy.
- Halaman `/admin` tidak diindeks mesin pencari dan hanya bisa menulis data kalau akun terdaftar di tabel `admins`.

## Hemat kuota Supabase (free tier)

Batas gratis yang paling cepat habis adalah **egress 5 GB/bulan**, terutama dari foto. Yang sudah diatur:

- **Foto kecil untuk katalog**: saat upload, admin membuat foto penuh (maks. 1200px) dan foto kecil 480px di `thumbs/…`. Kartu katalog memakai foto kecil (±20–40 KB, bukan ±200 KB). Foto lama otomatis tetap tampil (fallback ke foto penuh); simpan ulang produk dengan foto baru untuk membuat versi kecilnya.
- **Cache halaman di edge** (`src/middleware.ts`): beranda & katalog 5 menit, detail produk 2 menit. Aktif di domain sendiri; di `*.workers.dev` Cache API tidak bekerja (tidak merusak, hanya tanpa cache).
- **Katalog dimuat bertahap** (36 produk per halaman + tombol "Muat lebih banyak"), query hanya kolom yang dipakai, dan prefetch kartu produk hanya saat disorot.
- **Service worker** menyimpan foto yang sudah dilihat (tidak diunduh ulang).
- **Keep-alive**: `.github/workflows/keepalive.yml` menyentuh database tiap 3 hari agar proyek tidak di-pause. Isi secret `SUPABASE_URL` dan `SUPABASE_ANON_KEY` di GitHub.

## Pesanan & stok otomatis

Tombol "Pesan via WhatsApp" (halaman produk) dan keranjang kini mencatat pesanan di tabel `orders` dan menambahkan **Kode pesanan** (mis. `TK-7K2PQA`) ke pesan WhatsApp. Stok tidak berkurang saat pembeli menekan tombol, melainkan saat admin menekan **Konfirmasi** di tab **Pesanan**; membatalkan pesanan yang sudah dikonfirmasi mengembalikan stok.

Aktifkan sekali: jalankan `supabase/migrations/2026-12-10_orders.sql` di Supabase > SQL Editor (sudah termasuk di `schema.sql` untuk instalasi baru).
