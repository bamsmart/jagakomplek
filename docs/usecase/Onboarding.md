# Onboarding (Mulai Pakai, Bergabung, dan Persetujuan)

> Satu-satunya rujukan untuk semua alur onboarding Jaga Komplek: membuat komplek, mengundang pengurus, warga mendaftar rumah, satpam, HP Pos, sampai keluar dan hapus akun. Siapa pun yang memperbaiki atau mengubah onboarding cukup membaca dokumen ini. Setiap alur ditulis dengan aktor, prasyarat, alur utama, alur alternatif, pengecualian, status akhir, layar, RPC, dan tabel.
>
> Serah terima jabatan dan pemberhentian pengurus punya dokumen rinci sendiri (`docs/usecase/Pergantian_pengurus.md`). Di sini keduanya hanya diringkas sejauh menyentuh onboarding.

> **Status 25 Des 2026.** Migrasi `0140`–`0142` merapikan pendaftaran warga: statusnya jelas dan diberi tahu lewat notifikasi, warga yang sudah diterima selalu masuk Beranda, pengurus inti diingatkan soal pendaftaran yang belum diputuskan (UC-07), penyewa bisa didaftarkan pemilik (UC-09), dan pengurus inti bisa mengeluarkan warga (UC-16).
>
> **Status 20 Des 2026.** Migrasi `0123_smooth_onboarding_dan_fcm.sql` menyempurnakan alur mulus: undangan pengurus cukup buat & salin/bagikan link tanpa wajib nomor WhatsApp, rumah pengurus baru langsung aktif saat disetujui Ketua tanpa menunggu persetujuan pengurus lain, `preview_invite` mengembalikan `approved` agar layar menunggu langsung masuk komplek tanpa glitch "Undangan tidak berlaku", glitch komplek baru ditutup, dan FCM diperbaiki (background handler Android, pendaftaran token sejak calon menunggu, trigger dispatch outbox interaktif, dan sinkronisasi ulang saat pindah komplek). Pembaruan kode 20 Des 2026 juga menambahkan sanitasi satu baris (`AppInputValidators.sanitizeText(..., singleLine: true)`) untuk nama komplek/pengurus/rekening/satpam, validasi PIN satpam lengkap (`validateCustomGuardPin`, termasuk tolak 6 digit terakhir HP & `PIN_IN_USE`) pada `KomplekOnboarding.acceptGuardInvite` sisi klien, pembersihan timer/sesi pada `switchCloudComplex`/`signOutCloud`, serta penyegaran otomatis jadwal starter saat `deactivateGuard`. Celah yang masih terbuka ditandai **[CELAH]** dan dikumpulkan di bagian 9. Keputusan yang perlu dikonfirmasi pemilik produk ada di bagian 10.

---

## Daftar isi

1. Cara memakai dokumen ini
2. Peta alur onboarding
3. Aktor
4. Aturan bisnis
5. Status dan diagram (state machine)
6. Use case
7. Pemeriksaan: setiap status punya jalan keluar
8. Kode error onboarding
9. Celah yang belum ditutup
10. Keputusan
11. Notifikasi dan tujuan saat diketuk
12. Tes dan cara menguji
13. Riwayat perubahan

---

## 1. Cara memakai dokumen ini

- **Mengubah alur?** Cari use case-nya di bagian 6, ubah kodenya, lalu perbarui use case, diagram di bagian 5, dan tabel di bagian 7 dalam PR yang sama.
- **Menambah status baru?** Status itu wajib punya jalan keluar (disetujui, ditolak, dibatalkan, atau kedaluwarsa) dan wajib muncul di tabel bagian 7. Status tanpa jalan keluar adalah alur menggantung.
- **Menambah notifikasi?** Daftarkan tipenya di `PushRouteResolver.resolveRoute` (`lib/data/services/push_notification_service.dart`) dan di tabel bagian 11. Notifikasi yang tidak dirutekan tidak membuka apa pun saat diketuk.
- **Menambah kartu persetujuan di dasbor pengurus?** Kartu wajib memuat ulang sendiri saat data yang ditunggunya berubah (pakai mixin `_ReloadWhenChanged` di `admin_onboarding_views.dart`) dan wajib dihitung di "Perlu tindakan". Kartu yang hanya memuat sekali adalah akar defect di bagian 6, UC-03.
- **Versi fungsi server.** Migrasi bernomor paling tinggi yang `CREATE OR REPLACE` sebuah fungsi adalah versi yang berlaku. Banyak fungsi dibungkus pola `public.x` → `app._x_impl`; periksa keduanya.

---

## 2. Peta alur onboarding

| Jalur | Siapa | Masuk lewat | Siapa yang menyetujui | Use case |
| --- | --- | --- | --- | --- |
| Membuat komplek | Calon ketua | "Buat komplek baru" | Tidak perlu | UC-01 |
| Persiapan komplek | Ketua | Kartu Kesiapan, layar Persiapan | Tidak perlu | UC-02 |
| Mengundang pengurus | Pengurus inti | Link undangan 10 menit (salin / bagikan) | Pengurus inti lain | UC-03, UC-04, UC-05 |
| Satu rumah satu pengurus | Calon pengurus | Isian rumah di link pengurus | Ditolak server | UC-06 |
| Warga mendaftar rumah | Warga, penyewa, keluarga | Kode atau link komplek | Pengurus inti (kadang dua) | UC-07, UC-08 |
| Pemilik mendaftarkan penyewa | Pemilik rumah, pengurus | Menu Daftarkan penyewa | Pengurus inti | UC-09 |
| Satpam HP pos bersama | Pengurus | Tambah satpam + PIN | Tidak perlu | UC-10 |
| Satpam HP pribadi | Satpam | Link 24 jam | Pengurus | UC-11 |
| HP Pos | Pengurus + HP pos | QR 3 menit | Pengurus | UC-12 |
| Pindah komplek | Siapa saja | Profil → Pindah komplek | Tidak perlu | UC-13 |
| Keluar: mundur, diberhentikan, serah terima | Pengurus | Pengaturan pengurus | Lihat dokumen Pergantian pengurus | UC-14 |
| Hapus akun | Siapa saja | Profil → Hapus akun | Tidak perlu | UC-15 |
| Mengeluarkan warga | Pengurus inti | Detail rumah → Keluarkan | Tidak perlu | UC-16 |

Rute aplikasi (`lib/ui/routing/app_router.dart`): `login /masuk`, `startChoice /awal`, `createComplex /mulai`, `joinInvite /gabung`, `wargaDaftar /warga/daftar`, `wargaMenunggu /warga/menunggu`, `wargaDataDiri /warga/data-diri`, `wargaSewa /warga/sewa`, `pengurusDashboard /pengurus`, `pengurusPersiapan /pengurus/persiapan`, `pengurusTambahSatpam /pengurus/satpam/tambah`, `pengurusQrHpPos /pengurus/satpam/qr-pos`, `satpamMasukShift /satpam/masuk-shift`.

---

## 3. Aktor

| Aktor | Siapa | Catatan |
| --- | --- | --- |
| Calon ketua | Orang yang membuat komplek | Wajib akun Google atau email asli (bukan anonim). |
| Pengurus inti | Ketua, sekretaris, bendahara, koordinator keamanan | `canManageCommitteeFeatures`. Pemeriksa kas hanya membaca. |
| Pengundang | Pengurus inti | Selain ketua, harus sudah menjabat 7 hari. |
| Calon pengurus | Orang yang membuka link pengurus | Bisa orang baru atau warga yang sudah terdaftar. Belum punya akses sampai disetujui. |
| Penyetuju | Pengurus inti selain calon itu sendiri | Siapa saja di antara pengurus inti, tidak harus pengundang. |
| Warga / penyewa / keluarga | Pendaftar rumah | Wajib akun Google. |
| Pemilik rumah lama | Pemilik aktif rumah yang diklaim orang lain | Diberi tahu (AB-09). |
| Satpam | Penjaga | HP pos bersama (PIN) atau HP pribadi (link + konfirmasi). |
| HP Pos | HP bersama di pos | Dipasangkan lewat QR, disetujui pengurus. |
| Server | Supabase | Menjalankan aturan, kedaluwarsa, dan notifikasi. |

---

## 4. Aturan bisnis

| # | Aturan | Di mana ditegakkan |
| --- | --- | --- |
| A1 | Membuat komplek dan membuka undangan wajib akun asli, bukan anonim. | `create_complex_v2`, `preview_invite`, `accept_*` (`ANONYMOUS_NOT_ALLOWED`) |
| A2 | Link pengurus berlaku 10 menit, sekali pakai, tidak wajib diisi nomor WhatsApp (opsional jika dibagikan ke warga terpilih). Jabatan ketua tidak bisa diundang. | `create_committee_invite` (0079, 0118, 0123) |
| A3 | Membuka link pengurus **tidak** memberi akses. Akses baru ada setelah pengurus inti lain menekan Setujui. | `accept_committee_invite_v2`, `decide_committee_join_request` |
| A4 | Permintaan pengurus yang 24 jam tidak diputuskan menjadi `kedaluwarsa`. Link undangannya sendiri hanya berlaku 10 menit untuk dibuka dan diisi. | `app.expire_committee_join_requests` + pg_cron tiap jam (0118) |
| A5 | Pembuka link boleh membatalkan permintaannya sendiri selama masih `menunggu`. | `cancel_my_committee_join_request` (0118) |
| A6 | **Satu rumah satu pengurus.** Calon pengurus tidak boleh memakai rumah yang sudah dipakai pengurus aktif, atau rumah yang sedang diajukan calon pengurus lain. Dicek di tiga tempat: saat membuat undangan untuk warga terpilih, saat link dibuka, dan sekali lagi saat Setujui ditekan. | `app.house_committee_holder` (0118), kode `HOUSE_HAS_COMMITTEE` |
| A7 | Pesan A6 untuk calon pengurus tidak menyebut nama orang lain (dia belum anggota). Pesan untuk pengurus inti menyebut nama dan jabatan pemakai rumah. | `accept_committee_invite_v2`, `decide_committee_join_request`, `list_committee_join_requests` |
| A8 | Pendaftaran rumah sendiri harus disetujui pengurus lain. | `approve_registration` (`SELF_APPROVAL`) |
| A9 | Satu akun hanya boleh punya satu pendaftaran rumah yang menunggu, lintas komplek. Paling banyak 3 pendaftaran per hari. | `submit_registration_v2` (0095) |
| A10 | Mengklaim sebagai pemilik rumah yang sudah punya pemilik aktif butuh persetujuan pengurus kedua bila pengurus inti lebih dari satu. | AB-09 (0095), `queue_finance_approval` |
| A11 | Link satpam HP pribadi berlaku 24 jam dan HP-nya harus dikonfirmasi pengurus. | AB-14 (0090) |
| A12 | QR HP Pos berlaku 3 menit; setelah dipindai, pengurus punya 10 menit untuk menyetujui. HP Pos yang 72 jam tidak dipakai harus dipasangkan ulang. | AB-11 (0087) |
| A13 | Komplek tidak boleh tanpa ketua dan tanpa pengurus. Pengurus terakhir dan ketua terakhir tidak bisa mundur atau menghapus akun. | `resign_from_committee`, `request_account_deletion` (0078, 0085) |
| A14 | Saat akun dihapus, pendaftaran rumah dan permintaan pengurus yang masih menunggu ikut ditutup. | trigger `trg_close_requests_of_deleted_account` (0118) |
| A15 | Pembatasan penyalahgunaan: 3 komplek baru per akun per hari, 3 per jaringan per hari, 50 per hari secara global; 10 undangan pengurus per komplek per hari; 4 link pengurus aktif sekaligus. | 0104, 0079 |
| A16 | Penyewa selalu tercatat di rumah yang disewa. Rumah yang masih punya penyewa aktif tidak berubah jadi dihuni pemilik. | `submit_registration_v2`, `set_my_house`, `app.house_status_after_join` (0141) |
| A17 | Akses pengurus melekat pada akun yang memegang jabatan, tidak menular ke anggota keluarga serumah. | `committee_terms` |
| A18 | Hanya pengurus inti yang bisa mengeluarkan warga dari rumah, wajib dengan alasan, dan tidak bisa untuk diri sendiri. | `remove_house_member` (0142) |

