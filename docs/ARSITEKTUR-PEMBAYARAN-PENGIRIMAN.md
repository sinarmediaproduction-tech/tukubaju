# Rancangan arsitektur: Midtrans + ongkir/pengiriman otomatis (TukuBaju)

**Status: rencana saja.** Belum ada kode, migrasi, atau pengaturan yang diubah. Dokumen ini disiapkan supaya implementasi nanti bisa dikerjakan bertahap tanpa mengganggu alur WhatsApp yang berjalan sekarang.

> Catatan: detail API Midtrans dan agregator ekspedisi di bawah ditulis dari pengetahuan umum. Verifikasi ke dokumentasi resmi masing-masing (endpoint, nama field, format signature) sebelum menulis kode.

---

## 1. Prinsip

1. **Alur WhatsApp sekarang tetap jalan.** Fitur baru dinyalakan lewat pengaturan (flag), default **mati**. Flag mati = perilaku persis seperti sekarang.
2. **Server yang menghitung** subtotal, ongkir, dan total. Angka dari browser pembeli tidak dipercaya (sama seperti `create_order` sekarang yang mengambil harga dari database).
3. **Semua secret hanya di Cloudflare** (Secrets/Variables), tidak pernah berawalan `PUBLIC_`.
4. **Adapter pengiriman**: satu antarmuka, agregator bisa diganti tanpa mengubah halaman dan admin.
5. **Migrasi aditif** (`add column if not exists`, nullable/ber-default), aman diulang, mengikuti gaya migrasi yang sudah ada di `supabase/migrations/`.

## 2. Kondisi sekarang (ringkas)

| Hal | Sekarang |
|---|---|
| Platform | Astro `output: 'server'` di Cloudflare Workers, Supabase (client anon key) |
| Pesanan | Tombol WhatsApp/keranjang → `POST /pesan` → RPC `create_order` (security definer) mencatat order + item; harga diambil dari DB |
| Alamat | Teks bebas di keranjang (disimpan di localStorage, ikut ke pesan WhatsApp dan `orders.note`) |
| Ongkir | Dikonfirmasi manual admin lewat WhatsApp |
| Pembayaran | COD atau transfer manual (rekening di pengaturan), bukti dikirim lewat WhatsApp |
| Stok | Berkurang saat admin menekan "Konfirmasi" (`set_order_status`) |
| Status order | `menunggu → dikonfirmasi → selesai` / `batal` |

## 3. Alur target

```
Pembeli (/keranjang)                 Server TukuBaju (Workers)            Pihak luar
────────────────────                 ─────────────────────────            ──────────
1. isi nama, HP, alamat
2. cari kecamatan/kode pos  ───────► GET  /api/area?q=        ─────────► Agregator: cari area
3. minta ongkir             ───────► POST /api/ongkir         ─────────► Agregator: tarif
                                      (berat dihitung dari DB)
4. pilih kurir + layanan + metode bayar
5. bayar                    ───────► POST /api/checkout
                                      a. create_order_v2 (hitung ulang subtotal dari DB)
                                      b. verifikasi ulang ongkir ─────► Agregator
                                      c. buat transaksi Snap     ─────► Midtrans
                            ◄─────── snap token
6. popup Snap (snap.js) ────────────────────────────────────────────► Midtrans
                                      POST /api/midtrans-notif ◄────── Midtrans (webhook)
                                      a. cek signature
                                      b. cek status ke API Midtrans
                                      c. mark_order_paid (idempoten) → kurangi stok
7. Admin: tab Pesanan lihat "lunas" → tombol "Buat resi"
                                      POST agregator: buat order ────► Agregator
                                      POST /api/kirim-notif    ◄────── Agregator (webhook status)
8. (opsional) pesan WhatsApp ke admin sebagai notifikasi, bukan lagi sumber kebenaran
```

Jalur lama (`/pesan`, WhatsApp, COD/transfer manual) tetap ada untuk toko yang tidak menyalakan fitur baru.

## 4. Komponen kode (semua baru, belum dibuat)

