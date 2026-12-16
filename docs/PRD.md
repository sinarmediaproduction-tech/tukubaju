# PRD: TukuBaju

Dokumen kebutuhan produk (Product Requirements Document) untuk TukuBaju, toko/katalog baju online dengan pemesanan lewat WhatsApp.

- **Status dokumen:** draf, disusun dari kode yang ada per Desember 2026
- **Penanda status fitur:** **Ada** (sudah berjalan di kode) · **Rencana** (belum dikerjakan)
- Angka target dan keputusan bisnis yang belum pernah dinyatakan pemilik ditandai **(usulan)** atau masuk Bagian 11

---

## 1. Ringkasan

TukuBaju memungkinkan pembeli menjelajahi koleksi baju, memilih warna dan ukuran, memasukkannya ke keranjang, lalu mengirim pesanan ke pemilik toko lewat WhatsApp. Pemilik toko mengelola katalog, stok, pesanan, dan keuntungan lewat panel admin. Aplikasi berjalan sebagai situs web yang bisa dipasang seperti aplikasi (PWA), dengan biaya operasional rendah (Cloudflare Workers + Supabase).

## 2. Latar belakang dan masalah

| Masalah | Dampak |
|---|---|
| Katalog lewat chat/status WhatsApp sulit dicari dan stoknya tidak jelas | Pembeli bertanya hal yang sama berulang; penjual kewalahan |
| Pencatatan pesanan, stok, dan modal manual | Salah hitung stok dan untung |
| Pembeli butuh cara pesan yang cepat dan familiar | Aplikasi checkout penuh dirasa asing/ribet; WhatsApp adalah kanal yang dipercaya |
| Ongkir dan pembayaran dikonfirmasi manual | Proses lama, bergantung admin online |

## 3. Tujuan dan non-tujuan

**Tujuan**
1. Pembeli bisa menemukan produk, melihat stok per ukuran/warna, dan memesan dalam beberapa ketukan, terutama dari HP.
2. Pemilik toko mengelola produk, stok, pesanan, dan melihat keuntungan tanpa menyentuh kode.
3. Pesanan tercatat rapi (kode unik, rincian barang, alamat, metode bayar) walau transaksi tetap dilanjutkan lewat WhatsApp.
4. Biaya hosting dan kuota database tetap rendah.
5. (Rencana) Pembayaran online dan ongkir/resi otomatis tanpa memutus alur WhatsApp yang sudah ada.

**Non-tujuan (saat ini)**
- Akun pembeli, login pembeli, atau riwayat pesanan pembeli
- Marketplace multi-penjual
- Program loyalitas, kupon, ulasan produk
- Aplikasi native

## 4. Persona

**Pembeli.** Orang Indonesia yang berbelanja lewat HP, terbiasa dengan WhatsApp, belum tentu nyaman mengisi formulir panjang. Butuh melihat foto, ukuran yang tersedia, harga akhir, dan cara bayar yang jelas.

**Pemilik/admin toko.** Mengelola toko sendiri atau dengan sedikit staf. Bekerja dari HP atau laptop, bukan developer. Butuh memperbarui stok cepat, memantau pesanan masuk, dan tahu untung per bulan.

## 5. Ruang lingkup fitur

### 5.1 Sisi pembeli

