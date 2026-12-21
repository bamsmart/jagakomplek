# Migrasi Komplek Lama & Tunggakan Periode Sebelumnya

> Analisis mendalam, customer story, use case, keputusan desain untuk direview bersama, dan tasklist implementasi bagi komplek yang sudah berjalan sebelumnya (dari catatan WhatsApp, Excel, atau buku kas manual) dan berpindah ke aplikasi **Jaga Komplek** dengan membawa catatan tunggakan maupun pembayaran di muka periode sebelumnya.
>
> Dokumen terkait: [`docs/rancangan/Rancangan-Aplikasi-Komplek.md`](../rancangan/Rancangan-Aplikasi-Komplek.md) (§Saldo awal), [`docs/usecase/Onboarding.md`](./Onboarding.md), [`docs/usecase/Pergantian_pengurus.md`](./Pergantian_pengurus.md), [`docs/usecase/Catat_iuran_oleh_pengurus.md`](./Catat_iuran_oleh_pengurus.md) (mode pengurus dulu & catat bukti transfer via WhatsApp).

> **Status 21 Des 2026 — Selesai dibangun.** Server: migrasi `0127_migrasi_komplek_tunggakan_lama.sql` + pgTAP `79_legacy_arrears_migration_test.sql`. Aplikasi: layar **Migrasi & Tunggakan Lama** (`admin_legacy_migration_view.dart`), impor Excel kolom tunggakan, `P04` riwayat & koreksi, antrean sanggahan, Beranda/Tagihan/Bayar warga lintas tahun, dan tab **Matriks Tahunan** (`yearly_house_matrix_view.dart`). Tes: `test/domain/legacy_arrears_parser_test.dart`, `test/data/legacy_migration_repo_test.dart`, `test/ui/legacy_arrears_migration_test.dart`. Rincian per task di [`docs/tasklist-migrasi-tunggakan-lama.md`](../tasklist-migrasi-tunggakan-lama.md).

---

## 1. Ringkasan & Studi Kasus Nyata

Banyak komplek perumahan tidak memulai dari nol. Sebelum memakai aplikasi, mereka sudah bertahun-tahun menjalankan IPL melalui catatan Excel, buku kas, dan pengumuman berkala di grup WhatsApp.

Dari studi kasus nyata grup warga komplek (**"All of Warga GU"**, transisi Desember 2026 → Januari 2027), terlihat 4 pola penting yang **wajib** ditangani aplikasi:

1. **Tunggakan sering tidak berurutan ("bolong-bolong").**
   Pada rekap akhir tahun 2026 oleh pengurus lama:
   - Sebagian rumah menunggak 1 bulan (`A3 ❌ Des`, `B1 ❌ Des`),
   - Sebagian menunggak berurutan (`C4 ❌ Agu Sep Okt Nov Des`, `D1 ❌ Sep Okt Nov Des`, `G6 ❌ Okt Nov Des`),
   - Sebagian **melompati bulan** (`A4 ❌ Okt Des` — sudah bayar Nov 2026; `B2 ❌ Agu Sep Okt Des` — sudah bayar Nov 2026; `B5 ❌ Agu Sep Des` — sudah bayar Okt & Nov 2026).
   Karena itu, model migrasi yang hanya menyimpan *"lunas sampai bulan X"* **tidak valid** untuk kasus nyata seperti `A4`, `B2`, dan `B5`.

2. **Peralihan aplikasi sering bersamaan dengan pergantian pengurus & rekening baru.**
   Pengurus 2026 (Mas Jabar F3) menutup rekap tunggakan 2026, lalu per 1 Januari 2027 pembayaran masuk ke rekening Bendahara 2027 (Bank Mandiri a.n. Ayu Sipa Khairiyah) dengan tarif Rp200.000/bulan, jatuh tempo tanggal 10, dan blast status tanggal 11.
   Artinya ada **pemisahan akuntansi yang ketat**:
   - **Kas yang sudah terkumpul** sebelum tanggal mulai aplikasi → masuk sebagai **Saldo Awal (`opening_balances`)**.
   - **Tunggakan 2026 (`Agu–Des 2026`) yang baru dibayar pada 2027** → masuk sebagai **pemasukan kas aktif 2027 (`transactions`)** di rekening pengurus baru, sekaligus melunasi tagihan bulan 2026 tersebut (tidak boleh menggelembungkan saldo awal).
   - **Bulan berjalan/depan yang sudah telanjur dibayar ke pengurus lama** (mis. warga sudah membayar Jan–Jun 2027 pada Des 2026 dan uangnya sudah tergabung di saldo awal) → harus ditandai **Lunas pra-aplikasi** tanpa menambah transaksi pemasukan baru di kas 2027.

3. **Sebagian besar warga belum mendaftar akun saat migrasi dilakukan.**
   Pengurus baru perlu memasukkan daftar rumah **beserta tunggakan lamanya lebih dulu** pada hari pertama setup—jauh sebelum seluruh pemilik/penghuni mengunduh aplikasi dan menyambungkan akun ke rumah masing-masing. Saat warga nanti mendaftar dan disetujui pengurus, catatan tunggakan lama rumahnya harus **otomatis terikat**, bukan tertimpa atau hilang.

4. **Warga meminta tampilan matriks 12 bulan read-only ("semacam spreadsheet") + pengurus butuh rekap blast WhatsApp.**
   Dalam chat warga GU, seorang warga (`+62 897-2226-669`) secara khusus menyarankan:
   > *"Mohon izin saran dibuatkan semacam spreadsheet (hanya view/lihat dan tidak bisa di edit) agar bisa di lihat semua bulan ditahun tersebut apakah sudah bayar atau belum, sebab kadang lupa dan terlewat."*
   Selain itu, pengurus juga membutuhkan format salin teks rekap tunggakan ala WhatsApp (`A3 ❌ Des`, `B2 ❌ Agu Sep Okt Des`) tanpa menampilkan nominal Rupiah agar privasi rumah lain tetap terjaga sesuai rancangan.

---

## 2. Kondisi saat ini (temuan audit di kode)

Audit terhadap schema Supabase (`0001`–`0125`) dan codebase Flutter menemukan **13 celah konkret**:

