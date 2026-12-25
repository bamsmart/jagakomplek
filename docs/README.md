# Aset proyek Aplikasi Komplek

Disalin dari artifact proyek pada 7 Des 2026.

- `rancangan/Rancangan-Aplikasi-Komplek.md` : dokumen rancangan (fitur, alur, aturan iuran, satpam, keuangan, keamanan). Diperbarui 20 Des 2026 (migrasi `0001`–`0125`, lokalisasi 5 bahasa, & sanitasi kode) dan isinya sama dengan bagian *Rancangan aplikasi* di README utama.
  Sumber: https://claude.ai/artifact/8t52MRBfANQrhb6a7NNQQE
- `desain/screens/*.dc.html` : 98 layar desain UI. Awalan nama file:
  - `P..` web admin pengurus (31 layar)
  - `S..` aplikasi satpam (19 layar)
  - `W..` aplikasi warga (42 layar)
  - `Main`, `Admin`, `Satpam`, `Tagihan`, `Bayar`, `Kas` : layar utama / komponen bersama
- `desain/canvas.json` : susunan kanvas desain (urutan dan posisi layar).
  Sumber: https://claude.ai/artifact/RDVCHw7L7LzAXubPKN51j8

Catatan: file `.dc.html` adalah format kanvas desain Claude. Bisa dibuka di browser untuk
melihat markup dan teksnya, tapi tampilan lengkapnya paling pas dilihat di link artifact di atas.

Dokumen rencana kerja & status teknis:

- `tasklist.md` : daftar tugas teknis tunggal, temuan audit, edge case, dan matriks cakupan use case.
- `status-sinkron-server.md` : inventaris aksi `KomplekRepository` & UI yang sudah tersimpan di server vs masih lokal.
- `tasklist-golive-supabase-firebase.md` : langkah provisioning, Firebase Auth/FCM, CI/CD, uji pilot, & Play Store.
- `tasklist-security-abuse.md` : 31 celah penyalahgunaan (warga, satpam, pengurus, orang luar) beserta perbaikan dan cara uji, diurutkan dari yang paling kritis, dengan status migrasi dan PR per celah.
- `panduan-penerapan-keamanan.md` : urutan PR dan migrasi perbaikan keamanan, fungsi server yang dipasang ulang, nama secret, jadwal pg_cron, pengaturan konsol (termasuk App Check), dan dampak ke pengguna.
- `usecase/Onboarding.md` : satu rujukan untuk semua alur onboarding (komplek baru, undangan dan persetujuan pengurus, warga dan penyewa, mengeluarkan warga, satpam, HP Pos, hapus akun), diagram status, kode error, dan celah yang belum ditutup.
- `usecase/Pergantian_pengurus.md` : use case serah terima jabatan pengurus (Tahap 1–5) dan status pembangunannya.
- `usecase/Migrasi_komplek_dan_tunggakan_lama.md` : use case migrasi komplek lama, tunggakan periode sebelumnya (termasuk bulan bolong-bolong & bayar di muka), matriks tahunan read-only, dan sanggahan data awal (draft review).
- `usecase/Catat_iuran_oleh_pengurus.md` : use case mode "pengurus dulu" & pencatatan iuran transfer via WhatsApp (input jumlah, bulan, rekening tujuan, dan foto bukti oleh pengurus hingga tampil lunas beserta bukti di menu warga, draft review).
- `usecase/Absen_satpam.md` : use case absen satpam lengkap: masuk shift di HP Pos dan HP pribadi, titik lokasi absen, izin sekali pakai, akhiri shift, pencegahan kecurangan, kode error, dan batasannya.
- `tasklist-migrasi-tunggakan-lama.md` : tasklist implementasi terpisah (`ML-01`–`ML-26`) lengkap dengan target file, dependensi, dan kriteria penerimaan untuk `usecase/Migrasi_komplek_dan_tunggakan_lama.md`.
- `tasklist-catat-iuran-pengurus.md` : tasklist implementasi terpisah (`CI-01`–`CI-18`) lengkap dengan target file, dependensi, dan kriteria penerimaan untuk `usecase/Catat_iuran_oleh_pengurus.md`.
- `panduan-rilis-otomatis.md` : rilis Android lewat tag ke Firebase App Distribution (beta) dan Google Play internal testing.
- `panduan-reset-staging.md` : cara mengosongkan data staging untuk uji ulang.
- `tasklist-next.md`, `tasklist-edgecase-advance.md` : tugas berikutnya dan edge case lanjutan.
- `panduan-tahap0-akun.md` : panduan menyiapkan akun server bersama.
- `panduan-secrets-dan-konfigurasi.md` : rujukan tunggal seluruh secret, token, Vault, GitHub Secrets/Variables, dan `.env` (dapat nilainya dari mana & ditaruh di mana).
- `panduan-uji-hp-fisik.md` : skenario uji onboarding di HP sungguhan (buat komplek, undangan, HP pos, satpam, kesiapan, warga), termasuk kasus tepi per use case.
- `skenario-uat-dan-golive.md` : skenario test & UAT end-to-end (Pengurus, Warga, Satpam), panduan reset database (`scripts/reset_testing.sh`), uji portrait/landscape/PWA, dan checklist Go-Live.
- `upgrade-flutter.md` : panduan rencana upgrade ke Flutter 3.50+.
- `kebijakan-privasi-dan-hapus-akun.md` : draf kebijakan privasi, Google Play Data Safety, & hapus akun.
