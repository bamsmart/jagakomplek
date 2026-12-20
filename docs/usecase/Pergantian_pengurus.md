# Pergantian Pengurus (Serah Terima Jabatan)

> Analisis fitur, customer story, use case, dan tasklist implementasi untuk menyerahkan jabatan pengurus ke warga lain.
> Dokumen ini dibangun di atas yang sudah ada: tabel `committee_terms`, `committee_handovers` (0045), pagar F-11 (0068), undangan pengurus (0018/0058), layar P23 Pengurus dan P24 Serah terima, serta bagian **Jangka panjang dan pergantian pengurus** di `docs/rancangan/Rancangan-Aplikasi-Komplek.md`.


> **Status 20 Des 2026.** Sudah dibangun di PR #45 (migrasi `0078`): Tahap 1 sampai 3 dan Tahap 5. **Belum dibuat:** Tahap 4 (serah terima paksa untuk pengurus yang tidak bisa dihubungi; kolom `is_forced` sudah ada di tabel), sehingga komplek yang sudah tidak punya ketua belum bisa mendapat ketua baru lewat aplikasi. Juga belum: snapshot sinkron serah terima, realtime `committee_terms`, tombol di baris P23, entri "Perlu tindakan", dan laporan serah terima di W21/W22.
>
> Aturan yang berubah sesudah dokumen ini ditulis: undangan pengurus berlaku 10 menit, sekali pakai, nomor WhatsApp opsional sejak `0123` (cukup salin/bagikan link), dan harus disetujui pengurus inti lain dalam 24 jam (AB-01, `0079`, `0118`, `0123`); satu rumah satu pengurus untuk undangan baru dengan kartu peringatan rumah ganda (`0118`, `0120`); memberhentikan pengurus butuh penyetuju yang sudah menjabat 30 hari, dan memberhentikan ketua butuh 2 penyetuju plus masa tunggu 48 jam (AB-21, `0105`); hapus akun ikut aturan berhenti jadi pengurus (AB-29, `0085`); batas selisih saldo serah terima paling banyak Rp100.000 dan tidak bisa dinaikkan selama serah terima berjalan (AB-30, `0084`). Rinciannya ada di bagian *Jangka panjang dan pergantian pengurus* dan *Keamanan dan pembatasan penyalahgunaan* di dokumen rancangan.

---

## 1. Ringkasan

Pengurus komplek berganti secara rutin (akhir periode) atau mendadak (pindah rumah, sakit, mundur). Saat ini aplikasi hanya **mencatat** serah terima sebagai berita acara; jabatan, hak akses, dan rekening **tidak ikut berpindah**. Akibatnya pengurus baru tetap harus diundang lewat link terpisah, pengurus lama tetap memegang akses sampai ada yang memberhentikannya, dan jabatan **Ketua tidak bisa diserahkan sama sekali** karena link undangan menolak jabatan ketua.

Fitur ini menjadikan serah terima satu alur utuh:

1. Pengurus lama memilih **warga terdaftar** sebagai penerus untuk **satu jabatan tertentu**.
2. Penerus **menerima atau menolak** di aplikasinya sendiri.
3. Bila jabatan memegang uang (rekening atau kas tunai), saldo dipindahkan dan **dikonfirmasi penerus** sesuai mutasi.
4. Saat selesai, server **secara atomik** mengakhiri masa jabatan lama, membuka masa jabatan baru, memindahkan rekening, mencatat audit log, dan mengumumkan ke warga.

---

## 2. Kondisi saat ini (temuan di kode)

| Area | Yang sudah ada | Celah |
| --- | --- | --- |
| Jabatan | `committee_terms` (user, role, `start_date`, `end_date`, `is_active`). Realtime & delta sync sudah memuat tabel ini (0030, 0066). | Tidak ada RPC yang memindahkan satu jabatan dari orang A ke B. `app.end_committee_terms` mengakhiri **semua** jabatan seseorang, bukan satu jabatan. |
| Undangan pengurus | `create_committee_invite` (0058) dan `accept_committee_invite` (0018): link sekali pakai, 7 hari. | Jabatan `ketua` **ditolak** (`INVALID_ROLE`), jadi ketua tidak bisa diganti. Undangan tidak mengakhiri jabatan pengurus lama. |
| Serah terima | `committee_handovers` + `initiate_committee_handover` / `complete_committee_handover` (0045, diperketat 0068: yang menyerahkan tidak boleh konfirmasi sendiri bila ada pengurus lain). | Penerus berupa **teks bebas** (`to_officer_name`); di UI `toOfficerUserId` diisi konstanta `'user_new_officer'`. Selesai = hanya `completed_at`; jabatan, rekening, dan akses tidak berubah. Penerus tidak pernah dimintai persetujuan. `HANDOVER_IN_PROGRESS` memblokir seluruh komplek, padahal dua jabatan bisa berganti bersamaan. `position_label` teks bebas, bukan `committee_roles.code`. |
| Saldo | `account_transfers` + `create_account_transfer` (0044/0054, ada cek saldo), `deactivate_bank_account`. | Tidak dikaitkan ke serah terima; `verified_balance_idr` di klien diambil dari jumlah **semua** rekening, bukan rekening milik pengurus yang menyerahkan. |
| Pagar F-11 | `request_committee_removal` + persetujuan pengurus kedua (7 hari), `resign_from_committee` menolak `LAST_COMMITTEE`. | Belum ada "serah terima paksa" untuk pengurus yang menghilang sambil memegang uang (disebut di rancangan, belum dibuat). |
| UI | P23 (daftar pengurus, tombol "Mulai serah terima"), P24 (5 langkah, tabel rekening: saldo aplikasi / diterima / selisih). Implementasi Flutter ada di `admin_governance_setup_views.dart` sebagai satu kartu sederhana. | Belum ada pemilih warga, kotak masuk penerus, langkah pemindahan saldo, laporan serah terima, maupun pengumuman ke warga. |
| Tabel lama | `handovers` (0001) tidak dipakai. | Perlu diputuskan: dibuang atau dibiarkan. Rekomendasi: dibiarkan, ditandai usang di dokumen. |