---

## 5. Status dan diagram (state machine)

### 5.1 Link undangan pengurus (`complex_invites`, kind `pengurus`)

```
                 create_committee_invite
                          │
                          ▼
                   ┌─────────────┐  revoke_invite     ┌─────────────┐
                   │    aktif    │───────────────────▶│  dicabut    │ (akhir)
                   └─────────────┘                    └─────────────┘
                     │         │
      10 menit lewat │         │ accept_committee_invite_v2 (lolos semua cek)
                     ▼         ▼
             ┌─────────────┐ ┌──────────────┐
             │ kedaluwarsa │ │ dipakai      │──▶ lihat 5.2 (permintaan pengurus)
             │   (akhir)   │ │ (used_at)    │
             └─────────────┘ └──────────────┘

  HOUSE_HAS_COMMITTEE / INVALID_* saat dibuka: link TETAP aktif,
  pembuka membetulkan isian lalu mengirim lagi (selama 10 menit belum lewat).
```

### 5.2 Permintaan pengurus (`committee_join_requests.status`)

```
                  accept_committee_invite_v2
                            │
                            ▼
                     ┌─────────────┐   Setujui ditolak server (HOUSE_HAS_COMMITTEE):
                     │  menunggu   │◀─ status tetap menunggu, pengurus diminta Tolak
                     └─────────────┘
       │             │              │                  │
       │ Setujui     │ Tolak        │ Batalkan         │ 24 jam tanpa keputusan
       │ (pengurus   │ (pengurus    │ (pembuka link)   │ (cron tiap jam, atau saat
       │  inti lain) │  inti lain)  │                  │  permintaan dibaca)
       ▼             ▼              ▼                  ▼
 ┌───────────┐ ┌───────────┐ ┌─────────────┐ ┌──────────────┐
 │ disetujui │ │  ditolak  │ │ dibatalkan  │ │ kedaluwarsa  │
 │  (akhir)  │ │  (akhir)  │ │   (akhir)   │ │   (akhir)    │
 └───────────┘ └───────────┘ └─────────────┘ └──────────────┘

Disetujui: users dibuat/diaktifkan, committee_terms dibuka, rumah langsung dibuat/diaktifkan di houses + house_members dan tagihan bulan berjalan terbit (0123; tidak menunggu persetujuan pengurus lain). Jika calon masih menunggu dan menerima push FCM atau refresh, preview_invite mengembalikan status 'approved'.
Akun pembuka link dihapus selagi menunggu → 'dibatalkan' (trigger 0118).
```

### 5.3 Pendaftaran rumah (`registration_requests.status`)

```
   submit_registration_v2 / resubmit_registration
                  │
                  ▼
           ┌─────────────┐  pemilik ganda + pengurus inti > 1
           │   pending   │──────────────────────────────┐
           └─────────────┘                              ▼
      │         │          │                 ┌──────────────────────┐
      │ Setujui │ Tolak    │ Batal           │ antrean persetujuan  │
      │         │ +alasan  │ (pendaftar,     │ pengurus kedua       │
      │         │          │  atau akun      │ (finance_approvals)  │
      ▼         ▼          │  dihapus)       └──────────────────────┘
┌──────────┐ ┌──────────┐  │                    │ Setujui      │ Tolak / 24 jam
│ approved │ │ rejected │  │                    ▼              ▼
│ (akhir)  │ └──────────┘  ▼               approved     kembali 'pending' [CELAH H9]
└──────────┘   │    │   ┌───────────┐
               │    └──▶│ cancelled │ (akhir)
               │        └───────────┘
               │ Perbaiki data → baris BARU 'pending' (baris lama tetap rejected)
```

### 5.4 Link satpam HP pribadi (`complex_invites` kind `satpam` + `app.guard_link_requests`)

```
   add_guard (personal) / renew_guard_invite
                  │
                  ▼
           ┌─────────────┐  accept_guard_invite  ┌──────────────────────┐
           │    aktif    │──────────────────────▶│ menunggu konfirmasi  │
           └─────────────┘   (pending_at diisi)  │ (pending_at, request)│
             │      │                            └──────────────────────┘
       24 jam│      │ renew / revoke                │          │        │
             ▼      ▼                    "Benar, ini│  "Bukan" │ 24 jam │
     ┌─────────────┐ ┌─────────┐            HP-nya" ▼          ▼        ▼
     │ kedaluwarsa │ │ dicabut │           ┌─────────┐  ┌─────────┐ ┌─────────────┐
     │  (akhir)    │ │ (akhir) │           │ dipakai │  │ dicabut │ │ kedaluwarsa │
     └─────────────┘ └─────────┘           │ (akhir) │  │ (akhir) │ │  (akhir)    │
                                           └─────────┘  └─────────┘ └─────────────┘
  Layar satpam yang menunggu memeriksa preview_invite tiap 30 detik:
  dicabut/kedaluwarsa → pesan "minta link baru"; dipakai → masuk shift.
```

### 5.5 HP Pos (`pos_devices`)

```
 create_pos_pairing_code ─▶ QR 'waiting' (3 menit) ─▶ dipindai ─▶ 'scanned' / pending_approval
        │                                                        │        │         │
        └──3 menit──▶ 'expired' (akhir)          approve_pos_device│ revoke │  10 menit│
                                                                  ▼        ▼         ▼
                                                          'approved'  'rejected'  'expired'
                                                          (aktif)     (akhir)     (akhir)
                                                              │
                                                72 jam tidak dipakai → pasang ulang
```

### 5.6 Serah terima dan pemberhentian

Diagram lengkap ada di `docs/usecase/Pergantian_pengurus.md` bagian 3.3. Ringkasnya: serah terima `menunggu_penerus → diterima → menunggu_saldo → … → selesai`, dengan `ditolak`, `dibatalkan`, `kedaluwarsa` (7 hari, hanya untuk `menunggu_penerus`). Pemberhentian `pending → approved | cancelled | expired` (7 hari) dengan masa tunggu 48 jam untuk ketua.

---

## 6. Use case

### UC-01 Membuat komplek

| | |
| --- | --- |
| **Aktor utama** | Calon ketua |
| **Prasyarat** | Sudah masuk dengan akun asli, online. |
| **Pemicu** | Menekan "Buat komplek baru" di layar awal. |
| **Pascakondisi** | Komplek, ketua, rumah ketua, rekening, dan tagihan bulan berjalan tercipta. Ketua dibawa ke layar Persiapan. |
| **Layar** | `CreateComplexView` (`onboarding_views.dart`), rute `createComplex`. Wizard 4 langkah: data diri, rumah, rekening, iuran. Draf disimpan per akun 14 hari (`CreateComplexDraftStore`). |
| **RPC** | `create_complex_v2` (→ `app._create_complex_v2_impl`, 0057), `set_dues_period` bila periode bukan 12 bulan. |
| **Tabel** | `complexes`, `users`, `committee_terms`, `houses`, `house_members`, `bank_accounts`, `bills`, `audit_logs`. |

**Alur utama**
1. Calon ketua mengisi nama dan nomor WhatsApp.
2. Mengisi blok, nomor rumah, dan status dihuni/disewa.
3. Mengisi rekening komplek.
4. Mengisi iuran keamanan/kebersihan (minimal satu lebih dari Rp0) dan periode.
5. Aplikasi mengirim `create_complex_v2` dengan `p_client_op_id` (idempoten).
6. Server membuat semua data dan mengembalikan komplek. Aplikasi membersihkan `pendingInviteCode` lama (bila sebelumnya pengguna pernah membuka link undangan yang gagal/kedaluwarsa) sebelum memuat komplek dan membuka Persiapan (`pengurusPersiapan`), sehingga tidak pernah terjadi glitch "Undangan tidak berlaku" saat pertama kali membuat komplek.

**Alur alternatif**
- 5a. Jaringan putus sesudah server membuat komplek: menekan tombol lagi mengembalikan komplek yang sama (tidak dobel).
- 6a. Komplek dibuat tetapi gagal dimuat: pesan "Komplek sudah dibuat, tetapi datanya belum termuat … Ketuk tombol sekali lagi; komplek tidak akan dibuat dua kali."
- 1a. Aplikasi ditutup di tengah: draf dipulihkan sampai 14 hari.

**Pengecualian**: `NOT_SIGNED_IN`, `ANONYMOUS_NOT_ALLOWED`, `INVALID_NAME`, `INVALID_PHONE`, `INVALID_ADDRESS`, `INVALID_HOUSE_STATUS`, `INVALID_ACCOUNT`, `INVALID_FEE`, `RATE_LIMITED`. Kesalahan isian membawa wizard kembali ke langkah yang salah.

**Status akhir**: komplek aktif. Komplek berumur lebih dari 30 hari tanpa warga lain ditandai tidur (`dormant_at`) dan bangun sendiri saat ada warga baru.