| # | Area | Kondisi saat ini di kode | Celah / Dampak |
| --- | --- | --- | --- |
| 1 | **Dokumen use case** | Hanya ada 1 paragraf singkat di `docs/rancangan/Rancangan-Aplikasi-Komplek.md` (§Saldo awal, baris 636). | Belum ada spesifikasi alur data, UI, RPC, edge case, maupun tasklist implementasi. |
| 2 | **Checklist kesiapan (`tunggakanLama`)** | `ReadinessItem.tunggakanLama` di `lib/domain/models/onboarding_models.dart` dan kartu setup `admin_onboarding_views.dart:234` mengarahkan ke bagian *Iuran & mutasi*. | `get_complex_readiness()` di `0020_onboarding_readiness.sql:284-334` **tidak pernah mengembalikan key `'tunggakan_lama'`**. Item ini hanya bisa di-*skip* (`set_setup_item_dismissed`), tidak punya layar input maupun status selesai otomatis. |
| 3 | **Impor Excel rumah (P30)** | `ExcelHouseImporter` (`lib/ui/features/pengurus/excel_house_importer.dart`) dan RPC `import_houses` (`0042`, `0058:4127`) hanya menerima `Blok, Nomor, Gang, Status, Nama Pemilik, Nomor HP`. | Server `import_houses` mengabaikan kolom nama/HP, **tidak menerbitkan tagihan bulan ini**, dan **tidak mendukung** kolom bulan menunggak, tarif historis, total tunggakan lama, maupun bulan lunas di muka. |
| 4 | **Backdate tarif & terbit tagihan mundur** | `set_fee_rate` (`0031`, `0113`) menolak `effective_month <= v_this_month` (`RATE_BACKDATE`). `issue_house_bills_for_month` hanya dijalankan ke depan saat pendaftaran warga disetujui (`0060:519`, `0123:351`). | Tidak ada mekanisme legal di server untuk menerbitkan `bills` periode sebelum bulan berjalan (`< app_start_month`), termasuk bila tarif tahun lalu berbeda (mis. 2026 Rp150.000 vs 2027 Rp200.000). Catatan: kolom `bills.component_id` di `0001_initial_schema.sql:185` sudah **nullable** dan `supabase_snapshot_hydrator.dart:320` aman jika `null`. |
| 5 | **Beranda warga (`WargaHomeView`)** | `lib/ui/features/warga/warga_home_view.dart:36-41` hanya menjumlahkan `bills` untuk `currentMonth`, dan menyembunyikan tombol bayar jika `currentMonth` sudah lunas (`if (!isPaid)` di baris 508). | Jika rumah sudah bayar Jan 2027 tetapi masih menunggak Okt & Des 2026, Beranda menampilkan **"Lunas · Semua iuran bulan ini sudah lunas"** dan menyembunyikan tombol **Bayar sekarang**. |
| 6 | **Kalender tagihan warga (`BillsCalendarView`)** | `lib/ui/features/warga/bills_and_payment_views.dart:163-192, 281` hanya membuat tab tahun `[_baseYear, _baseYear + 1]` dan menghitung `openMonths`/`openTotal` hanya dari `_selectedYear`. | Pada tahun 2027, tagihan menunggak tahun **2026 tidak muncul di tab tahun** dan hero total bisa mengklaim **"Tidak ada tunggakan"** padahal ada tunggakan 2026. |
| 7 | **Layar bayar warga (`PayDuesView`)** | `lib/ui/features/warga/bills_and_payment_views.dart:803-841, 1682-1700` mengabaikan `widget.draft.selectedMonths` dari kalender dan hanya mengambil `unpaid.take(_draft.monthCount)` dengan chip tetap `[1, 3, 6, 12]`. RPC `submit_payment_idempotent` (`0094:353`) membatasi maksimal **24 bulan** (`TOO_MANY_MONTHS`). | Warga yang menunggak 4 bulan 2026 + ingin bayar Jan 2027 (5 bulan), atau memilih bulan spesifik, tidak punya opsi yang pas. Bila tunggakan >24 bulan, pengiriman terblokir `TOO_MANY_MONTHS` tanpa panduan batch/cicilan. |
| 8 | **Matriks tahunan read-only ("Spreadsheet")** | `AllHousesStatusView` (`W11`, `lib/ui/features/warga/kas_and_status_views.dart:322-582`) hanya menampilkan grid status **1 bulan berjalan**. | Belum ada tampilan matriks 12 bulan per tahun (`Rumah × Jan..Des`, read-only, tanpa nominal Rupiah) seperti permintaan warga di screenshot 2. |
| 9 | **Daftar & detail rumah pengurus (P04)** | `AdminHousesResidentsSection` (`lib/ui/features/pengurus/admin_residents_billing_views.dart:737-740, 1177`) filter tab *"Belum bayar"* dan tombol *"Catat tunai"* hanya memakai `currentMonth`. | Rumah yang lunas bulan ini tapi menunggak bulan/tahun lalu lolos dari filter *"Belum bayar"*. Bendahara juga tidak bisa mencatat pembayaran tunai untuk bulan tunggakan lama lewat detail rumah. *(Di server, `record_cash_payment` di `0064`/`0112` sebenarnya sudah menerima parameter `p_month` apa saja dan tidak wajib punya warga terdaftar di rumah tsb.)* |
| 10 | **Sanggahan data awal oleh warga** | Rancangan (§Saldo awal) menyebut masa cek warga bisa *"menyanggah"* data awal sebelum dikunci. Saat ini layar sanggah (`W12-Sanggah-penolakan`) hanya untuk bukti transfer yang ditolak (`payment_id`). | Tidak ada alur resmi bagi warga untuk melapor *"Okt 2026 saya sudah bayar via rekening lama, ini buktinya"* sebelum data migrasi dikunci. |
| 11 | **Kunci data awal (`is_locked`)** | `lock_initial_setup()` (`0058:4194`) hanya menulis `configurations['initial_setup_locked'] = true`. Kolom `opening_balances.is_locked` (`0020:142`) dicek saat `set_opening_balance`, tetapi tidak pernah diubah menjadi `TRUE`. | Penguncian saldo awal & tunggakan lama belum terpadu, dan belum ada mekanisme koreksi pasca-kunci dengan persetujuan dua pengurus (`AB-26`). |
| 12 | **Daftar kunci pengaturan (`AB-30`) & `finance_approvals` (`AB-26`)** | `0084_ab30_daftar_kunci_pengaturan.sql` membatasi semua kunci `configurations` lewat `app.config_key_rule()`. `app.finance_approvals.kind` (`0091`/`0094`) hanya mengizinkan 6 jenis tetap. | Setiap kunci baru wajib didaftarkan di `app.config_key_rule()`, dan koreksi pasca-kunci wajib memperluas `CHECK` constraint `finance_approvals`, `list_finance_approvals()`, `decide_finance_approval()`, serta `app.send_weekly_finance_summary()`. |
| 13 | **3 Generator tagihan terpisah (`0031`, `0062`)** | Tagihan rutin diterbitkan di 3 fungsi berbeda: `issue_house_bills_single_month`, `generate_monthly_bills`, dan `job_generate_monthly_bills` (`pg_cron`). Ketiganya hanya mengecek bentrok berdasarkan `component_id`. | Bila `legacy_prepaid` disimpan dengan `component_id = NULL`, ketiga generator akan **tetap menerbitkan tagihan rutin `unpaid`** pada bulan yang sudah lunas pra-aplikasi (tagihan ganda!). |
| 14 | **Batas 8.000 baris `bills` tertutup di snapshot (`supabase_data_gateway.dart:1718`)** | `_selectAllBillsOptional` memuat semua tagihan `open` tetapi membatasi tagihan `closed` (`paid`/`exempt`) maks. 8.000 baris terbaru. | Pada komplek besar (>150 rumah) setelah berjalan 2–3 tahun, status `paid` tahun lama (mis. 2026) dapat terpotong pada Matriks Tahunan `W11` bila tidak memakai RPC agregat khusus per tahun. |
| 15 | **Rekap teks blast WhatsApp & normalisasi alamat** | Belum ada fitur ekspor/salin teks daftar tunggakan per rumah tanpa nominal; teks WA nyata menulis `A4`/`B2` tanpa pemisah blok-nomor. | Pengurus masih mengetik manual di WA, dan parser teks WA berisiko salah memecah `A12` (`A-12` vs `A1-2`) bila tidak dicocokkan ketat ke daftar `houses` yang sudah ada. |

---

## 3. Analisis

### 3.1 Aktor

| Aktor | Peran di alur |
| --- | --- |
| **Pengurus Eksekutif** (Ketua / Bendahara / Sekretaris) | Menetapkan bulan mulai pakai aplikasi (*cut-off*), mengimpor/menginput rumah beserta tunggakan lama dan bulan lunas di muka, memverifikasi sanggahan warga, mencatat pembayaran tunai atas tunggakan lama, dan mengunci data awal. |
| **Pengurus Kedua (Penyetuju)** | Wajib menyetujui penghapusan/pengurangan tunggakan lama pada rumah pengurus pembuat perubahan (anti *self-approval*), serta menyetujui koreksi bila data awal sudah dikunci (`AB-26`). |
| **Pemeriksa Kas** | Membaca riwayat tunggakan lama, log penyesuaian, dan memastikan tidak ada duplikasi antara saldo awal dengan pelunasan tunggakan pasca-migrasi. |
| **Warga Terdaftar** | Mengecek kalender & matriks 12 bulan untuk memastikan catatan awal rumahnya benar, mengajukan sanggahan bila ada bulan yang sebenarnya sudah dibayar, dan melunasi tunggakan lama via transfer atau tunai. |
| **Warga Belum Terdaftar** | Rumah dan tunggakannya sudah tercatat lebih dulu; saat nanti mendaftar (`UC-07` Onboarding) atau menerima undangan (`UC-03`), seluruh tagihan historis otomatis melekat ke akunnya. |
| **Server (Supabase)** | Menjamin integritas akuntansi (memisahkan saldo awal, lunas pra-aplikasi, dan pelunasan pasca-aplikasi), mencegah dobel tagihan, dan menegakkan pagar keamanan (`SELF_HOUSE`, `AB-26`, `AB-30`). |

### 3.2 Prinsip & keputusan desain (rekomendasi)

1. **Tetapkan `app_start_month` (*cut-off*) secara eksplisit per komplek.**
   Contoh pada kasus GU: `app_start_month = 2027-01-01`.
   - Bulan `< app_start_month` (mis. `2026-08` s.d. `2026-12`) dikategorikan sebagai **periode pra-aplikasi (historis)**.
   - Bulan `>= app_start_month` (mis. `2027-01` dst.) dikategorikan sebagai **periode berjalan di aplikasi**.
   Default untuk komplek baru tetap bulan saat komplek dibuat (`v_this_month`), dapat dimundurkan hanya saat `initial_setup_locked = false` (selama belum ada transaksi/tagihan yang bertentangan).

2. **Dukung tunggakan per bulan secara eksplisit (termasuk bolong-bolong) DAN opsi total gelondongan (*lump-sum*).**
   - **Mode per bulan (disarankan & utama):** Pengurus mencatat daftar bulan yang menunggak per rumah (mis. `A4 -> [2026-10, 2026-12]`), baik melalui impor Excel, grid cepat di aplikasi, maupun detail rumah. Tiap bulan membuat baris `bills` dengan `bill_origin = 'legacy_arrears'`, `billing_month` = bulan tunggakan, `amount_idr` = tarif historis bulan tersebut (default mengikuti tarif berjalan, dapat diubah bila tarif tahun lalu berbeda, mis. Rp150.000).
   - **Mode gelondongan (*lump-sum*, fallback):** Jika komplek lama hanya punya catatan total utang per rumah tanpa rincian bulan (mis. `"Blok B7 kurang bayar Rp450.000 sebelum 2027"`), sistem membuat 1 baris `bills` dengan `bill_origin = 'legacy_lumpsum'`, `billing_month = app_start_month - 1 bulan` (atau `cut_off_month - 1`), dan `item_label = 'Tunggakan lama sebelum aplikasi'`. Ini bisa dicicil/dibayar penuh tanpa merusak kalender per bulan.

3. **Pisahkan akuntansi dengan tegas antara *Saldo Awal*, *Lunas Pra-Aplikasi*, dan *Pelunasan Tunggakan Lama*.**

   | Situasi di dunia nyata | Dampak ke `opening_balances` | Dampak ke `bills` | Dampak ke `transactions` (kas berjalan) |
   | --- | --- | --- | --- |
   | Uang iuran 2026 yang sudah diterima pengurus lama & diserahkan ke pengurus baru | **Termasuk** dalam nominal saldo awal per tanggal mulai | Bulan 2026 yang sudah lunas tidak menunggak | **Tidak** buat transaksi pemasukan baru |
   | Warga sudah bayar di muka (mis. Jan–Jun 2027 dibayar Des 2026 ke pengurus lama, uangnya ikut di saldo awal) | **Sudah termasuk** dalam saldo awal | Buat `bills` untuk `2027-01..2027-06` berstatus `paid` dengan `bill_origin = 'legacy_prepaid'` (atau tanda terima `'PRA-APLIKASI'`) | **Tidak** buat transaksi pemasukan baru (mencegah *double counting*!) |
   | Tunggakan 2026 (`Agu–Des 2026`) yang baru ditransfer/dibayar tunai pada Jan 2027 ke pengurus baru | **Tidak** mengubah saldo awal | `bills` (`legacy_arrears`) berubah dari `unpaid` → `paid` saat diverifikasi/dicatat tunai | **Ya**, tercatat sebagai `income` di rekening aktif 2027 pada tanggal bayar 2027 |