---

## 3. Analisis

### 3.1 Aktor

| Aktor | Peran di alur |
| --- | --- |
| **Pengurus lama** (pemegang jabatan) | Memulai serah terima jabatannya sendiri, memindahkan saldo, menjelaskan selisih. |
| **Penerus** (warga terdaftar di komplek yang sama) | Menerima/menolak, mendaftarkan rekening baru bila perlu, mengonfirmasi saldo diterima. |
| **Pengurus lain** (eksekutif aktif) | Menyetujui serah terima paksa, menjadi saksi, bisa memulai serah terima atas nama pengurus yang mundur/menghilang. |
| **Pemeriksa kas** | Membaca laporan serah terima; tidak ikut menyetujui operasional. |
| **Warga** | Menerima pengumuman dan laporan serah terima; melihat rekening tujuan yang baru. |
| **Server (Supabase)** | Sumber kebenaran: validasi, perpindahan jabatan atomik, audit log, notifikasi. |

### 3.2 Prinsip & keputusan desain (rekomendasi)

1. **Satu serah terima = satu jabatan.** Orang yang merangkap (misal Bendahara + Sekretaris) membuat dua serah terima. Ini membuat aturan rekening dan riwayat lebih jelas.
2. **Penerus wajib warga terdaftar** di komplek yang sama: `users.is_active`, `is_approved`, punya `house_members` aktif (atau pendaftaran rumah masih menunggu, sama seperti undangan pengurus). Bukan satpam, bukan diri sendiri, belum memegang jabatan yang sama.
3. **Penerus harus setuju.** Tidak ada jabatan yang "ditempelkan" ke orang tanpa persetujuannya. Batas waktu 7 hari, sama dengan undangan dan usulan pemberhentian.
4. **Warga yang belum punya akun** tidak bisa dipilih langsung; pengurus memakai link undangan pengurus yang sudah ada, lalu melanjutkan serah terima setelah orang itu terdaftar. (Ketua diizinkan lewat serah terima, bukan lewat link, supaya link bocor tidak bisa menghasilkan ketua.)
5. **Pemeriksa kas tetap independen.** Penerus jabatan eksekutif yang sedang menjadi pemeriksa kas harus melepas jabatan pemeriksa kas (diakhiri otomatis saat serah terima selesai, dengan peringatan di layar). Sebaliknya, pengurus eksekutif tidak boleh menerima jabatan pemeriksa kas.
6. **Perpindahan jabatan atomik di server** dalam satu transaksi: akhiri `committee_terms` lama untuk role itu saja, buat `committee_terms` baru untuk penerus (`start_date` = hari ini WIB, `end_date` = sisa periode lama; lihat Keputusan K1), pindahkan rekening, tulis audit log, kirim notifikasi.
7. **Jabatan pemegang uang wajib beres saldo dulu.** Bila pengurus lama memegang rekening aktif atau kas tunai, serah terima baru bisa selesai setelah: transfer antar rekening tercatat dengan bukti, penerus mengonfirmasi saldo diterima, dan selisih (bila ada) dijelaskan pengurus lama.
8. **Pagar F-11 tetap berlaku:** yang menyerahkan tidak bisa mengonfirmasi sendiri; komplek tidak boleh kehilangan pengurus pengelola terakhir; ketua tidak boleh kosong.
9. **Server-only.** Serah terima butuh koneksi; tidak masuk antrean offline. Mode demo memakai implementasi lokal `KomplekRepository` dengan aturan yang sama.
10. **Transparan ke warga.** Saat selesai, laporan serah terima (saldo per rekening, selisih, pekerjaan menggantung) dibagikan sebagai pengumuman.

### 3.3 Status serah terima (state machine)

```
            ┌──────────── batal (pengurus lama / pengurus lain) ───────────┐
            │                                                               ▼
[menunggu_penerus] ──tolak──► [ditolak]                                [dibatalkan]
      │ terima                                                             ▲
      ▼                                                                    │
[diterima] ── jabatan tanpa uang ───────────────────────────► [selesai]    │
      │ jabatan pemegang uang                                    ▲         │
      ▼                                                          │         │
[menunggu_saldo] ──transfer dicatat──► [menunggu_konfirmasi_saldo]         │
                                            │ saldo sama ─────────┘        │
                                            │ ada selisih                  │
                                            ▼                              │
                                     [menunggu_penjelasan] ──dijelaskan──► [selesai]

menunggu_penerus lewat 7 hari ──► [kedaluwarsa]
serah terima paksa (disetujui pengurus kedua) ──► [selesai_paksa] + dana tertahan
```

