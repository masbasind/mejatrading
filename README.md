# Meja Riset

Aplikasi riset trading pribadi. Bentuknya PWA, jadi bisa dipasang di layar utama HP dan dipakai tanpa internet.

| Halaman | Isi |
|---|---|
| Peta | 11 rilis data ekonomi AS, faktor penggeraknya, reaksi pasar, dan kalkulator kejutan |
| Lot | Kalkulator lot untuk forex, komoditas, dan kripto, dengan mode rilis berita dan TP bertahap |
| Sentimen | Barometer sentimen ritel, COT, ETF, Fed, DXY, yield riil |
| Rencana | Rencana sebelum news: konteks, skenario, dan checklist aturan |
| Alarm | Penyusun alarm BUY/SELL untuk EA MejaRisetAlarm (Telegram) |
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

## Alarm Telegram (`mt5/MejaRisetAlarm.mq5`)
EA ini hanya mengirim pesan; tidak membuka posisi. MT5 harus tetap menyala (komputer atau VPS).
1. Buat bot lewat **@BotFather** (`/newbot`), simpan token. Buka bot dan tekan **Start**.
2. Cari Chat ID di halaman **Alarm** aplikasi (tombol *Cari Chat ID saya*).
3. MT5 → **Tools → Options → Expert Advisors** → centang **Allow WebRequest for listed URL** → tambahkan `https://api.telegram.org`.
4. Salin `MejaRisetAlarm.mq5` ke `MQL5/Experts/`, compile di MetaEditor, seret ke chart emas, isi Token dan Chat ID.
5. Susun alarm di halaman **Alarm**, salin perintah `/tambah ...`, kirim ke bot. Ketik `/bantuan` di bot untuk semua perintah.

Format aturan: `nama | BUY/SELL/INFO | TF | syarat & syarat | entry | SL | TP | catatan`.
Syarat: `bid>=3704`, `close<3640`, `close>>3668` (memotong naik), `rsi14<30`, `ema9>>ema21`, `close>ema50`, `atr14>5`, `news:retail control>=0.6`, `surp:retail control>=0.2` (rilis dikurangi konsensus).
Tanpa diminta, EA juga mengirim pengingat sebelum news AS penting dan hasil rilisnya (aktual, konsensus, revisi bulan lalu).

Materi belajar dan alat bantu pribadi, bukan saran finansial.
