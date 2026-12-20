# Pencatatan Pembayaran Iuran oleh Pengurus (Mode Pengurus Dulu & Bukti via WhatsApp)

> Analisis fitur, customer story, use case, keputusan desain untuk direview bersama, dan tasklist implementasi agar pengurus dapat menginputkan pembayaran iuran warga—baik **transfer bank** (misalnya warga hanya mengabari dan mengirim foto bukti lewat WhatsApp) maupun **tunai**—sehingga datanya langsung masuk ke kas/rekening yang tepat dan tampil **Sudah Bayar / Lunas** lengkap dengan bukti & kuitansinya di menu warga.
>
> Dokumen terkait: [`docs/rancangan/Rancangan-Aplikasi-Komplek.md`](../rancangan/Rancangan-Aplikasi-Komplek.md), [`docs/usecase/Migrasi_komplek_dan_tunggakan_lama.md`](./Migrasi_komplek_dan_tunggakan_lama.md), [`docs/usecase/Onboarding.md`](./Onboarding.md).

> **Status 21 Des 2026 — Implementasi selesai (`CI-01`–`CI-18`, migrasi `0126_catat_iuran_oleh_pengurus.sql`).** Seluruh tahap server (RPC `record_committee_payment` & `reverse_committee_payment`, Storage RLS & kuota 200/hari, integrasi `AB-26`/`AB-08`, pgTAP), data/domain Flutter, UI Pengurus (`P04`, Tab Keuangan, Verifikasi, `FinanceApprovalsCard`), UI Warga (`W08`, `W01`, `W02`, `W11`), lokalisasi 5 bahasa (`id`, `en`, `jv`, `su`, `bew`), widget test (`test/ui/committee_recorded_payment_test.dart`), dan dokumentasi operasional telah diterapkan. Ringkasan progres detail ada di [`docs/tasklist-catat-iuran-pengurus.md`](../tasklist-catat-iuran-pengurus.md).

---

## 1. Ringkasan & Latar Belakang

Pada tahap awal adopsi di banyak komplek (**"mode pengurus dulu"**), aplikasi sering dipakai oleh pengurus (Ketua/Bendahara/Sekretaris) lebih dulu sebelum seluruh warga menginstal aplikasi atau terbiasa mengunggah bukti sendiri.

Di lapangan, alur yang paling sering terjadi adalah:
1. Warga mentransfer IPL ke rekening bank komplek (misalnya BCA / Bank Mandiri), lalu **hanya mengabari dan mengirim screenshot bukti transfer lewat WhatsApp** ke bendahara/grup komplek.
2. Setelah bendahara mengecek mutasi bank dan **dana memang masuk**, bendahara perlu menginputkan data pembayaran rumah warga tersebut ke aplikasi: **rumah, bulan yang dibayar (1 atau banyak bulan), rekening bank tujuan, nominal, tanggal transfer/masuk, serta foto bukti dari WhatsApp**.
3. Begitu warga membuka aplikasi (baik warga yang sudah terdaftar maupun warga yang baru mendaftar akun di kemudian hari), di **menu warga** (Beranda, Kalender Tagihan, Riwayat & Kuitansi, Status Semua Rumah, dan Laporan Kas) harus langsung tampil bahwa rumah tersebut **sudah membayar / lunas**, lengkap dengan nomor kuitansi, keterangan bahwa pembayaran dicatat oleh pengurus, dan **foto bukti transfer** yang dapat dilihat kembali oleh warga.

Saat ini aplikasi baru menyediakan pencatatan **bayar tunai** 1 bulan ke akun **Kas Tunai** dan belum mendukung pencatatan **transfer bank dengan bukti WhatsApp** oleh pengurus.

---

## 2. Kondisi saat ini (temuan audit di kode)

Audit terhadap codebase Flutter dan migrasi Supabase (`0001`–`0125`) menemukan **12 celah konkret**:

| # | Area | Kondisi saat ini di kode | Celah / Dampak |
| --- | --- | --- | --- |
| 1 | **RPC `record_cash_payment` (`0064`, `0112`)** | `supabase/migrations/0064_ka05_cash_payment_idempotent_and_reversal.sql` memaksa `bank_account_id` memilih `ORDER BY is_cash_register DESC` (Kas Tunai), hanya menerima **1 bulan** (`p_month`), memberi kategori `'Iuran Tunai'` & nomor `'TUNAI-...'`, serta tidak memiliki parameter `proof_url` maupun `bank_reference`. | Jika bendahara memakai fitur ini untuk warga yang **transfer bank via WA**, saldo malah masuk ke **Kas Tunai** (bukan rekening Bank Mandiri/BCA yang sebenarnya), tidak bisa upload foto bukti WA, dan harus input satu per satu jika warga bayar beberapa bulan sekaligus. |
| 2 | **RPC `submit_payment_idempotent` (`0093`, `0094`)** | Meski baris `0093:128` membolehkan pengurus memanggil `submit_payment_idempotent` untuk rumah lain, hasilnya selalu berstatus `'pending'` (harus diverifikasi lagi), mewajibkan alur kode unik warga, dan dibatasi rate limit warga `10/jam` (`AB-06`). | Tidak cocok untuk alur bendahara yang sudah memastikan dana masuk di mutasi dan ingin langsung mencatat belasan transaksi WA menjadi sah (`approved`). Di UI pengurus juga belum ada form-nya sama sekali. |
| 3 | **Storage RLS `payment-proofs` (`0100`, `0065`)** | `rls_storage_complex_insert` di `0100_ab16_file_tidak_bisa_ditimpa.sql:39-48` hanya mengizinkan upload ke folder `{complex_id}/{user_id}/...` atau `{complex_id}/{house_id}/...` jika pengunggah adalah `house_members` rumah tersebut. | Pengurus **terblokir RLS** bila mencoba mengunggah foto bukti transfer WA ke folder `{complex_id}/{house_id}/...` milik rumah warga lain! Padahal policy baca `0065_ta01_rls_initplan_and_indexes.sql:742-754` hanya mengizinkan warga pemilik rumah membaca bukti di folder `{house_id}` (bukan folder `user_id` milik pengurus). |
| 4 | **Kuota unggah harian `AB-04` (`0082_ab04_kuota_storage.sql:40-99`)** | `app.storage_quota_ok()` membatasi setiap akun **30 unggahan per 24 jam** (`per_account_daily = 30`); hanya sesi satpam/HP Pos yang diberi `per_guard_daily = 400`. | Pada tanggal 10–11 atau saat "mode pengurus dulu", Bendahara yang menginput 50–100 screenshot bukti transfer WA dari warga akan langsung **terblokir `STORAGE_QUOTA` pada unggahan ke-31**. |
| 5 | **Risiko dobel hitung Saldo Awal & Tutup Buku (`0050`, `0078`, `0058:2800`)** | `get_account_balances()` / `app.bank_account_balance()` menjumlahkan `opening_balances.amount_idr` + **seluruh** `transactions` tanpa menyaring `tx_date >= balance_date`. Dan `record_cash_payment` tidak memeriksa apakah bulan `paid_at_date` sudah ditutup di `published_reports` (`close_monthly_book`). | Bila bendahara menginput bukti transfer WA bertanggal **sebelum `opening_balances.balance_date`**, saldo rekening terhitung **dua kali**! Bila menginput/membatalkan pada bulan yang sudah tutup buku, laporan yang sudah diaudit berubah diam-diam. |
| 6 | **Celah bypass `AB-08` kelebihan bayar & `AB-07` sidik bukti (`0064`, `0093`, `0094`)** | `record_cash_payment` (`0064:201-210`) langsung memasukkan kelebihan bayar ke `house_credits` tanpa cek `app.overpayment_needs_second_approval()` (`AB-08`). `record_cash_payment` juga belum mengisi `proof_etag`/`bank_reference_norm`. | Tanpa cek `AB-08`, satu pengurus nakal bisa membuat saldo kredit fiktif >Rp1 juta; tanpa `proof_etag`/`bank_reference_norm`, bukti WA yang sudah dicatat pengurus bisa dipakai ulang oleh warga lewat aplikasi. |
| 7 | **UI Pengurus (`P04` Detail Rumah & Keuangan)** | `lib/ui/features/pengurus/admin_residents_billing_views.dart:287-303, 496-605` hanya menyediakan tombol *"Catat bayar tunai"* yang terkunci pada `currentMonth` (1 bulan), tanpa pemilih bulan/multi-bulan, tanpa pemilih rekening bank, dan tanpa unggah foto bukti. | Belum ada form *"Catat Pembayaran Warga (Transfer WA / Tunai)"* di Detail Rumah maupun jalur input beruntun dari tab Keuangan/Verifikasi. |
| 8 | **Tagihan rumah impor yang belum terbit (`0042`, `0058`)** | `import_houses` hanya menyisipkan `houses` dan belum memanggil `issue_house_bills_for_month`. Tagihan rutin baru diterbitkan saat warga disetujui (`0060`, `0123`) atau cron bulanan (`0031`). | Dalam mode "pengurus dulu" (rumah diimpor, warga belum mendaftar), tagihan bulan berjalan bisa belum ada di `bills`, sehingga pencatatan pembayaran ditolak dengan `NO_UNPAID_BILLS`. |
| 9 | **Tampilan Riwayat Warga (`W08` / `warga_secondary_views.dart`)** | `lib/ui/features/warga/warga_secondary_views.dart:170-185` memformat semua item dengan awalan `'Transfer ...'` dan `supabase_snapshot_hydrator.dart:2197-2200` mengisi `submittedByName` dari `submitted_by`. | Belum ada penanda/badge yang jelas di menu warga bahwa transaksi diinput oleh pengurus (mis. *"Dicatat oleh Bendahara · Transfer via WhatsApp"*), dan kuitansi tunai pun ikut berlabel *"Transfer"* di baris 171. |
| 10 | **Daftar pembatalan 24 jam, `finance_approvals`, & `payments` limit 500** | `admin_residents_billing_views.dart:309-321` hanya menyaring awalan `TUNAI-`. `app.finance_approvals.kind` belum punya jenis pembatalan >24 jam. Snapshot `payments` dibatasi `limit: 500` (`supabase_data_gateway.dart:360`). | Pencatatan transfer pengurus belum muncul di daftar pembatalan 24 jam, pembatalan >24 jam belum tersambung ke `AB-26`, dan di komplek besar (>150 rumah) riwayat rumah pada `P04` bisa terpotong bila hanya membaca snapshot. |
| 11 | **Ringkasan mingguan otomatis (`0091:919`)** | `app.send_weekly_finance_summary()` hanya menghitung `Catat bayar tunai` & `Batalkan pencatatan bayar tunai`. | Pencatatan transfer manual oleh pengurus dan pembatalannya belum masuk ke ringkasan mingguan otomatis bagi Ketua & Pemeriksa Kas. |
| 12 | **Komplek 1 pengurus pada tahap awal ("pengurus dulu")** | `SELF_HOUSE` (`0091`/`0112`) tetap memblokir pengurus mencatat rumah miliknya sendiri walau pengurus inti baru 1 orang. | Tanpa pesan panduan yang jelas, ketua/bendahara tunggal bisa bingung kenapa rumahnya sendiri tidak bisa dicatat sebelum mengundang pengurus kedua. |

---

## 3. Analisis

### 3.1 Aktor

| Aktor | Peran di alur |
| --- | --- |
| **Pengurus Eksekutif** (Ketua / Bendahara / Sekretaris) | Menginput pembayaran warga (transfer bank berdasarkan konfirmasi & bukti WA, atau tunai), memilih bulan & rekening tujuan, melampirkan bukti, serta membatalkan bila salah input dalam 24 jam. |
| **Pengurus Kedua (Penyetuju)** | Menyetujui pembatalan/koreksi jika sudah lewat 24 jam (`AB-26`), dan memproses pencatatan apabila rumah yang dibayar adalah rumah milik pengurus pertama (`SELF_HOUSE`). |
| **Pemeriksa Kas** | Mengaudit seluruh transaksi inputan pengurus beserta foto bukti WA dan kecocokannya terhadap mutasi rekening bank. |
| **Warga Terdaftar** | Melihat status lunas, nomor kuitansi, keterangan pencatat, dan foto bukti transfer yang diinputkan pengurus langsung di menu warga tanpa perlu mengunggah ulang. |
| **Warga Belum Terdaftar** | Pembayaran rumahnya tetap dapat dicatat sekarang; saat warga mendaftar & disetujui belakangan, seluruh status lunas, kuitansi, dan foto buktinya langsung terlihat di akunnya. |
| **Server (Supabase)** | Menjamin atomisitas (`payments`, `bills`, `transactions`, `bank_accounts`, `house_credits`, `audit_logs`), mencegah `SELF_HOUSE` dan duplikasi bukti (`AB-07`), serta mengatur izin baca/tulis storage `payment-proofs`. |

### 3.2 Prinsip & keputusan desain (rekomendasi)

1. **Satu kemampuan terpadu: "Catat Pembayaran Warga" (Transfer Bank via WA & Tunai).**
   Pengurus memilih:
   - **Rumah** (semua rumah aktif di komplek, baik sudah punya akun warga maupun belum),
   - **Metode pembayaran**:
     - **Transfer Bank** → pilih **Rekening Bank aktif** tujuan (mis. Bank Mandiri / BCA),
     - **Tunai** → otomatis masuk ke akun **Kas Tunai** (`is_cash_register = true`),
   - **Bulan tagihan**: bisa **1 bulan atau banyak bulan sekaligus** (`p_billing_months DATE[]`), termasuk **tunggakan periode sebelumnya** maupun **bulan berjalan/depan** yang tagihannya sudah ada (atau diterbitkan otomatis *on-demand* untuk bulan aktif bila rumah baru diimpor),
   - **Nominal uang diterima (`p_amount_idr`)** (default otomatis = jumlah sisa tagihan bulan dipilih, dapat diubah jika kurang bayar atau lebih bayar),
   - **Tanggal uang masuk/transfer (`p_paid_at_date`)** (default hari ini WIB, boleh diisi tanggal mundur sesuai mutasi bank, dilarang tanggal masa depan),
   - **Foto bukti transfer dari WhatsApp** (`proof_url`, diunggah ke `payment-proofs/{complex_id}/{house_id}/{uuid}.jpg`) + **Nomor referensi mutasi bank** (opsional) + **Nama pengirim / catatan** (opsional, mis. *"Transfer a.n. istri Pak Budi via WA"*).