Kolom `status` baru menggantikan arti `incoming_confirmed`/`completed_at` (keduanya tetap diisi supaya klien lama tidak rusak).

### 3.4 Aturan bisnis & kode error

| Kode | Kapan |
| --- | --- |
| `FORBIDDEN` | Pemanggil bukan pemegang jabatan yang diserahkan dan bukan pengurus eksekutif yang berwenang. |
| `INVALID_ROLE` | Kode jabatan tidak dikenal atau pemanggil tidak memegang jabatan itu. |
| `INVALID_SUCCESSOR` | Penerus = diri sendiri, satpam, akun nonaktif, beda komplek, atau belum disetujui. |
| `ALREADY_HOLDS_ROLE` | Penerus sudah memegang jabatan yang sama. |
| `AUDITOR_CONFLICT` | Pengurus eksekutif diserahi jabatan pemeriksa kas. |
| `HANDOVER_IN_PROGRESS` | Sudah ada serah terima aktif **untuk jabatan yang sama dari orang yang sama** (bukan seluruh komplek lagi). |
| `SAME_OFFICER` | Yang menyerahkan mencoba menyelesaikan sendiri padahal ada pengurus lain (sudah ada di 0068). |
| `BALANCE_NOT_SETTLED` | Mencoba menyelesaikan jabatan pemegang uang sebelum saldo dikonfirmasi. |
| `VARIANCE_UNEXPLAINED` | Ada selisih saldo di atas Rp10.000 tanpa penjelasan (selisih ≤ Rp10.000 dicatat otomatis sebagai biaya bank, Keputusan K5). |
| `HANDOVER_EXPIRED` | Penerus menjawab setelah 7 hari. |
| `LAST_KETUA` | Aksi yang membuat komplek tanpa ketua (misal ketua mundur tanpa penerus). |

### 3.5 Perubahan data

- `committee_handovers` ditambah: `role_code TEXT` (FK logis ke `committee_roles.code`), `status TEXT`, `to_user_id` jadi wajib untuk serah terima baru, `initiated_by UUID` (bisa beda dari `from_user_id` untuk serah terima paksa), `term_end_date DATE` (diisi otomatis = akhir periode lama), `report_snapshot JSONB`, `account_transfer_ids UUID[]` atau tabel anak `committee_handover_accounts` (rekening lama, rekening baru, saldo aplikasi, saldo diterima, selisih, penjelasan), `responded_at`, `expires_at` (default +7 hari), `cancelled_by`, `cancel_reason`, `is_forced BOOLEAN`, `updated_at` (ikut delta sync).
- Index unik parsial: satu serah terima aktif per `(complex_id, from_user_id, role_code)`.
- RLS baca: pengurus komplek (sudah ada) **ditambah** penerus boleh membaca baris yang `to_user_id`-nya dirinya. Tulis hanya lewat RPC `SECURITY DEFINER`.
- Helper baru `app.end_committee_term(p_complex_id, p_user_id, p_role_code)` untuk mengakhiri satu jabatan.

### 3.6 RPC baru / diubah

| RPC | Fungsi |
| --- | --- |
| `list_handover_candidates(p_role_code)` | Daftar warga yang sah menjadi penerus (nama, rumah, jabatan saat ini, tanda konflik pemeriksa kas). |
| `initiate_committee_handover_v2(p_role_code, p_to_user_id, p_note)` | Membuat serah terima `menunggu_penerus`, menyusun `report_snapshot`, mendaftar rekening milik pengurus lama, notifikasi ke penerus. Versi lama tetap ada untuk kompatibilitas tetapi ditandai usang. |
| `respond_committee_handover(p_handover_id, p_accept, p_reason)` | Penerus menerima/menolak. |
| `record_handover_balance_transfer(p_handover_id, p_from_account_id, p_to_account_id, p_amount_idr, p_proof_path)` | Memanggil logika `create_account_transfer`, mengaitkan ke serah terima. |
| `confirm_handover_balance(p_handover_id, p_account_id, p_received_idr)` | Penerus mengonfirmasi saldo diterima per rekening; selisih tercatat. |
| `explain_handover_variance(p_handover_id, p_account_id, p_note)` | Pengurus lama menjelaskan selisih. |
| `complete_committee_handover(p_handover_id)` | Diubah: validasi status, lalu perpindahan jabatan atomik + rekening + audit + pengumuman. |
| `cancel_committee_handover(p_handover_id, p_reason)` | Pengurus lama atau pengurus lain membatalkan sebelum selesai. |
| `request_forced_handover(p_from_user_id, p_role_code, p_to_user_id, p_reason)` + persetujuan pengurus kedua | Serah terima paksa; memakai pola `committee_removal_requests` (pengusul ≠ penyetuju ≠ target, 7 hari). Saldo yang belum dipindahkan dicatat sebagai **dana tertahan**. |
| `list_my_handovers()` | Serah terima yang melibatkan saya (sebagai penerus atau yang menyerahkan) beserta langkah berikutnya. |

