# Rencana Test Case & Tes Otomatis (disiapkan, dijalankan menjelang rilis)

Status: DISIMPAN. Dikerjakan setelah fitur stabil / menjelang rilis (arahan Bams, 10 Des 2026).

## Kondisi per 10 Des 2026
- Sekitar 265 tes (unit, widget, onboarding tahap 1-6) di `test/`, plus pgTAP SQL di `supabase/tests` (jalan di CI).
- Tes belum dipetakan ke use case di `docs/rancangan/Rancangan-Aplikasi-Komplek.md`.
- Mode demo (`KomplekRepository.createPilotDemo()`, data di memori) memungkinkan aplikasi utuh dijalankan di CI dan diketuk seperti pengguna, tanpa HP dan tanpa server.

## Tasklist
1. Dokumen test case `docs/testing/test-case.md`: semua use case per peran (Warga, Satpam, Pengurus), lintas peran, sistem, dan bab "Edge case dan penanganannya". Tiap kasus: ID (TC-WRG-xxx, TC-SAT-xxx, TC-PGR-xxx, TC-LNT-xxx, TC-SYS-xxx), rujukan bab rancangan, prasyarat, langkah, hasil diharapkan, prioritas, status otomatis/manual.
2. Matriks cakupan: use case ke file tes; tandai yang sudah tertutup tes lama dan yang belum.
3. Tes skenario otomatis `test/scenarios/{warga,satpam,pengurus,lintas_peran}`: JagaKomplekApp + repo demo + jam palsu, mengetuk tombol per alur (mis. warga upload bukti -> pengurus verifikasi -> warga lunas; satpam masuk shift & patroli -> warga lihat -> gaji dengan bonus/potongan). Jalan di CI via `flutter test`.
4. Versi `integration_test/` dari skenario yang sama untuk emulator/Chrome/HP. Hanya disiapkan; tidak dijalankan di HP tanpa izin Bams.
5. Tes backend pgTAP untuk RPC penting yang belum tertutup (verifikasi iuran, shift, gaji).
6. Penjaga cakupan di CI: skrip yang gagal bila test case berstatus "otomatis" tidak punya tes ber-ID sama.
7. Review berkala: tiap PR fitur memperbarui dokumen; opsional jadwal mingguan cek selisih rancangan-dokumen-tes lalu buka PR.

## Catatan saat mulai
- Rebase ke main terbaru; pastikan perombakan onboarding (PR 19) sudah merge; skenario onboarding dikerjakan paling akhir.
- Jangan ubah dokumen rancangan; semua lewat PR, tidak di-merge sendiri.