4. **3 jalur input untuk pengurus (ringan dipakai di HP maupun laptop).**
   - **Jalur A — Impor Excel terstruktur (perluasan P30):** Cocok untuk komplek yang sudah punya rekap di Excel/Google Sheets. Mendukung kolom baru opsional: `Bulan Menunggak` (format fleksibel: `2026-08; 2026-10; 2026-12` atau `Agu 2026, Okt 2026`), `Tarif Lama / Bulan`, `Nominal Tunggakan Lama`, `Lunas s.d. Bulan` / `Bayar Di Muka Bulan`. Jika kolom baru kosong, impor tetap bekerja identik seperti sekarang (backward compatible).
   - **Jalur B — Input Cepat Grid Tunggakan di Aplikasi (tanpa Excel):** Cocok untuk kasus seperti screenshot 1! Pengurus memilih rentang bulan historis (mis. `Agu–Des 2026`) dan tarif default historis (mis. Rp150.000 atau Rp200.000), lalu tinggal mencentang bulan-bulan yang **belum bayar** di samping tiap rumah (`A4: [x] Okt [x] Des`, `B2: [x] Agu [x] Sep [x] Okt [x] Des`). Fitur *"Tempel daftar dari WhatsApp"* (parser deterministik lokal) **hanya mencocokkan terhadap daftar `houses` yang sudah ada** berbasis kunci normalisasi `normalize(block) + normalize(number)`; baris yang tidak cocok atau ambigu (mis. `A12` cocok ke `A-12` dan `A1-2`) ditandai kuning agar dipilih manual dan **tidak pernah otomatis membuat rumah baru**.
   - **Jalur C — Edit Per Rumah di P04 Detail Rumah:** Untuk penyesuaian satu rumah (tambah tunggakan, ubah nominal sisa akibat bayar sebagian pra-aplikasi, bebaskan/hapus tunggakan karena salah catat, atau tandai lunas pra-aplikasi).

5. **Rumah belum punya akun warga tetap bisa punya tagihan historis & dicatat bayar tunai/transfer.**
   - `bills` hanya bergantung pada `house_id`, bukan `user_id`.
   - Saat warga rumah tersebut baru mendaftar belakangan dan disetujui (`approve_registration` / `decide_committee_join_request`), server mengikat `house_members` ke `house_id` yang sudah ada, **mempertahankan seluruh `bills` historis (`legacy_*`) tanpa duplikasi**, dan hanya menerbitkan tagihan rutin dari `GREATEST(app_start_month, v_this_month)` yang belum ada (melewati bulan bertanda `legacy_prepaid`).
   - Selama warga belum terdaftar, pengurus tetap bisa mencatat pembayaran **transfer WA maupun tunai** atas tunggakan lama maupun bulan berjalan rumah tersebut (lihat [Catat_iuran_oleh_pengurus.md](./Catat_iuran_oleh_pengurus.md)).

6. **Integritas tagihan ganda, `house_credits`, & kenaikan tarif.**
   - **Ketiga generator tagihan rutin** (`issue_house_bills_single_month`, `generate_monthly_bills`, dan `job_generate_monthly_bills` di `0031`/`0062`) **wajib** melewati penerbitan tagihan rutin pada `(house_id, billing_month)` yang sudah memiliki baris `bill_origin = 'legacy_prepaid'`.
   - **`legacy_prepaid` berstatus `paid` (bukan `exempt`)**, sehingga tetap dihitung sebagai rumah lunas di `collectionProgressForMonth` dan tampil sebagai *"Lunas (Pra-aplikasi)"* di Kalender & Matriks Tahunan.
   - **Tidak otomatis memakan `house_credits`:** Saat memasukkan `legacy_arrears` / `legacy_lumpsum`, server **tidak** memanggil `app.apply_house_credits_to_bill_impl` agar migrasi tidak diam-diam menggerus saldo kredit pasca-aplikasi.
   - **Kenaikan tarif (`set_fee_rate`) atas bulan `legacy_prepaid`:** Bulan `legacy_prepaid` diperlakukan sama seperti bulan `paid` lain (tidak diubah nominal dasarnya; bila pengurus menaikkan tarif untuk bulan depan, selisih kenaikan tarif tetap mengikuti aturan `0031` kecuali pengurus memilih membebaskannya).

7. **Warga melihat seluruh tunggakan lintas tahun & bisa memilih cara bayar yang jelas.**
   - **Beranda (`WargaHomeView`)**: Kartu utama menampilkan tagihan bulan ini **dan** banner/baris rincian *"Ditambah tunggakan periode sebelumnya: X bulan (Rp...)"* sehingga status rumah tidak pernah terlihat "Lunas" bila masih punya tunggakan tahun lalu, dan tombol **Bayar** tetap tampil.
   - **Kalender (`BillsCalendarView`)**: Tab tahun dibangun dinamis dari seluruh tahun yang memiliki `bills` pada rumah tersebut (termasuk tahun sebelum `nowWib.year`, mis. `2026`, `2027`, `2028`), dengan label khusus *"Pra-aplikasi"* pada bulan `< app_start_month`. Hero ringkasan menghitung total kewajiban lintas seluruh tahun.
   - **Layar Bayar (`PayDuesView`)**:
     - Menghormati `selectedMonths` dari kalender atau menyediakan preset cepat yang relevan: *"Tunggakan lama (N bln)"*, *"Lunas s.d. bulan ini"*, *1, 3, 6, 12 bulan*.
     - Mengurutkan dari bulan tertua (*oldest-first*) secara default agar tidak menumpuk tunggakan lama; bila warga sengaja melompati tunggakan lama (hanya bayar bulan ini), tampilkan peringatan jelas di layar warga dan tanda *"Ada tunggakan lebih lama yang belum dibayar"* di antrean verifikasi pengurus (sesuai aturan rancangan baris 195).
     - Jika tunggakan >24 bulan, pecah otomatis atau izinkan batas batch khusus pelunasan di klien/server dengan pesan yang jelas.

8. **Matriks Tahunan Read-Only ("Spreadsheet") & Rekap WhatsApp (skalabel & ramah privasi).**
   - Pada layar `W11 Status semua rumah` (`AllHousesStatusView`), tambahkan tab/saklar tampilan: **Bulan ini** (tampilan ringkas yang ada) dan **Matriks Tahun (Spreadsheet)**.
   - Matriks Tahun menampilkan tabel `Rumah × Jan..Des` untuk tahun yang dipilih (termasuk tahun lalu jika ada datanya), **read-only**, **tanpa nominal Rupiah** (hanya ikon/warna: Lunas, Lunas pra-aplikasi, Menunggu, Belum bayar, Bebas/Kosong), dengan kolom nama/blok lengket (*sticky*) saat digeser horizontal dan pencarian/filter blok.
   - Untuk menghindari terpotongnya data tahun lama akibat batas 8.000 baris tagihan tertutup di snapshot (`supabase_data_gateway.dart:1718`), sediakan RPC ringan `get_yearly_house_status_matrix(p_year INT)` yang hanya mengembalikan `(house_id, billing_month, aggregate_status)` tanpa kolom Rupiah.
   - Untuk Pengurus (di P04/P06 atau header status rumah), sediakan tombol **Salin Rekap WA** yang menghasilkan daftar teks rapi seperti format screenshot 1 (hanya nomor rumah & daftar bulan yang belum bayar untuk periode berjalan + historis, tanpa nominal Rupiah).

9. **Masa review warga, sanggahan data awal (anti race-condition), & penguncian (`is_locked`).**
   - Setelah data awal & tunggakan lama selesai diinput, statusnya masuk ke **Masa Review Warga** (opsional batas tanggal, mis. 7–14 hari, atau hingga dikunci pengurus). Warga mendapat kartu ajakan cek kalender di Beranda: *"Cek catatan iuran awal rumah Anda"*.
   - Bila ada kekeliruan (mis. warga punya bukti transfer tahun 2026 ke rekening pengurus lama), warga mengirim **Sanggahan Data Awal** (`legacy_bill_disputes`) lengkap dengan catatan dan foto bukti lama (opsional). Hanya diizinkan bila `bill.status = 'unpaid'` (`BILL_NOT_UNPAID`).
   - Pengurus memverifikasi (`FOR UPDATE` pada baris `bills`): **Setujui** (hanya bila tagihan masih `unpaid`; tagihan ditandai `paid` tanpa memicu `transactions` di rekening baru!) atau **Tolak** dengan alasan jelas. Sebaliknya, jika tagihan keburu dilunasi lewat transfer/tunai (`verify_payment` / `record_committee_payment`), sanggahan `pending` untuk `bill_id` tsb otomatis ditutup (`rejected`, alasan *"Tagihan sudah dilunasi"*).
   - Saat semua beres, pengurus menekan **Kunci Data Awal** (`lock_initial_setup`):
     - `configurations['initial_setup_locked'] = true`,
     - `opening_balances.is_locked = TRUE`,
     - `configurations['legacy_setup_locked'] = true`.
   - Setelah terkunci, perubahan atau penghapusan tunggakan lama tetap dimungkinkan untuk koreksi manusiawi, tetapi **wajib melalui alur persetujuan 2 pengurus** (`app.finance_approvals` kind `'legacy_bill_adjust'`, pola `AB-26`) — termasuk cek `SELF_HOUSE` pada **pengusul maupun penyetuju** — dan tercatat di audit log, `app.send_weekly_finance_summary()`, serta notifikasi ke pemeriksa kas dan warga terkait. Bila komplek baru memiliki 1 pengurus inti (`executive_committee_count <= 1`), koreksi pasca-kunci ditolak dengan `SECOND_OFFICER_REQUIRED` dan diarahkan mengundang pengurus kedua dulu. Pengurus **tidak pernah boleh** menghapus/mengurangi tunggakan rumah miliknya sendiri (`SELF_HOUSE`).

---

### 3.3 State machine

#### A. Status migrasi data awal komplek

```
[belum_mulai]
   │ (set app_start_month + input saldo awal & tunggakan lama)
   ▼
[draf_migrasi] ──buka review warga──► [masa_review_warga]
   ▲                                         │   ▲
   └──── revisi oleh pengurus ───────────────┘   │ warga ajukan sanggahan / pengurus tanggapi
                                                 │
                                    (kunci data awal)
                                                 ▼
                                           [terkunci]
                                                 │
                                   (koreksi darurat via AB-26, 2 pengurus)
                                                 └─► tetap [terkunci] + audit log
```

#### B. Status tagihan tunggakan lama (`bill_origin = 'legacy_arrears' | 'legacy_lumpsum'`)