**[CELAH H16]** Rancangan menyebut "komplek kosong bisa dihapus pembuatnya", tetapi RPC-nya belum ada.

---

### UC-02 Persiapan komplek dan Kartu Kesiapan

| | |
| --- | --- |
| **Aktor utama** | Ketua (dan pengurus inti lain) |
| **Prasyarat** | UC-01 selesai. |
| **Pemicu** | Selesai membuat komplek, atau menekan "Lanjutkan persiapan" di Kartu Kesiapan. |
| **Pascakondisi** | Item wajib kesiapan tercentang satu per satu. |
| **Layar** | `ComplexSetupView` (`complex_setup_view.dart`, rute `pengurusPersiapan`): siap → pengurus → shift → satpam → QR Pos → terbitkan jadwal. `ComplexReadinessCard` di dasbor. |
| **RPC** | `get_complex_readiness` (0020). |

**Alur utama**
1. Ketua melihat ringkasan komplek dan menekan "Mulai atur sekarang".
2. Langkah pengurus: mengundang minimal satu pengurus (UC-03). Tombol lanjut aktif setelah link dibuat.
3. Jam shift, satpam (bisa dilewati), QR Pos (opsional), terbitkan jadwal (bisa dilewati).

**Alur alternatif**
- 1a. "Nanti saja, ke beranda pengurus": Kartu Kesiapan di dasbor tetap menunjukkan sisa langkah.

**Item kesiapan `tunggakan_lama` (0127, opsional)**: kartu *Tunggakan lama* membuka layar **Migrasi & Tunggakan Lama** (`admin_legacy_migration_view.dart`). Item tercentang bila sudah ada catatan tunggakan/bayar di muka sebelum aplikasi, bila pengurus menekan **Tidak ada tunggakan lama** (`confirm_no_legacy_arrears`), atau setelah data awal dikunci. **Kunci data awal** (`lock_initial_setup`) ditolak selama masih ada sanggahan warga (`PENDING_LEGACY_DISPUTES`); setelah kunci, koreksi tunggakan lama butuh pengurus inti kedua (`AB-26`). Status kunci kini ikut dimuat ulang dari server (`initial_setup_locked`) setelah login ulang. Detail: [`Migrasi_komplek_dan_tunggakan_lama.md`](./Migrasi_komplek_dan_tunggakan_lama.md).

**Status akhir**: item `pengurus_bergabung` baru tercentang setelah pengurus kedua **disetujui** (bukan saat link dibuat atau dibuka).

---

### UC-03 Mengundang pengurus dan menyetujuinya (defect yang dilaporkan)

| | |
| --- | --- |
| **Aktor utama** | Pengundang (pengurus inti), calon pengurus, penyetuju (pengurus inti selain calon) |
| **Prasyarat** | Pengundang pengurus inti; selain ketua sudah menjabat 7 hari. Calon pengurus punya akun Google. |
| **Pemicu** | Pengundang menekan "Ajak pengurus" (dasbor, Pengaturan pengurus, atau layar Persiapan). |
| **Pascakondisi** | Calon pengurus menjadi pengurus aktif dengan jabatan yang diundang dan rumahnya langsung tercatat aktif di komplek (`houses` + `house_members`) beserta tagihan bulan berjalan, tanpa perlu menunggu persetujuan pengurus lain. |
| **Layar** | Pengundang: `InviteCommitteePanel` (`admin_onboarding_views.dart`). Penyetuju: `CommitteeJoinRequestsCard` (di dasbor dan di bawah judul sheet *"Ajak pengurus"*) serta tombol **Setujui** / **Tolak** langsung di kartu riwayat undangan `InviteCommitteePanel`. Calon: `JoinWithCodeView` (`onboarding_views.dart`, rute `joinInvite`), tahap `pengurus` lalu `waiting`. |
| **RPC** | `create_committee_invite`, `preview_invite`, `accept_committee_invite_v2`, `list_committee_join_requests`, `decide_committee_join_request`, `list_invites`, `revoke_invite`, `cancel_my_committee_join_request`. |
| **Tabel** | `complex_invites`, `committee_join_requests`, `users`, `committee_terms`, `houses`, `house_members`, `bills`, `push_tokens`, `user_active_complex`, `notification_outbox`, `audit_logs`. |

**Alur utama**
1. Pengundang memilih jabatan (bendahara, sekretaris, koordinator keamanan, pemeriksa kas), lalu mengetuk **Buat link {Jabatan}** tanpa perlu menginputkan nomor WhatsApp.
2. Server membuat link 10 menit. Pengundang tetap berada di dalam aplikasi dan langsung melihat kode + tautan, lalu bisa menekan **Salin link** atau **Bagikan** (share sheet OS) sesuai kebutuhan.
3. Calon membuka link, masuk Google, dan melihat "Anda diundang menjadi … di …".
4. Calon mengisi nama, nomor HP, blok, nomor rumah, dan dihuni/disewa, lalu menekan kirim. (Jika undangan lama membawa `target_phone`, `preview_invite` mengembalikannya sehingga nomor HP terisi otomatis).
5. Server memeriksa aturan A6 (satu rumah satu pengurus), membuat permintaan `menunggu`, menandai link dipakai, dan mengirim notifikasi `committee_join_request` ke pengurus inti (langsung dipicu via `notification_outbox` trigger agar FCM cepat sampai).
6. Calon melihat layar "Menunggu persetujuan" yang menampilkan kartu aktivasi notifikasi (`PushActivationCard`) agar calon pengguna baru bisa memberi izin notifikasi dan mendaftarkan token FCM sejak menunggu (sekaligus sinkronisasi otomatis bila izin sudah ada). Layar memeriksa sendiri tiap **10 detik**, saat aplikasi dibuka lagi, dan langsung bereaksi seketika saat push FCM `committee_join_approved` / `committee_join_rejected` tiba. Kode link disimpan, jadi layar ini kembali walau aplikasi ditutup.
7. Di HP pengurus inti, kartu "Menunggu persetujuan Anda" muncul sendiri: `complex_invites` ada di realtime, pesan FCM `committee_join_request` memicu pemuatan ulang seketika, dan jumlahnya masuk "Perlu tindakan". Di bagian "Riwayat undangan" pada `InviteCommitteePanel`, setiap baris menampilkan status (ikon + lencana), tanggal dan jam pembuatan dalam WIB (`Dibuat {tanggal} · {jam} WIB`), serta aksi langsung: **Batalkan** (*revoke*) saat link masih `aktif` belum dibuka, dan **Tolak** / **Setujui** langsung di kartu baris saat permintaan berstatus `menunggu`. Hanya undangan yang sudah `disetujui` / bergabung yang memakai ikon centang hijau.
8. Penyetuju menekan **Setujui** (dari `CommitteeJoinRequestsCard` maupun langsung dari baris undangan di `InviteCommitteePanel`). Server memeriksa A6 sekali lagi, membuat akun dan jabatan, **langsung mengaktifkan rumah calon pengurus** (`houses` + `house_members` aktif + menerbitkan tagihan bulan berjalan dan menutup `registration_requests` pending jika ada), memindahkan komplek aktif calon, menautkan token FCM calon yang menunggu ke `user_id`, lalu mengirim push `committee_join_approved` ke calon dan `committee_joined` ke pengurus lain.
9. Saat calon mengetuk **Muat ulang & cek status**, timer 10 detik berjalan, aplikasi dibuka kembali, atau FCM masuk (termasuk jika ditekan saat polling latar masih berlangsung—permintaan diantrekan, bukan dibuang), `preview_invite` mengembalikan `status = 'approved'`. Aplikasi menyegarkan keanggotaan, beralih ke komplek baru bila perlu, membersihkan `pendingInviteCode` sebelum hidrasi akhir agar `_ComplexApp` langsung membuka `pengurusDashboard` (tidak tertahan di `/gabung` atau `wargaDataDiri`, karena `decide_committee_join_request` menandai `profile_completed_at` saat data rumah terisi dan `_resolveRouteForProfile` tidak mengalihkan `pengurusDashboard` selama tidak ada kolom wajib yang kosong), serta menampilkan ucapan selamat bergabung. Bila penyegaran/hidrasi jaringan gagal sementara setelah disetujui, `pendingInviteCode` dipertahankan dan layar menunggu masuk ke mode pemulihan dengan tombol **Muat ulang & masuk** agar pengguna tinggal memuat ulang & masuk langsung ke dasbor pengurus.

**Alur alternatif**
- 7a. Daftar permintaan gagal dimuat padahal undangan menyatakan ada yang menunggu: kartu tetap muncul dengan pesan dan tombol "Muat ulang" (dulu kartu disembunyikan).
- 7b. Pengurus mengetuk notifikasi `committee_join_request`: aplikasi membuka dasbor.
- 7c. Aplikasi pengurus berada di latar belakang: saat dibuka lagi kartu memuat ulang.
- 8a. Penyetuju menekan **Tolak**: status `ditolak`. Calon yang sudah warga komplek mendapat notifikasi `committee_join_rejected`. Calon baru melihat hasilnya di layar menunggu: "Permintaan Anda ditolak pengurus. Hubungi pengurus yang mengundang kalau ini keliru."
- 6a. Calon menekan **Batalkan permintaan** (UC-05).
- 6b. Tidak ada yang memutuskan dalam 24 jam (UC-04).
- 4a. Calon mengisi rumah yang sudah dipakai pengurus lain (UC-06).
- 3a. Pengurus atau warga yang **sudah login dan sudah tergabung di komplek** tidak sengaja mengetuk link yang sudah tidak berlaku (kedaluwarsa/dipakai/dibatalkan): aplikasi membaca status login dan kompleknya, menghapus kode undangan tersimpan, menampilkan pemberitahuan "Undangan tidak berlaku", lalu mengembalikan ke layar sebelumnya atau Home perannya (`AppSession.currentHomeRoute`) — tidak tertahan di halaman undangan tidak berlaku.

**Pengecualian**: `FORBIDDEN`, `INVALID_ROLE`, `TOO_NEW`, `INVALID_TARGET`, `INVALID_TARGET_PHONE`, `INVITE_LIMIT`, `RATE_LIMITED`, `ANONYMOUS_NOT_ALLOWED`, `TOO_MANY_ATTEMPTS`, `INVITE_NOT_FOUND`, `INVITE_REVOKED`, `INVITE_USED`, `INVITE_EXPIRED`, `INVALID_NAME`, `INVALID_PHONE`, `INVALID_ADDRESS`, `INVALID_HOUSE_STATUS`, `ALREADY_MEMBER`, `HOUSE_HAS_COMMITTEE`, `NOT_FOUND`, `JOIN_REQUEST_CLOSED`, `JOIN_REQUEST_EXPIRED`.