### 3.7 Laporan serah terima (`report_snapshot`)

Dibuat saat serah terima dimulai dan diperbarui saat selesai:

- Saldo per rekening yang dipegang pengurus lama (saldo aplikasi).
- Pembayaran warga yang menunggu verifikasi ke rekening tersebut.
- Pengeluaran yang belum disetujui, kasbon satpam yang belum diputus.
- Keluhan terbuka yang ditugaskan ke pengurus lama.
- Progres iuran tambahan, jumlah rumah menunggak.
- Rekonsiliasi terakhir dan selisih yang belum dijelaskan.

### 3.8 Dampak ke bagian lain aplikasi

- **Sesi & mode pengurus:** perubahan `committee_terms` sudah tersiar lewat realtime. Klien perlu memastikan pengurus lama langsung kehilangan mode pengurus (kembali ke mode warga) dan penerus langsung mendapat mode pengurus tanpa keluar-masuk.
- **Rekening tujuan warga (W07 Upload bukti, Bayar):** rekening lama dinonaktifkan untuk pembayaran baru; pembayaran yang sudah dikirim ke rekening lama tetap bisa diverifikasi oleh pengurus mana pun.
- **Verifikasi tertunda:** tidak ada yang hilang karena semua pengurus eksekutif setara (F-11); laporan hanya menandai.
- **Apresiasi pengurus:** pengurus lama tetap mendapat bagian bulan-bulan yang syaratnya terpenuhi, dihitung setelah serah terima selesai (sesuai rancangan). Di luar cakupan tahap ini.
- **Audit log:** setiap langkah tercatat (`module = 'pengurus'`).
- **Riwayat:** nama pengurus lama tetap tampil di riwayat persetujuan, tidak diubah.

---

## 4. Customer story

**CS-01 — Bendahara akhir periode.**
Sebagai **Rina, bendahara** yang masa jabatannya selesai, saya ingin menyerahkan jabatan bendahara ke **Dewi** lengkap dengan saldo BCA dan kas tunai, supaya warga tahu uang komplek berpindah dengan benar dan saya tidak lagi dimintai pertanggungjawaban setelah serah terima.

**CS-02 — Penerus menerima jabatan.**
Sebagai **Dewi, warga**, saya ingin melihat dulu jabatan apa yang ditawarkan, berapa saldo yang akan saya terima, dan pekerjaan apa yang masih menggantung sebelum saya menekan "Terima", supaya saya tidak menanggung masalah lama tanpa tahu.

**CS-03 — Menolak tawaran.**
Sebagai **warga yang ditunjuk**, saya ingin bisa menolak dengan sopan dan memberi alasan, supaya pengurus bisa mencari orang lain tanpa harus menunggu tujuh hari.

**CS-04 — Pergantian ketua.**
Sebagai **Hendra, ketua lama**, saya ingin menyerahkan jabatan ketua ke ketua terpilih hasil rapat warga, supaya komplek tidak pernah kosong ketua dan saya tetap bisa memakai aplikasi sebagai warga biasa.

**CS-05 — Jabatan tanpa uang.**
Sebagai **koordinator keamanan** yang pindah rumah, saya ingin menyerahkan jabatan ke tetangga dengan cepat (cukup pilih, dia terima, selesai), tanpa langkah saldo yang tidak relevan.

**CS-06 — Pengurus menghilang.**
Sebagai **ketua**, saya ingin bisa menjalankan serah terima paksa untuk bendahara yang tidak bisa dihubungi, dengan persetujuan pengurus kedua, supaya rekening tujuan warga segera diganti dan saldo yang belum kembali tercatat jelas sebagai dana tertahan.

**CS-07 — Warga ingin transparansi.**
Sebagai **warga**, saya ingin mendapat pengumuman bahwa bendahara berganti beserta ringkasan saldo dan selisihnya, dan saat membayar iuran saya otomatis melihat rekening yang baru.

**CS-08 — Pemeriksa kas.**
Sebagai **pemeriksa kas**, saya ingin membaca laporan setiap serah terima, termasuk selisih dan penjelasannya, supaya saya bisa memeriksanya saat audit tahunan.

**CS-09 — Salah pilih orang.**
Sebagai **pengurus yang memulai serah terima**, saya ingin bisa membatalkan selama penerus belum menerima, supaya salah ketik atau perubahan keputusan rapat tidak merusak data.

---

## 5. Use case

### UC-01 Memulai serah terima jabatan

| | |
| --- | --- |
| **Aktor utama** | Pengurus lama (pemegang jabatan) |
| **Prasyarat** | Online; pemanggil memegang jabatan aktif `role_code`; tidak ada serah terima aktif untuk jabatan & orang yang sama. |
| **Pemicu** | P23 → baris jabatan saya → **Serahkan jabatan**. |
| **Pascakondisi** | Baris `committee_handovers` status `menunggu_penerus`, `report_snapshot` terisi, penerus mendapat notifikasi, audit log tercatat. |