```
[unpaid] ──(warga upload bukti / pengurus catat tunai di 2027)──► [pending_verification] ──setuju──► [paid] (+ transactions kas baru)
   │                                                                          │
   │                                                                        tolak ──► [unpaid]
   │
   ├──(warga sanggah data awal + disetujui pengurus)──► [paid] (label: Terkoreksi pra-aplikasi, TANPA transactions baru)
   │
   └──(pengurus koreksi/bebaskan — bukan rumah sendiri; 2 pengurus jika terkunci)──► [exempt]
```

#### C. Status tagihan lunas di muka (`bill_origin = 'legacy_prepaid'`)

```
[paid] (dibuat langsung lunas pra-aplikasi untuk bulan >= app_start_month; TANPA transactions kas baru)
   └──(koreksi pra-kunci oleh pengurus / pasca-kunci via 2 pengurus)──► [unpaid] atau [exempt]
```

---

### 3.4 Aturan bisnis & kode error

| Kode error | Kapan terjadi | Pesan pengguna (Indonesia) |
| --- | --- | --- |
| `CUTOFF_LOCKED` | Pengurus mengubah `app_start_month` setelah data awal dikunci atau sudah ada pembayaran pasca-cut-off. | Bulan mulai aplikasi tidak dapat diubah karena data awal sudah dikunci / transaksi sudah berjalan. |
| `LEGACY_MONTH_NOT_PAST` | Menandai `legacy_arrears` untuk bulan `>= app_start_month` saat bulan tsb seharusnya diterbitkan sebagai tagihan rutin (kecuali mode revisi khusus). | Tunggakan lama hanya untuk bulan sebelum aplikasi mulai dipakai. |
| `PREPAID_MONTH_PAST` | Menandai `legacy_prepaid` (bayar di muka) untuk bulan `< app_start_month`. | Bulan sebelum aplikasi mulai dipakai cukup tidak perlu dimasukkan sebagai tunggakan. |
| `DUPLICATE_BILL_MONTH` | Impor/input mencoba membuat tunggakan pada `(house_id, billing_month)` yang sudah memiliki tagihan rutin atau lunas, tanpa opsi timpa eksplisit. | Rumah ini sudah memiliki tagihan untuk bulan tersebut. |
| `SELF_HOUSE` | Pengurus mengubah nominal turun, membebaskan, atau menyetujui sanggahan tunggakan lama untuk **rumahnya sendiri**. | Perubahan tunggakan untuk rumah Anda sendiri harus diproses pengurus lain. |
| `LEGACY_LOCKED_NEEDS_APPROVAL` | Mencoba menambah/menghapus/membebaskan tunggakan lama setelah `legacy_setup_locked = true` secara langsung (bukan lewat usulan persetujuan ganda). | Data awal sudah dikunci. Perubahan memerlukan persetujuan pengurus kedua. |
| `SECOND_OFFICER_REQUIRED` | Mengajukan koreksi pasca-kunci saat komplek baru memiliki 1 pengurus inti aktif (`executive_committee_count <= 1`). | Koreksi data yang sudah dikunci butuh pengurus inti kedua. Undang satu pengurus lagi terlebih dahulu. |
| `INVALID_LEGACY_AMOUNT` | Nominal tunggakan `<= 0` atau melebihi batas wajar per bulan (mis. `> 50_000_000`). | Nominal tunggakan harus lebih dari Rp0 dan dalam batas wajar. |
| `DISPUTE_ALREADY_OPEN` | Warga mengajukan sanggahan baru untuk bulan yang sama sementara sanggahan sebelumnya masih `pending`. | Sanggahan untuk bulan tersebut masih diperiksa pengurus. |
| `BILL_NOT_UNPAID` | Warga mengajukan sanggahan untuk tagihan yang sudah `paid`, `exempt`, atau `pending_verification`. | Tagihan ini tidak lagi berstatus belum bayar sehingga tidak perlu disanggah. |
| `BILL_ALREADY_PROCESSED` | Pengurus menyetujui sanggahan saat tagihan ternyata sudah keburu dilunasi atau sedang menunggu verifikasi bukti bayar. | Tagihan sudah dilunasi atau sedang diproses pembayaran lain. Muat ulang halaman. |
| `DISPUTE_WINDOW_CLOSED` | Warga mengajukan sanggahan lewat antarmuka cepat setelah batas review ditutup (diarahkan ke hubungi pengurus secara langsung jika darurat). | Masa review data awal sudah ditutup. Hubungi pengurus bila masih ada kekeliruan. |
| `TOO_MANY_MONTHS` | Pengiriman satu bukti transfer >24 bulan sekaligus (`0094`). | Maksimal 24 bulan dalam satu kali pengajuan pembayaran. Selesaikan sebagian dulu, lalu lanjutkan sisanya. |

---

### 3.5 Perubahan data (Schema Supabase & Model Dart)

1. **Tabel `complexes` / `configurations`:**
   - Tambahkan kunci pengaturan (didaftarkan di `app.config_key_rule()` pada migrasi baru, melanjutkan `0084`):
     - `app_start_month` (`DATE` ISO `YYYY-MM-01`, default bulan dibuatnya komplek; mis. `'2027-01-01'`).
     - `legacy_setup_locked` (`BOOLEAN`, default `false`).
     - `legacy_locked_at` (`TIMESTAMPTZ` nullable).
     - `legacy_dispute_deadline` (`DATE` nullable — akhir masa review warga).
     - `legacy_default_rate_idr` (`BIGINT` nullable — catatan tarif periode lama, mis. `150000`, hanya sebagai nilai bantu pengisian).
   - Catatan: kolom `opening_balances.is_locked` (sudah ada sejak `0020`) diubah menjadi `TRUE` saat `lock_initial_setup` dipanggil.

2. **Tabel `bills` (perluasan minimal yang kompatibel mundur):**
   - `bill_origin TEXT NOT NULL DEFAULT 'routine'` (`CHECK (bill_origin IN ('routine', 'legacy_arrears', 'legacy_lumpsum', 'legacy_prepaid'))`).
   - `legacy_note TEXT` (keterangan opsional, mis. *"Rekap akhir 2026 Mas Jabar"* atau *"Bayar di muka sebelum aplikasi"*).
   - `created_by UUID REFERENCES public.users(id)` (jejak pengurus yang menginput data migrasi).
   - Pastikan indeks unik `UNIQUE (house_id, billing_month, item_label, is_rate_hike_diff)` aman dari bentrok antara `legacy_arrears` / `legacy_prepaid` dan tagihan rutin:
     - Untuk `legacy_arrears` di bulan `< app_start_month`, `billing_month` = bulan tunggakan (mis. `2026-10-01`), `item_label` = `'Tunggakan IPL pra-aplikasi'` (atau `'IPL (pra-aplikasi)'`), `component_id = NULL`.
     - Untuk `legacy_lumpsum`, `billing_month = (app_start_month - INTERVAL '1 month')::date`, `item_label = 'Tunggakan lama sebelum aplikasi'`.
     - Untuk `legacy_prepaid` di bulan `>= app_start_month`, `billing_month` = bulan bersangkutan, `status = 'paid'`, `paid_amount_idr = amount_idr`, `component_id` bisa mengikuti komponen utama atau `NULL` dengan label `'Lunas pra-aplikasi'` — dan generator tagihan rutin (`issue_house_bills_for_month`) **wajib melewati bulan yang sudah memiliki `legacy_prepaid`** untuk komponen/rumah tersebut agar tidak muncul tagihan ganda!

3. **Tabel baru `legacy_bill_disputes` (Sanggahan Data Awal):**
   - `id UUID PK`, `complex_id UUID NOT NULL`, `house_id UUID NOT NULL`, `bill_id UUID NOT NULL REFERENCES bills(id)`, `submitted_by UUID NOT NULL`, `reason TEXT NOT NULL`, `proof_path TEXT` (foto bukti transfer/kuitansi lama di private bucket `payment-proofs/{complex_id}/{house_id}/...`; kolom `proof_path` otomatis terlindungi dari `list_orphan_uploads` `0082`), `status TEXT CHECK (status IN ('pending', 'approved', 'rejected'))`, `reviewed_by UUID`, `reviewed_at TIMESTAMPTZ`, `review_note TEXT`, `created_at`, `updated_at`.
   - RLS: Warga hanya bisa membaca & membuat untuk rumahnya sendiri (`house_members`); pengurus eksekutif & pemeriksa kas bisa membaca sekomplek; perubahan hanya via RPC `SECURITY DEFINER`.
   - Sinkronisasi: Daftarkan ke publikasi **`supabase_realtime`** (pola `0030`), fungsi **`get_changes_since()`** (pola `0116`, slice `'paymentsAndBills'`, audience `'no_guard'`), dan `SupabaseDataGateway.liveDataTables`.

4. **Perluasan `app.finance_approvals` (`0091`/`0094`) & `app.send_weekly_finance_summary()`:**
   - Tambahkan `'legacy_bill_adjust'` pada `CHECK` constraint `finance_approvals_kind_check`, dukung eksekusinya di `decide_finance_approval()` (dengan cek `SELF_HOUSE` pada penyetuju), dan sertakan ringkasan koreksi tunggakan lama serta sanggahan disetujui pada `app.send_weekly_finance_summary()`.

5. **Kesiapan Komplek (`get_complex_readiness`):**
   - Kembalikan item `'tunggakan_lama'` sebagai `ready = true` apabila `legacy_setup_locked = true` ATAU sudah ada minimal 1 baris `bills` dengan `bill_origin LIKE 'legacy_%'` ATAU pengurus menandai *"Tidak ada tunggakan periode sebelumnya"* (`set_setup_item_dismissed` / RPC konfirmasi eksplisit).

6. **Model Dart (`lib/domain/models/billing_models.dart` & `onboarding_models.dart`):**
   - Tambah enum `BillOrigin { routine, legacyArrears, legacyLumpsum, legacyPrepaid }` dan field opsional `billOrigin`, `legacyNote` pada `BillItem` (`fromJson` aman dengan fallback ke `BillOrigin.routine` bila null).
   - Tambah model `LegacyBillDispute` dan `YearlyHouseStatusRow`.
   - Tambah `appStartMonth` dan status migrasi/kunci pada `ComplexConfig` / `ReadinessState`.

---

### 3.6 RPC baru / diubah

