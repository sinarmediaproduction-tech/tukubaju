# Corong penjualan (funnel)

Tampil di **Admin > Pengunjung**, di atas grafik harian, mengikuti pilihan periode (Hari ini / 7 / 30 / 90 hari).

## Langkah yang dihitung
| Langkah | Dihitung dari | Satuan |
|---|---|---|
| Pengunjung | halaman apa pun dibuka (`visits`) | perangkat unik |
| Lihat produk | membuka `/produk/...` | perangkat unik |
| Tertarik beli | menekan tombol keranjang **atau** langsung memesan (`funnel_events`) | perangkat unik |
| Kirim pesanan | menekan tombol WhatsApp (`funnel_events`) | perangkat unik |
| Dikonfirmasi | pesanan berstatus dikonfirmasi/selesai (`orders`) | jumlah pesanan |

Selain itu ada: **keranjang ditinggal** (masuk keranjang tapi tidak memesan), pesanan **menunggu**, dan tabel **per asal kunjungan** (Instagram, Facebook, Google, dst).

## Pasang
1. Jalankan `supabase/migrations/2026-12-21_funnel.sql` di Supabase SQL Editor (butuh `2026-12-17_visit_log.sql` sudah dijalankan).
2. Deploy. Data mulai terkumpul sejak saat itu; kunjungan sebelumnya tidak punya langkah keranjang/pesan, jadi persentase periode lama akan terlihat rendah.

## Catatan membaca angka
- Perangkat admin tidak dihitung. Satu orang dengan dua HP dihitung dua kali.
- Persen "dari langkah sebelumnya" bukan standar baku; bandingkan dengan periode Anda sendiri, bukan dengan angka toko lain.
- Di bawah 30 pengunjung, persen belum layak dijadikan kesimpulan (ada peringatan di tampilan).
- Tombol "Pesan sekarang" di halaman produk melewati keranjang, makanya "Tertarik beli" menggabungkan keduanya.
- Pesanan yang masuk ke langkah "Dikonfirmasi" dihitung dari tanggal pesanan dibuat, bukan tanggal dikonfirmasi.