**Alur utama**
1. Pengurus membuka P23 dan menekan **Serahkan jabatan** pada jabatannya.
2. Aplikasi menampilkan daftar calon penerus (`list_handover_candidates`), bisa dicari nama/rumah.
3. Pengurus memilih penerus dan mengisi catatan opsional. Periode penerus otomatis melanjutkan sisa periode lama (K1).
4. Aplikasi menampilkan ringkasan laporan serah terima (saldo rekening yang dipegang, pekerjaan menggantung).
5. Pengurus menekan **Kirim ke penerus**.
6. Server memvalidasi, menyimpan, dan mengirim notifikasi push + notifikasi di aplikasi ke penerus.
7. Aplikasi menampilkan status "Menunggu jawaban Dewi, berlaku sampai 23 Des 2026".

**Alur alternatif**
- 2a. Calon penerus belum punya akun → aplikasi menawarkan **Kirim link undangan warga** atau link pengurus (bukan ketua); serah terima dilanjutkan setelah orang itu terdaftar.
- 3a. Penerus sedang pemeriksa kas dan jabatan yang diserahkan eksekutif → peringatan "Jabatan pemeriksa kas Pak Agus akan berakhir saat serah terima selesai."

**Pengecualian**
- `INVALID_SUCCESSOR`, `ALREADY_HOLDS_ROLE`, `AUDITOR_CONFLICT`, `HANDOVER_IN_PROGRESS` → pesan sesuai §3.4, form tidak direset.
- Offline → tombol nonaktif dengan teks "Butuh internet".

### UC-02 Penerus menanggapi tawaran

| | |
| --- | --- |
| **Aktor utama** | Penerus |
| **Prasyarat** | Ada serah terima `menunggu_penerus` dengan `to_user_id` = saya, belum kedaluwarsa. |
| **Pemicu** | Notifikasi, atau kartu "Tawaran jabatan" di Beranda/W06. |
| **Pascakondisi** | Status `diterima` (atau `ditolak`); pengurus lama dan pengurus lain diberi tahu. |

**Alur utama**
1. Penerus membuka kartu tawaran: jabatan, dari siapa, periode, ringkasan laporan.
2. Penerus menekan **Terima jabatan** dan mengonfirmasi.
3. Server mengubah status ke `diterima`.
4. Bila jabatan **tidak** memegang uang → lanjut otomatis ke UC-05 (selesai) karena persetujuan penerus memenuhi syarat "bukan yang menyerahkan".
5. Bila jabatan memegang uang → status `menunggu_saldo`; penerus diminta menambahkan rekening baru (memakai `upsert_bank_account` yang ada) bila belum punya.

**Alur alternatif**
- 2a. **Tolak** + alasan (opsional, maks 300 huruf) → status `ditolak`; pengurus lama diberi tahu dan bisa memulai ulang dengan orang lain.
- 2b. Lewat 7 hari → status `kedaluwarsa` (dijalankan saat daftar dibaca, pola `expire_committee_removals`).

### UC-03 Memindahkan saldo rekening

| | |
| --- | --- |
| **Aktor utama** | Pengurus lama |
| **Prasyarat** | Status `menunggu_saldo`; penerus sudah punya rekening tujuan aktif. |
| **Pascakondisi** | `account_transfers` tercatat dengan bukti; status `menunggu_konfirmasi_saldo`. |

**Alur utama**
1. Pengurus lama melihat tabel P24: rekening lama → rekening baru, saldo aplikasi.
2. Untuk tiap rekening, ia mentransfer di bank, lalu mengunggah bukti dan nominal.
3. Server mencatat transfer antar rekening (bukan pemasukan/pengeluaran), mengecek saldo cukup.
4. Penerus mendapat notifikasi untuk mengonfirmasi.

**Alur alternatif**
- 2a. **Kas tunai**: tidak ada bukti transfer; diganti foto berita acara hitung fisik. Pemegang kas tunai pada `bank_accounts.is_cash_register` dipindah ke penerus.
- 2b. Saldo rekening Rp0 → langkah dilewati otomatis.

### UC-04 Penerus mengonfirmasi saldo diterima

| | |
| --- | --- |
| **Aktor utama** | Penerus |
| **Prasyarat** | Transfer sudah dicatat. |
| **Pascakondisi** | Saldo diterima tercatat per rekening; bila sama → siap selesai, bila beda → `menunggu_penjelasan`. |

**Alur utama**
1. Penerus mengecek mutasi rekeningnya, mengisi nominal yang diterima.
2. Server menghitung selisih = saldo aplikasi − diterima.
3. Selisih 0 → lanjut UC-05.

**Alur alternatif**
- 3a. Selisih 1 s.d. Rp10.000 → dicatat otomatis sebagai pengeluaran kategori **biaya bank** dengan catatan "selisih serah terima", lalu lanjut UC-05 (K5).
- 3b. Selisih > Rp10.000 atau saldo diterima lebih besar → pengurus lama wajib mengisi penjelasan (UC-04b), lalu penerus menekan **Selesaikan**. Selisih tampil di laporan warga.

### UC-05 Menyelesaikan serah terima