| RPC | Fungsi |
| --- | --- |
| `set_complex_cutoff_month(p_start_month DATE, p_dispute_deadline DATE DEFAULT NULL)` | Menetapkan `app_start_month` selama data awal belum dikunci dan belum ada transaksi pasca-aplikasi yang konflik. |
| `upsert_house_legacy_bills(p_house_id UUID, p_unpaid_months JSONB, p_prepaid_months JSONB DEFAULT '[]', p_lumpsum_amount BIGINT DEFAULT NULL, p_note TEXT DEFAULT NULL)` | Menyimpan/memperbarui tunggakan per bulan (dengan nominal per bulan opsional), bulan lunas di muka (`legacy_prepaid`), atau gelondongan (`legacy_lumpsum`) untuk 1 rumah secara atomik **tanpa** memanggil `apply_house_credits_to_bill_impl`. Menegakkan `SELF_HOUSE` bila mengurangi/menghapus tagihan rumah sendiri, serta `LEGACY_LOCKED_NEEDS_APPROVAL` bila sudah terkunci. |
| `batch_save_legacy_arrears(p_entries JSONB)` | Menjalankan impor batch (dari Excel atau Grid Input Cepat di aplikasi) secara atomik: membuat rumah yang belum ada (jika berasal dari impor baru) + mengisi tunggakan/prepaid-nya dalam satu transaksi. Idempoten per rumah/bulan (mode: `skip_existing` atau `replace_legacy_unpaid`). |
| `exempt_or_adjust_legacy_bill(p_bill_id UUID, p_action TEXT, p_new_amount BIGINT DEFAULT NULL, p_reason TEXT DEFAULT NULL)` | Menghapus/membebaskan/mengoreksi nominal tunggakan lama per baris. Menolak `SELF_HOUSE`. Jika sudah `legacy_setup_locked = true`, membuat permintaan persetujuan 2 pengurus di `app.finance_approvals` (`kind = 'legacy_bill_adjust'`; menolak `SECOND_OFFICER_REQUIRED` bila pengurus inti hanya 1). |
| `confirm_no_legacy_arrears()` | Menyatakan komplek tidak memiliki tunggakan lama sehingga checklist `tunggakan_lama` di kartu kesiapan menjadi hijau tanpa harus men-*skip*. |
| `submit_legacy_dispute(p_bill_id UUID, p_reason TEXT, p_proof_path TEXT DEFAULT NULL)` | Warga mengirim sanggahan atas salah satu bulan tunggakan lama rumahnya (`bill.status = 'unpaid'`). Memvalidasi kepemilikan file bukti (`app.assert_own_upload`) jika ada. |
| `decide_legacy_dispute(p_dispute_id UUID, p_approve BOOLEAN, p_review_note TEXT DEFAULT NULL)` | Pengurus mengunci `bills ... FOR UPDATE`, mengecek status masih `'unpaid'` (`BILL_ALREADY_PROCESSED`), lalu menyetujui (menandai tagihan lama `paid` tanpa membuat `transactions` baru) atau menolak sanggahan. Menegakkan `SELF_HOUSE`. |
| `get_yearly_house_status_matrix(p_year INT)` | RPC ringan read-only untuk `W11` Matriks Tahunan: mengembalikan `(house_id, billing_month, aggregate_status)` seluruh rumah aktif pada tahun `p_year` **tanpa nominal Rupiah** dan tidak terpotong batas 8.000 baris snapshot. |
| `lock_initial_setup()` *(diubah)* | Selain menyetel `initial_setup_locked = true`, kini juga mengunci `opening_balances.is_locked = TRUE` dan `legacy_setup_locked = true` secara atomik (menolak bila masih ada `legacy_bill_disputes` berstatus `pending`), mencatat audit log, dan mengakhiri masa review warga. |
| `approve_registration()` & `decide_committee_join_request()` *(diubah)* | Saat mengikat warga baru ke `house_id` yang sudah diimpor sebelumnya, **pertahankan** seluruh `bills` historis (`legacy_*`), lewati bulan yang sudah punya `legacy_prepaid`, dan hanya terbitkan tagihan rutin mulai `GREATEST(app_start_month, v_this_month)` ke bulan aktif yang belum ada. |
| `issue_house_bills_single_month()`, `generate_monthly_bills()`, & `job_generate_monthly_bills()` *(diubah)* | **Ketiga** generator wajib melewati penerbitan tagihan rutin pada `(house_id, billing_month)` yang sudah memiliki baris `bill_origin = 'legacy_prepaid'`. |
| `verify_payment_atomic_impl()` *(diubah)* | Saat melunasi `bills` yang masih memiliki `legacy_bill_disputes` berstatus `pending`, otomatis menutup sanggahan tersebut (`rejected`, catatan `'Tagihan sudah dilunasi'`). |
| `record_committee_payment()` *(lihat dokumen terkait)* | Menangani pencatatan pembayaran transfer via WhatsApp maupun tunai (termasuk untuk bulan tunggakan lama `< app_start_month`), otomatis menutup sanggahan `pending` terkait. |

---

### 3.7 Dampak ke bagian lain aplikasi

- **Onboarding & Checklist Kesiapan (`P02`):** Kartu *"Tunggakan lama"* kini nyata mengarah ke layar/sheet **Migrasi & Tunggakan Lama** (bukan stub ke *Iuran & mutasi*), dan otomatis tercentang hijau saat data disimpan atau *"Tidak ada tunggakan"* dikonfirmasi.
- **Impor Excel Rumah (`P30`):** Template `.xlsx` bawaan diperbarui dengan contoh kolom opsional tunggakan lama + lunas di muka; pratinjau menampilkan jumlah rumah baru, jumlah bulan tunggakan, dan total nominal tunggakan sebelum tombol simpan ditekan.
- **Beranda Warga (`W01`):** Hero card menampilkan kewajiban bulan berjalan sekaligus lencana/teks jelas bila ada tunggakan periode sebelumnya; tombol **Bayar sekarang** tetap tampil jika ada tunggakan lama walaupun bulan berjalan sudah lunas.
- **Kalender Tagihan (`W02`):** Tab tahun dinamis (mis. `2026`, `2027`, `2028`), status *"Pra-aplikasi"* tampil dengan badge pembeda, dan ringkasan angka menunjukkan total seluruh tahun.
- **Bayar Iuran (`W03`):** Memperbaiki bug `selectedMonths` yang sebelumnya terabaikan; menambah preset *"Lunasi tunggakan lama (N bln)"*; menampilkan peringatan jika warga membayar bulan baru sebelum tunggakan lama lunas.
- **Status Semua Rumah (`W11`):** Menambah tampilan **Matriks Tahunan (Spreadsheet Read-Only)** `Rumah × Jan..Des` per tahun (dengan pemilih tahun) yang bebas nominal Rupiah, serta tombol **Salin Rekap WA** khusus pengurus.
- **Daftar & Detail Rumah Pengurus (`P04`):** Filter *"Belum bayar"* memperhitungkan rumah yang masih punya tunggakan periode sebelumnya (bukan hanya `currentMonth`), dan modal *"Catat tunai"* di detail rumah memiliki pemilih bulan (bisa memilih bulan tunggakan lama seperti `Okt 2026` atau `Des 2026`).
- **Kas & Laporan Tahunan:** Pemasukan kas dari pembayaran tunggakan lama pada 2027 tetap tercatat rapi pada laporan arus kas bulan diterimanya uang (2027), sedangkan `legacy_prepaid` tidak muncul sebagai kas masuk ganda.
- **Pergantian Pengurus (`committee_handovers`):** `handover_report_snapshot` otomatis menghitung jumlah rumah dengan tunggakan lama yang belum terbayar sebagai bagian dari daftar pekerjaan berjalan saat serah terima jabatan.
- **Audit Log & Mode Demo:** Setiap input batch, koreksi, sanggahan, dan penguncian tercatat di `audit_logs`. `KomplekRepository` mode demo dilengkapi skenario contoh rumah dengan tunggakan 2026 bolong-bolong (meniru kasus GU) untuk pengujian visual dan widget test.

---

## 4. Customer story

**CS-01 — Pengurus baru migrasi dari rekap WA/Excel.**
Sebagai **Yudhi (Ketua 2027) & Ayu (Bendahara 2027)**, kami ingin memasukkan daftar rumah beserta sisa tunggakan 2026 dari catatan pengurus lama (termasuk yang bulannya bolong-bolong seperti `A4 ❌ Okt Des` dan `B2 ❌ Agu Sep Okt Des`) sebelum warga mulai mendaftar, supaya hari pertama aplikasi dibuka tagihan tiap rumah sudah akurat.

**CS-02 — Pengurus memisahkan kas awal dan piutang lama.**
Sebagai **Bendahara baru**, saya ingin uang kas hasil serah terima masuk ke *Saldo Awal*, sementara warga yang baru melunasi tunggakan 2026 di rekening Bank Mandiri 2027 tercatat sebagai pemasukan rekening baru pada hari transfer diterima, supaya saldo aplikasi selalu cocok dengan mutasi bank saya.

**CS-03 — Warga bayar di muka sebelum aplikasi dipakai.**
Sebagai **Pak Budi (warga)** yang sudah membayar IPL Jan–Jun 2027 secara tunai ke pengurus lama di Desember 2026, saya ingin Jan–Jun 2027 di aplikasi langsung berstatus lunas tanpa membuat saldo kas 2027 bertambah dua kali.

**CS-04 — Pengurus input cepat tanpa harus buka laptop.**
Sebagai **Sekretaris** yang memegang daftar WA tunggakan dari pengurus lama, saya ingin bisa menandai bulan-bulan menunggak tiap rumah lewat grid centang cepat langsung di HP tanpa harus membuat file Excel dulu.

**CS-05 — Warga melihat seluruh tunggakan tahun lalu di aplikasi.**
Sebagai **warga Blok B2** yang baru mendaftar di Januari 2027 dan sudah membayar Januari 2027, saya tetap ingin melihat tunggakan Agu, Sep, Okt, Des 2026 di Beranda dan tab tahun `2026` di Kalender Tagihan agar tidak lupa melunasinya.