2. **Dampak langsung ke menu warga & ketepatan akuntansi (tanpa dobel hitung).**
   Karena bendahara/pengurus sudah memverifikasi dana benar-benar masuk ke rekening komplek:
   - `payments` langsung dibuat dengan status `'approved'` (atau `'underpaid'` bila nominal < total bulan dipilih) dengan **`unique_code_idr = 0`** agar seluruh nominal uang masuk dialokasikan penuh ke tagihan.
   - Jika terdapat **kelebihan bayar**, selisih masuk ke `house_credits` — **namun bila kelebihan `> Rp1.000.000` atau `> 3× tagihan`** dan komplek memiliki >1 pengurus inti, wajib ditampung ke `app.queue_overpayment_credit(...)` (`AB-08`, menunggu persetujuan pengurus kedua) agar tidak menjadi celah bypass saldo kredit fiktif!
   - `bills` untuk bulan-bulan yang dipilih berubah menjadi `paid` (atau teralokasi parsial mengikuti urutan bulan tertua lebih dulu), dan sanggahan data awal `pending` pada `bill_id` terkait otomatis ditutup.
   - Baris `transactions` (`tx_type = 'income'`) tercipta pada `p_paid_at_date` untuk rekening tujuan; saldo rekening di server dihitung dinamis dari `opening_balances + SUM(transactions)` via `get_account_balances()` / `app.bank_account_balance()` *(tabel `bank_accounts` tidak menyimpan kolom saldo statis)*.
   - **Pagar anti dobel hitung Saldo Awal & Tutup Buku:**
     - `p_paid_at_date` **dilarang lebih awal dari `opening_balances.balance_date`** pada rekening tujuan (`DATE_BEFORE_OPENING_BALANCE`) karena uang sebelum tanggal saldo awal sudah tergabung di Saldo Awal (untuk kasus tsb, gunakan status *Lunas Pra-Aplikasi*).
     - `p_paid_at_date` **dilarang jatuh pada bulan yang bukunya sudah ditutup** di `published_reports` (`BOOK_CLOSED`); bila ada transfer terlambat dilaporkan setelah tutup buku, catat pada tanggal hari ini (bulan terbuka) dengan keterangan tanggal transfer asli di `notes`.
   - Di **menu warga**:
     - **Beranda (`W01`)** & **Kalender (`W02`)**: langsung hijau / **Lunas** (atau sisa kurang bayar berkurang).
     - **Status Semua Rumah (`W11` & Matriks Tahunan)**: rumah otomatis tercentang **Lunas** (tanpa nominal).
     - **Riwayat Pembayaran & Kuitansi (`W08`)**: menampilkan entri pembayaran lengkap dengan nomor kuitansi (`TRF-MNL-...` atau `TUNAI-...`), badge **"Dicatat oleh Pengurus (Transfer via WA)"**, nama pengurus pencatat, catatan/pengirim, dan tombol **"Lihat bukti transfer"** untuk membuka foto yang diunggah pengurus!

3. **Rumah yang baru diimpor & warga belum punya akun.**
   - Pencatatan tetap berjalan walau `house_members` untuk rumah tersebut masih kosong (selama `houses` sudah ada).
   - Jika bulan berjalan (`>= app_start_month` & `<= dues_issued_until`) belum memiliki baris `bills` karena rumah berasal dari impor sebelum ada warga yang daftar, server **otomatis menerbitkan tagihan bulan tersebut** via `issue_house_bills_single_month` sebelum mengalokasikan pembayaran (selama tarif komponen iuran sudah diatur dan rumah tidak sedang kosong bebas iuran).
   - Di form pencatatan, tampilkan juga info bila rumah memiliki **`house_credits` aktif** agar bendahara mengetahui adanya sisa saldo kredit rumah.

4. **Keamanan & integritas data (`AB-04`, `AB-07`, `AB-08`, `AB-26`, `0112`).**
   - **`SELF_HOUSE` tetap berlaku mutlak (termasuk komplek 1 pengurus):** Pengurus **dilarang** mencatat atau membatalkan pembayaran (baik transfer WA maupun tunai) untuk rumahnya sendiri; harus dicatat oleh pengurus lain. Pada komplek 1 pengurus ("mode pengurus dulu"), UI menampilkan panduan ramah + tombol pintasan *"Undang pengurus inti kedua"* agar rumahnya sendiri dapat dicatat/diverifikasi.
   - **Anti bukti ganda & kemiripan visual (`AB-07`):** `record_committee_payment` **wajib** mengambil `proof_etag` & `proof_size` dari `storage.objects` serta menyimpan `proof_sha256`, `proof_dhash`, dan `bank_reference_norm` di `payments`, termasuk pemeriksaan `DUPLICATE_PROOF`, `DUPLICATE_BANK_REFERENCE`, dan kemiripan dHash (`app.hex_hamming`). Dengan begitu, screenshot WA yang sudah diinput pengurus tidak bisa dipakai ulang untuk rumah lain maupun diunggah ulang oleh warga lewat aplikasi!
   - **Pembatalan bersih atas `overpayment_credit` tertunda:** Bila suatu pembayaran yang memiliki usulan `overpayment_credit` `pending` di `app.finance_approvals` dibatalkan (`reverse_committee_payment`), server **otomatis menolak/menutup** usulan kredit tersebut agar pengurus kedua tidak dapat menyetujui kredit dari pembayaran yang sudah dibatalkan.
   - **Bentrok dengan bukti warga `pending` (`0112`):** Jika warga kebetulan sudah sempat mengirim bukti transfer sendiri di aplikasi untuk bulan yang sama dan statusnya masih `pending`:
     - Jika bukti warga `pending` hanya untuk bulan yang sama → otomatis digantikan oleh catatan pengurus + kirim notifikasi ke pengirimnya (*"Pembayaran bulan X sudah dicatat oleh pengurus"*).
     - Jika bukti warga `pending` mencakup bulan lain (`PENDING_TRANSFER_OTHER_MONTHS`) → tolak dengan pesan jelas agar pengurus memeriksa antrean bukti warga dulu sebelum mencatat manual.
   - **Kuota unggah & rate limit ramah bendahara (`AB-04`):** Tambahkan `per_committee_daily = 300` pada `app.storage_quota_settings` (`0082`) agar bendahara tidak mentok di batas warga `30 foto/hari` saat menginput puluhan bukti WA; rate limit RPC diatur `120 pencatatan/jam` per komplek dengan idempotensi `p_client_operation_id`.
   - **Storage RLS `payment-proofs`:** Perluasan terkontrol agar pengurus eksekutif dapat mengunggah ke path `{complex_id}/{house_id}/...` milik rumah mana pun di kompleknya (validasi di `storage.objects` + RPC), sehingga warga rumah tersebut otomatis berhak membaca bukti miliknya saat membuka aplikasi. Saat membatalkan salah rumah (`C3`) lalu menginput ulang ke rumah benar (`C2`), aplikasi **wajib mengunggah ulang file ke folder `/{complex_id}/{house_C2_id}/...`** (tidak boleh memakai path folder `C3`).

5. **2 titik masuk cepat di UI Pengurus (hemat ketukan saat rekap WA).**
   - **Titik masuk 1 — P04 Detail Rumah:** Tombol *"Catat pembayaran"* (gantikan *"Catat bayar tunai"* dengan dialog pilihan **Transfer Bank (via WA)** atau **Tunai**, lengkap dengan checkbox bulan-bulan yang belum lunas).
   - **Titik masuk 2 — Tab Keuangan / Pembayaran Pengurus:** Tombol **"Catat Transfer / Tunai Warga"** dengan opsi **"Simpan & Catat Berikutnya"** agar bendahara yang sedang membuka mutasi rekening + chat WA di akhir tanggal 10 dapat menginput belasan warga berturut-turut tanpa keluar-masuk layar detail rumah.