| | |
| --- | --- |
| **Aktor utama** | Penerus (atau pengurus lain bila penerus tidak bisa) |
| **Prasyarat** | Status `diterima` (jabatan tanpa uang) atau saldo beres; pemanggil bukan yang menyerahkan bila ada pengurus lain. |
| **Pascakondisi** | Dalam satu transaksi: jabatan lama berakhir, jabatan baru aktif, rekening lama nonaktif untuk pembayaran baru, `holder_user_id` kas tunai pindah, audit log, notifikasi ke pengurus, pengumuman ke warga, status `selesai`. |

**Alur utama**
1. Penerus menekan **Selesaikan serah terima**.
2. Server memvalidasi status, mengunci baris (`FOR UPDATE`), menjalankan perpindahan.
3. Aplikasi penerus langsung menampilkan mode pengurus; aplikasi pengurus lama kembali ke mode warga bila ia tidak punya jabatan lain.
4. Warga otomatis menerima pengumuman (tanpa tombol "Bagikan", K4) "Bendahara berganti: Rina → Dewi" beserta tautan laporan.

**Pengecualian**
- `SAME_OFFICER`, `BALANCE_NOT_SETTLED`, `VARIANCE_UNEXPLAINED`.
- Jabatan ketua: bila ketua lama juga satu-satunya pengurus eksekutif, ia boleh menyelesaikan setelah penerus menerima (persetujuan penerus sudah dua pihak).

### UC-06 Membatalkan serah terima

Pengurus lama atau pengurus eksekutif lain dapat membatalkan selama status belum `selesai`. Bila transfer saldo sudah tercatat, pembatalan ditolak sampai transfer dibalik (atau pembatalan memerlukan pengurus kedua). Penerus diberi tahu. Audit log mencatat alasan.

### UC-07 Serah terima paksa *(versi berikutnya, Keputusan K3)*

| | |
| --- | --- |
| **Aktor utama** | Pengurus eksekutif (pengusul) + pengurus eksekutif kedua (penyetuju) |
| **Prasyarat** | Pemegang jabatan tidak merespons; pengusul ≠ penyetuju ≠ pemegang jabatan. |
| **Pascakondisi** | Jabatan dialihkan ke penerus (yang tetap harus menerima, UC-02); rekening lama dinonaktifkan; saldo yang belum dipindahkan dicatat sebagai **dana tertahan** di laporan warga; status `selesai_paksa`. |

Komplek dengan hanya satu pengurus eksekutif selain target tidak bisa memakai jalur ini; aplikasi menyarankan rapat warga dan bantuan Admin Sistem.

### UC-08 Melihat riwayat & laporan serah terima

Pengurus dan pemeriksa kas melihat daftar serah terima (P24, riwayat) beserta laporan; warga melihat laporan serah terima yang sudah selesai lewat pengumuman/W21 Info komplek. Data rekening tetap disamarkan (`•••• 4821`).

---

## 6. Edge case

| Situasi | Perilaku |
| --- | --- |
| Penerus juga pengurus lama di jabatan lain (rangkap) | Diizinkan, kecuali konflik pemeriksa kas. |
| Dua jabatan diserahkan ke orang yang sama sekaligus | Diizinkan; dua baris serah terima terpisah. |
| Pengurus lama memegang dua rekening (BCA + kas tunai) | Satu baris per rekening di tabel P24; semua harus beres. |
| Warga transfer ke rekening lama setelah dinonaktifkan | Tetap bisa diunggah dan diverifikasi; pengurus mencatat transfer lanjutan dari rekening lama. |
| Penerus keluar dari komplek / akun dinonaktifkan sebelum menerima | Serah terima otomatis `dibatalkan` saat dibaca. |
| Pengurus lama mundur (`resign_from_committee`) saat serah terima berjalan | Ditolak dengan pesan "Selesaikan atau batalkan serah terima dulu" bila ia memegang rekening; bila tidak, serah terima tetap bisa dilanjutkan pengurus lain. |
| Usulan pemberhentian aktif terhadap pengurus lama | Serah terima yang selesai menutup usulan itu (`cancelled`, alasan "sudah diserahkan"). |
| Penerus belum disetujui rumahnya (pendaftaran menunggu) | Boleh menerima; mode pengurus aktif, tetapi aturan SELF_APPROVAL tetap berlaku untuk pendaftaran rumahnya sendiri. |
| Dua pengurus menekan Selesaikan bersamaan | `FOR UPDATE` + cek status; panggilan kedua tidak berbuat apa-apa (idempoten). |
| Penerus menerima lewat 7 hari | `HANDOVER_EXPIRED`. |
| Komplek demo | Alur yang sama di `KomplekRepository` lokal, data contoh hanya saat `isDemoMode`. |

---

## 7. Tasklist implementasi

Penomoran `PP-xx`. Kerjakan berurutan per tahap; setiap tahap bisa jadi satu PR. Definisi selesai umum: `flutter analyze`, `flutter test`, `dart format --set-exit-if-changed .`, dan tes pgTAP lulus.

### Tahap 1 — Server (migrasi `0073_committee_handover_v2.sql`)