**CS-06 — Warga ingin tabel tahunan ala spreadsheet read-only.**
Sebagai **warga komplek**, saya ingin melihat matriks 12 bulan (Jan–Des) untuk seluruh rumah secara *read-only* dalam satu tahun agar saya dan tetangga bisa mengecek bulan mana saja yang terlewat tanpa takut salah edit dan tanpa melihat nominal uang orang lain.

**CS-07 — Warga menyanggah catatan lama yang keliru.**
Sebagai **warga Blok A4**, jika di catatan migrasi bulan Okt 2026 tertulis belum bayar padahal saya sudah transfer ke pengurus lama, saya ingin bisa menekan tombol sanggah di bulan tersebut dan melampirkan bukti transfer lama untuk dicek pengurus.

**CS-08 — Pengurus mencegah salah klik/kecurangan pasca-kunci.**
Sebagai **Ketua**, saya ingin data awal dan tunggakan lama bisa dikunci setelah masa review warga selesai, dan bila ada koreksi setelah terkunci harus disetujui pengurus kedua serta tidak boleh dilakukan untuk rumah pengurus itu sendiri.

**CS-09 — Pengurus mengirim pengingat tanggal 11 lewat WhatsApp.**
Sebagai **Bendahara**, saya ingin bisa menyalin ringkasan tunggakan tanpa nominal dalam format ringkas ala WhatsApp untuk di-blast ke grup warga bagi yang masih menunggak (termasuk yang masih menunggak tahun lalu).

**CS-10 — Rumah belum daftar tetap bisa bayar tunai tunggakannya.**
Sebagai **Bendahara**, jika pemilik rumah `C4` belum menginstal aplikasi tetapi menitipkan uang tunai untuk melunasi tunggakan `Agu–Sep 2026`, saya tetap bisa mencatat pembayaran tunai atas bulan-bulan tersebut di detail rumah `C4`.

---

## 5. Use case

### UC-01 Mengatur bulan mulai aplikasi (*cut-off*) & tarif periode sebelumnya

| | |
| --- | --- |
| **Aktor utama** | Pengurus eksekutif |
| **Prasyarat** | Online; `legacy_setup_locked = false`. |
| **Pemicu** | Pengurus membuka kartu kesiapan *"Tunggakan lama"* atau bagian *Migrasi & tunggakan lama* di Pengaturan iuran. |
| **Pascakondisi** | `app_start_month`, `legacy_default_rate_idr` (opsional), dan `legacy_dispute_deadline` tersimpan di `configurations`. |

**Alur utama**
1. Pengurus memilih bulan mulai aplikasi (mis. `Januari 2027`).
2. Pengurus mengisi tarif standar periode sebelumnya (opsional, mis. `Rp150.000` jika 2026 lebih rendah dari 2027, atau pakai tarif saat ini `Rp200.000`) dan batas tanggal review warga (opsional).
3. Aplikasi menyimpan via `set_complex_cutoff_month`.

**Alur alternatif**
- 1a. Pengurus memilih **"Komplek baru / Tidak ada tunggakan periode sebelumnya"** → memanggil `confirm_no_legacy_arrears`, checklist kesiapan langsung hijau tanpa input per rumah.

**Pengecualian**
- `CUTOFF_LOCKED` bila sudah terkunci atau sudah ada transaksi pasca-cut-off yang berbenturan.

---

### UC-02 Mengimpor daftar rumah beserta tunggakan lama & bayar di muka lewat Excel

| | |
| --- | --- |
| **Aktor utama** | Pengurus eksekutif |
| **Prasyarat** | Online; `app_start_month` sudah ditetapkan (default bulan berjalan). |
| **Pemicu** | P30 Impor Excel → unduh template terbaru / pilih file `.xlsx`. |
| **Pascakondisi** | Rumah baru dibuat (jika belum ada); `bills` `legacy_arrears`, `legacy_lumpsum`, dan/atau `legacy_prepaid` tercatat atomik via `batch_save_legacy_arrears`; tidak menambah `transactions`. |

**Alur utama**
1. Pengurus mengunduh template `.xlsx` yang berisi kolom: `Blok, Nomor, Gang, Status, Nama Pemilik, Nomor HP, Bulan Menunggak, Nominal per Bulan, Total Tunggakan Gelondongan, Bulan Lunas Di Muka, Catatan`.
2. Pengurus mengisi data, misalnya untuk `A4`: `Bulan Menunggak = 2026-10; 2026-12`, `Nominal per Bulan = 200000`.
3. Pengurus mengunggah file di aplikasi; `ExcelHouseImporter` mem-parsing dan menampilkan tabel pratinjau: baris valid, baris peringatan (duplikat/akan di-skip), baris error format bulan.
4. Pengurus memilih mode konflik (lewati rumah/bulan yang sudah ada vs timpa tunggakan lama yang belum terkunci) lalu menekan **Simpan ke server**.
5. Server memvalidasi setiap baris secara atomik, menyimpan `houses` & `bills`, dan mencatat audit log.

**Alur alternatif**
- 2a. Komplek hanya mengisi `Total Tunggakan Gelondongan` tanpa merinci bulan → sistem membuat `bill_origin = 'legacy_lumpsum'`.
- 2b. Pengurus mengisi `Bulan Lunas Di Muka = 2027-01..2027-06` → sistem membuat `bills` `legacy_prepaid` berstatus `paid` tanpa `transactions`.

**Pengecualian**
- Format bulan tidak dikenali → baris ditandai merah pada pratinjau sebelum dikirim.
- `LEGACY_LOCKED_NEEDS_APPROVAL` bila data awal sudah dikunci.

---

### UC-03 Input cepat tunggakan lama lewat Grid / Checklist di aplikasi (termasuk tempel WA)

| | |
| --- | --- |
| **Aktor utama** | Pengurus eksekutif |
| **Prasyarat** | Daftar rumah sudah ada di aplikasi; `legacy_setup_locked = false`. |
| **Pemicu** | Layar **Input Cepat Tunggakan Lama** (dari checklist kesiapan atau menu Kelola Rumah). |
| **Pascakondisi** | Daftar `bills` `legacy_arrears` tersimpan per rumah dan bulan yang dicentang. |

**Alur utama**
1. Pengurus memilih rentang bulan historis yang ingin direkap (mis. `Agu 2026 – Des 2026`) dan tarif default per bulan (`Rp200.000`).
2. Aplikasi menampilkan daftar rumah beserta kotak centang bulan `[Agu] [Sep] [Okt] [Nov] [Des]` di setiap baris.
3. Pengurus mencentang bulan yang menunggak (mis. `A4`: centang `Okt` dan `Des`; `B2`: centang `Agu, Sep, Okt, Des`), dapat mencari/filter per blok, dan bila perlu mengetuk nominal bulan tertentu untuk mengubah jumlah (mis. sisa kurang bayar).
4. Aplikasi menampilkan ringkasan total (mis. `19 rumah menunggak · total 38 bulan · Rp7.600.000`), lalu pengurus menekan **Simpan seluruh data**.
5. Server menyimpan melalui `batch_save_legacy_arrears`.

**Alur alternatif**
- 2a. **Tempel dari teks WhatsApp**: Pengurus menempel teks rekap seperti di screenshot 1 (`A4 ❌ Okt Des`, `B2 ❌ Agu Sep Okt Des`). Parser lokal memetakan label rumah ke `house_id` dan nama bulan Indonesia (`Agu`→8, `Okt`→10, `Des`→12) pada tahun sebelum `app_start_month`, lalu otomatis mencentang grid pratinjau agar pengurus dapat memeriksa sebelum menyimpan.

---

### UC-04 Mengelola tunggakan lama & bayar di muka per rumah (P04 Detail Rumah)

| | |
| --- | --- |
| **Aktor utama** | Pengurus eksekutif |
| **Prasyarat** | Rumah terdaftar di `houses`. |
| **Pemicu** | P04 → pilih rumah → bagian **Riwayat & Tunggakan Lama**. |
| **Pascakondisi** | Tagihan lama rumah ditambah/diperbaiki/dibebaskan/ditandai lunas pra-aplikasi dengan audit log. |

**Alur utama**
1. Pengurus membuka detail rumah dan melihat daftar bulan tunggakan (baik bulan berjalan maupun periode sebelum aplikasi).
2. Pengurus dapat:
   - **Catat bayar tunai**: memilih bulan spesifik mana pun yang belum lunas (termasuk `Okt 2026` atau `Des 2026`), nominal, dan tanggal bayar. Saldo akun kas tunai & `transactions` bertambah pada tanggal penerimaan uang.
   - **Tambah tunggakan lama / bayar di muka** (bila belum terkunci).
   - **Bebaskan / Koreksi nominal** dengan alasan wajib (bila tidak ada sanggahan formal).

**Pengecualian**
- `SELF_HOUSE`: Jika rumah tersebut adalah rumah milik pengurus yang sedang login, ia **dilarang** mencatat bayar tunai, membebaskan, atau menurunkan nominal tunggakan rumahnya sendiri.
- `LEGACY_LOCKED_NEEDS_APPROVAL`: Setelah data awal dikunci, aksi hapus/bebaskan/ubah nominal memicu permintaan persetujuan pengurus kedua (`AB-26`) alih-alih berubah seketika.

---

### UC-05 Warga baru mendaftar & mewarisi catatan tunggakan rumah

| | |
| --- | --- |
| **Aktor utama** | Warga belum terdaftar + Pengurus eksekutif |
| **Prasyarat** | Rumah & tunggakan lamanya sudah diimpor sebelum warga mendaftar. |
| **Pemicu** | Warga mendaftar memilih blok & nomor rumah (`UC-07` Onboarding) atau menerima undangan warga (`UC-03` Onboarding), lalu disetujui pengurus. |
| **Pascakondisi** | Akun warga terikat ke `house_id` yang sudah ada; seluruh `legacy_arrears`/`legacy_prepaid` tetap utuh; tagihan rutin diterbitkan hanya untuk bulan aktif `>= app_start_month` yang belum ada. |

**Alur utama**
1. Warga menyelesaikan pendaftaran dan disetujui oleh pengurus (`approve_registration`).
2. Server menemukan `house_id` cocok, mengikat `house_members`, dan menjaga semua `bills` historis tidak tersentuh.
3. Saat warga membuka aplikasi pertama kali, Beranda & Kalender menampilkan tunggakan lama miliknya + kartu ajakan review data awal (jika masih dalam masa review).