**Status akhir**: `disetujui`, `ditolak`, `dibatalkan`, atau `kedaluwarsa`. Tidak ada status yang tinggal selamanya.

**Akar defect (17 Des 2026).** Server sudah benar (tes pgTAP 41). Yang salah di aplikasi:
1. `CommitteeJoinRequestsCard` hanya memuat daftar sekali saat pertama dibangun, lalu bersembunyi bila kosong. Ketua yang sudah membuka dasbor atau panel undangan sebelum calon membuka link tidak pernah melihat tombol Setujui.
2. Kartu tidak dimuat ulang saat undangan berubah, saat aplikasi kembali ke depan, atau saat notifikasi datang. Kesalahan muat ditelan diam-diam.
3. Notifikasi `committee_join_request` tidak dirutekan, jadi mengetuknya tidak membuka apa pun.
4. Baris undangan menulis "menunggu persetujuan" tanpa tombol, dan dasbor tidak menghitungnya di "Perlu tindakan".

Semua sudah diperbaiki (lihat bagian 13).

---

### UC-04 Permintaan pengurus kedaluwarsa

| | |
| --- | --- |
| **Aktor utama** | Server |
| **Prasyarat** | Permintaan `menunggu` lebih dari 24 jam. |
| **Pemicu** | pg_cron `jk-committee-join-requests-expire` (tiap jam, menit ke-20), atau RPC yang membaca permintaan (`list_committee_join_requests`, `preview_invite`, `accept_committee_invite_v2`). |
| **Pascakondisi** | Status `kedaluwarsa`, undangan disentuh (`updated_at`) supaya HP pengurus memuat ulang. |
| **RPC** | `app.expire_committee_join_requests(p_complex_id)` (hanya service_role). |

**Alur utama**
1. Server menutup permintaan lama.
2. Kartu pengurus tidak lagi menampilkannya. Baris undangan menulis "Tidak diputuskan 24 jam, permintaan ditutup".
3. Layar menunggu calon menampilkan "Permintaan Anda tidak diputuskan pengurus dalam 24 jam, jadi ditutup. Minta link baru …".

**Alur alternatif**
- 1a. Pengurus menekan Setujui pada permintaan yang baru lewat 24 jam sebelum cron berjalan: server menolak dengan `JOIN_REQUEST_EXPIRED` dan pesan "Permintaan ini sudah lebih dari 24 jam dan ditutup. Kirim link undangan baru kalau masih perlu." (perilaku ini dipertahankan supaya aplikasi versi lama tidak salah mengira berhasil).

---

### UC-05 Calon pengurus membatalkan permintaannya

| | |
| --- | --- |
| **Aktor utama** | Calon pengurus |
| **Prasyarat** | Permintaannya `menunggu`. |
| **Pemicu** | Menekan "Batalkan permintaan" di layar menunggu, lalu "Batalkan" di dialog konfirmasi. |
| **Pascakondisi** | Status `dibatalkan`, kode link dihapus dari HP, kembali ke isian kode dengan pesan "Permintaan Anda sudah dibatalkan …". |
| **RPC** | `cancel_my_committee_join_request(p_code)` (0118). |

**Pengecualian**: `NOT_FOUND` (kode bukan milik akun ini), `JOIN_REQUEST_CLOSED` (sudah diputuskan). Pengurus yang menekan Setujui/Tolak sesudahnya mendapat `JOIN_REQUEST_CLOSED` dengan pesan "Permintaan ini sudah dibatalkan oleh orangnya."

---

### UC-06 Satu rumah satu pengurus

| | |
| --- | --- |
| **Aktor utama** | Calon pengurus, pengundang, penyetuju |
| **Prasyarat** | Rumah yang diisi (atau rumah warga terpilih) sudah dipakai pengurus aktif, sedang diajukan pengurus aktif (pendaftaran rumah menunggu), atau sedang diajukan calon pengurus lain yang permintaannya masih `menunggu` (24 jam terakhir). Orang yang sama tidak dihitung. |
| **Pemicu** | Salah satu dari tiga titik cek di bawah. |
| **Pascakondisi** | Tidak ada dua pengurus yang tercatat di satu rumah. |
| **RPC / fungsi** | `app.house_committee_holder` (pencocokan blok/nomor memakai `app.normalize_house_block` dan `app.normalize_house_number`, jadi " a " = "A" dan "001" = "1"), `app.user_house_addresses`. |

**Titik cek dan pesannya** (kode selalu `HOUSE_HAS_COMMITTEE`, pesan ada di HINT dan ditampilkan apa adanya):

| Titik | Yang melihat | Pesan |
| --- | --- | --- |
| Membuat undangan untuk warga terpilih | Pengundang | "Rumah A-01 sudah dipakai {nama} ({jabatan}). Satu rumah hanya boleh satu pengurus. Pilih warga dari rumah lain." |
| Membuka link, mengisi alamat baru | Calon pengurus | "Rumah A-01 sudah dipakai pengurus lain. Satu rumah hanya boleh satu pengurus. Periksa lagi blok dan nomor rumah Anda, atau hubungi ketua yang mengundang Anda." |
| Membuka link, calon sudah warga di rumah itu | Calon pengurus | "Rumah Anda (A-01) sudah tercatat sebagai rumah pengurus lain. Satu rumah hanya boleh satu pengurus. Hubungi ketua yang mengundang Anda." |
| Menekan Setujui | Penyetuju | "Rumah A-01 sudah dipakai {nama} ({jabatan}). Satu rumah hanya boleh satu pengurus. Tolak permintaan ini, lalu undang orang dari rumah lain." |
| Daftar permintaan | Penyetuju | Baris peringatan "Peringatan: Rumah A-01 sudah dipakai {nama} ({jabatan}). Satu rumah hanya boleh satu pengurus." sebelum Setujui ditekan. |

**Alur utama (calon pengurus)**
1. Calon mengisi rumah yang sudah dipakai pengurus lain dan menekan kirim.
2. Server menolak **sebelum** link ditandai dipakai, jadi link masih bisa dipakai.
3. Aplikasi menampilkan dialog "Rumah ini sudah punya pengurus" berisi pesan di atas, juga teks merah di bawah isian. Setelah "Mengerti", kursor pindah ke isian blok.
4. Calon membetulkan rumah dan mengirim lagi selama 10 menit link belum lewat.

**Alur alternatif**
- 4a. Rumahnya memang benar dan sudah ada pengurus: calon menghubungi ketua. Ketua bisa mencabut link dan mengundang orang dari rumah lain.

**Batas aturan**: aturan ini hanya untuk undangan pengurus. Serah terima jabatan dan pengurus yang sudah aktif sebelum 0118 tidak ditolak otomatis (lihat Keputusan K3, K4).

**Rumah ganda yang sudah ada (0120)**: dasbor pengurus inti menampilkan kartu "Satu rumah dipakai dua pengurus" bila ada rumah yang dipakai dua pengurus aktif atau lebih. Kartu menyebut alamat rumah dan nama serta jabatan setiap pengurus (ketua lebih dulu), dan tombol "Buka daftar pengurus" membuka bagian Pengurus & pengaturan. Ketua memilih siapa yang tetap, lalu mengganti rumah pengurus lain (Rumah & warga) atau mengakhiri jabatannya. Data diambil dari `list_shared_committee_houses()`, yang hanya membaca: tidak ada jabatan, anggota rumah, atau rumah yang diubah atau dihapus. "Memakai rumah" sama dengan aturan di atas: anggota rumah aktif, atau pendaftaran rumahnya masih menunggu. Kartu hilang sendiri setelah tinggal satu pengurus di rumah itu. Bila daftar gagal dimuat, kartu tidak tampil.

---

### UC-07 Warga mendaftar rumah

| | |
| --- | --- |
| **Aktor utama** | Warga, penyewa, atau keluarga |
| **Prasyarat** | Akun Google; punya kode atau link komplek. |
| **Pemicu** | Memasukkan kode komplek di "Gabung" atau membuka link komplek. |
| **Pascakondisi** | Warga disetujui, rumah dibuat bila belum ada, tagihan bulan berjalan terbit. |
| **Layar** | `JoinWithCodeView` (tahap warga) → `RegisterHouseView` (`warga_onboarding_views.dart`, rute `wargaDaftar`) → `PendingApprovalView` (rute `wargaMenunggu`) → `ProfileCompletionView` (rute `wargaDataDiri`) atau Beranda. Pengurus: kartu pendaftaran di dasbor. |
| **RPC** | `preview_invite`, `lookup_complex_server`, `submit_registration_v2`, `resubmit_registration`, `get_my_onboarding_state`, `cancel_my_registration`, `approve_registration` (setuju dan tolak), `decide_finance_approval` (AB-09). |
| **Tabel** | `registration_requests`, `users`, `houses`, `house_members`, `bills`, `finance_approvals`, `notifications`. |

**Alur utama**
1. Warga membuka link (atau memasukkan kode); aplikasi memeriksa server khusus komplek bila ada.
2. Warga mengisi nama, WhatsApp, blok, nomor, "Anda di rumah ini sebagai" (pemilik/penyewa/keluarga), dan "Siapa yang menempati rumah ini?" (pemilik/keluarga atau penyewa; tidak ditanyakan kepada penyewa; rumahnya selalu tercatat disewa, dan server menolak penyewa di rumah yang dihuni pemilik). Kode komplek dari link dipakai di belakang layar dan tidak tampil; kolomnya hanya muncul bila formulir dibuka tanpa link atau kodenya sudah diganti pengurus (`COMPLEX_NOT_FOUND`).
3. Server membuat pendaftaran `pending` dan mengirim `registration_submitted` ke semua pengurus inti (digabung paling banyak satu per 15 menit). Yang belum diputuskan lebih dari sehari diingatkan tiap 3 hari (`app.job_remind_pending_registrations`, `0141`).
4. Saat mengetuk Kirim, HP meminta izin notifikasi; setelah tokennya tercatat, server mengirim `registration_received` (sekali per pendaftaran, `0140`). Warga melihat layar menunggu yang memeriksa tiap 15 detik, saat aplikasi dibuka, dan seketika saat push keputusan masuk. Bila notifikasi belum aktif, layar ini menampilkan tombol untuk mengaktifkannya.
5. Pengurus inti (bukan pemilik rumah itu sendiri) menekan Setujui.
6. Warga mendapat `registration_approved`; dari layar mana pun aplikasi memuat komplek dan langsung membuka Beranda. "Lengkapi data diri" hanya muncul bila nama atau nomor HP benar-benar kosong. Statusnya (Pemilik, Penyewa, Keluarga) tampil di samping namanya di daftar dan detail rumah pengurus serta di Profil. Status keluarga tidak memberi akses menu pengurus; akses itu melekat pada akun yang memegang jabatan.