> **Catatan implementasi (16 Des 2026, cabang `feat/pergantian-pengurus`):** nomor 0073 dan 39 sudah terpakai, jadi server ada di `0078_committee_handover_v2.sql` dan tesnya `supabase/tests/40_committee_handover_v2_test.sql`. Ada status tambahan `siap_selesai` (semua saldo cocok, tinggal diselesaikan). Penerus wajib mendaftarkan rekening bila ada rekening bank, walau saldonya 0, karena rekening lama dinonaktifkan. Di aplikasi, model `HandoverRecord` diganti `CommitteeHandover` dan serah terima lokal di `KomplekRepository` dihapus; kartu baru memakai `CommitteeHandoverBackend` (live dan demo), seperti pola F-11.

- [x] **PP-01** Tambah kolom ke `committee_handovers` (§3.5) + backfill baris lama: `status = CASE WHEN completed_at IS NULL THEN 'menunggu_penerus' ELSE 'selesai' END`, `role_code` dipetakan dari `position_label`.
      *Selesai bila:* migrasi idempoten, baris lama tetap terbaca klien versi sekarang.
- [x] **PP-02** Tabel anak `committee_handover_accounts` (handover, rekening lama, rekening baru, saldo aplikasi, transfer id, saldo diterima, selisih, penjelasan) + RLS baca sama dengan induk.
- [x] **PP-03** Index unik parsial satu serah terima aktif per `(complex_id, from_user_id, role_code)`; hapus pemeriksaan `HANDOVER_IN_PROGRESS` per komplek.
- [x] **PP-04** RLS: penerus boleh `SELECT` baris dengan `to_user_id = current_app_user_id()`; tambahkan `updated_at` + trigger ke delta sync (pola 0066).
- [x] **PP-05** Helper `app.end_committee_term(complex, user, role_code)` dan `app.handover_report_snapshot(complex, user)`.
- [x] **PP-06** RPC `list_handover_candidates`.
- [x] **PP-07** RPC `initiate_committee_handover_v2` (validasi §3.4, snapshot, daftar rekening, notifikasi penerus, audit). Tandai RPC lama usang di komentar.
- [x] **PP-08** RPC `respond_committee_handover` + kedaluwarsa 7 hari.
- [x] **PP-09** RPC `record_handover_balance_transfer` (memakai logika `create_account_transfer`, termasuk cek saldo dan bukti), `confirm_handover_balance` (selisih ≤ Rp10.000 otomatis jadi pengeluaran biaya bank, ambang disimpan di `configurations.handover_variance_tolerance_idr` default 10000), `explain_handover_variance`.
- [x] **PP-10** Ubah `complete_committee_handover`: perpindahan atomik (akhiri term lama, buat term baru, akhiri term pemeriksa kas penerus bila konflik, nonaktifkan rekening lama, pindah `holder_user_id` kas tunai, tutup usulan pemberhentian, audit log, `app.notify_committee`, buat pengumuman warga). Pertahankan pagar `SAME_OFFICER`.
- [x] **PP-11** RPC `cancel_committee_handover`.
- [x] **PP-12** `resign_from_committee`: tolak bila ada serah terima aktif yang memegang rekening; tolak `LAST_KETUA`.
- [x] **PP-13** Izinkan serah terima jabatan **ketua** (bukan lewat link undangan; `create_committee_invite` tetap menolak `ketua`).
- [x] **PP-14** Hak eksekusi: `REVOKE ... FROM PUBLIC, anon`, `GRANT ... TO authenticated`, catat di `schema_migrations`.
- [x] **PP-15** Tes pgTAP `supabase/tests/39_committee_handover_v2_test.sql`: alur bendahara penuh, jabatan tanpa uang, tolak, kedaluwarsa, batal, `SAME_OFFICER`, `AUDITOR_CONFLICT`, `ALREADY_HOLDS_ROLE`, penerus beda komplek, ketua berganti, komplek satu pengurus, RLS penerus hanya melihat barisnya, idempotensi selesai ganda. Perbarui `24_function_privileges_test.sql`.

### Tahap 2 — Data & domain (Flutter)

- [x] **PP-16** Model `HandoverRecord` → tambahkan `roleCode` (`CommitteePosition`), `status` (enum `HandoverStatus`), `accounts` (`List<HandoverAccountLine>`), `expiresAtUtc`, `isForced`, `reportSnapshot`; `fromJson` dengan pattern matching. Tes unit `test/domain/`.
- [x] **PP-17** `SupabaseRpcGateway`: metode untuk tiap RPC PP-06..PP-11 + pemetaan kode error ke pesan Indonesia. Tes `test/data/`.
- [ ] **PP-18** `supabase_data_gateway` / snapshot hydrator: muat `list_my_handovers` dan baris serah terima saat sinkron. *(Belum: kartu memuat `list_my_handovers` saat dibuka, belum lewat snapshot sinkron.)*
- [x] **PP-19** `KomplekRepository`: ganti `initiateCommitteeHandover` (hapus `'user_new_officer'`), tambah `respond`, `recordBalanceTransfer`, `confirmBalance`, `explainVariance`, `cancel`; implementasi lokal untuk demo dengan aturan yang sama. Hitung saldo dari rekening **milik pengurus lama**, bukan semua rekening.
- [ ] **PP-20** `AppSession`: sambungkan callback cloud baru; saat `committee_terms` berubah lewat realtime, segarkan `committeePositions` dan pindahkan mode (pengurus ↔ warga) tanpa logout. *(Sebagian: setelah menerima atau menyelesaikan, aplikasi memuat ulang data sesi sehingga mode pengurus berubah. Penyegaran otomatis lewat realtime `committee_terms` belum.)*
- [x] **PP-21** Perbarui `docs/status-sinkron-server.md`.

