# Meja Riset

Aplikasi riset trading pribadi. Bentuknya PWA, jadi bisa dipasang di layar utama HP dan dipakai tanpa internet.

| Halaman | Isi |
|---|---|
| Peta | 9 rilis data ekonomi AS, faktor penggeraknya, reaksi pasar, dan kalkulator kejutan |
| Lot | Kalkulator lot untuk forex, komoditas, dan kripto, dengan mode rilis berita dan TP bertahap |
| Rencana | Rencana sebelum news: konteks, skenario, dan checklist aturan |
| Jurnal | Catatan trade, statistik, kurva hasil, hasil per news, ekspor/impor cadangan |

Semua data jurnal dan rencana hanya tersimpan di browser perangkat masing-masing, tidak di repo ini. Rutinlah menekan **Ekspor cadangan (JSON)** di halaman Jurnal.

## Menayangkan di GitHub Pages
1. Buka repo di GitHub → **Settings → Pages**.
2. Di **Build and deployment**, pilih **Deploy from a branch**, branch `main`, folder `/ (root)`, lalu **Save**.
3. Tunggu 1–2 menit. Alamatnya akan berbentuk `https://NAMA-AKUN.github.io/NAMA-REPO/`.

GitHub Pages gratis hanya untuk repo **public**. Kode aplikasinya jadi bisa dilihat orang, tapi data trading Anda tidak ikut, karena tersimpan di HP Anda.

## Memasang di HP
- **Android (Chrome):** buka alamatnya → menu ⋮ → **Tambahkan ke layar utama / Instal aplikasi**.
- **iPhone (Safari):** buka alamatnya → tombol Bagikan → **Tambah ke Layar Utama**.

## Memperbarui aplikasi
Setelah mengubah file, naikkan versi di baris pertama `sw.js` (misalnya `meja-riset-v1` menjadi `meja-riset-v2`), lalu push. Buka aplikasi dua kali agar HP mengambil versi baru.

## Kalkulator lot di MT5 (`mt5/MejaRisetLot.mq5`)
1. MT5 → **File → Open Data Folder** → masuk ke `MQL5/Experts/`, lalu salin `MejaRisetLot.mq5` ke sana.
2. Buka **MetaEditor** (F4), buka file itu, lalu tekan **Compile** (F7).
3. Di MT5, Navigator → Expert Advisors → seret **MejaRisetLot** ke chart. Centang **Allow Algo Trading** bila ingin tombol order berfungsi.
4. Tarik garis merah (SL) dan hijau (TP). Arah ditentukan oleh posisi SL: di bawah harga = BUY, di atas = SELL. Lot, risiko, R:R, dan margin dihitung langsung memakai spesifikasi broker.
5. Tombol BUY/SELL selalu meminta konfirmasi sebelum mengirim order. Saat news, naikkan **Cadangan slippage SL** di pengaturan EA.

Coba dulu di akun demo.

Materi belajar dan alat bantu pribadi, bukan saran finansial.