| ID | Kebutuhan | Status |
|---|---|---|
| B-01 | Beranda dengan teks hero berganti otomatis (hingga 6 teks, interval 3–15 detik), daftar kategori, dan koleksi pilihan | Ada |
| B-02 | Katalog dengan filter kategori dan ukuran, pencarian, urutan harga (termurah/termahal), dan halaman | Ada |
| B-03 | Filter dan kartu produk hanya menampilkan ukuran yang masih ada stok | Ada |
| B-04 | Detail produk: galeri foto, pilih warna dan ukuran, stok per varian, harga (termasuk harga per varian), diskon | Ada |
| B-05 | Pesan langsung dari halaman produk lewat WhatsApp dengan template pesan dari `store_settings.wa_message_template` (diubah lewat database; belum ada isian di panel admin) | Ada |
| B-06 | Tombol "Share" untuk membagikan foto produk ke Status WhatsApp | Ada |
| B-07 | Keranjang di perangkat pembeli: maks 15 baris, maks 20 per baris; harga, stok, dan foto selalu terbaru dari server | Ada |
| B-08 | Isian alamat pengiriman wajib sebelum memesan; alamat terakhir diingat di perangkat | Ada |
| B-09 | Pilihan metode bayar (COD / transfer bank) sesuai pengaturan toko; rekening dan catatan pembayaran ditampilkan | Ada |
| B-10 | Pesan WhatsApp berisi daftar barang, total, alamat, metode bayar, dan kode pesanan `TK-XXXXXX` | Ada |
| B-11 | Pesanan dicatat di database di belakang layar tanpa menunda pembukaan WhatsApp | Ada |
| B-12 | Situs bisa dipasang (PWA), punya halaman offline, dan navigasi cepat tanpa muat ulang total | Ada |
| B-13 | Pratinjau link (Open Graph) per produk, sitemap, robots, canonical | Ada |
| B-14 | Footer menampilkan nama toko dan alamat toko, tautan Instagram, dan tombol "Pasang aplikasi" | Ada (footer disembunyikan di layar < 720px) |
| B-18 | Stok tinggal ≤5 ditandai di halaman produk; varian/produk habis menampilkan tombol "Kabari saya" ke WhatsApp toko | Ada |
| B-19 | Panduan ukuran per produk (tabel, diisi admin) | Ada |
| B-20 | Kode promo (persen, rupiah, gratis ongkir) dan gratis ongkir otomatis di atas batas belanja; potongan dihitung ulang di database | Ada |
| B-21 | Pita pengingat keranjang untuk pembeli yang kembali dengan barang belum dipesan (>20 menit) | Ada |
| B-15 | Ongkir otomatis berdasarkan kecamatan/kode pos | Rencana |
| B-16 | Bayar online (Midtrans) di checkout | Rencana |
| B-17 | Pelacakan paket/resi untuk pembeli | Rencana |

### 5.2 Sisi admin (`/admin`)

Login lewat Supabase Auth; hanya akun yang terdaftar di tabel `admins` yang dapat mengubah data.

| ID | Kebutuhan | Status |
|---|---|---|
| A-01 | **Pesanan:** daftar pesanan, filter status (menunggu, dikonfirmasi, selesai, batal), lencana pesanan baru | Ada |
| A-02 | Konfirmasi pesanan (stok berkurang), tandai selesai, batalkan (stok kembali jika sudah dikonfirmasi), hapus | Ada |
| A-03 | Laporan untung bulanan; untung per pesanan dari modal yang dicatat saat pesanan dibuat | Ada |
| A-04 | **Produk:** tambah/ubah/hapus, varian (ukuran × warna) dengan harga dan stok sendiri, publikasi dan "unggulan" | Ada |
| A-05 | Unggah foto per produk/warna; otomatis dikecilkan, diubah ke WebP, dan dibuatkan thumbnail | Ada |
| A-06 | Diskon per produk (0–90%) | Ada |
| A-07 | Harga dasar (modal) per produk, tersimpan terpisah dan tidak terlihat publik | Ada |
| A-08 | **Stok:** ubah stok cepat sebagai selisih atomik (aman untuk beberapa admin/perangkat) | Ada |
| A-09 | **Kategori:** tambah/ubah/hapus kategori dan atur nomor urutnya | Ada |
| A-10 | **Pengaturan:** nama toko, nomor WhatsApp, Instagram, alamat toko (tampil di footer) | Ada |
| A-11 | Pengaturan teks beranda berganti dan interval | Ada |
| A-12 | Pengaturan metode bayar: COD, transfer bank (hingga 5 rekening), catatan pembayaran | Ada |
| A-13 | Optimasi foto lama (kecilkan, WebP, thumbnail) dari browser admin | Ada |
| A-14 | Perubahan di admin langsung membersihkan cache halaman publik | Ada |
| A-17 | **Ringkasan** (halaman awal admin): omzet dan untung hari ini, pesanan menunggu (5 terlama), varian stok habis/menipis, produk terlaris 7/30/90 hari; tanpa migrasi | Ada |
| A-18 | Tab Pesanan: tombol pesan WhatsApp siap kirim per status (stok ready, tanya kelanjutan, minta bukti transfer, barang dikirim, minta testimoni); penanda pesanan menunggu >2 jam | Ada |
| A-19 | Tab **Promo**: buat/ubah/nonaktifkan/hapus kode promo (jenis, minimal belanja, maks. potongan, kuota, masa berlaku); batas gratis ongkir di Pengaturan > Pembayaran | Ada |
| A-20 | Isian panduan ukuran di editor produk | Ada |
| A-21 | Tab Pesanan: tombol "Unduh CSV" di laporan, berisi pesanan dikonfirmasi/selesai pada bulan terpilih (satu baris per barang: harga, modal, untung, promo, alamat). Pemisah `;` + BOM UTF-8 agar langsung rapi di Excel/Google Sheets untuk pembukuan bulanan; tanpa migrasi | Ada |
| A-22 | Notifikasi pesanan baru selama panel admin terbuka: database dicek tiap 30 detik; pesanan baru memunculkan toast, bunyi, notifikasi browser (setelah admin mengizinkan lewat tombol di tab Pesanan), dan angka di judul tab; tanpa migrasi | Ada |
| A-23 | Tombol "Cetak label" pada pesanan dikonfirmasi/selesai: halaman cetak A6 berisi kode `TK-XXXXXX`, alamat, daftar barang, total, dan tagihan COD | Ada |
| A-15 | Status pembayaran, ongkir, dan resi di tab Pesanan; tombol "Buat resi" | Rencana |
| A-16 | Pengaturan asal pengiriman, kurir aktif, dan Midtrans | Rencana |
| A-24 | Notifikasi pesanan baru saat panel admin **tertutup**: web push (butuh kunci VAPID, tabel langganan, dan pengirim di sisi server) atau pesan WhatsApp otomatis ke admin (butuh WhatsApp Business API). A-22 hanya bekerja selagi panel terbuka | Rencana |