---

### UC-06 Warga melihat total tunggakan lintas tahun & membayar tunggakan lama

| | |
| --- | --- |
| **Aktor utama** | Warga terdaftar |
| **Prasyarat** | Rumah memiliki `bills` berstatus `unpaid` dari periode `< app_start_month` maupun `>= app_start_month`. |
| **Pemicu** | Warga membuka Beranda (`W01`), Kalender Tagihan (`W02`), atau Bayar (`W03`). |
| **Pascakondisi** | Bukti transfer terkirim untuk bulan-bulan pilihan (`pending_verification`); saat disetujui pengurus, `transactions` masuk ke rekening aktif 2027 dan tunggakan 2026 menjadi `paid`. |

**Alur utama**
1. Di Beranda, warga melihat status bulan ini sekaligus ringkasan *"Tunggakan periode sebelumnya: 4 bln (Rp800.000)"*.
2. Di Kalender Tagihan, warga berpindah ke tab tahun `2026` untuk melihat bulan-bulan yang bertanda **Menunggak (Pra-aplikasi)** (`Agu, Sep, Okt, Des`), atau mengetuk **Bayar tunggakan**.
3. Di layar Bayar, aplikasi memprioritaskan bulan tertua (*oldest-first*) secara default atau memakai bulan-bulan yang dipilih warga dari kalender, menghitung kode unik transfer ke rekening aktif pengurus baru, dan mengirim bukti transfer.
4. Pengurus memverifikasi di antrean verifikasi → tagihan 2026 lunas dan kas masuk tercatat di rekening aktif 2027 pada tanggal verifikasi.

**Alur alternatif**
- 3a. **Warga memilih bayar bulan berjalan lebih dulu sementara tunggakan lama masih ada**: Layar menampilkan konfirmasi bahwa masih ada tunggakan periode sebelumnya; di layar verifikasi pengurus, pengajuan ini ditandai dengan lencana *"Rumah masih punya tunggakan lebih lama"* agar pengurus dapat memutuskan setuju atau mengingatkan warga.
- 3b. **Tunggakan >24 bulan**: Layar membatasi paling banyak 24 bulan dalam satu bukti transfer dan memberi tombol cepat *"Bayar 24 bulan tertua dulu"*, sisanya di pengajuan berikutnya.

---

### UC-07 Warga melihat Matriks Tahunan Read-Only ("Spreadsheet") & Pengurus menyalin Rekap WA

| | |
| --- | --- |
| **Aktor utama** | Warga terdaftar (lihat matriks) / Pengurus (salin rekap WA) |
| **Prasyarat** | Rumah aktif berada di komplek yang sama. |
| **Pemicu** | Warga membuka **Status semua rumah** (`W11`) → memilih tab **Matriks Tahun**. |
| **Pascakondisi** | Pengguna melihat status 12 bulan tiap rumah tanpa nominal Rupiah; pengurus dapat menyalin ringkasan teks WhatsApp ke clipboard. |

**Alur utama**
1. Warga membuka `W11 Status semua rumah` dan memilih tampilan **Matriks Tahun** serta tahun yang diinginkan (mis. `2026` atau `2027`).
2. Aplikasi menampilkan tabel read-only: kolom kiri `Blok/Rumah` (beku saat digeser), kolom kanan `Jan` s.d. `Des` berisi simbol status (`✓` Lunas/Pra-aplikasi, `⏳` Menunggu verifikasi, `✗` Belum bayar, `—` Bebas/sebelum rumah aktif). **Tidak ada nominal Rupiah yang ditampilkan.**
3. Warga dapat memfilter per blok (`Semua`, `Blok A`, `Blok B`, ...) atau mencari nomor rumahnya.
4. *(Khusus pengurus)* Menekan **Salin Rekap WA** menghasilkan teks ke clipboard:
   - Daftar rumah yang belum bayar beserta kode bulan pendeknya (`A3 ❌ Des`, `A4 ❌ Okt Des`, `B2 ❌ Agu Sep Okt Des`), tanpa nominal uang.

---

### UC-08 Warga menyanggah catatan tunggakan lama sebelum dikunci

| | |
| --- | --- |
| **Aktor utama** | Warga terdaftar (pengaju) & Pengurus lain (pemeriksa) |
| **Prasyarat** | `legacy_setup_locked = false` (atau masih dalam masa review); tagihan berstatus `unpaid` dengan `bill_origin IN ('legacy_arrears', 'legacy_lumpsum')`. |
| **Pemicu** | Di detail bulan tunggakan lama pada Kalender (`W02`), warga menekan **"Sudah pernah bayar? Sanggah"**. |
| **Pascakondisi** | Sanggahan tersimpan (`pending`); pengurus mendapat notifikasi. Bila disetujui, tagihan menjadi `paid` (pra-aplikasi) **tanpa** menambah pemasukan kas baru. |

**Alur utama**
1. Warga membuka bulan `Okt 2026` yang tertanda menunggak, lalu menekan **Sanggah catatan ini**.
2. Warga mengisi alasan (mis. *"Sudah transfer ke rekening lama tgl 5 Okt 2026"*) dan opsional melampirkan foto bukti transfer/kuitansi lama.
3. Pengurus membuka antrean **Sanggahan Data Awal**, memeriksa arsip mutasi pengurus lama:
   - **Setujui**: tagihan `Okt 2026` menjadi `paid` dengan catatan `"Lunas pra-aplikasi (sanggahan disetujui)"` — **tidak** membuat baris `transactions` baru.
   - **Tolak**: tagihan tetap `unpaid`, warga mendapat notifikasi beserta alasan penolakan.

**Pengecualian**
- `SELF_HOUSE`: Jika sanggahan datang dari rumah milik seorang pengurus, ia tidak boleh memutus sanggahan tersebut.

---

### UC-09 Mengunci data awal & melakukan koreksi pasca-kunci

| | |
| --- | --- |
| **Aktor utama** | Pengurus eksekutif (dan Pengurus kedua bila pasca-kunci) |
| **Prasyarat** | Online; saldo awal & tunggakan lama sudah diinput; tidak ada sanggahan `pending`. |
| **Pemicu** | Pengurus menekan **Kunci Data Awal** di kartu kesiapan / halaman Migrasi. |
| **Pascakondisi** | `opening_balances.is_locked = true`, `initial_setup_locked = true`, `legacy_setup_locked = true`; perubahan berikutnya tunduk pada persetujuan dua pengurus (`AB-26`). |

**Alur utama**
1. Aplikasi menampilkan ringkasan yang akan dikunci: saldo awal tiap rekening, total jumlah bulan & nominal tunggakan lama, serta status 0 sanggahan tertunda.
2. Pengurus mengonfirmasi **Kunci Data Awal**.
3. Server mengunci saldo awal + data migrasi, menulis audit log, dan menandai item kesiapan selesai permanen.
4. Bila suatu hari ditemukan kekeliruan setelah dikunci (mis. warga menemukan bukti transfer 2026 yang terlewat): pengurus pertama mengajukan usulan koreksi di detail rumah → pengurus kedua menyetujui (`AB-26`) → perubahan diterapkan beserta notifikasi ke warga & pemeriksa kas.

---

## 6. Edge case