**Alur alternatif**
- 5a. Ditolak dengan alasan: warga melihat dialog "Pengurus menolak pendaftaran rumah X. Alasan: …", pilihan "Perbaiki data" (pendaftaran baru) atau "Ke halaman awal".
- 4a. Warga menekan batal: status `cancelled`.
- 5b. Pemilik ganda (UC-08).
- 1a. Aplikasi ditutup: saat dibuka lagi, sesi membawa warga ke layar menunggu, atau ke Beranda bila sudah diterima.
- 1b. Link dibuka lagi setelah mendaftar: `preview_invite.my_status` (`0140`) `pending` membuka layar menunggu, `approved` membuka Beranda. Link warga yang sudah diganti tidak menghalangi: yang sudah diterima tetap ke Beranda.

**Pengecualian**: `ANONYMOUS_NOT_ALLOWED`, `RATE_LIMITED`, `COMPLEX_NOT_FOUND`, `INVALID_REGISTRATION`, `INVALID_PHONE`, `INVALID_ADDRESS`, `OTHER_REGISTRATION_PENDING`, `NOT_FOUND`, `FORBIDDEN`, `SELF_APPROVAL`, `ALREADY_REVIEWED`, `HOUSE_LIMIT`, `CANNOT_CANCEL`.

**Status akhir**: `approved`, `rejected` (bisa diperbaiki), `cancelled`.

**Aturan alamat dan status rumah (`0141`)**
- Kata "Blok" di depan nama blok dibuang ("Blok F" = "F"). Alamat rumah yang sudah digabung masuk ke rumah tujuannya.
- Rumah yang masih punya penyewa aktif tetap `rented`. Jawaban anggota keluarga tidak mengubah status rumah yang sudah berpenghuni.
- Membatalkan pendaftaran ikut menutup penolakan lama di komplek itu dan permintaan persetujuan kedua (AB-09).
- Warga komplek lain yang mendaftar di komplek kedua tetap berada di komplek lamanya sampai diterima.
- Layar menunggu kembali ke halaman awal bila pendaftarannya sudah ditutup di server.
- Warga yang sudah diterima dan mendaftarkan rumah lain melihat status rumah itu sendiri (menunggu, atau ditolak dengan alasannya). Menutup layar status membawanya ke Beranda, bukan keluar akun.
- Warga yang diterima tanpa rumah (misalnya mantan pengurus) melihat kartu "Rumah Anda belum tercatat / menunggu / ditolak" di Beranda sebagai pengganti kartu iuran.
- "Daftarkan penyewa" hanya tampil untuk pemilik rumah dan pengurus. Nomor HP penyewa diperiksa dengan aturan yang sama seperti pendaftar. Pengajuannya mengabari pengurus inti; keputusannya sampai ke pemilik sebagai `tenant_registration_approved` / `tenant_registration_rejected`. Mengajukan lagi penyewa yang sudah tinggal berarti memperpanjang masa sewanya.
- Rumah yang diajukan pengurus lewat "Rumah saya" juga mengabari pengurus inti lain, dan mengganti alamatnya membatalkan persetujuan kedua untuk alamat lama.

---

### UC-08 Pemilik rumah ganda (AB-09)

| | |
| --- | --- |
| **Aktor utama** | Pengurus inti pertama, pengurus inti kedua, pendaftar, pemilik lama |
| **Prasyarat** | Pendaftar mengaku pemilik rumah yang sudah punya pemilik aktif; pengurus inti lebih dari satu. |
| **Pemicu** | Pengurus pertama menekan Setujui. |
| **Pascakondisi** | Setelah pengurus kedua setuju, pendaftaran `approved`. |
| **Layar** | `FinanceApprovalsCard` di dasbor. |
| **RPC** | `approve_registration` → `queue_finance_approval` (kind `owner_registration`) → `decide_finance_approval`. |

**Alur utama**
1. Pemilik lama mendapat notifikasi `owner_claim` saat pendaftaran masuk.
2. Pengurus pertama menekan Setujui: "Sudah dikirim ke pengurus lain. Perubahan berlaku setelah disetujui."
3. Pengurus kedua menyetujui di kartu persetujuan.

**Pengecualian**: `APPROVAL_ALREADY_PENDING`, `REQUEST_NOT_FOUND`, `APPROVAL_EXPIRED` (7 hari), `SELF_APPROVAL`.

**[CELAH H9]** Bila pengurus kedua menolak atau persetujuan lewat 7 hari, pendaftaran kembali `pending` tanpa memberi tahu pendaftar; pengurus pertama harus memutuskan lagi. Sejak `0141` pengurus inti tetap diingatkan tiap 3 hari, dan pendaftar bisa membatalkan sendiri.

---

### UC-09 Pemilik mendaftarkan penyewa

| | |
| --- | --- |
| **Aktor utama** | Pemilik rumah atau pengurus inti |
| **Prasyarat** | Pemilik tercatat aktif di rumah itu. Penyewa tidak perlu punya akun dulu. |
| **Pemicu** | Menu "Daftarkan penyewa" (hanya tampil untuk pemilik dan pengurus, `canRegisterTenant`). |
| **Pascakondisi** | Rumah tercatat disewa. Penyewa menjadi penghuni setelah ia mendaftar sendiri. |
| **Layar** | `RegisterTenantView` (`warga_onboarding_views.dart`, rute `wargaSewa`). |
| **RPC** | `register_tenant` (0137, 0141), `approve_registration`. |

**Alur utama**
1. Pemilik mengisi nama, nomor HP, dan tanggal akhir sewa (opsional).
2. Server membuat pengajuan `pending` tanpa akun (`user_id` kosong, `is_owner_invited`) dan mengabari pengurus inti.
3. Pengurus inti menyetujui. Pemilik mendapat `tenant_registration_approved` berisi kode komplek untuk diteruskan ke penyewa.
4. Penyewa memasang aplikasi dan mendaftar lewat UC-07 sebagai penyewa dengan nomor HP yang sama. Setelah disetujui, tanggal akhir sewa dari pengajuan pemilik ikut terbawa.

**Alur alternatif**
- 2a. Pengajuan yang sama dikirim dua kali: server memakai pengajuan yang masih menunggu.
- 3a. Ditolak: pemilik mendapat `tenant_registration_rejected` beserta alasannya.
- 3b. Penyewa sudah tinggal di rumah itu: persetujuan memperbarui tanggal akhir sewanya ("Masa sewa diperbarui").

**Pengecualian**: `UNAUTHORIZED`, `HOUSE_NOT_FOUND`, `FORBIDDEN`, `INVALID_TENANT`, `INVALID_PHONE`, `INVALID_LEASE_END`.

---

### UC-10 Satpam dengan HP pos bersama

| | |
| --- | --- |
| **Aktor utama** | Pengurus |
| **Prasyarat** | Pengurus inti. |
| **Pemicu** | "Tambah satpam" dengan mode HP pos bersama. |
| **Pascakondisi** | Satpam terdaftar dengan PIN 6 angka; masuk shift di HP Pos dengan PIN. |
| **Layar** | `AdminAddGuardView` (rute `pengurusTambahSatpam`), `GuardSetupPanel`, `showSetGuardPinDialog`. |
| **RPC** | `add_guard` (0072, idempoten), `add_guard_quick` (0069), `choose_guard_pin`, `reset_guard_pin` (0086). |

**Pengecualian**: `FORBIDDEN`, `GUARD_EXISTS`, `INVALID_NAME`, `INVALID_PIN_FORMAT`, `WEAK_PIN`, `PIN_IN_USE`, `RATE_LIMITED`.

---

### UC-11 Satpam dengan HP pribadi

| | |
| --- | --- |
| **Aktor utama** | Satpam, pengurus |
| **Prasyarat** | Satpam sudah ditambahkan dengan mode HP pribadi; satpam punya akun Google. |
| **Pemicu** | Satpam membuka link 24 jam. |
| **Pascakondisi** | HP satpam terhubung; satpam masuk shift dengan PIN pilihannya. |
| **Layar** | Satpam: `JoinWithCodeView` tahap satpam lalu menunggu. Pengurus: `GuardLinkRequestsCard` di dasbor ("HP satpam menunggu konfirmasi", tombol "Benar, ini HP-nya" / "Bukan"), `showRenewGuardLinkDialog`. |
| **RPC** | `preview_invite`, `accept_guard_invite` (0090), `list_guard_link_requests`, `decide_guard_link`, `renew_guard_invite`. |
| **Tabel** | `complex_invites` (`pending_at`), `app.guard_link_requests`, `users`, `guard_devices`. |

**Alur utama**
1. Satpam membuka link, masuk Google, memilih PIN 6 angka.
2. Server mencatat permintaan, mengisi `pending_at`, dan mengirim `guard_link_pending` (hanya saat pertama dibuka).
3. Kartu pengurus muncul sendiri (memuat ulang saat undangan satpam berubah dan saat aplikasi kembali ke depan) dan masuk hitungan "Perlu tindakan".
4. Pengurus menekan "Benar, ini HP-nya". Satpam mendapat `guard_link_approved`.
5. Layar menunggu satpam memeriksa tiap 30 detik; saat link sudah dipakai, satpam dibawa ke Masuk shift.

**Alur alternatif**
- 4a. "Bukan": link dicabut. Layar satpam menampilkan "Link ini sudah dibatalkan oleh koordinator keamanan …".
- 4b. Link lewat 24 jam sebelum dikonfirmasi: kartu pengurus tidak lagi menampilkannya; layar satpam menampilkan "Link ini sudah kedaluwarsa … Minta link baru". Pengurus membuat link baru (`renew_guard_invite`).

**Pengecualian**: `NOT_SIGNED_IN`, `INVALID_PIN_FORMAT`, `WEAK_PIN`, `INVITE_NOT_FOUND`, `INVITE_REVOKED`, `INVITE_USED`, `INVITE_EXPIRED`, `INVITE_IN_USE`, `ACCOUNT_IN_USE`, `REQUEST_NOT_FOUND`, `GUARD_NOT_FOUND`.

