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
3. Tambahkan produk (sementara lewat Table Editor, sampai panel admin jadi):
   kategori di `categories`, produk di `products` (centang `is_published`),
   varian ukuran/warna/stok di `product_variants`, foto di bucket `product-images`
   lalu path-nya di `product_images`.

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

### Perubahan sudah di-push tapi tidak muncul di situs
1. Buka `https://DOMAIN-KAMU/status` dan lihat bagian `build.commit`. Angka itu harus sama dengan 7 huruf pertama
   commit terakhir di GitHub. Kalau beda, deploy terbaru belum masuk (cek Workers & Pages > Deployments > log build).
2. File harus berada di path aslinya, misalnya `src/pages/produk/[slug].astro`. Hanya isi `src/` yang dipakai;
   file dengan nama sama di root repo diabaikan oleh Astro.
3. Nama Worker di `wrangler.jsonc` (`tukubaju`) harus sama dengan nama Worker di Cloudflare.
4. Domain sendiri (`tukubaju.web.id`) diatur di `wrangler.jsonc` bagian `routes`. Domainnya harus sudah menjadi
   Zone di akun Cloudflare yang sama. Tambahkan juga di Supabase > Authentication > URL Configuration.

### Build gagal / situs tidak ikut berubah
Astro 7 butuh Node 22.23.4 atau lebih baru. File `.node-version` (isi `22`) membuat Cloudflare memakai Node 22 terbaru.
Kalau build masih gagal, buka Deployments > klik build yang merah > baca baris error paling atas.