| Path | Fungsi |
|---|---|
| `src/lib/supabase-admin.ts` | Client Supabase dengan `SUPABASE_SERVICE_ROLE_KEY`. **Hanya** diimpor endpoint server (webhook, checkout). Tidak boleh diimpor halaman/komponen yang ikut ke browser |
| `src/lib/midtrans.ts` | `createSnapTransaction`, `verifySignature` (SHA-512 lewat `crypto.subtle`), `getStatus` |
| `src/lib/shipping/index.ts` | Antarmuka `ShippingProvider`: `searchArea`, `rates`, `createShipment`, `track`, `parseWebhook` |
| `src/lib/shipping/biteship.ts` | Adapter default yang diusulkan |
| `src/lib/shipping/rajaongkir.ts` | Adapter opsional (hanya cek ongkir) |
| `src/pages/api/area.ts` | Proxy pencarian area/kecamatan |
| `src/pages/api/ongkir.ts` | Hitung berat dari DB + minta tarif; cache singkat per (area, berat) |
| `src/pages/api/checkout.ts` | Buat order v2 + transaksi Snap |
| `src/pages/api/midtrans-notif.ts` | Webhook pembayaran |
| `src/pages/api/kirim-notif.ts` | Webhook status pengiriman |
| `src/pages/keranjang.astro` (ubah nanti) | Form alamat terstruktur, pilih kurir, tombol bayar |
| `src/pages/admin.astro` (ubah nanti) | Pengaturan asal pengiriman dan Midtrans; tab Pesanan: status bayar, ongkir, resi, tombol "Buat resi"; form berat produk |

Semua endpoint `api/*` memakai `export const prerender = false` dan header `cache-control: no-store`, seperti `pesan.ts`.

## 5. Skema database (draft)

Akan dijadikan satu file migrasi bertanggal, mis. `supabase/migrations/2026-12-xx_payment_shipping.sql`.

**`store_settings`** (tambahan)
- `midtrans_enabled boolean not null default false`
- `shipping_enabled boolean not null default false`
- `ship_origin_area_id text`, `ship_origin_name text`, `ship_origin_phone text`, `ship_origin_address text`
- `ship_couriers text[] not null default '{}'` (kurir yang ditawarkan)
- `default_weight_gram int not null default 300`

**`products`** (tambahan)
- `weight_gram int` (kosong = pakai `default_weight_gram`)

**`orders`** (tambahan, semua nullable atau ber-default)
- Pembeli: `customer_name`, `customer_phone`, `dest_area_id`, `dest_postal`, `dest_address`
- Angka: `subtotal int`, `shipping_cost int default 0`, `total int`
- Pembayaran: `payment_status text` (`belum`, `menunggu`, `lunas`, `gagal`, `kedaluwarsa`, `refund`), `payment_ref`, `payment_type`, `paid_at`
- Pengiriman: `shipping_courier`, `shipping_service`, `shipping_eta`, `shipment_ref`, `tracking_no`, `shipping_status`

**`payment_events`** (baru): log webhook dan kunci idempotensi
- `id`, `order_code`, `source` (`midtrans` | `shipping`), `event_key text unique`, `payload jsonb`, `created_at`
- RLS aktif, **tanpa** akses anon/authenticated; hanya service role.

**Fungsi**
- `create_order_v2(...)`: security definer, hitung subtotal dari DB, simpan data pembeli, ongkir, total. Pertahankan batas laju seperti `create_order` (200 order/jam) dan **pakai rumus harga yang sama dengan versi terbaru `create_order`** (cek migrasi diskon dan profit sebelum menulis).
- `mark_order_paid(p_code, p_ref, p_type)`: idempoten; set `payment_status='lunas'`, `paid_at`, lalu jalankan logika konfirmasi + kurangi stok yang sama dengan `set_order_status('dikonfirmasi')`. **`revoke ... from public, anon, authenticated; grant ... to service_role`**.

**Pemetaan status Midtrans → `payment_status`**

| `transaction_status` Midtrans | `payment_status` |
|---|---|
| `capture` (fraud accept) / `settlement` | `lunas` |
| `pending` | `menunggu` |
| `deny` / `cancel` / `failure` | `gagal` |
| `expire` | `kedaluwarsa` |
| `refund` / `partial_refund` | `refund` |

Status order yang sudah ada (`menunggu/dikonfirmasi/selesai/batal`) tidak diubah; `lunas` otomatis menggerakkan `menunggu → dikonfirmasi`.

## 6. Konfigurasi dan secret

| Nama | Jenis | Dipakai di |
|---|---|---|
| `MIDTRANS_SERVER_KEY` | **secret** | `midtrans.ts` |
| `MIDTRANS_CLIENT_KEY` | variabel (boleh publik) | `keranjang.astro` (snap.js) |
| `MIDTRANS_ENV` | variabel (`sandbox`/`production`) | `midtrans.ts` |
| `SHIPPING_PROVIDER` | variabel (`biteship`/`rajaongkir`) | `shipping/index.ts` |
| `SHIPPING_API_KEY` | **secret** | adapter pengiriman |
| `SHIPPING_WEBHOOK_SECRET` | **secret** (kalau agregator mendukung) | `kirim-notif.ts` |
| `SUPABASE_SERVICE_ROLE_KEY` | **secret** | `supabase-admin.ts` |