**[CELAH H15]** Di server (`accept_guard_invite`, migrasi `0090`), PIN lewat link baru menolak 5 PIN mudah dan belum memakai aturan PIN lengkap F-09 (`app.validate_guard_pin`, `PIN_IN_USE`). Di sisi aplikasi/mode lokal (`KomplekOnboarding.acceptGuardInvite`), validasi PIN lemah, 6 digit terakhir HP, dan `PIN_IN_USE` sudah ditegakkan sejak 20 Des 2026.
**[CELAH H4-satpam]** Kode link satpam tidak disimpan selama menunggu. Bila aplikasi ditutup, satpam harus membuka link lagi untuk melihat statusnya (link masih bisa dibuka karena belum dipakai).

---

### UC-12 Memasangkan HP Pos

| | |
| --- | --- |
| **Aktor utama** | Pengurus, HP Pos |
| **Pemicu** | Pengurus membuka "QR HP Pos" (rute `pengurusQrHpPos`); HP pos memindai. |
| **Pascakondisi** | HP Pos aktif (maksimal 5 per komplek). |
| **Layar** | `PosDeviceQrPanel` (memantau tiap 3 detik), `_PosScannedApproval`, `PosDeviceListCard`. HP Pos: `login_and_pin_views.dart`, menunggu persetujuan paling lama 10 menit. |
| **RPC** | `create_pos_pairing_code`, `pair_pos_device`, `pos_pairing_code_status`, `approve_pos_device`, `revoke_pos_device`, `my_pos_pairing_status`, `list_pos_devices`. |

**Pengecualian**: `FORBIDDEN`, `PAIR_CODE_INVALID`, `PAIR_CODE_USED`, `PAIR_CODE_EXPIRED`, `POS_LIMIT`, `DEVICE_IN_USE`, `POS_NOT_FOUND`, `POS_PAIRING_EXPIRED`.

**[CELAH H14]** HP yang sudah memindai hanya bisa disetujui dari panel QR yang masih terbuka; daftar HP Pos tidak menampilkan yang menunggu. Ada jalan keluar: HP Pos berhenti menunggu setelah 10 menit, lalu pengurus membuat QR baru.

---

### UC-13 Beberapa komplek dan pindah komplek

| | |
| --- | --- |
| **Aktor utama** | Siapa saja yang anggota lebih dari satu komplek |
| **Layar** | `_CloudComplexSwitcherCard` di Profil ("Pindah komplek"). |
| **RPC** | `my_complexes` (hanya keanggotaan aktif dan disetujui), `switch_active_complex`. |

**Catatan**: pendaftaran yang menunggu dan permintaan pengurus yang menunggu tidak muncul di daftar komplek. Calon pengurus dan pendaftar kembali ke layarnya sendiri lewat kode yang disimpan (pengurus) atau status pendaftaran di profil sesi (warga). Hanya boleh ada satu pendaftaran rumah menunggu lintas komplek (`OTHER_REGISTRATION_PENDING`).

**[CELAH]** Belum ada "keluar dari komplek/rumah" untuk warga. Jalur yang ada: ubah status rumah, gabung rumah, atau hapus akun.

---

### UC-14 Mundur, diberhentikan, dan serah terima

Rincian ada di `docs/usecase/Pergantian_pengurus.md`. Yang menyentuh onboarding:

- Mundur (`resign_from_committee`) ditolak bila pengurus terakhir (`LAST_COMMITTEE`), ketua terakhir (`LAST_KETUA`), atau serah terima berjalan (`HANDOVER_IN_PROGRESS`).
- Pemberhentian (AB-21, 0105) butuh penyetuju yang menjabat 30 hari; ketua butuh 2 penyetuju dan masa tunggu 48 jam. Usulan kedaluwarsa 7 hari.
- **[CELAH H12]** Serah terima yang sudah memindahkan saldo lalu penerusnya keluar tidak bisa diselesaikan atau dibatalkan, dan memblokir mundur serta hapus akun.
- **[CELAH H13]** Komplek yang kehilangan ketua tidak punya jalur ketua baru (link pengurus menolak jabatan ketua; serah terima paksa belum dibuat).

---

### UC-15 Hapus akun

| | |
| --- | --- |
| **Aktor utama** | Siapa saja |
| **Layar** | Profil → Hapus akun (`info_rating_profile_views.dart`). |
| **RPC** | `request_account_deletion` (0085), trigger `trg_close_requests_of_deleted_account` (0118). |

**Alur utama**
1. Server memastikan akun boleh berhenti dari semua jabatannya (A13).
2. Data akun dianonimkan ("Mantan Warga"), jabatan diakhiri, token push dihapus.
3. Sejak 0118: pendaftaran rumah `pending` milik akun itu menjadi `cancelled`, dan permintaan pengurus `menunggu` menjadi `dibatalkan`, jadi pengurus tidak lagi bisa menyetujui akun yang sudah tidak ada.

**Pengecualian**: `LAST_COMMITTEE`, `LAST_KETUA`, `HANDOVER_IN_PROGRESS`.

---

### UC-16 Pengurus mengeluarkan warga dari rumah

| | |
| --- | --- |
| **Aktor utama** | Pengurus inti |
| **Prasyarat** | Orang itu tercatat aktif di rumah tersebut. |
| **Pemicu** | Menekan "Keluarkan" di samping nama penghuni pada detail rumah. |
| **Pascakondisi** | Orang itu tidak lagi tercatat di rumah itu. Tagihan, riwayat bayar, dan status rumah tidak berubah. |
| **Layar** | Detail rumah (`admin_residents_billing_views.dart`); warga: `PendingApprovalView` atau Beranda. |
| **RPC** | `remove_house_member` (0142) mengembalikan `keeps_access`. |
| **Tabel** | `house_members`, `users`, `registration_requests` (`is_removal`), `notification_outbox`, `audit_logs`. |

**Alur utama**
1. Pengurus menekan "Keluarkan" dan menulis alasan (minimal 5 huruf).
2. Server menonaktifkan keanggotaan rumahnya, mencatat jejak audit, dan mengirim `house_member_removed` beserta alasannya.
3. Bila orang itu tidak punya rumah lain, jabatan, atau tugas satpam di komplek itu, aksesnya dicabut (`users.is_approved = FALSE`). Ia melihat "Anda dikeluarkan dari rumah" beserta alasannya.

**Alur alternatif**
- 3a. Masih punya rumah lain, jabatan, atau tugas satpam: aksesnya tetap.
- 3b. Orang itu mendaftar lagi lewat UC-07 dan menunggu persetujuan seperti pendaftar baru.
- 2a. Rumahnya jadi kosong: pengurus mengubah status rumah sendiri.

**Pengecualian**: `NOT_SIGNED_IN`, `FORBIDDEN`, `SELF_HOUSE`, `REASON_REQUIRED`, `NOT_FOUND`.

---

## 7. Pemeriksaan: setiap status punya jalan keluar

| Objek | Status tidak akhir | Jalan keluar | Siapa/apa yang menjalankan | Batas waktu |
| --- | --- | --- | --- | --- |
| Link pengurus | aktif | dipakai, dicabut, kedaluwarsa | calon, pengundang, waktu | 10 menit |
| Permintaan pengurus | menunggu | disetujui, ditolak, dibatalkan, kedaluwarsa | penyetuju, calon, cron | 24 jam |
| Layar menunggu calon pengurus | menunggu | masuk dasbor, pesan ditolak/kedaluwarsa/dibatalkan, batal sendiri | pemeriksaan 10 detik + FCM + saat dibuka | ikut permintaan |
| Kartu Setujui pengurus | muncul/tersembunyi | dimuat ulang saat undangan berubah, saat aplikasi dibuka, atau tombol "Muat ulang" | realtime `complex_invites` | — |
| Pendaftaran rumah | pending | approved, rejected, cancelled | pengurus, pendaftar, hapus akun | **tidak ada**, pengurus inti diingatkan tiap 3 hari [CELAH H10] |
| Pendaftaran rumah | rejected | pendaftaran baru, cancelled | pendaftar | — |
| Dikeluarkan dari rumah | rejected (`is_removal`) | pendaftaran baru, cancelled | pendaftar | — |
| Antrean pemilik ganda | pending | approved, rejected, kedaluwarsa | pengurus kedua | 7 hari (lalu kembali ke pengurus pertama) [CELAH H9] |
| Link satpam | aktif | dibuka, dicabut, kedaluwarsa | satpam, pengurus, waktu | 24 jam |
| HP satpam menunggu | menunggu konfirmasi | dipakai, dicabut, kedaluwarsa | pengurus, waktu | 24 jam |
| Layar menunggu satpam | menunggu | masuk shift, pesan dicabut/kedaluwarsa | pemeriksaan 30 detik + saat dibuka | 24 jam |
| QR HP Pos | waiting | scanned, expired | HP pos, waktu | 3 menit |
| HP Pos dipindai | pending_approval | approved, rejected, expired | pengurus, waktu | 10 menit |
| Serah terima | menunggu_penerus | diterima, ditolak, dibatalkan, kedaluwarsa | penerus, pengurus | 7 hari |
| Serah terima | diterima … siap_selesai | selesai, dibatalkan | pengurus | **tidak ada**; macet bila saldo sudah pindah dan penerus keluar [CELAH H12] |
| Pemberhentian | pending | approved, cancelled, expired | penyetuju, ketua, waktu | 7 hari (+48 jam untuk ketua) |
| Komplek tanpa ketua | — | **tidak ada** | — | [CELAH H13] |

---

## 8. Kode error onboarding

Pesan yang dilihat pengguna berasal dari HINT server. Untuk `HOUSE_HAS_COMMITTEE`, `JOIN_REQUEST_CLOSED`, dan `JOIN_REQUEST_EXPIRED` aplikasi menampilkan HINT apa adanya (`_hintFirstErrors` di `supabase_rpc_gateway.dart`); kode lain dipetakan ke pesan tetap di `SupabaseErrorMapper`.

