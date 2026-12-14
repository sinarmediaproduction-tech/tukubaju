# Integrasi Google (GTM, Analytics, Search Console)

## 1. Jalankan migrasi
Supabase > SQL Editor: jalankan `supabase/migrations/2026-12-19_google_integration.sql`.

## 2. Isi di Admin > Pengaturan > Iklan & Google
| Kolom | Isi |
|---|---|
| ID Google Tag Manager | `GTM-XXXXXXX` (dari tagmanager.google.com) |
| Kode verifikasi Search Console | Search Console > Tambah properti > Awalan URL > metode **Tag HTML**. Salin hanya isi `content="..."`. |

Kalau ID GTM diisi, **ID Google tag dan label konversi Google Ads di form diabaikan**. gtag.js tidak dimuat; semua tag Google diatur di dalam GTM. Kosongkan ID GTM untuk kembali ke mode gtag lama. Meta Pixel tidak terpengaruh.

## 3. Setup di dalam GTM
Situs mengirim event ke `dataLayer` (format GA4 e-commerce):

| Event | Kapan | Data |
|---|---|---|
| `page_view` | tiap halaman dibuka (termasuk pindah halaman tanpa reload) | `page_location`, `page_title` |
| `view_item` | halaman produk | `ecommerce.items`, `currency`, `value` |
| `add_to_cart` | tombol Keranjang | `ecommerce.items`, `currency`, `value` |
| `generate_lead` | pesanan dikirim ke WhatsApp | `method`, `transaction_id` |

Langkah:
1. **Tag > Baru > Google tag**: isi Tag ID `G-XXXXXXXXXX` (GA4), trigger **Initialization - All Pages**. Tambah parameter konfigurasi `send_page_view` = `false` (supaya tidak dobel dengan event `page_view` dari situs).
2. **Tag > Baru > Google Analytics: GA4 Event** untuk tiap event di atas. Nama event sama, trigger **Custom Event** dengan nama itu. Untuk `view_item` dan `add_to_cart`, centang **Send Ecommerce data** (sumber: Data Layer). Untuk `page_view`, tambah parameter `page_location` dan `page_title` dari variabel Data Layer.
3. Google Ads (opsional): tag **Conversion Tracking** dengan trigger Custom Event `generate_lead`, Transaction ID dari variabel Data Layer `transaction_id`.
4. Uji dengan **Preview** (Tag Assistant), lalu **Submit**/Publish container.

Perangkat admin (yang pernah login di /admin) tidak dilacak.

## 4. Search Console
1. Setelah kode verifikasi disimpan, tunggu ±2 menit (cache), lalu klik **Verifikasi**.
2. Menu **Sitemap**: kirim `sitemap.xml`.
3. Hubungkan ke GA4 lewat Admin GA4 > Product links > Search Console links.

## Tambahan SEO
- `sitemap.xml` memuat `lastmod` untuk produk.
- Beranda memuat data terstruktur `WebSite` dan `OnlineStore` (JSON-LD).