## 6. Alur utama

**Pembeli memesan (sekarang)**
1. Buka beranda/katalog → pilih produk → pilih warna dan ukuran.
2. Tambah ke keranjang (atau "Checkout Sekarang").
3. Di keranjang: periksa barang, isi alamat, pilih metode bayar.
4. Tekan tombol pesan → WhatsApp terbuka dengan pesan terisi, kode pesanan ikut tertulis; pesanan tercatat di database.
5. Admin mengonfirmasi stok dan ongkir lewat chat; pembeli membayar (COD atau transfer + bukti).

**Admin memproses**
1. Buka admin: tab Ringkasan menunjukkan pesanan yang menunggu, stok yang perlu diisi ulang, serta omzet dan untung hari ini.
2. Pesanan baru muncul di tab Pesanan (status "menunggu"); cocokkan kode dengan chat.
3. Tekan "Konfirmasi" → stok berkurang.
4. Setelah barang diterima pembeli → "Tandai selesai". Dibatalkan → stok kembali (jika sudah dikonfirmasi).
5. Cek laporan untung bulanan.

**Alur target (rencana):** ongkir otomatis → bayar via Midtrans → webhook menandai lunas dan mengurangi stok → admin membuat resi dari panel. Rincian di `docs/ARSITEKTUR-PEMBAYARAN-PENGIRIMAN.md`.

## 7. Aturan bisnis

1. Harga yang tampil ke pembeli adalah **harga jual** (setelah diskon); modal hanya terlihat admin.
2. Harga, nama barang, dan stok pada pesanan **ditentukan server**, bukan kiriman browser.
3. Stok berkurang saat admin **mengonfirmasi**, bukan saat pesanan masuk.
4. Pesanan yang dibatalkan setelah dikonfirmasi mengembalikan stok.
5. Untung pesanan = (harga jual − modal) × jumlah, hanya untuk barang yang modalnya tercatat; modal disalin ke pesanan saat dibuat sehingga perubahan modal kemudian tidak mengubah untung lama.
6. Produk hanya tampil publik bila berstatus tayang; varian nonaktif tidak ditawarkan.
7. Harga dalam rupiah bulat; diskon produk otomatis diterapkan pada harga barang di pesanan (trigger `apply_discount`), dengan pembulatan yang sama seperti `afterDisc()` di aplikasi.
8. Pembatasan: maks 15 baris dan 20 pcs per baris di keranjang; maks 200 pesanan/jam di database (anti-penyalahgunaan).

## 8. Model data (ringkas)

| Tabel/objek | Isi |
|---|---|
| `categories` | Kategori dan urutan |
| `products` | Nama, slug, deskripsi, harga dasar jual, diskon, tayang/unggulan |
| `product_variants` | Ukuran × warna, harga opsional, stok, aktif |
| `product_images` | Foto per produk/warna, urutan |
| `product_costs` | Modal per produk (terpisah, hanya admin) |
| `store_settings` | Satu baris: nama toko, WhatsApp, Instagram, alamat, template pesan, teks hero, metode bayar |
| `orders` / `order_items` | Pesanan dan barangnya (nama, warna, ukuran, harga, jumlah, modal), status, metode bayar |
| `admins` | Daftar akun admin |
| `catalog_products` (view) | Data ringkas untuk katalog: harga minimum, total stok, ukuran ber-stok, warna, foto sampul |