| # | Situasi | Perilaku yang diharapkan |
| --- | --- | --- |
| 1 | **Bulan menunggak bolong-bolong** (`A4 ❌ Okt Des`, Nov lunas) | Sistem menyimpan eksplisit hanya `2026-10` dan `2026-12` sebagai `unpaid`; bulan `2026-11` otomatis tampil lunas/hijau di kalender 2026 & matriks tahunan (tidak ada tagihan `unpaid`). |
| 2 | **Tarif tahun lalu berbeda dengan tarif tahun berjalan** (2026 Rp150.000, 2027 Rp200.000) | Setiap baris `legacy_arrears` menyimpan `amount_idr` historisnya sendiri (`150000`), tidak otomatis berubah ketika tarif 2027 ditetapkan Rp200.000. |
| 3 | **Sudah bayar sebagian untuk satu bulan sebelum pakai aplikasi** (tagihan Rp200.000, baru titip Rp100.000) | Pengurus dapat mengisi nominal `amount_idr = 200000` dengan `paid_amount_idr = 100000` (atau sisa Rp100.000) beserta catatan `"Sisa kurang bayar pra-aplikasi"`. Warga tinggal melunasi sisanya Rp100.000. |
| 4 | **Rumah kosong / bebas iuran di 2026, baru ditempati di 2027** | Rumah di-import tanpa tunggakan 2026; di matriks tahunan 2026 tampil tanda `—` (bebas/tidak aktif), sedangkan tagihan rutin baru berjalan mulai Jan 2027. |
| 5 | **Rumah belum punya akun warga saat awal migrasi** | Rumah dan tunggakannya langsung masuk `houses` & `bills`. Bisa menerima catat tunai dan muncul di matriks tahunan & Rekap WA. Saat warga mendaftar belakangan, akun otomatis terhubung ke `house_id` tsb tanpa menghapus tunggakannya. |
| 6 | **Warga pindahan / penyewa baru menempati rumah yang masih punya tunggakan lama** | Tunggakan melekat pada **rumah (`house_id`)** (sesuai model IPL komplek di rancangan). Jika pengurus dan pemilik rumah sepakat membebaskan/memindahkan kewajiban penyewa lama ke catatan khusus, pengurus dapat membebaskan atau memberi catatan via P04. |
| 7 | **Dua rumah digabung (`merged_into_house_id`)** | Impor/input tunggakan untuk rumah anak yang sudah digabung ditolak atau diarahkan ke rumah induk agar tidak ada tagihan yatim di luar hitungan penagihan. |
| 8 | **Warga bayar bulan berjalan (Jan 2027) duluan sementara tunggakan 2026 masih ada** | Di Beranda tetap tampil badge/tombol untuk melunasi tunggakan lama (tidak pernah tertulis "Semua iuran lunas"). Di antrean verifikasi pengurus muncul penanda *"Masih ada tunggakan periode lalu"*. |
| 9 | **Rumah punya >24 bulan tunggakan lama** | Klien memecah pembayaran ke dalam batch maks. 24 bulan (batas server `0094`) dengan tombol *"Bayar 24 bulan tertua dulu"*, atau pengurus dapat mengkonsolidasikan menjadi *lump-sum* jika disepakati warga untuk cicilan bertahap. |
| 10 | **Impor Excel dijalankan dua kali dengan file yang diperbarui** | Mode default **Idempoten**: baris yang sudah ada dan sudah dibayar (`paid`) atau sedang `pending_verification` **tidak pernah ditimpa**; hanya menambah bulan yang belum ada (atau memperbarui baris `legacy_arrears` yang masih `unpaid` bila pengurus memilih opsi *Perbarui tunggakan*). |
| 11 | **Terdapat `bill` ganda jika `app_start_month` dimajukan/dimundurkan** | Server menolak memasukkan `legacy_arrears` pada bulan yang sudah memiliki tagihan rutin aktif, dan menolak mengubah `app_start_month` melewati bulan yang sudah memiliki pembayaran terverifikasi (`CUTOFF_LOCKED`). |
| 12 | **Pengurus mencoba membebaskan/menyetujui sanggahan tunggakan rumahnya sendiri** | Server menolak dengan `SELF_HOUSE`; tombol aksi pada rumah pengurus sendiri dinonaktifkan dengan penjelasan bahwa pengurus lain yang harus memprosesnya. |
| 13 | **Transfer pembayaran tunggakan lama ditolak oleh pengurus** | `bills` (`legacy_arrears`) kembali ke status `unpaid` seperti semula (tanpa membuat transaksi kas), dan kuota perbaikan bukti warga tetap mengikuti aturan `0094`. |
| 14 | **Race condition: warga menyanggah Okt 2026 lalu anggota rumah lain juga melunasi Okt 2026** | `decide_legacy_dispute` mengunci baris `bills` (`FOR UPDATE`) dan menolak `BILL_ALREADY_PROCESSED` bila sudah lunas; sebaliknya saat pembayaran disetujui/dicatat, sanggahan `pending` untuk `bill_id` tsb otomatis ditutup. |
| 15 | **Rumah sudah punya `house_credits` lalu pengurus menambah `legacy_arrears`** | Pembuatan tagihan historis **tidak** otomatis memotong `house_credits` pasca-aplikasi; bila memang ingin memakai kredit, pengurus mencatat penyesuaian terpisah secara sadar. |
| 16 | **Teks WA memiliki label rumah ambigu (`A12` bisa `A-12` atau `A1-2`)** | Parser teks WA hanya mencocokkan ke daftar `houses` yang sudah ada; baris ambigu/tidak ditemukan ditandai kuning agar dipilih manual dan **tidak** membuat rumah baru. |
| 17 | **Komplek besar (>150 rumah) membuka Matriks Tahunan 2026 pada tahun 2029** | `W11` Memakai RPC `get_yearly_house_status_matrix(p_year)` sehingga data tahun lama tidak pernah terpotong batas 8.000 baris snapshot dan tidak mengirim angka Rupiah rumah lain. |
| 18 | **Komplek 1 pengurus ingin mengoreksi tunggakan pasca-kunci** | Ditolak dengan `SECOND_OFFICER_REQUIRED` dan diarahkan mengundang pengurus inti kedua agar pagar penguncian tetap bermakna. |
| 19 | **Mode offline & mode demo** | Aksi konfigurasi, impor, pencatatan, sanggahan, dan penguncian bersifat **server-only** (wajib online, tombol nonaktif saat offline). Mode demo menyediakan implementasi lokal pada `KomplekRepository` dengan contoh komplek transisi 2026→2027 (termasuk rumah dengan tunggakan bolong-bolong). |

---

## 7. Keputusan untuk direview bareng

Sebelum mulai menulis migrasi SQL maupun kode UI, berikut **7 poin keputusan desain** yang perlu kita sepakati bersama:

| # | Topik | Pilihan | Rekomendasi |
| --- | --- | --- | --- |
| **K1** | **Struktur penyimpanan tunggakan lama** | **(A)** Selalu per bulan (`legacy_arrears` per `billing_month`) + opsi fallback `legacy_lumpsum` jika arsip lama tidak rinci. <br>**(B)** Hanya satu nominal total gelondongan per rumah. | **Pilihan (A)**. Karena kasus nyata (screenshot GU & permintaan matriks spreadsheet 12 bulan) jelas membutuhkan rincian per bulan (`Okt`, `Des`, dll.), sementara fallback *lump-sum* tetap menampung komplek yang catatannya benar-benar hanya total utang. |
| **K2** | **Urutan bayar tunggakan lama oleh warga** | **(A)** Wajib *oldest-first* (harus pilih dari bulan paling lama dulu; tidak boleh lompat). <br>**(B)** Default *oldest-first*, boleh pilih bulan tertentu dengan peringatan di layar warga & lencana di verifikasi pengurus. | **Pilihan (B)** (selaras dengan `Rancangan-Aplikasi-Komplek.md` baris 195). Warga tidak terblokir saat ingin membayar bulan tertentu sambil mencicil tunggakan lama sesuai kesepakatan dengan pengurus, namun pengurus langsung tahu ada tunggakan lebih lama. |
| **K3** | **Batas waktu masa review warga sebelum kunci data awal** | **(A)** Opsional (pengurus boleh langsung kunci kapan saja, atau set tanggal batas review mis. 7–14 hari). <br>**(B)** Wajib tunggu N hari sebelum bisa dikunci. | **Pilihan (A)**. Komplek kecil yang datanya sudah disepakati di rapat/WA warga tidak perlu dipaksa menunggu 14 hari untuk mengunci data awal; tetap boleh menyalakan masa review opsional agar warga menyanggah di aplikasi. |
| **K4** | **Siapa yang bisa melihat Matriks Tahunan 12 Bulan (`W11`)** | **(A)** Semua warga & pengurus di komplek (read-only, hanya ikon status per bulan, **tanpa nominal Rupiah** — mengikuti prinsip `W11`). <br>**(B)** Hanya pengurus, warga hanya lihat milik sendiri. | **Pilihan (A)**. Sesuai langsung dengan saran warga pada screenshot 2 (*"agar bisa dilihat semua bulan ditahun tersebut"*) dan sudah dijawab *"Sudah ada"* oleh Pak RT, tetap menjaga privasi nominal uang sesuai rancangan. *(Atau bisa diberi toggle di pengaturan komplek jika suatu komplek ingin menyembunyikan matriks lintas rumah.)* |
| **K5** | **Jalur input utama yang diprioritaskan di aplikasi** | **(A)** Ketiganya (Impor Excel diperluas + Grid Cepat/Tempel WA di HP + Edit Detail Rumah). <br>**(B)** Excel + Detail Rumah dulu; Tempel WA belakangan. | **Pilihan (A)** untuk Excel + Grid Cepat + Detail Rumah; fitur *Tempel teks WA* cukup parser deterministik ringan (tanpa AI/server) sebagai helper pada Grid Cepat. |
| **K6** | **Status rumah "Lunas" vs punya tunggakan lama di Beranda & Filter P04** | **(A)** Tab *"Belum bayar"* dan Beranda warga menampilkan indikator terpisah namun tegas (bulan berjalan lunas vs masih ada tunggakan lama X bulan), dan tombol *Bayar* tetap muncul. <br>**(B)** Tetap hanya cek bulan berjalan. | **Pilihan (A)**. Menghindari kesalahpahaman warga mengira sudah bebas utang padahal masih menunggak 2026. |
| **K7** | **Jika komplek memiliki banyak komponen iuran (mis. IPL + Keamanan + Sampah)** | **(A)** Tunggakan lama dicatat sebagai 1 item gabungan per bulan (`IPL pra-aplikasi` dengan nominal total bulan tersebut, `component_id = NULL`). <br>**(B)** Dipecah per komponen. | **Pilihan (A)**. Catatan historis komplek hampir selalu berupa satu angka gabungan per bulan (mis. Rp200.000/bln), jauh lebih sederhana saat impor dan aman terhadap `component_id NULL` yang sudah didukung schema. |

---

## 8. Tasklist implementasi

Daftar tugas pelacakan implementasi (`ML-01`–`ML-26`) dipisahkan ke dokumen tasklist tersendiri agar menjadi satu sumber kebenaran (*single source of truth*) beserta target file, dependensi, dan kriteria penerimaan tiap task:

- **Tasklist lengkap:** [docs/tasklist-migrasi-tunggakan-lama.md](../tasklist-migrasi-tunggakan-lama.md)

Ringkasan tahapan:

| Tahap | Rentang ID | Fokus |
| --- | --- | --- |
| Tahap 1 — Server | `ML-01`–`ML-08` | Kolom `bill_origin` pada `bills`, tabel `legacy_bill_disputes` + realtime/delta, kunci `AB-30` & `AB-26`, RPC cut-off/batch/sanggahan/kunci awal, update **ketiga** generator tagihan, RPC `get_yearly_house_status_matrix`, & pgTAP |
| Tahap 2 — Data & Domain | `ML-09`–`ML-13` | Model `BillOrigin`/`LegacyBillDispute`/`YearlyHouseStatusRow`, hydrator & delta sync, `SupabaseRpcGateway`, `KomplekRepository` (agregasi lintas tahun + demo seed 2026→2027), & unit test parser Excel/WA |
| Tahap 3 — UI Pengurus | `ML-14`–`ML-19` | Impor Excel (`P30`), layar **Migrasi & Tunggakan Lama** (cut-off, Grid Cepat, Tempel WA, Kunci Data Awal), verifikasi Sanggahan & `AB-26`, `P04` lintas tahun, lencana antrean transfer, & **Salin Rekap WA** |
| Tahap 4 — UI Warga | `ML-20`–`ML-23` | Beranda `W01` lintas tahun, Kalender `W02` multi-tahun & sanggahan, Layar Bayar `W03` (`selectedMonths`, >24 bln), & tab **Matriks Tahunan Read-Only** (`W11`) tanpa Rupiah |
| Tahap 5 — QA & Docs | `ML-24`–`ML-26` | Lokalisasi 5 bahasa (`id`, `en`, `jv`, `su`, `bew`), widget test (termasuk `360 dp`), & pembaruan `Onboarding.md`, `status-sinkron-server.md`, `tasklist.md`, & UAT |