Dibaca lewat `env` dari `cloudflare:workers`, pola yang sama dengan `src/lib/supabase.ts`. Kunci sandbox dan produksi dipisah.

**Mengapa service role key:** webhook tidak punya sesi admin, sedangkan tabel `orders` dilindungi RLS. Membuka fungsi `mark_order_paid` ke `anon` berarti siapa pun bisa menandai pesanan lunas. Service role key di server menutup celah itu.

URL webhook yang didaftarkan di dashboard: `https://<domain>/api/midtrans-notif` dan `https://<domain>/api/kirim-notif`. Domain harus bisa diakses publik.

## 7. Keamanan

1. **Signature Midtrans**: `SHA512(order_id + status_code + gross_amount + server_key)` dibandingkan dengan `signature_key`; tolak jika beda. Setelah itu, konfirmasi status lewat API status Midtrans sebelum mengubah apa pun.
2. **Idempoten**: webhook bisa terkirim berulang; `payment_events.event_key` unique mencegah stok berkurang dua kali.
3. **Total dihitung server**: `gross_amount` = subtotal + ongkir, integer rupiah. Midtrans mensyaratkan jumlah `item_details` sama dengan `gross_amount`; ongkir dan diskon harus masuk sebagai item tersendiri agar cocok.
4. **Ongkir diverifikasi ulang** di `/api/checkout` (jangan percaya angka yang dikirim browser).
5. **Batas laju**: pertahankan batas order per jam; batasi `/api/ongkir` dan `/api/area` (cache hasil, batasi panjang query).
6. **Cache**: `middleware.ts` hanya meng-cache GET halaman publik, jadi POST webhook tidak terpengaruh. Saat implementasi, pastikan `public/sw.js` tidak men-cache `/api/*`.
7. **Data pribadi** (nama, HP, alamat): RLS hanya admin. Tentukan masa simpan dan tambahkan keterangan privasi.
8. **Jangan menyimpan** data kartu; Snap menanganinya di sisi Midtrans.

## 8. Fase implementasi

| Fase | Isi | Selesai bila |
|---|---|---|
| F0 | Persiapan tanpa kode: akun Midtrans sandbox, akun + API key sandbox agregator, putuskan agregator, siapkan alamat asal dan berat produk | Semua kunci sandbox dan data asal tersedia |
| F1 | Migrasi aditif + `supabase-admin.ts` + secret di Cloudflare | Migrasi jalan, situs tampil normal, flag masih mati |
| F2 | Ongkir: `/api/area`, `/api/ongkir`, form alamat terstruktur, total + ongkir di keranjang, pengaturan asal di admin | Tarif tampil benar di sandbox; jalur WhatsApp lama tidak rusak |
| F3 | `create_order_v2` + `/api/checkout` | Order tersimpan dengan subtotal, ongkir, total yang benar |
| F4 | Midtrans: Snap, webhook, `mark_order_paid`, status bayar di admin | Pembayaran sandbox mengubah order jadi lunas dan stok berkurang tepat sekali |
| F5 | Resi: tombol "Buat resi", webhook status, tampilan tracking | Resi terbit di sandbox dan status pengiriman ikut berubah |
| F6 | Uji end-to-end, ganti ke kunci produksi, nyalakan flag | Satu transaksi nyata kecil berhasil dari bayar sampai resi |

## 9. Kompatibilitas dan rollback

- Flag `midtrans_enabled` dan `shipping_enabled` mati = alur sekarang.
- Tidak ada fungsi/endpoint lama yang dihapus (`create_order`, `/pesan`).
- Kolom baru nullable/ber-default, jadi rollback kode tidak butuh rollback database.

## 10. Keputusan yang masih terbuka

1. **Agregator**: Biteship (diusulkan: Orders API, COD, webhook), RajaOngkir/Komerce (terutama cek ongkir), atau KiriminAja. "Mengantar" yang disebut belum terverifikasi punya API publik; cek dulu sebelum dijadikan pilihan.
2. **Kebijakan stok**: kurangi saat lunas (sederhana, tapi bisa kehabisan antara bayar dan lunas) atau tahan stok saat pending dengan batas waktu (lebih aman, lebih rumit).
3. **COD**: tetap manual seperti sekarang, atau lewat fitur COD agregator.
4. **Data pembeli**: nama dan nomor HP wajib diisi? (sekarang hanya alamat teks).
5. **Metode pembayaran Midtrans** yang ditampilkan dan siapa yang menanggung biayanya.
6. **Alamat asal dan berat per produk**: perlu diisi admin sebelum F2 bisa diuji.

## 11. Yang sengaja tidak diubah sekarang

Seluruh kode, skema database, pengaturan Cloudflare, dan alur WhatsApp/COD/transfer saat ini.