Fungsi penting: `create_order`, `set_order_status`, `adjust_stock`, `is_admin`, `apply_discount`.

## 9. Kebutuhan non-fungsional

| Area | Kebutuhan |
|---|---|
| Perangkat | Utama HP (tab bar bawah, target sentuh besar); layar lebar tetap nyaman |
| Performa | Halaman publik di-cache di edge Cloudflare; pengaturan di-cache 3 menit; font tidak menahan render; foto kartu memakai thumbnail |
| Biaya | Tanpa layanan berbayar tambahan untuk gambar; hemat kuota Supabase (tanpa prefetch massal) |
| Keamanan | RLS di semua tabel; publik hanya baca produk tayang; modal tak terbaca anon; pesanan hanya lewat fungsi database; anon key saja di browser |
| Ketersediaan | Jika Supabase gagal, pengaturan terakhir tetap dipakai dari memori; halaman offline untuk PWA |
| SEO | Meta, OG, canonical, sitemap, robots |
| Privasi | Alamat pembeli tersimpan di pesanan (bisa dihapus admin); proteksi ringan terhadap simpan/seret foto di sisi toko |
| Pemeliharaan | Migrasi idempoten; kode tahan bila migrasi belum dijalankan |
| Aksesibilitas | Label ARIA pada kontrol utama; kontras dan fokus terlihat |

## 10. Metrik keberhasilan (usulan)

Belum ada instrumentasi di kode; angka target perlu ditetapkan pemilik.

- Rasio pengunjung → penambahan ke keranjang → pesanan tercatat
- Jumlah pesanan per minggu dan nilai rata-rata pesanan
- Waktu dari pesanan masuk sampai dikonfirmasi admin
- Persentase pesanan yang dibatalkan karena stok tidak cocok
- Waktu muat halaman katalog di HP dengan jaringan biasa
- (Setelah Midtrans) rasio pesanan yang dibayar online dan yang kedaluwarsa

## 11. Rencana dan urutan

1. **Stabil:** pertahankan fitur yang ada; hapus `/status` bila tidak diperlukan lagi.
2. **Ongkir otomatis:** alamat terstruktur, tarif kurir, ongkir masuk total.
3. **Midtrans:** pembayaran online, webhook, status lunas, stok otomatis.
4. **Resi:** buat resi dari admin, status pengiriman.

Fase dan rancangan teknis lengkap: `docs/ARSITEKTUR-PEMBAYARAN-PENGIRIMAN.md`.

## 12. Risiko

| Risiko | Mitigasi |
|---|---|
| Stok tidak sinkron antara pesanan masuk dan konfirmasi | Konfirmasi manual sekarang; kebijakan tahan-stok dipertimbangkan saat Midtrans |
| Penyalahgunaan pembuatan pesanan | Batas pesanan per jam di database; validasi input di server |
| Kebocoran modal | Tabel terpisah tanpa akses anon |
| Ketergantungan pada WhatsApp | Alur WhatsApp tetap sebagai jalur cadangan walau pembayaran online ada |
| Salinan file lama di root repo membingungkan | Dicatat di `CLAUDE.md`; bersihkan bila pemilik setuju |
| Migrasi belum dijalankan setelah deploy | Kode memberi fallback dan pesan yang menyebut file migrasinya |

## 13. Pertanyaan terbuka

1. Agregator ekspedisi mana yang dipakai (Biteship, RajaOngkir/Komerce, KiriminAja)? Apakah mengantar.com punya API publik?
2. Stok ditahan saat pesanan pending atau dikurangi saat lunas?
3. COD tetap manual atau lewat COD agregator?
4. Apakah nama dan nomor HP pembeli wajib diisi (sekarang hanya alamat)?
5. Siapa yang menanggung biaya metode pembayaran Midtrans?
6. Target pesanan dan metrik yang ingin dipantau?
7. Footer perlu tampil di HP, atau cukup alamat toko saja?
8. Perlu isian template pesan WhatsApp di panel admin (sekarang hanya lewat database)?