---

### 3.3 State machine

```
[tagihan unpaid]
   │
   ├─► Pengurus buka "Catat Pembayaran Warga" (pilih rumah, 1..N bulan, Transfer Bank / Tunai, nominal, tanggal, bukti WA)
   │      │
   │      ├── gagal validasi (SELF_HOUSE / DUPLICATE_PROOF / PENDING_TRANSFER_OTHER_MONTHS / NO_UNPAID_BILLS)
   │      │     └─► ditolak server, data tidak berubah
   │      │
   │      └── berhasil (idempoten via p_client_operation_id)
   │            ├─► nominal >= sisa tagihan bulan dipilih ─► payment [approved], bills [paid] (+ house_credits jika lebih)
   │            └─► nominal <  sisa tagihan bulan dipilih ─► payment [underpaid], bills teralokasi sebagian (tertua dulu)
   │                                                          │
   │                                                          ▼
   │                                           [Tampil Lunas / Terbayar di Menu Warga + Mutasi Rekening Tujuan]
   │                                                          │
   └─◄── (dibatalkan dalam 24 jam via reverse_committee_payment, atau >24 jam via AB-26 2 pengurus) ────┘
```

---

### 3.4 Aturan bisnis & kode error

| Kode error | Kapan terjadi | Pesan pengguna (Indonesia) |
| --- | --- | --- |
| `SELF_HOUSE` | Pengurus mencatat atau membatalkan pembayaran untuk **rumahnya sendiri**. | Pembayaran untuk rumah Anda sendiri harus dicatat oleh pengurus lain. |
| `INVALID_BANK_ACCOUNT` | Rekening tujuan tidak ditemukan, tidak aktif, atau memilih metode transfer untuk rekening kas tunai (dan sebaliknya). | Rekening tujuan tidak valid atau sudah tidak aktif. |
| `PROOF_OR_REF_REQUIRED` | Metode **Transfer Bank** dipilih tanpa foto bukti transfer maupun nomor referensi mutasi bank *(lihat Keputusan KP-1)*. | Lampirkan foto bukti transfer dari warga atau isi nomor referensi mutasi bank. |
| `DUPLICATE_PROOF` | Foto bukti transfer WA yang diunggah sudah pernah dipakai pada pembayaran aktif lain (`AB-07`). | Foto bukti ini sudah pernah dipakai di pembayaran lain. |
| `DUPLICATE_BANK_REFERENCE` | Nomor referensi mutasi bank sudah pernah tercatat pada rekening yang sama (`AB-07`). | Nomor referensi transfer ini sudah pernah dicatat di rekening tersebut. |
| `PENDING_TRANSFER_OTHER_MONTHS` | Warga sudah mengirim bukti transfer `pending` di aplikasi yang mencakup bulan dipilih sekaligus bulan lain (`0112`). | Warga sudah mengirim bukti transfer untuk beberapa bulan termasuk bulan ini. Periksa bukti di antrean verifikasi dulu. |
| `NO_UNPAID_BILLS` | Seluruh bulan yang dipilih sudah `paid`/`exempt`, atau tidak ada tagihan yang dapat dibayar. | Tidak ada tagihan belum lunas pada bulan yang dipilih. |
| `INVALID_DATE` | Tanggal bayar/mutasi di masa depan (`> hari ini WIB`). | Tanggal penerimaan dana tidak boleh di masa depan. |
| `DATE_BEFORE_OPENING_BALANCE` | Tanggal mutasi (`p_paid_at_date`) lebih awal dari `opening_balances.balance_date` rekening tujuan. | Tanggal mutasi lebih awal dari tanggal Saldo Awal rekening ini. Jika dananya sudah masuk di Saldo Awal, tandai sebagai Lunas Pra-Aplikasi agar saldo tidak terhitung ganda. |
| `BOOK_CLOSED` | Tanggal mutasi atau transaksi yang hendak dibatalkan jatuh pada bulan yang bukunya sudah ditutup (`published_reports`). | Buku kas bulan tersebut sudah ditutup. Catat pada bulan yang masih terbuka dan tuliskan tanggal transfer asli di catatan. |
| `INVALID_AMOUNT` | Nominal `<= 0` atau terlalu besar melebihi batas kewajaran. | Nominal pembayaran harus lebih dari Rp0. |
| `TOO_MANY_MONTHS` | Memilih lebih dari 24 bulan dalam satu pencatatan. | Maksimal 24 bulan dalam satu kali pencatatan. |
| `REVERSAL_WINDOW_EXPIRED` | Mencoba membatalkan langsung lewat 24 jam sejak dicatat (harus lewat alur persetujuan 2 pengurus). | Batas 24 jam pembatalan mandiri telah lewat. Gunakan pengajuan koreksi dua pengurus. |
| `SECOND_OFFICER_REQUIRED` | Mengajukan pembatalan >24 jam saat komplek hanya memiliki 1 pengurus inti aktif. | Pembatalan lewat 24 jam butuh pengurus inti kedua. Undang satu pengurus lagi terlebih dahulu. |
| `CREDIT_ALREADY_USED` | Membatalkan pembayaran yang kelebihan saldonya (`house_credits`) sudah terpakai untuk melunasi tagihan lain (`0064`). | Sebagian saldo kredit dari pembayaran ini sudah terpakai tagihan lain sehingga tidak dapat dibatalkan otomatis. |

---

### 3.5 Perubahan data (Schema Supabase, Storage RLS, & Model Dart)

1. **Tabel `public.payments`:**
   - Tambah kolom:
     - `payment_channel TEXT NOT NULL DEFAULT 'resident_app'` (`CHECK (payment_channel IN ('resident_app', 'committee_cash', 'committee_transfer'))`).
     - `recorded_by_committee BOOLEAN NOT NULL DEFAULT FALSE`.
     - `sender_name TEXT` (nama pengirim pada rekening bank/chat WA jika berbeda dari nama warga terdaftar).
   - Backfill baris lama: baris yang `is_cash_payment = TRUE` diset `payment_channel = 'committee_cash'`, `recorded_by_committee = TRUE`.

2. **Tabel alokasi `public.payment_allocations` (atau generalisasi `cash_payment_allocations`):**
   - Menampung alokasi per `bill_id` (`payment_id`, `bill_id`, `amount_idr`) untuk semua pencatatan oleh pengurus (baik tunai maupun transfer multi-bulan), sehingga pembatalan (*reversal*) dapat mengembalikan `bills.paid_amount_idr` & `bills.status` secara presisi untuk tiap komponen/bulan.

