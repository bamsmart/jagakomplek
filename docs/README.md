# Aset proyek Aplikasi Komplek

Disalin dari artifact proyek pada 7 Des 2026.

- `rancangan/Rancangan-Aplikasi-Komplek.md` : dokumen rancangan (fitur, alur, aturan iuran, satpam, keuangan).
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

Dokumen rencana kerja:

- `tasklist.txt` : peta jalan Tahap 0-11.
- `tasklist-prioritas.txt` : hasil audit (P0-P3).
- `tasklist-golive-supabase-firebase.md` : langkah dari mode demo ke aplikasi nyata
  (Supabase, login Firebase Auth, notifikasi FCM, foto, CI/CD, Play Store), lengkap
  dengan urutan, estimasi, tugas yang butuh Bams, dan kriteria selesai.
- `panduan-tahap0-akun.md` : panduan menyiapkan akun server bersama.
- `panduan-uji-hp-fisik.md` : skenario uji onboarding di HP sungguhan (buat komplek,
  undangan, HP pos, satpam, kesiapan, warga), termasuk kasus tepi per use case.