### Tahap 3 — UI

- [ ] **PP-22** P23 Pengurus: tombol **Serahkan jabatan** per baris jabatan milik saya; status serah terima aktif per baris. *(Sebagian: tombol **Serahkan** per jabatan ada di kartu Serah terima jabatan, belum di baris P23.)*
- [x] **PP-23** P24 Serah terima jadi wizard: (1) pilih jabatan & penerus (pencarian, tanda konflik), (2) ringkasan laporan, (3) kirim, lalu halaman status dengan langkah aktif, tabel rekening (saldo aplikasi / diterima / selisih), unggah bukti transfer, isi penjelasan selisih, batal. Teks dinamis: nama, nomor rekening, dan nominal tidak boleh terpotong bila ruang masih ada (pakai `Flexible`/`Wrap`, bukan lebar tetap). *(Dibuat sebagai kartu dengan dialog: pilih penerus, catat pemindahan, konfirmasi, jelaskan selisih, selesaikan, batal.)*
- [x] **PP-24** Penerus: kartu **Tawaran jabatan** di Beranda warga + entri di W06 Notifikasi; layar detail tawaran dengan Terima/Tolak; layar konfirmasi saldo diterima; ajakan menambah rekening. *(Tawaran tampil sebagai kartu di Beranda; notifikasi dikirim server ke kotak keluar. Belum ada layar detail terpisah.)*
- [ ] **PP-25** Pengurus lain: entri "Perlu tindakan" di dashboard pengurus bila ada serah terima menunggu mereka (selesaikan atas nama penerus, setujui serah terima paksa). *(Belum: pengurus lain bisa menyelesaikan dari kartu serah terima, tapi belum ada entri "Perlu tindakan" di dashboard.)*
- [ ] **PP-26** Warga: pengumuman otomatis + laporan serah terima di W21/W22; W07/Bayar otomatis memakai rekening aktif terbaru. *(Sebagian: pengumuman otomatis dan rekening aktif terbaru sudah lewat server; laporan serah terima di W21/W22 belum.)*
- [x] **PP-27** Hapus kartu sederhana lama di `admin_governance_setup_views.dart` setelah P24 baru terpasang.
- [x] **PP-28** l10n: semua teks baru di `app_id.arb`, `app_en.arb`, `app_su.arb`, `app_jv.arb`, `app_bew.arb`.
- [x] **PP-29** Tes widget: wizard P24, kartu tawaran, layar konfirmasi saldo, perpindahan mode setelah selesai; tes layar sempit (360 dp) dan teks panjang untuk memastikan tidak ada overflow/terpotong. *(Tes `test/ui/committee_handover_card_test.dart`; perpindahan mode setelah selesai belum dites otomatis.)*

### Tahap 4 — Serah terima paksa (versi berikutnya, tidak masuk rilis pertama)

- [ ] **PP-30** Tabel `committee_forced_handover_requests` + RPC usul/setuju/batal (pola `committee_removal_requests`, 7 hari).
- [ ] **PP-31** Pencatatan **dana tertahan** di laporan keuangan warga untuk saldo yang belum dipindahkan.
- [ ] **PP-32** UI usulan & persetujuan di P23 + tes pgTAP & widget.

### Tahap 5 — Dokumentasi & UAT

- [x] **PP-33** Perbarui `docs/rancangan/Rancangan-Aplikasi-Komplek.md` bagian **Alur serah terima** sesuai keputusan di dokumen ini.
- [x] **PP-34** Tambah skenario UAT di `docs/skenario-uat-dan-golive.md`: bendahara berganti dengan selisih Rp50.000, koordinator keamanan berganti tanpa uang, ketua berganti, penerus menolak.
- [x] **PP-35** Tandai tabel `handovers` (0001) usang di dokumen skema.

---

## 8. Keputusan (disetujui Bams, 16 Des 2026)

| # | Keputusan |
| --- | --- |
| K1 | **Periode jabatan:** penerus melanjutkan sisa periode pengurus lama; tidak ada isian periode di form. |
| K2 | **Konflik pemeriksa kas:** jabatan pemeriksa kas penerus diakhiri otomatis saat serah terima jabatan eksekutif selesai, dengan peringatan di layar sebelum mengirim dan sebelum menerima. |
| K3 | **Serah terima paksa** tidak masuk rilis pertama; dikerjakan di Tahap 4. |
| K4 | **Pengumuman ke warga** terbit otomatis saat serah terima selesai, berisi ringkasan laporan. |
| K5 | **Selisih saldo ≤ Rp10.000** dicatat otomatis sebagai pengeluaran biaya bank tanpa penjelasan; di atas itu wajib dijelaskan pengurus lama. |