3. **Storage RLS `payment-proofs` (`storage.objects`) & Kuota Unggah (`AB-04`):**
   - Perbarui policy `INSERT` `rls_storage_complex_insert` ([melanjutkan 0100](file:///Users/bambangtryono/StudioProjects/jaga_komplek/supabase/migrations/0100_ab16_file_tidak_bisa_ditimpa.sql#L39-L48)): izinkan `app.is_executive_committee(complex_id)` mengunggah file ke `payment-proofs/{complex_id}/{house_id}/...` selama `{house_id}` adalah rumah aktif milik `complex_id` tersebut.
   - Policy `SELECT` di [0065](file:///Users/bambangtryono/StudioProjects/jaga_komplek/supabase/migrations/0065_ta01_rls_initplan_and_indexes.sql#L742-L754) **tidak perlu diubah** karena otomatis sudah mengizinkan pengurus komplek DAN seluruh `house_members` aktif rumah `{house_id}` membaca file di folder `{complex_id}/{house_id}/...`.
   - Tambahkan `per_committee_daily INT NOT NULL DEFAULT 300` pada `app.storage_quota_settings` dan perbarui `app.storage_quota_ok()` ([0082](file:///Users/bambangtryono/StudioProjects/jaga_komplek/supabase/migrations/0082_ab04_kuota_storage.sql#L40-L99)) agar pengurus eksekutif mendapat kuota harian `per_committee_daily`.
   - Pada validasi `proof_url` di RPC pencatatan pengurus, pastikan pengunggah pemilik objek (`storage.objects.owner_id`) sama dengan `app.current_sub()` (pengurus yang sedang menginput) dan folder keduanya cocok dengan `p_house_id`.

4. **Perluasan `app.finance_approvals` (`0091`/`0094`) & `app.send_weekly_finance_summary()`:**
   - Tambahkan `'reverse_committee_payment'` pada `finance_approvals_kind_check`, dukung eksekusinya di `decide_finance_approval()` (dengan cek `SELF_HOUSE` pada penyetuju), dan hitung aksi `'Catat transfer warga'` serta `'Batalkan pencatatan pembayaran'` pada `app.send_weekly_finance_summary()`.

5. **Model Dart (`lib/domain/models/billing_models.dart` & `supabase_snapshot_hydrator.dart`):**
   - Tambah enum `PaymentChannel { residentApp, committeeCash, committeeTransfer }`.
   - Tambah field pada `PaymentSubmission`: `paymentChannel`, `recordedByCommittee`, `senderName`, `paidAtDateWib`, `notes` (mengisi `fromJson` dengan fallback aman untuk baris lama).

---

### 3.6 RPC baru / diubah

| RPC | Fungsi |
| --- | --- |
| `record_committee_payment(...)` | Parameter: `p_house_id UUID`, `p_billing_months DATE[]`, `p_payment_method TEXT` (`'transfer'` \| `'cash'`), `p_bank_account_id UUID DEFAULT NULL`, `p_amount_idr BIGINT DEFAULT NULL`, `p_paid_at_date DATE DEFAULT NULL`, `p_proof_url TEXT DEFAULT NULL`, `p_proof_sha256 TEXT DEFAULT NULL`, `p_proof_dhash TEXT DEFAULT NULL`, `p_bank_reference TEXT DEFAULT NULL`, `p_sender_name TEXT DEFAULT NULL`, `p_receiver_label TEXT DEFAULT NULL`, `p_notes TEXT DEFAULT NULL`, `p_client_operation_id UUID DEFAULT gen_random_uuid()`. <br>Menjalankan validasi (§3.4 termasuk `DATE_BEFORE_OPENING_BALANCE`, `BOOK_CLOSED`, `SELF_HOUSE`, anti-bukti-ganda `AB-07` beserta `proof_etag`/`proof_dhash`/`bank_reference_norm`, dan bentrok pending `0112`), menerbitkan tagihan bulan aktif bila rumah impor belum memiliki `bills` di bulan tersebut, mencatat `payments` (`approved`/`underpaid`, `unique_code_idr = 0`, nomor kuitansi `TRF-MNL-...` atau `TUNAI-...`), mengalokasikan `bills` dari bulan tertua, menutup sanggahan `legacy_bill_disputes` yang `pending` pada `bill_id` terkait, mencatat `house_credits` (atau `app.queue_overpayment_credit` bila melebihi ambang `AB-08`), menambah `transactions` pada rekening tujuan, menulis `audit_logs`, dan mengirim notifikasi ke warga rumah tsb (jika sudah ada akun). |
| `record_cash_payment(...)` *(tetap ada)* | Tetap dipertahankan untuk kompatibilitas mundur; mendelegasikan secara internal ke logika `record_committee_payment(..., 'cash', ...)` sehingga ikut terlindungi pagar `AB-08`, `DATE_BEFORE_OPENING_BALANCE`, dan `BOOK_CLOSED`. |
| `reverse_committee_payment(p_payment_id, p_reason, p_client_operation_id)` | Membalikkan pencatatan tunai maupun transfer pengurus dalam 24 jam (menolak `BOOK_CLOSED`, `CREDIT_ALREADY_USED`, dan `SELF_HOUSE`). Jika lewat 24 jam, membuat permintaan persetujuan 2 pengurus di `app.finance_approvals` (`kind = 'reverse_committee_payment'`, menolak `SECOND_OFFICER_REQUIRED` jika pengurus inti hanya 1). Saat pembatalan dieksekusi: otomatis membatalkan usulan `overpayment_credit` yang masih `pending` untuk `p_payment_id` tsb, mengembalikan `bills` & `house_credits`, menulis `transactions` pembalikan pada rekening tujuan, dan `audit_logs`. |

---

### 3.7 Dampak ke menu warga & bagian lain aplikasi

- **Beranda Warga (`W01`)**: Otomatis menampilkan status **Lunas** (atau sisa kewajiban terbaru) segera setelah sinkron/realtime `bills` & `payments` diterima.
- **Kalender Tagihan (`W02`)**: Bulan yang dibayarkan lewat pengurus langsung berwarna hijau **Lunas** (termasuk bulan tahun lalu bila melunasi tunggakan lama).
- **Riwayat Pembayaran & Kuitansi (`W08`)**:
  - Menampilkan nominal, tanggal bayar aktual (`paid_at_date`), nomor kuitansi, dan penanda jelas:
    - *"Dicatat oleh [Nama Pengurus] · Transfer Bank (via WhatsApp)"* untuk `committee_transfer`, atau
    - *"Dicatat oleh [Nama Pengurus] · Pembayaran Tunai"* untuk `committee_cash`.
  - Tombol **"Lihat bukti transfer"** tampil untuk warga dan dapat membuka foto bukti yang diunggah pengurus dari WhatsApp.
- **Status Semua Rumah (`W11` & Matriks Tahunan)**: Rumah langsung tercentang lunas pada bulan-bulan tersebut tanpa membocorkan nominal Rupiah.
- **Kas & Mutasi (`W10` / Pengurus)**: Pemasukan masuk tepat ke rekening bank tujuan (`Bank Mandiri` / `BCA` / `Kas Tunai`) dengan tanggal mutasi yang akurat (`p_paid_at_date`), bukan tercampur ke Kas Tunai.
- **Mode Demo (`KomplekRepository`)**: Mendukung `recordCommitteePayment` lokal untuk metode `transfer` dan `cash`, multi-bulan, lampiran gambar lokal, serta pembatalan 24 jam.

---

## 4. Customer story

**CS-01 — Aplikasi baru dipakai pengurus dulu, warga kirim bukti lewat WhatsApp.**
Sebagai **Ayu (Bendahara)** di komplek yang baru mulai memakai aplikasi sebelum seluruh warga mengunduhnya, saat warga Blok A3 mengirim screenshot bukti transfer BCA Rp200.000 lewat WhatsApp dan dananya sudah masuk mutasi BCA, saya ingin menginput jumlah, bulan, rekening BCA, dan screenshot tersebut atas nama Blok A3, supaya kas BCA tercatat benar dan nanti saat warga A3 membuka aplikasi langsung terlihat sudah bayar.

**CS-02 — Warga sudah pakai aplikasi tapi malas upload sendiri, nitip bukti via WA.**
Sebagai **warga Blok D1** yang terbiasa mengirim bukti transfer lewat grup WhatsApp, ketika saya membuka menu Kalender dan Riwayat Pembayaran di aplikasi, saya ingin bulan tersebut sudah berstatus **Lunas** dengan keterangan *"Dicatat oleh Bendahara"* dan foto bukti transfer saya bisa dibuka di kuitansi aplikasi.

**CS-03 — Warga transfer satu kali untuk melunasi beberapa bulan sekaligus.**
Sebagai **Bendahara**, ketika warga Blok B2 mentransfer Rp800.000 sekaligus lewat WA untuk membayar 4 bulan (`Agu, Sep, Okt, Des 2026`), saya ingin bisa mencentang ke-4 bulan tersebut dalam satu kali pencatatan dan melampirkan 1 foto bukti transfernya.

**CS-04 — Bendahara menginput belasan mutasi masuk sekaligus setelah tanggal jatuh tempo.**
Sebagai **Bendahara** pada tanggal 11 yang sedang mencocokkan mutasi bank dan chat WhatsApp warga, saya ingin tombol **"Simpan & Catat Berikutnya"** dari tab Keuangan agar bisa menginput pembayaran 10–20 rumah dengan cepat tanpa bolak-balik membuka halaman detail tiap rumah.

**CS-05 — Pengurus tidak bisa memanipulasi bukti ganda atau mencatat rumah sendiri.**
Sebagai **Ketua & Pemeriksa Kas**, saya ingin sistem tetap menolak jika foto bukti WA yang sama diunggah dua kali untuk rumah berbeda (`AB-07`) dan menolak jika seorang pengurus mencoba mencatat pembayaran transfer/tunai fiktif untuk rumahnya sendiri (`SELF_HOUSE`).

**CS-06 — Salah pilih rumah atau salah bulan saat menginput.**
Sebagai **Bendahara**, jika saya tidak sengaja menginput bukti WA milik `C2` ke rumah `C3`, saya ingin bisa membatalkan pencatatan tersebut dalam 24 jam agar tagihan `C3` kembali belum lunas dan saldo bank dikoreksi otomatis, lalu menginput ulang ke `C2`.

**CS-07 — Warga baru mendaftar setelah pengurus lebih dulu mencatat pembayarannya.**
Sebagai **warga baru menginstal aplikasi di bulan Februari**, saat akun saya disetujui untuk rumah `A3`, saya ingin langsung melihat bahwa Januari sudah berstatus Lunas lengkap dengan kuitansi dan bukti transfer WA yang dulu pernah saya kirim ke bendahara.

---

## 5. Use case

### UC-01 Pengurus mencatat pembayaran transfer warga dari bukti di luar aplikasi (WhatsApp)

| | |
| --- | --- |
| **Aktor utama** | Pengurus eksekutif (Ketua / Bendahara / Sekretaris) |
| **Prasyarat** | Online; pemanggil adalah pengurus eksekutif aktif; rumah bukan milik sendiri (`!is_own_house`); komplek memiliki rekening bank aktif. |
| **Pemicu** | P04 Detail Rumah → **Catat pembayaran**, atau Tab Keuangan/Verifikasi → **Catat Transfer / Tunai Warga**. |
| **Pascakondisi** | `payments` (`payment_channel = 'committee_transfer'`, `status = 'approved'` atau `'underpaid'`), `bills` lunas/teralokasi, `transactions` masuk ke rekening bank tujuan, foto tersimpan di `payment-proofs/{complex_id}/{house_id}/...`, audit log tercatat, notifikasi terkirim ke warga (jika sudah terdaftar). |

**Alur utama**
1. Pengurus membuka form **Catat Pembayaran Warga** dan memilih rumah (mis. `A3`), atau langsung dari detail rumah `A3`.
2. Pengurus memilih metode **Transfer Bank (via WhatsApp / luar app)** dan memilih **Rekening Tujuan** tempat dana masuk (mis. `Bank Mandiri · Ayu`).
3. Aplikasi menampilkan daftar bulan tagihan rumah yang belum lunas (baik tunggakan lama maupun bulan berjalan/berikutnya yang aktif). Pengurus mencentang 1 atau lebih bulan (mis. `Des 2026` & `Jan 2027`).
4. Nominal otomatis terisi = total sisa tagihan bulan yang dipilih (dapat diedit bila warga transfer kurang/lebih), dan tanggal masuk default = hari ini WIB (dapat diubah ke tanggal mutasi bank).
5. Pengurus melampirkan **foto bukti transfer** yang dikirim warga lewat WhatsApp dan opsional mengisi **Nomor Referensi Mutasi**, **Nama Pengirim**, serta **Catatan**.
6. Pengurus menekan **Simpan Pembayaran**.
7. Aplikasi mengunggah foto ke `payment-proofs/{complex_id}/{house_id}/...` lalu memanggil `record_committee_payment`.
8. Server memvalidasi (`SELF_HOUSE`, anti-duplikat bukti `AB-07`, bentrok pending `0112`), menerbitkan tagihan bulan aktif bila rumah baru diimpor dan belum terbit, melunasi tagihan, menambah saldo rekening bank tujuan, mencatat transaksi & audit log, lalu menampilkan konfirmasi berhasil.

**Alur alternatif**
- 4a. **Bayar lebih**: Jika nominal > sisa tagihan bulan dipilih, kelebihan otomatis masuk ke saldo kredit rumah (`house_credits`) dan tercatat di kuitansi.
- 4b. **Bayar kurang / cicilan**: Jika nominal < sisa tagihan bulan dipilih, status pembayaran menjadi `underpaid`, alokasi mengisi dari bulan tertua, sisa tagihan bulan terakhir tetap `unpaid`.
- 5a. **Hanya ada nomor referensi mutasi tanpa foto** (sesuai `KP-1`): Pengurus dapat mengisi nomor referensi/catatan mutasi tanpa mengunggah gambar.

**Pengecualian**
- `SELF_HOUSE`, `DUPLICATE_PROOF`, `DUPLICATE_BANK_REFERENCE`, `PENDING_TRANSFER_OTHER_MONTHS`, `INVALID_BANK_ACCOUNT`, `INVALID_DATE`.
- Offline → tombol simpan nonaktif dengan pesan *"Butuh koneksi internet"*.

---

### UC-02 Input beruntun beberapa warga sekaligus dari mutasi bank & WA

| | |
| --- | --- |
| **Aktor utama** | Pengurus eksekutif (umumnya Bendahara) |
| **Prasyarat** | Sama seperti UC-01. |
| **Pemicu** | Tab Keuangan/Verifikasi → **Catat Transfer / Tunai Warga**. |
| **Pascakondisi** | Beberapa pencatatan tersimpan berurutan tanpa harus keluar dari form. |

**Alur utama**
1. Bendahara membuka form dari Tab Keuangan, memilih rekening bank default (tetap teringat selama sesi input beruntun).
2. Bendahara memilih rumah pertama, mencentang bulan, mengunggah foto bukti WA, lalu menekan **Simpan & Catat Berikutnya**.
3. Setelah tersimpan dan muncul konfirmasi toast singkat, form langsung mengosongkan rumah & foto bukti namun mempertahankan pilihan rekening dan tanggal mutasi untuk warga berikutnya.

---

### UC-03 Warga melihat status lunas, kuitansi, & bukti transfer di menu warga

| | |
| --- | --- |
| **Aktor utama** | Warga terdaftar (termasuk yang baru mendaftar setelah pembayaran dicatat) |
| **Prasyarat** | Akun warga terhubung aktif ke `house_id` lewat `house_members`. |
| **Pemicu** | Warga membuka aplikasi (`W01` Beranda, `W02` Kalender, `W08` Riwayat & Kuitansi, atau `W11` Status Semua Rumah). |
| **Pascakondisi** | Warga melihat seluruh status pembayaran & bukti transfer yang diinputkan pengurus dengan transparan. |

**Alur utama**
1. Di Beranda (`W01`), kartu iuran menampilkan status **Lunas** (bila tidak ada bulan lain yang menunggak) dan progres warga komplek bertambah.
2. Di Kalender (`W02`), bulan yang dicatat pengurus tampil hijau **Lunas**.
3. Di Riwayat & Kuitansi (`W08`), warga melihat item pembayaran tersebut lengkap dengan:
   - Bulan yang dibayar, nominal, dan tanggal bayar aktual,
   - Nomor kuitansi,
   - Penanda *"Dicatat oleh [Nama Bendahara] · Transfer Bank (via WhatsApp)"* (atau *"Tunai"*),
   - Tombol **"Lihat bukti transfer"** yang mengunduh dan menampilkan screenshot bukti WA yang diunggah pengurus.

---

### UC-04 Pengurus mencatat pembayaran tunai multi-bulan

| | |
| --- | --- |
| **Aktor utama** | Pengurus eksekutif |
| **Prasyarat** | Komplek memiliki akun Kas Tunai aktif; rumah bukan milik sendiri. |
| **Pemicu** | P04 atau Tab Keuangan → **Catat Pembayaran Warga** → pilih metode **Tunai**. |
| **Pascakondisi** | Sama seperti UC-01, namun dana masuk ke akun Kas Tunai (`payment_channel = 'committee_cash'`), bukti foto opsional, dan boleh memilih 1 atau banyak bulan sekaligus (termasuk tunggakan lama). |

---

### UC-05 Membatalkan / mengoreksi catatan pembayaran yang salah input

| | |
| --- | --- |
| **Aktor utama** | Pengurus eksekutif (dan Pengurus kedua bila >24 jam) |
| **Prasyarat** | Pembayaran memiliki `recorded_by_committee = true`, status belum `reversed`, dan rumah bukan milik pemanggil (`SELF_HOUSE`). |
| **Pemicu** | P04 Detail Rumah → daftar *Pencatatan 24 jam terakhir* → **Batalkan pencatatan**. |
| **Pascakondisi** | Status `payments` menjadi `reversed`, alokasi pada `bills` dan `house_credits` dikembalikan ke kondisi semula, saldo rekening bank/kas dikurangi kembali dengan `transactions` pembalikan, dan audit log tercatat. |

---

## 6. Edge case

| # | Situasi | Perilaku yang diharapkan |
| --- | --- | --- |
| 1 | **Rumah belum punya akun warga saat pembayaran dicatat** | Pencatatan tetap berhasil karena `payments` dan `bills` terikat ke `house_id`. Ketika warga mendaftar beberapa minggu kemudian, ia langsung melihat status Lunas, kuitansi, dan bukti fotonya di `payment-proofs/{complex_id}/{house_id}/...`. |
| 2 | **Rumah baru diimpor dan tagihan bulan ini belum terbentuk di `bills`** | `record_committee_payment` otomatis menerbitkan tagihan bulan aktif (`issue_house_bills_for_month`) sebelum mengalokasikan pembayaran, selama komplek sudah menetapkan tarif iuran dan rumah tidak berstatus kosong-bebas. |
| 3 | **Warga mengirim foto bukti yang sama ke WA pengurus dan juga sempat upload sendiri di aplikasi** | Jika kiriman warga masih `pending` untuk bulan yang sama saja → otomatis digantikan dan warga diberi notifikasi. Jika warga sudah `pending` mencakup bulan lain → ditolak dengan `PENDING_TRANSFER_OTHER_MONTHS` agar bendahara memproses antrean verifikasi dulu. Jika sudah `approved` → `DUPLICATE_PROOF` menolak duplikasi. |
| 4 | **Warga tidak sengaja mengirim foto bukti WA yang sama dua kali di hari berbeda** | `proof_etag` di server (`AB-07`) mendeteksi hash file sama dan menolak dengan `DUPLICATE_PROOF`. |
| 5 | **Satu transfer gabungan di WA membayar 3 bulan (termasuk tunggakan lama 2026 + Jan 2027)** | Semua bulan dipilih dalam satu `record_committee_payment`; `payment_allocations` mencatat porsi tiap `bill`, satu transaksi pemasukan tercatat pada tanggal mutasi rekening aktif. |
| 6 | **Warga transfer 30 Des, sedangkan Saldo Awal rekening baru diset per 1 Jan** | Jika bendahara mengisi `p_paid_at_date = 30 Des`, server menolak dengan `DATE_BEFORE_OPENING_BALANCE` agar uang yang sudah termasuk Saldo Awal tidak terhitung dua kali (arahkan pakai status *Lunas Pra-Aplikasi*). Jika uang baru masuk mutasi 2 Jan setelah saldo awal 1 Jan, isi `p_paid_at_date = 2 Jan`. |
| 7 | **Warga transfer di bulan yang bukunya sudah ditutup (`close_monthly_book`)** | Server menolak `BOOK_CLOSED` bila `p_paid_at_date` jatuh di bulan yang sudah tutup buku; bendahara mencatat dengan tanggal hari ini di bulan yang masih terbuka dan menuliskan tanggal transfer asli di catatan. |
| 8 | **Bendahara menginput 60 screenshot bukti WA pada tanggal 10–11** | Kuota unggah pengurus dinaikkan ke `per_committee_daily = 300` (`AB-04`) dan foto dikompres <1 MB sebelum upload sehingga tidak terblokir di unggahan ke-31. |
| 9 | **Salah input bukti WA ke rumah `C3`, lalu dibatalkan dan diinput ulang ke `C2`** | Karena status `C3` menjadi `reversed`, `proof_etag` dan `bank_reference_norm` otomatis bebas dari indeks unik aktif (`0093`). Aplikasi mengunggah ulang file ke folder `/{complex_id}/{house_C2_id}/...` sehingga warga `C2` dapat membaca buktinya. |
| 10 | **Pengurus input kelebihan bayar besar (>Rp1 juta atau >3× tagihan)** | Mengikuti `AB-08`: tagihan lunas, tetapi kelebihan saldonya ditahan di `app.finance_approvals` (`overpayment_credit`) sampai disetujui pengurus kedua. Bila pembayaran dibatalkan sebelum kredit disetujui, usulan kredit otomatis ditolak. |
| 11 | **Pengurus mencoba input bukti WA untuk rumahnya sendiri (termasuk komplek 1 pengurus)** | Ditolak server dengan `SELF_HOUSE`; tombol pencatatan di detail rumah sendiri menampilkan penjelasan dan (bila pengurus inti baru 1 orang) pintasan *"Undang pengurus inti kedua"*. |
| 12 | **Warga meminta pembatalan atau koreksi salah input setelah lewat 24 jam** | Pembatalan langsung ditolak (`REVERSAL_WINDOW_EXPIRED`); harus melalui usulan persetujuan pengurus kedua (`app.finance_approvals` kind `'reverse_committee_payment'`, menolak `SECOND_OFFICER_REQUIRED` jika pengurus hanya 1). |
| 13 | **Foto bukti dari WhatsApp ukurannya >1 MB (batas bucket `payment-proofs`)** | Aplikasi mengompres gambar lebih dulu di sisi klien sebelum upload (memakai kompresi bukti transfer yang sudah ada di aplikasi) agar selalu lolos batas 1 MB bucket. |
| 14 | **Klik dua kali / koneksi terputus tepat saat menyimpan** | `p_client_operation_id` + `sync_queue_receipts` menjamin pengiriman ulang mengembalikan hasil pertama tanpa menambah saldo rekening dua kali. |
| 15 | **Transfer ternyata palsu / gagal kliring setelah sempat diinput pengurus** | Pengurus membatalkan pencatatan lewat UC-05 dengan alasan *"Mutasi tidak ditemukan / gagal kliring"*, status tagihan kembali `unpaid`, dan warga mendapat notifikasi jika sudah terdaftar. |
| 16 | **Komplek besar (>150 rumah): riwayat `P04` melampaui 500 baris snapshot `payments`** | Detail rumah `P04` memuat riwayat pembayaran rumah tersebut secara terfokus (bila perlu lewat query per `house_id` / paged) agar catatan 24 jam terakhir & riwayat rumah tidak hilang terpotong batas 500 baris global. |
| 17 | **Mode offline & mode demo** | Pencatatan wajib online (tombol nonaktif saat offline, bukan masuk antrean lokal, karena butuh verifikasi rekening & upload bukti). Mode demo menyediakan alur identik secara lokal di `KomplekRepository`. |

---

## 7. Keputusan untuk direview bareng

Sebelum implementasi dimulai, berikut **5 poin keputusan** khusus untuk fitur ini agar kita sepakati bersama:

| # | Topik | Pilihan | Rekomendasi |
| --- | --- | --- | --- |
| **KP-1** | **Syarat bukti saat pengurus input Transfer Bank (via WA)** | **(A)** Foto bukti transfer **wajib** diunggah setiap kali pilih Transfer Bank. <br>**(B)** Wajib isi **minimal salah satu**: foto bukti transfer WA **atau** nomor referensi mutasi bank (foto sangat disarankan). | **Pilihan (B)**. Terkadang warga hanya menginfokan *"Sudah transfer Rp200rb ke Mandiri a.n. Budi"* dan bendahara mengecek langsung di mutasi m-banking tanpa gambar; mewajibkan minimal salah satu (foto ATAU referensi mutasi) menjaga jejak audit tanpa memblokir bendahara. |
| **KP-2** | **Notifikasi ke warga saat pengurus mencatat pembayaran** | **(A)** Kirim notifikasi push & in-app ke akun warga rumah tersebut (*"Pembayaran iuran Anda telah dicatat oleh Bendahara"*). <br>**(B)** Diam-diam saja di riwayat tanpa notifikasi. | **Pilihan (A)** untuk transaksi baru pasca-onboarding (memberi kepastian instan ke warga). Untuk migrasi massal pra-aplikasi tetap memakai mekanisme [Migrasi_komplek_dan_tunggakan_lama.md](./Migrasi_komplek_dan_tunggakan_lama.md). |
| **KP-3** | **Pengisian nominal transfer oleh pengurus** | **(A)** Otomatis mengikuti total tagihan bulan dipilih (terkunci). <br>**(B)** Terisi otomatis = total tagihan bulan dipilih, namun **boleh diedit** untuk mendukung kurang bayar (`underpaid`) maupun lebih bayar (`house_credits`). | **Pilihan (B)**. Di WhatsApp sering terjadi warga transfer kurang Rp10.000 atau sekalian menitip lebih Rp50.000; mekanisme `underpaid` dan `house_credits` di server (`0062`/`0064`) sudah siap menanganinya. |
| **KP-4** | **Batas pembatalan mandiri oleh pengurus** | **(A)** Bebas dibatalkan dalam 24 jam (selama bukan rumah sendiri), lewat 24 jam wajib persetujuan pengurus kedua (`AB-26`). <br>**(B)** Setiap pembatalan selalu butuh 2 pengurus. | **Pilihan (A)**. Konsisten dengan `reverse_cash_payment` di `0064` yang sudah memakai jendela 24 jam untuk perbaikan salah klik cepat, lalu memperketat setelah 24 jam. |
| **KP-5** | **Tampilan di Riwayat Pembayaran Warga (`W08`)** | **(A)** Tampilkan badge eksplisit *"Dicatat oleh [Nama Pengurus] · Transfer via WA"* / *"Tunai"*, tetap izinkan warga membuka foto bukti transfer yang diunggah pengurus. <br>**(B)** Tampilkan sama persis seperti upload warga sendiri. | **Pilihan (A)**. Memberi transparansi penuh (warga tahu siapa pengurus yang mencatat & tetap bisa melihat bukti transfernya kapan saja sebagai arsip). |

---

## 8. Tasklist implementasi

Daftar tugas pelacakan implementasi (`CI-01`–`CI-18`) dipisahkan ke dokumen tasklist tersendiri agar menjadi satu sumber kebenaran (*single source of truth*) beserta target file, dependensi, dan kriteria penerimaan tiap task:

- **Tasklist lengkap:** [docs/tasklist-catat-iuran-pengurus.md](../tasklist-catat-iuran-pengurus.md)

Ringkasan tahapan:

| Tahap | Rentang ID | Fokus |
| --- | --- | --- |
| Tahap 1 — Server | `CI-01`–`CI-06` | Skema `payments` & alokasi multi-bulan, Storage RLS pengurus + kuota `per_committee_daily = 300`, RPC `record_committee_payment` & `reverse_committee_payment` (`AB-07`, `AB-08`, `AB-26`, `SELF_HOUSE`, `BOOK_CLOSED`, `DATE_BEFORE_OPENING_BALANCE`), auto-tagihan hasil impor, & pgTAP |
| Tahap 2 — Data & Domain | `CI-07`–`CI-10` | Model `PaymentChannel` & `PaymentSubmission`, hydrator/delta sync, upload bukti pengurus & fetch per rumah, `SupabaseRpcGateway`, `KomplekRepository` (cloud + demo), & unit test |
| Tahap 3 — UI Pengurus | `CI-11`–`CI-13` | Dialog terpadu **Catat Pembayaran Warga** di `P04`, tombol cepat + *Simpan & Catat Berikutnya* di Tab Keuangan, daftar batal 24 jam & antrean `AB-26` |
| Tahap 4 — UI Warga | `CI-14`–`CI-15` | Riwayat & kuitansi `W08` (label metode, badge *"Dicatat oleh Pengurus · Transfer via WA"*, lihat bukti) + refresh instan `W01`, `W02`, `W11` |
| Tahap 5 — QA & Docs | `CI-16`–`CI-18` | Lokalisasi 5 bahasa (`id`, `en`, `jv`, `su`, `bew`), widget test (termasuk `360 dp`), & pembaruan dokumen sinkron/UAT |
