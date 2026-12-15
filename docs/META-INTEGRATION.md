# Integrasi Meta: Pixel + Conversion API (CAPI)

## Cara kerja
| Event | Browser (Pixel) | Server (CAPI) | Deduplikasi |
|---|---|---|---|
| `PageView` | ✅ | ❌ (sengaja, hemat kuota Worker) | n/a |
| `ViewContent` | ✅ | ✅ lewat `/api/meta-capi` | `eventID` = `event_id` (UUID) |
| `AddToCart` | ✅ | ✅ lewat `/api/meta-capi` | sama |
| `Lead` (tombol WhatsApp) | ✅ | ✅ dari `/pesan` | `event_id` = kode pesanan `TK-XXXXXX` |
| `Purchase` | ❌ | ✅ saat admin menekan **Konfirmasi** | `purchase-TK-XXXXXX`, nilai = total pesanan sebenarnya |

Perangkat admin (yang pernah login di /admin) tidak dikirim, baik dari browser maupun server.

## 1. Jalankan migrasi
Supabase > SQL Editor: `supabase/migrations/2026-12-20_meta_capi.sql`.
Tanpa ini Lead tetap terkirim, tapi Purchase tidak bisa dicocokkan ke iklan.

## 2. Buat access token
Events Manager > pilih Pixel > Settings > **Conversions API** > **Generate access token**. Salin tokennya.

## 3. Isi secret di Cloudflare
Workers & Pages > project TukuBaju > Settings > **Variables and Secrets** > Add > tipe **Secret**:
| Nama | Isi | Wajib |
|---|---|---|
| `META_CAPI_TOKEN` | token dari langkah 2 | ya |
| `META_TEST_EVENT_CODE` | kode dari tab Test Events (mis. `TEST12345`) | hanya saat uji; **hapus setelah selesai** |
| `META_API_VERSION` | mis. `v23.0` | tidak (default `v23.0`) |

Token **jangan** ditaruh di Admin > Pengaturan atau di tabel `store_settings`: tabel itu bisa dibaca publik.
ID Pixel tetap diisi di Admin > Pengaturan > Iklan & Google. Setelah deploy, simpan sekali dari admin agar cache situs diperbarui.

## 4. Uji
1. Buka Events Manager > Test Events, masukkan kode tes (sama dengan `META_TEST_EVENT_CODE`).
2. Buka situs dari HP/browser **yang bukan perangkat admin**: lihat produk, tambah keranjang, kirim pesanan WhatsApp.
3. Di Test Events, `ViewContent`, `AddToCart`, dan `Lead` harus muncul dengan keterangan diterima dari **Browser dan Server** (artinya dedup bekerja).
4. Konfirmasi pesanan itu di admin: `Purchase` muncul dari Server.
5. Cek `/status`: `metaCapiToken` harus `true`.
6. Beberapa jam kemudian lihat **Event Match Quality** di Overview.

## Catatan
- Yang dikirim ke Meta: cookie `_fbp`/`_fbc`, user agent, alamat halaman, dan data produk (id, nama, harga, jumlah). Nama, alamat, dan nomor telepon pembeli tidak dikirim. IP dikirim untuk event ViewContent/AddToCart/Lead, tapi tidak disimpan.
- `Purchase` hanya dikirim sekali per pesanan. Pesanan yang dibatalkan sesudah dikonfirmasi tidak menarik event itu kembali.
- Tanpa `META_CAPI_TOKEN`, semuanya berjalan seperti sebelumnya (Pixel saja).
- Kalau Meta menolak versi API, isi `META_API_VERSION` dengan versi yang masih didukung.
