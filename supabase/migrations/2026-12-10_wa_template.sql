-- Jalankan sekali di Supabase > SQL Editor untuk merapikan pesan WhatsApp.
-- Bisa juga diganti lewat Admin > Pengaturan > Template pesan WhatsApp.
update public.store_settings
set wa_message_template = E'Halo kak, saya mau pesan:\n\n*{produk}*\nWarna: {warna}\nUkuran: {ukuran}\nHarga: {harga}\n\nLink produk:\n{link}\n\nMohon dicek ketersediaannya ya. Terima kasih!'
where id = 1;