| Kode | Kapan | Pesan (ringkas) |
| --- | --- | --- |
| `ANONYMOUS_NOT_ALLOWED` | Akun anonim membuat komplek/membuka undangan | Masuk dengan akun Google dulu. |
| `RATE_LIMITED` | Batas harian/jam terlampaui | Coba lagi besok / satu jam lagi. |
| `TOO_MANY_ATTEMPTS` | Terlalu banyak kode salah | Coba lagi satu jam lagi, atau minta link baru. |
| `INVITE_NOT_FOUND` / `INVITE_REVOKED` / `INVITE_USED` / `INVITE_EXPIRED` | Link tidak dikenal, dicabut, dipakai, lewat | Minta link baru. |
| `INVITE_LIMIT` | Sudah 4 link pengurus aktif | Tunggu 10 menit atau batalkan link yang tidak dipakai. |
| `INVALID_ROLE` | Jabatan tidak bisa diundang (termasuk ketua) | Pilih jabatan yang diundang. |
| `TOO_NEW` | Pengundang selain ketua menjabat kurang dari 7 hari | Minta ketua yang mengundang. |
| `INVALID_TARGET` / `INVALID_TARGET_PHONE` | Tujuan undangan salah | Nomor WhatsApp belum benar / warga tidak ditemukan. |
| `ALREADY_MEMBER` | Sudah memegang jabatan itu | — |
| **`HOUSE_HAS_COMMITTEE`** | Rumah sudah dipakai pengurus lain (A6) | Lihat tabel UC-06. |
| `JOIN_REQUEST_CLOSED` | Permintaan sudah diputuskan, dibatalkan, atau kedaluwarsa | Pesan menyebut alasannya. |
| `JOIN_REQUEST_EXPIRED` | Setujui pada permintaan lebih dari 24 jam | Kirim link undangan baru kalau masih perlu. |
| `NOT_FOUND` | Permintaan tidak ada / bukan milik akun ini | Permintaan tidak ditemukan. |
| `FORBIDDEN` | Bukan pengurus inti, atau menyetujui permintaan sendiri | — |
| `OTHER_REGISTRATION_PENDING` | Masih ada pendaftaran menunggu di komplek lain | Batalkan pendaftaran tersebut dulu. |
| `SELF_HOUSE` | Mengeluarkan diri sendiri dari rumah | Minta pengurus lain mengeluarkan Anda. |
| `REASON_REQUIRED` | Mengeluarkan warga tanpa alasan | Tulis alasannya, paling sedikit 5 huruf. |
| `INVALID_TENANT` / `INVALID_LEASE_END` | Pengajuan penyewa salah isi | Nama minimal 2 huruf / tanggal akhir sewa tidak boleh di masa lalu. |
| `SELF_APPROVAL` | Menyetujui pendaftaran/persetujuan sendiri | Harus pengurus lain. |
| `SENT_FOR_APPROVAL` | AB-09 diteruskan ke pengurus kedua (bukan error) | Sudah dikirim ke pengurus lain. |
| `APPROVAL_EXPIRED` | Persetujuan pengurus kedua lewat 7 hari | Minta diajukan ulang. |
| `INVITE_IN_USE` / `ACCOUNT_IN_USE` | Link satpam dibuka di HP lain / akun sudah warga | Pakai akun Google lain untuk satpam. |
| `PAIR_CODE_*`, `POS_LIMIT`, `DEVICE_IN_USE`, `POS_PAIRING_EXPIRED` | HP Pos | Buat QR baru. |
| `LAST_COMMITTEE` / `LAST_KETUA` / `HANDOVER_IN_PROGRESS` | Mundur atau hapus akun | Ajak pengurus lain / serahkan jabatan dulu. |

---

## 9. Celah yang belum ditutup

| # | Celah | Akibat | Saran |
| --- | --- | --- | --- |
| H4-satpam | Kode link satpam tidak disimpan selama menunggu | Setelah aplikasi ditutup satpam harus membuka link lagi | Simpan kode seperti jalur pengurus |
| H9 | Antrean pemilik ganda ditolak/lewat 7 hari: pendaftaran kembali pending tanpa kabar khusus | Pendaftar menunggu tanpa tahu (pengurus inti diingatkan tiap 3 hari) | Beri tahu pengurus pertama dan pendaftar |
| H10 | Pendaftaran rumah `pending` tidak pernah kedaluwarsa | Bisa menunggu lama; pengurus inti diingatkan tiap 3 hari sejak `0141` | Putuskan apakah perlu batas waktu |
| H12 | Serah terima macet setelah saldo pindah dan penerus keluar | Memblokir mundur dan hapus akun | Serah terima paksa (Tahap 4 Pergantian pengurus) |
| H13 | Komplek tanpa ketua | Tidak ada jalur ketua baru | Serah terima paksa / pemilihan ketua |
| H14 | HP Pos dipindai hanya bisa disetujui dari panel QR | Pengurus yang menutup panel harus mengulang | Tampilkan HP menunggu di daftar HP Pos |
| H15 | PIN lewat link satpam di server (`accept_guard_invite`, `0090`) belum memakai aturan F-09 (sisi klien sudah menegakkan `validateCustomGuardPin` + `PIN_IN_USE`) | Pemanggil RPC langsung dengan PIN lemah/dobel masih bisa lolos di server | Pakai `app.validate_guard_pin` di `accept_guard_invite` |
| H16 | Hapus komplek kosong belum ada | Bertentangan dengan rancangan | Putuskan: buat RPC atau ubah rancangan |
| H19 | `FinanceApprovalsCard` dan `PhoneChangeRequestsCard` masih memuat sekali | Pola sama dengan defect UC-03 | Pakai `_ReloadWhenChanged` dengan kunci yang sesuai |
| H20 | Aturan satu rumah satu pengurus tidak ditolak di serah terima jabatan | Dua pengurus satu rumah masih mungkin lewat serah terima | Kartu peringatan 0120 (UC-06) menampilkannya di dasbor; lihat Keputusan K3, K4 |

---

## 10. Keputusan

Keputusan yang diambil saat 0118 dibuat, dengan pilihan paling aman. **Perlu dikonfirmasi Bams.**

| # | Keputusan | Alasan |
| --- | --- | --- |
| K1 | Ketua punya 24 jam untuk menyetujui calon pengurus; lewat itu permintaannya kedaluwarsa (dipilih Bams, 17 Des 2026; sebelumnya 7 hari). Link undangan tetap hanya berlaku 10 menit untuk dibuka dan diisi. | Tidak ada status yang tinggal lama, dan ketua tetap sempat membuka notifikasi. |
| K2 | Calon pengurus yang masih menunggu (24 jam terakhir) ikut "memakai" rumah, jadi dua calon tidak bisa mengajukan rumah yang sama bersamaan. | Mencegah dua-duanya disetujui. |
| K3 | Aturan satu rumah satu pengurus hanya untuk undangan pengurus baru. Serah terima jabatan tidak diperiksa. | Serah terima memindahkan jabatan antar orang; aturan untuknya perlu dibahas sendiri. |
| K4 | Pengurus yang sudah aktif dan berbagi rumah sebelum 0118 tidak diubah otomatis. Dasbor pengurus inti menampilkan rumah ganda beserta nama pengurusnya (0120), dan ketua yang memutuskan siapa yang tetap. | Membetulkannya berarti mengganti rumah atau mengakhiri jabatan seseorang, dan itu keputusan ketua. |
| K5 | Pengurus inti melihat nama dan jabatan pemakai rumah; calon pengurus tidak. | Calon belum anggota komplek; nama warga tidak dibuka ke orang luar. |
| K6 | Setujui pada permintaan lebih dari 24 jam tetap ditolak server dengan `JOIN_REQUEST_EXPIRED` (bukan dijawab "kedaluwarsa"). | Aplikasi versi lama tidak salah mengira berhasil. |
| K7 | Calon pengurus baru yang menunggu persetujuan sekarang dapat mendaftarkan token FCM sementara (`upsert_push_token` + pembersihan AB-25 bila dibatalkan/ditolak/kedaluwarsa) dan saat disetujui token ditautkan ke `user_id` baru agar push `committee_join_approved` tetap terkirim. | Calon langsung mendapat respons seketika tanpa bergantung pada polling manual. |
| K8 | Aplikasi versi lama menampilkan pesan umum untuk `HOUSE_HAS_COMMITTEE`. Perlu rilis aplikasi supaya pesan jelas muncul. | Aturan tetap ditegakkan server. |
| K9 | Nomor HP di riwayat perubahan (audit log) disamarkan jadi 4 digit terakhir saat ditulis (0119). Nomor lengkap calon pengurus tetap ada di data undangan. | Riwayat perubahan dibaca semua pengurus inti dan pemeriksa kas; nomor lengkap tidak perlu di sana. |
| K10 | Catatan audit lama tidak diubah (audit hanya boleh ditambah). Aplikasi menyembunyikan catatan "UPDATE" lama yang punya catatan terbaca dalam 10 detik untuk data yang sama, dan menampilkan sisanya dengan rapi. | Riwayat lama tetap utuh di server. |

---

## 11. Notifikasi dan tujuan saat diketuk

| Tipe | Penerima | Dikirim oleh | Tujuan saat diketuk |
| --- | --- | --- | --- |
| `committee_join_request` | Pengurus inti | `accept_committee_invite_v2` | Dasbor pengurus |
| `committee_joined` | Pengurus lain | `decide_committee_join_request` | Dasbor pengurus |
| `committee_join_approved` | Pengurus baru | `decide_committee_join_request` (0118) | Dasbor pengurus |
| `committee_join_rejected` | Calon yang sudah warga | `decide_committee_join_request` (0118) | Beranda warga |
| `registration_submitted` | Pengurus inti | `submit_registration_v2`, `register_tenant`, `set_my_house`, `app.job_remind_pending_registrations` | Dasbor pengurus |
| `registration_received` | Pendaftar | trigger `push_tokens` (0140) | Layar menunggu warga |
| `registration_approved` | Pendaftar | `approve_registration` | Beranda warga |
| `registration_rejected` | Pendaftar | `approve_registration` | Layar menunggu warga |
| `tenant_registration_approved` / `tenant_registration_rejected` | Pemilik rumah | `approve_registration` (0141) | Beranda warga |
| `house_member_removed` | Warga yang dikeluarkan | `remove_house_member` (0142) | Layar status warga; Beranda bila masih punya akses |
| `owner_claim` | Pemilik lama | `submit_registration_v2` | Dasbor pengurus |
| `guard_link_pending` | Pengurus | `accept_guard_invite` | Dasbor pengurus |
| `guard_link_approved` | Satpam | `decide_guard_link` | Masuk shift |
| `committee_handover_*`, `committee_removal_*`, `committee_resigned`, `committee_account_deleted`, `finance_approval` | Pengurus | 0078, 0085, 0091, 0105 | Dasbor pengurus (Beranda untuk warga) |

---

## 12. Tes dan cara menguji

- pgTAP: `supabase/tests/75_onboarding_pengurus_tanpa_gantung_test.sql` (aturan satu rumah satu pengurus, batal, tolak, kedaluwarsa, notifikasi, hapus akun), `41_ab01_committee_invite_approval_test.sql`, `23_pending_registrant_flow_test.sql`, `57_ab09_registration_limits_test.sql`, `52_ab14_guard_link_confirmation_test.sql`, `49_ab11_pos_pairing_approval_test.sql`, `40_committee_handover_v2_test.sql`, `67_ab21_committee_removal_test.sql`. `76_audit_log_terbaca_test.sql` (riwayat perubahan tanpa catatan ganda, nama pelaku, HP disamarkan), `77_peringatan_rumah_ganda_pengurus_test.sql` (daftar rumah ganda, hanya baca, hanya pengurus inti). Pendaftaran warga: `93_pendaftaran_warga_tanpa_buntu_test.sql`, `94_celah_pendaftaran_rumah_test.sql`, `95_keluarkan_warga_dari_rumah_test.sql`. Jalankan `bash tool/sql_test/run.sh`.
- Flutter: `test/ui/audit_log_format_test.dart` (tampilan riwayat perubahan), `test/onboarding/onboarding_pengurus_tanpa_gantung_test.dart` (kartu Setujui muncul sendiri, dialog rumah sudah dipakai, batal dari layar menunggu, pesan, notifikasi), `test/onboarding/peringatan_rumah_ganda_test.dart` (kartu rumah ganda di dasbor), `test/onboarding/pendaftaran_warga_tanpa_buntu_test.dart` (formulir, layar menunggu, notifikasi, dan jalan ke Beranda), `test/ui/status_penghuni_rumah_test.dart` (status penghuni dan tombol Keluarkan), `test/onboarding/tahap2_invites_test.dart`, `test/data/ab01_ab05_security_gateway_test.dart`.
- HP fisik: `docs/panduan-uji-hp-fisik.md`. Skenario wajib untuk defect ini:
  1. Ketua membuka dasbor, lalu calon pengurus membuka link di HP lain. Tanpa menyentuh HP ketua, kartu "Menunggu persetujuan Anda" muncul dan angka "Perlu tindakan" bertambah.
  2. Calon mengisi rumah ketua. Dialog "Rumah ini sudah punya pengurus" muncul, link tetap bisa dipakai setelah rumah dibetulkan.
  3. Calon menutup aplikasi di layar menunggu, membuka lagi: layar menunggu kembali.
  4. Ketua menolak atau menyetujui: layar calon berubah seketika lewat FCM atau dalam 10 detik saat polling.

---

## 13. Riwayat perubahan

| Tanggal | Perubahan |
| --- | --- |
| 17 Des 2026 | Dokumen dibuat. Migrasi `0118`: status `kedaluwarsa` dan `dibatalkan`, cron tiap jam (kedaluwarsa 24 jam), `cancel_my_committee_join_request`, aturan satu rumah satu pengurus (`HOUSE_HAS_COMMITTEE`), notifikasi `committee_join_approved` / `committee_join_rejected`, `preview_invite.request_status`, kolom baru `list_invites` dan `list_committee_join_requests`, trigger hapus akun. Aplikasi: kartu Setujui dan kartu HP satpam memuat ulang sendiri, hitungan "Perlu tindakan", notifikasi onboarding dirutekan, layar menunggu memeriksa sendiri dan bisa dibatalkan, kode link pengurus disimpan selama menunggu, dialog rumah sudah dipakai. |
| 17 Des 2026 | Migrasi `0119` (riwayat perubahan pengurus): satu perubahan rumah tidak lagi tercatat dua kali, catatan otomatis hanya berisi kolom yang berubah dengan judul berbahasa Indonesia, judul ubah rumah menyebut alamat lama dan baru, pelaku tertulis dengan nama, nomor HP disamarkan. Aplikasi: label kategori sesuai bahasa, baris "Kolom: lama → baru", catatan ganda lama disembunyikan. |
| 17 Des 2026 | Atas pilihan Bams, batas ketua menyetujui calon pengurus diubah dari 7 hari menjadi 24 jam (K1); cron kedaluwarsa berjalan tiap jam. Link undangan tetap 10 menit. |
| 17 Des 2026 | Atas pilihan Bams (K4), migrasi `0120` menambah `list_shared_committee_houses()` (hanya baca). Aplikasi: kartu "Satu rumah dipakai dua pengurus" di dasbor pengurus inti dengan tombol ke daftar pengurus. Tidak ada data yang diubah. |
| 17 Des 2026 | Perbaikan UI/UX `InviteCommitteePanel` (`admin_onboarding_views.dart`) untuk UC-03: setiap baris riwayat undangan pengurus menampilkan tanggal dan jam pembuatan dalam WIB, ikon dan lencana status akurat per state (centang hijau hanya untuk yang sudah bergabung), tombol aksi inline **Setujui** dan **Tolak** saat `menunggu` serta **Batalkan** (*revoke*) saat link `aktif`, penempatan judul sheet di paling atas di atas `CommitteeJoinRequestsCard`, kotak peringatan jabatan ganda yang lebih jelas, dan lokalisasi penuh 5 bahasa (`id`, `en`, `jv`, `su`, `bew`). |
| 17 Des 2026 | Migrasi `0123` & pembaruan aplikasi: (1) perbaikan FCM (background handler Android di `main.dart`, sinkronisasi ulang token saat pindah komplek/pending, trigger `notification_outbox` untuk pesan interaktif, kartu aktivasi notifikasi di layar menunggu + pendaftaran token calon pengurus & satpam menunggu + cleanup AB-25), (2) pembersihan `pendingInviteCode` saat membuat komplek baru agar tidak memicu glitch "Undangan tidak berlaku", (3) undangan pengurus tanpa wajib nomor WhatsApp dengan tombol in-app **Salin link** dan **Bagikan**, (4) `preview_invite` mengembalikan `approved` serta layar menunggu mengecek tiap 10 detik + merespons FCM seketika tanpa glitch saat refresh, dan (5) rumah pengurus baru langsung aktif (`houses` + `house_members` + tagihan bulan berjalan) begitu disetujui Ketua tanpa menunggu persetujuan pengurus lain. |
| 17 Des 2026 | Perbaikan pengalihan otomatis calon pengurus setelah disetujui Ketua & footer versi aplikasi: (1) `decide_committee_join_request` (`0123`) menandai `profile_completed_at` saat rumah terisi dan `_resolveRouteForProfile` langsung menuju `pengurusDashboard`, (2) `hydrateActiveCloudComplex` mengantre di belakang hidrasi yang sedang berjalan agar pemanggilan eksplisit tidak mendapat snapshot kosong, (3) `JoinWithCodeView` mengantrekan aksi **Muat ulang & cek status**, membersihkan `pendingInviteCode` tepat sebelum hidrasi agar `_ComplexApp` langsung pindah ke `pengurusDashboard`, serta menyediakan tombol pemulihan **Muat ulang & masuk** bila hidrasi gagal sementara, dan (4) menambahkan `AppVersionFooter` (`Versi {version}`) di paling bawah seluruh halaman awal, masuk, dan onboarding (`IntroSplashView`, `LoginView`, `StartChoiceView`, `CreateComplexView`, `JoinWithCodeView`, `RegisterHouseView`, `PendingApprovalView`, `ProfileCompletionView`). |
| 20 Des 2026 | Sanitasi & hardening kode: (1) `AppInputValidators.sanitizeText(..., singleLine: true)` pada nama komplek, nama pengurus, nama bank/pemilik rekening, dan nama satpam di `KomplekOnboarding` serta `renameComplex`/`updateOwnProfile` (`0125`), (2) `KomplekOnboarding.acceptGuardInvite` menegakkan aturan PIN lengkap (tolak PIN lemah, 6 digit terakhir HP, & `PIN_IN_USE`), (3) `deactivateGuard` menyegarkan jadwal starter otomatis (`_autoScheduleActive`) agar satpam nonaktif langsung keluar dari shift mendatang, (4) `AppSession` membersihkan timer & state pada perpindahan akun/komplek (`switchCloudComplex`/`signOutCloud`), dan (5) `test/data/code_sanitation_bugfixes_test.dart` menambahkan uji regresi penuh. |
| 21 Des 2026 | Migrasi `0127` (tunggakan lama): item kesiapan `tunggakan_lama`, layar Migrasi & Tunggakan Lama, impor Excel kolom tunggakan, kunci data awal menolak bila ada sanggahan, status kunci dimuat ulang dari server. Keluar akun dan berhenti jadi pengurus kini memakai dialog konfirmasi lalu menghapus seluruh sesi lokal. |
| 23 Des 2026 | Layar masuk: tautan **Masuk dengan email** (`email_sign_in_dialog.dart`, `signInWithEmail`) untuk akun yang dibuat pengelola di Firebase Console, terutama akun reviewer Play Store. Tidak ada pendaftaran akun email di aplikasi; warga dan pengurus tetap memakai Google. Cara menyiapkan: [`panduan-akun-reviewer-play-store.md`](../panduan-akun-reviewer-play-store.md). |
| 25 Des 2026 | Migrasi `0140` & aplikasi (UC-07): kode komplek tidak tampil di formulir warga, blok dan nomor otomatis huruf kapital, pesan error tidak terpotong, pertanyaan status diperjelas, izin notifikasi diminta saat mendaftar, notifikasi `registration_received`, push keputusan dikirim dengan prioritas tinggi, dan warga yang sudah diterima selalu langsung ke Beranda (link lama, link kedaluwarsa, ketuk notifikasi, atau aplikasi dibuka lagi). |
| 25 Des 2026 | Migrasi `0141` & aplikasi: celah pendaftaran rumah ditutup (rumah gabungan, "Blok F", status rumah sewa, pembatalan, pengingat pengurus inti, layar menunggu yang macet). Formulir pengurus dan "Rumah saya" memakai dua pertanyaan yang sama dengan formulir warga (`HouseRoleFields`), jadi pengurus yang menyewakan rumahnya tercatat sebagai pemilik. |
| 25 Des 2026 | `0141` putaran kedua: layar status untuk warga lama, kartu rumah di Beranda, pengajuan penyewa dan rumah pengurus mengabari pengurus inti, perpanjangan sewa, persetujuan bersamaan, "BLOK F" pada aturan satu rumah satu pengurus. |
| 25 Des 2026 | Migrasi `0142` & aplikasi: pengurus inti bisa mengeluarkan warga yang pindah atau salah disetujui (UC-16). Dokumen dicocokkan ulang dengan kode: UC-09 ditulis ulang, celah H11 (selesai di `0137`) dan H17 (periode iuran) ditutup, tabel notifikasi diperbarui. |
