# Absen Satpam

> Satu rujukan untuk absen satpam: masuk shift di HP Pos dan HP pribadi, titik lokasi absen, izin saat GPS bermasalah, sampai akhiri shift.
> Pendaftaran satpam dan pemasangan HP Pos ada di [Onboarding.md](Onboarding.md) (UC-10 dan UC-11). Patroli ada di `docs/rancangan/Rancangan-Aplikasi-Komplek.md`.

> **Status 23 Des 2026.** Titik lokasi absen dibangun di migrasi `0131`, selfie bertiket dan jam server di `0132` (PR #74). Perubahan alur absen wajib memperbarui dokumen ini di PR yang sama.

---

## 1. Ringkasan

Sebelum `0131`, lokasi satpam dibaca saat absen tetapi tidak pernah dibandingkan dengan lokasi pos. Satpam bisa masuk shift dari rumah selama PIN dan selfienya benar.

Sekarang pengurus boleh mengatur **titik absen**:

1. **Opsional.** Belum ada titik berarti absen berjalan seperti biasa. GPS mati atau gagal tidak menghalangi.
2. **Wajib begitu diatur.** Ada satu titik saja, absen masuk hanya diterima di dalam jarak titik itu.
3. **Server yang memutuskan.** Aplikasi hanya mengirim hasil GPS. Layar satpam tidak bisa meloloskan absen sendiri.
4. **Selalu ada jalan keluar.** GPS HP rusak tidak membuat satpam buntu: ia meminta izin, pengurus mengizinkan sekali.
5. **Semua percobaan tercatat** 90 hari, termasuk yang ditolak.
6. **Selfie harus baru dan jam memakai server** (`0132`). Foto lama, foto satpam lain, dan jam HP yang diubah tidak berpengaruh.

## 2. Aktor

| Aktor | Peran di alur absen |
| --- | --- |
| Satpam di HP Pos | Memilih nama, memasukkan PIN, selfie, lalu Mulai shift di HP bersama. |
| Satpam di HP pribadi | Sama, tetapi HP sudah terikat ke satu satpam dan hanya bisa absen untuk dirinya. |
| Pengurus inti (ketua, sekretaris, bendahara, koordinator keamanan) | Mengatur titik, memutuskan izin, melihat riwayat. |
| Pemeriksa kas | Melihat titik dan riwayat. Bisa mengatur hanya bila komplek memberinya hak pengurus inti. |
| Warga | Tidak bisa melihat titik, izin, maupun riwayat lokasi. |
| Sistem | Menilai lokasi, mencatat percobaan, mengirim kabar, menghapus catatan lama. |

## 3. Aturan

| No | Aturan |
| --- | --- |
| T1 | Paling banyak 5 titik aktif per komplek. Satpam cukup berada di salah satunya. |
| T2 | Jarak absen 20 sampai 200 meter, bawaan 50 meter. |
| T3 | Titik diambil dari lokasi HP pengurus (akurasi 50 m atau lebih baik) atau dari titik patroli yang sudah ada. |
| T4 | Absen diterima bila jarak satpam ke titik tidak melebihi jarak titik **dan** GPS-nya cukup tepat. Batas ketepatan adalah 50 m, atau sebesar jarak titik bila jaraknya lebih dari 50 m. |
| T5 | Lokasi palsu (Fake GPS) selalu ditolak, juga saat titik belum diatur, dan tidak bisa dimintakan izin. |
| T6 | Izin hanya bisa diminta sesudah percobaan absen dengan PIN dan selfie yang benar, di HP yang sama, paling lama 30 menit sesudah percobaan itu. |
| T7 | Izin berlaku sekali, untuk satpam, shift, dan HP itu saja, selama 30 menit atau sampai shift berakhir (mana yang lebih dulu). |
| T8 | Paling banyak 3 permintaan izin per satpam per shift. |
| T9 | Pengurus yang juga satpam tidak bisa memutuskan izinnya sendiri. |
| T10 | Jam absen adalah jam server saat absen diterima. Izin tidak memundurkan jam masuk. |
| T11 | Menambah, mengubah, dan menghapus titik masuk audit log. Pengurus lain dan satpam HP pribadi diberi tahu. |
| T12 | Mengubah titik berlaku untuk absen berikutnya. Shift yang sedang berjalan tidak terputus. |
| T13 | Yang disimpan adalah jarak dan ketepatan GPS, bukan koordinat satpam. |
| S1 | Selfie hanya dari kamera, tidak dari galeri. Di Android dipakai kamera bawaan HP. |
| S2 | Tepat sebelum kamera dibuka, aplikasi meminta tiket dari server. Selfie berlaku 10 menit sejak tiket itu, dihitung dengan jam server. |
| S3 | Satu tiket hanya untuk satu satpam, satu HP, dan satu absen. |
| S4 | Berkas foto yang sudah pernah dipakai absen ditolak di seluruh komplek itu. |
| S5 | Wajah harus terlihat. Pemeriksaannya di HP, foto tidak dikirim ke layanan lain. Sesudah gagal dua kali, satpam boleh tetap memakai fotonya dan pengurus diminta memeriksa. |
| S6 | Jam masuk, jadwal yang berlaku, dan umur selfie memakai jam server. Bila jam HP meleset lebih dari 2 menit, layar menyebutnya dan mengikuti jam server. |
| N1 | Pengurus inti bisa menyalakan dan mematikan dua aturan secara terpisah: **Wajib di titik absen** dan **Periksa keaslian selfie**. Bawaannya menyala. |
| N2 | Mematikan aturan berlaku langsung di server untuk absen berikutnya. Titik, izin, dan riwayat tidak terhapus. |
| N3 | Setiap perubahan masuk audit log dan dikabarkan ke pengurus lain. |

## 4. Alur status

### 4.1 Aturan titik absen

```text
Belum diatur ── simpan titik pertama ──> Aktif dan wajib
     ^                                        │
     │                                        ├─ tambah / ubah / hapus titik lain (tetap wajib)
     └──────── hapus titik terakhir ──────────┘

Aktif dan wajib ── tombol dimatikan ──> Dimatikan (titik tersimpan, lokasi tidak diperiksa)
                <── tombol dinyalakan ──
```

### 4.2 Satu kali tekan "Mulai shift"

```text
HP dan akun sah ─> PIN benar ─> selfie bertiket ─> ada jadwal ─> cek lokasi
                                                                │
      lokasi palsu ───────────────────────────────> DITOLAK, pengurus diberi tahu
      titik belum diatur ─────────────────────────> DITERIMA
      di dalam jarak, GPS cukup tepat ────────────> DITERIMA
      di luar / GPS gagal, ada izin yang berlaku ─> DITERIMA (izin terpakai)
      di luar / GPS gagal, tanpa izin ────────────> DITOLAK, dicatat, bisa minta izin
```

Penolakan tidak mengubah apa pun selain catatan percobaan: shift satpam sebelumnya tidak ikut ditutup.

### 4.3 Izin absen (`app.check_in_permits`)

```text
menunggu ── Izinkan sekali ─> disetujui ── Mulai shift ─> terpakai
    │                             └─ lewat 30 menit ────> kedaluwarsa (bisa minta lagi)
    ├─ Tolak ───────────────────> ditolak (bisa minta lagi, paling banyak 3 kali)
    ├─ satpam berhasil absen di titik ─> dibatalkan otomatis
    └─ shift berakhir ──────────> hilang dari daftar pengurus dan layar satpam
```

Setiap status punya ujung. Permintaan yang tidak dijawab berakhir sendiri saat shift selesai.

## 5. Use case pengurus

### UC-A1 Mengatur titik absen pertama

| | |
| --- | --- |
| **Aktor** | Pengurus inti |
| **Pintu masuk** | **Pengurus > Satpam > Aturan absen satpam**, atau kartu **Kesiapan komplek** (item opsional, bisa dilewati) |
| **Hasil** | Status berubah menjadi **Aktif dan wajib** |

1. Pengurus berdiri di pos satpam dan membuka layar Aturan absen satpam.
2. Nama sudah terisi "Pos Satpam" dan jarak sudah terpilih 50 m. Pengurus bisa langsung menekan **Simpan lokasi saya sebagai titik absen**.
3. Aplikasi membaca GPS, server menyimpan titik.
4. Pengurus lain dan satpam HP pribadi menerima kabar.

Alternatif:

- 2a. Tidak sedang di pos: pilih salah satu titik patroli yang sudah tersimpan, lalu konfirmasi.
- 3a. GPS mati, izin lokasi ditolak, atau izin hanya "Perkiraan": pesan menyebut penyebabnya dan tombol **Buka pengaturan HP** muncul.
- 3b. GPS lebih kabur dari 50 m: tidak disimpan. Pindah ke tempat terbuka lalu coba lagi.
- 3c. Fake GPS menyala: ditolak.
- 3d. Nama kosong atau sudah dipakai: diberi tahu sebelum dikirim.

### UC-A2 Memeriksa titik sebelum dipakai

Pengurus menekan **Coba cek jarak dari tempat saya**. Tiap titik menampilkan jaraknya dan apakah pengurus berada di dalam jarak absen. Pemeriksaan ini tidak menyimpan apa pun.

### UC-A3 Mengubah titik

1. Tekan **Ubah** pada titik.
2. Ganti nama atau jarak lalu **Simpan perubahan**: lokasi titik tidak ikut berpindah.
3. Untuk memindahkan, tekan **Pindahkan titik ke lokasi saya** sambil berdiri di tempat baru.

Alternatif: titik sudah dihapus pengurus lain saat layar terbuka. Server menjawab "Titik absen ini sudah dihapus pengurus lain" dan daftar dimuat ulang.

### UC-A4 Menghapus titik atau mematikan aturan

- Masih ada titik lain: konfirmasi biasa, titik lain tetap wajib.
- Titik terakhir: konfirmasi khusus **Matikan aturan titik absen?** Sesudahnya absen kembali tanpa cek titik, dan pengurus lain diberi tahu siapa yang mematikannya.
- Menekan hapus dua kali atau bersamaan dengan pengurus lain memberi hasil akhir yang sama.

### UC-A4b Mematikan aturan saat ada masalah

| | |
| --- | --- |
| **Pemicu** | GPS, kamera, atau server bermasalah sehingga satpam gagal absen |
| **Layar** | **Pengurus > Satpam > Aturan absen satpam**, dua tombol nyala/mati paling atas |

| Tombol | Saat mati |
| --- | --- |
| **Wajib di titik absen** | Lokasi tidak diperiksa sama sekali: di luar titik, GPS mati, GPS kabur, aplikasi lama, dan salah deteksi lokasi palsu tidak menghalangi. Permintaan izin yang menunggu tidak diperlukan lagi. |
| **Periksa keaslian selfie** | Tanpa tiket, cek wajah, dan cek foto yang pernah dipakai. Selfie tetap wajib dan harus baru diunggah dari HP itu (aturan lama `0101`). |

1. Pengurus mematikan tombolnya, membaca konfirmasi, lalu menekan **Matikan**.
2. Satpam menekan **Mulai shift** lagi. HP satpam tidak perlu dibuka ulang, karena server yang memutuskan. Untuk selfie, satpam mengambil foto sekali lagi.
3. Setelah masalah selesai, pengurus menyalakannya lagi. Titik lama langsung wajib kembali.

Alternatif: belum ada titik, tombol titik tidak ditampilkan. Dua pengurus menekan bersamaan: hasil terakhir yang berlaku, tanpa kabar ganda. PIN, jadwal, dan jam server tidak bisa dimatikan.

### UC-A5 Memutuskan izin absen

| | |
| --- | --- |
| **Pemicu** | Notifikasi "Satpam minta izin absen di luar titik" |
| **Layar** | Kartu di beranda pengurus, memuat ulang tiap 30 detik |

1. Kartu menampilkan nama satpam, shift, jarak atau "Lokasi tidak terbaca", dan alasannya.
2. Pengurus memastikan lewat telepon bahwa satpam memang di pos.
3. Tekan **Izinkan sekali** atau **Tolak**. Satpam diberi tahu dan keputusan masuk audit log.

Alternatif:

- 3a. Pengurus lain sudah memutuskan: pesan menyebut keputusannya, kartu hilang.
- 3b. Satpam sudah berhasil absen di titik: izin tidak diperlukan lagi, kartu hilang.
- 3c. Shift sudah berakhir: izin tidak bisa dipakai.
- 3d. Permintaan milik pengurus itu sendiri: tidak ada tombol, pengurus lain yang memutuskan.
- 3e. **Tidak ada pengurus yang menjawab:** permintaan tetap menunggu sampai shift berakhir. Satpam masih bisa absen kapan saja di titik. Percobaannya tersimpan di riwayat sebagai bukti ia mencoba. Koordinator juga menerima peringatan "Satpam belum masuk shift" 15 menit sesudah shift mulai.

### UC-A6 Melihat riwayat lokasi absen

Bagian **Riwayat lokasi absen** menampilkan 30 percobaan terakhir: di titik, dengan izin (siapa yang mengizinkan dan alasannya), di luar titik, GPS kurang tepat, lokasi tidak terbaca, lokasi palsu, atau aplikasi versi lama. Bila satu satpam mencoba lebih dari 20 kali dalam satu shift, percobaan berikutnya digabung ke baris terakhir.

### UC-A6b Memeriksa selfie absen

**Pengurus > Satpam**, kartu **Selfie absen terakhir**, menampilkan 10 selfie terbaru dengan nama dan jam server, tepat di atas daftar satpam yang memuat foto profil. Pengurus menerima notifikasi "Periksa selfie absen satpam" bila satpam memakai foto yang wajahnya tidak terbaca.

### UC-A6d Warga melihat wajah satpam yang bertugas

Kartu **Satpam bertugas sekarang** di Beranda menampilkan selfie absen shift yang sedang berjalan (`0143`). Selama foto dimuat, atau bila tidak bisa dibuka, kartu memakai foto profil satpam. Warga tidak bisa membuka selfie dari shift yang sudah selesai, absen yang dilaporkan "Bukan saya", atau absen yang berjalan lebih dari 24 jam. Bila pos kosong, kartu berwarna merah muda dengan garis merah.

## 6. Use case satpam

### UC-A6c Mengambil selfie

1. Pilih nama, lalu tekan **Buka kamera depan**. Aplikasi meminta tiket ke server, baru membuka kamera.
2. Aplikasi memeriksa apakah ada wajah di foto.
3. Status berubah menjadi **Selfie tersimpan**.

Alternatif:

- 1a. Nama belum dipilih: diminta memilih nama dulu.
- 1b. Tidak ada internet: kamera tidak dibuka dan penyebabnya disebut.
- 1c. Jam HP salah: catatan kuning menyebut jam server yang dipakai. Absen tetap jalan.
- 2a. Wajah tidak terlihat: diminta mengulang. Sesudah gagal dua kali muncul **Tetap pakai foto ini**, supaya pos yang gelap tidak membuat satpam buntu.
- 2b. HP atau browser tidak bisa memeriksa wajah: foto diterima, pengurus tetap bisa melihatnya.
- 3a. Ganti nama satpam: selfie dihapus dan harus diambil lagi.
- 3b. Lewat 10 menit, misalnya karena menunggu izin: server menolak dan layar meminta selfie baru.
- 3c. Android menutup aplikasi saat kamera terbuka: selfie dan nama satpam dipulihkan saat aplikasi dibuka lagi.

### UC-A7 Masuk shift, titik belum diatur

1. Pilih nama (HP Pos), masukkan PIN, ambil selfie.
2. Tekan **Mulai shift**. Aplikasi mencoba membaca lokasi paling lama 6 detik lalu tetap melanjutkan.
3. Shift dimulai, satpam menerima notifikasi dengan tombol **Bukan saya**.

### UC-A8 Masuk shift di titik absen

1. Layar menampilkan kartu **Absen harus di titik ini** dengan nama titik dan jaraknya.
2. Satpam boleh menekan **Cek jarak saya** lebih dulu. Hasilnya hanya petunjuk.
3. Tekan **Mulai shift**. Tombol menampilkan "Memeriksa lokasi dan absen..." supaya tidak ditekan dua kali.
4. Lokasi dibaca ulang saat itu juga dan server menerima absen.

Koordinat titik tidak dikirim ke HP satpam, hanya nama, jarak absen, dan jarak satpam.

### UC-A9 Absen ditolak karena di luar titik

Kartu berubah merah: "Anda sekitar 320 m dari Pos Depan". Satpam mendekat lalu menekan **Cek lokasi lagi** atau **Mulai shift**. PIN dan selfie yang sudah diisi tetap tersimpan di layar, jadi tidak perlu diulang. Kalau memang harus absen dari tempat lain, lanjut ke UC-A11.

### UC-A10 GPS bermasalah

| Keadaan | Yang dilihat satpam |
| --- | --- |
| GPS mati | Pesan GPS mati dan tombol **Buka pengaturan HP** |
| Izin lokasi ditolak | Pesan izin dan tombol ke pengaturan aplikasi |
| Izin hanya "Perkiraan" | Petunjuk menyalakan "Gunakan lokasi akurat" |
| Sinyal kabur | Seberapa jauh melesetnya, dan saran pindah ke tempat terbuka |
| Tetap gagal | Sesudah **Mulai shift** ditolak, tombol **Minta izin pengurus** muncul (UC-A11) |

### UC-A11 Meminta izin pengurus

1. Tekan **Minta izin pengurus**, tulis alasan 5 sampai 200 huruf, lalu **Kirim ke pengurus**.
2. Layar menampilkan "Menunggu izin pengurus" dan memeriksa sendiri tiap 10 detik.
3. Disetujui: layar menampilkan batas waktunya. Satpam menekan **Mulai shift**.

Alternatif:

- 1a. Sudah ada permintaan yang menunggu: alasannya diperbarui, pengurus tidak menerima kabar ganda.
- 1b. Percobaan absen sudah lebih dari 30 menit: tekan Mulai shift sekali lagi.
- 1c. Sudah 3 kali meminta di shift ini: hubungi pengurus langsung.
- 1d. Pengurus menghapus semua titik saat satpam menunggu: Mulai shift langsung diterima.
- 3a. Ditolak: layar menyebutnya. Satpam datang ke titik atau meminta lagi.
- 3b. Lewat 30 menit: izin mati, satpam bisa meminta lagi.
- 3c. Satpam sudah sampai di titik sebelum dijawab: absen biasa diterima, permintaan dibatalkan otomatis.
- Aplikasi ditutup saat menunggu: status izin dimuat lagi saat layar dibuka dan nama dipilih.

### UC-A12 Lokasi palsu

Android menandai lokasi dari aplikasi Fake GPS. Absen ditolak, percobaan dicatat, dan pengurus menerima satu kabar per satpam per shift. Tidak ada tombol minta izin. Satpam mematikan aplikasi itu lalu mencoba lagi.

### UC-A13 Aplikasi versi lama dan sinyal putus

- **Aplikasi satpam versi lama, tiket selfie:** tetap diterima dengan aturan lama (foto diunggah paling lama 10 menit, tidak boleh foto yang sudah dipakai). HP yang pernah memakai tiket tidak bisa kembali ke cara lama.
- **Aplikasi satpam versi lama, titik sudah diatur:** ditolak dengan pesan "Perbarui aplikasi", karena versi itu tidak mengirim ketepatan GPS. Jalan keluarnya: perbarui, atau absen di HP Pos yang sudah diperbarui. **Perbarui aplikasi di HP Pos dulu sebelum mengatur titik.**
- **Aplikasi baru, server belum diperbarui:** absen tetap jalan seperti versi lama.
- **Sinyal putus sebelum jawaban datang:** tekan Mulai shift lagi. Kalau absen pertama ternyata sudah masuk, layar melanjutkan shift yang sama dan tidak membuat absen kedua.
- **Tanpa internet:** absen masuk tidak bisa dilakukan, dengan atau tanpa titik. Absen harus diputuskan server. Satpam menghubungi pengurus.

### UC-A14 Akhiri shift

Satpam menekan **Akhiri shift** (di HP Pos dengan PIN). Lokasi **sengaja tidak diwajibkan**, supaya shift tidak menggantung hanya karena GPS gagal. Keberadaan satpam selama shift dibuktikan oleh foto dan QR patroli. Shift yang lupa diakhiri ditutup otomatis pada jam selesainya saat shift berikutnya dimulai. Satpam berikutnya yang absen lebih awal (sampai 30 menit) tidak memotong shift ini: keduanya tercatat bertugas sampai jam shift lama selesai, jadi foto ronde terakhir tetap diterima. Ronde patroli hanya selesai oleh foto yang diambil pada jam ronde itu.

### UC-A15 "Bukan saya"

Satpam yang namanya dipakai orang lain menekan **Bukan saya** di notifikasi. Shift ditandai, koordinator diberi tahu, dan PIN terkunci 24 jam (`0108`).

## 7. Pencegahan kecurangan

| Cara curang | Yang mencegah |
| --- | --- |
| Absen dari rumah | Jarak dihitung server (T4). |
| Mematikan GPS supaya lolos | Titik diatur berarti lokasi wajib; tanpa lokasi ditolak. |
| Memakai Fake GPS | Ditolak dan pengurus diberi tahu (T5), termasuk saat punya izin. |
| Mengaku GPS sangat kabur supaya jarak tidak terbukti | GPS kabur, nol, atau tidak wajar ditolak. |
| Memakai aplikasi lama yang tidak mengecek lokasi | Ditolak server. |
| Memakai foto galeri atau foto lama | Hanya kamera, tiket 10 menit menurut server, dan berkas yang sama ditolak (S1, S2, S4). |
| Mengambil selfie di rumah lalu dipakai nanti | Umur selfie dihitung server sejak kamera dibuka (S2). |
| Mengubah jam HP | Jam masuk, jadwal, dan umur selfie memakai jam server (S6). |
| Selfie satu orang untuk absen orang lain | Tiket terikat satpam; ganti nama menghapus selfie (S3). |
| Foto tembok atau kamera ditutup | Cek wajah, dan pengurus diminta memeriksa (S5). |
| Menitip absen ke teman di pos | PIN, selfie baru dari HP itu, dan notifikasi "Bukan saya". |
| Memakai satu izin berkali-kali atau di HP lain | Sekali pakai, terikat satpam, shift, dan HP (T7). |
| Meminta izin atas nama satpam lain | Izin hanya lahir dari percobaan dengan PIN dan selfie yang benar (T6). |
| Menyetujui izin sendiri | Ditolak server (T9). |
| Meminta izin untuk mendapat jam masuk lebih awal | Jam masuk tetap saat absen diterima (T10). |
| Pengurus memindahkan titik atau mematikan aturan diam-diam | Audit log dan kabar ke pengurus lain (T11, N3). |
| Membanjiri catatan atau notifikasi | 20 baris dan 3 permintaan per shift, satu kabar lokasi palsu per shift. |
| Pengurus komplek lain ikut mengatur | Semua dibatasi komplek aktif pemanggil. |

## 8. Batasan yang perlu diketahui pengurus

- **Fake GPS di HP yang sudah di-root** atau aplikasi yang dimodifikasi bisa menyembunyikan tandanya. Tidak ada cara pasti untuk mendeteksinya. Selfie, foto patroli, dan QR pos menjadi pemeriksaan kedua.
- **Browser (PWA) dan iPhone** tidak selalu memberi tahu bahwa lokasinya palsu. Untuk pos, pakai aplikasi Android.
- **Aplikasi memastikan ada wajah, bukan wajah siapa.** Memotret foto cetak atau layar HP lain juga masih mungkin. Pengurus mencocokkannya lewat kartu Selfie absen terakhir.
- **Titik hanya membuktikan lokasi saat masuk shift.** Satpam yang pergi sesudah absen terlihat dari ronde yang terlewat.
- **Di dalam gedung GPS bisa meleset 5 sampai 30 m.** Pakai jarak 100 m untuk pos beratap beton.

## 9. Kode penolakan

| Kode | Arti | Bisa minta izin |
| --- | --- | --- |
| `OUTSIDE_CHECK_IN_POINT` | Di luar jarak semua titik | Ya |
| `GPS_INACCURATE` | GPS terlalu kabur atau tidak wajar | Ya |
| `LOCATION_REQUIRED` | GPS mati, izin ditolak, atau lokasi tidak terbaca | Ya |
| `LOCATION_APP_OUTDATED` | Aplikasi lama | Perbarui dulu; versi lama belum punya tombolnya |
| `FAKE_GPS` | Lokasi palsu | Tidak |
| `CHECK_EXPIRED`, `PERMIT_LIMIT`, `SHIFT_ENDED`, `NOT_REQUIRED` | Permintaan izin sudah tidak berlaku atau tidak perlu | Pesan menyebut langkah berikutnya |
| `SELF_APPROVAL`, `ALREADY_DECIDED` | Izin sendiri, atau sudah diputuskan | Tidak berlaku |
| `INVALID_PIN`, `PIN_LOCKED`, `POS_THROTTLED`, `SELFIE_REQUIRED`, `NO_ELIGIBLE_SHIFT`, `POS_REVOKED` | Ditolak sebelum lokasi diperiksa | Tidak berlaku |

## 10. Notifikasi

| Tipe | Penerima | Kapan |
| --- | --- | --- |
| `check_in_point_changed` | Pengurus lain | Titik ditambah, diubah, dihapus, atau aturan dinyalakan/dimatikan |
| `check_in_point_info` | Satpam HP pribadi | Sama |
| `check_in_permit_requested` | Pengurus selain peminta | Permintaan izin baru |
| `check_in_permit_decided` | Satpam peminta | Izin disetujui atau ditolak |
| `check_in_selfie_review` | Pengurus selain satpam itu | Absen diterima dengan selfie yang wajahnya tidak terbaca |
| `check_in_fake_gps` | Pengurus selain satpam itu | Lokasi palsu, sekali per satpam per shift |
| `shift_started` | Satpam | Absen diterima, dengan tombol Bukan saya |

Satpam yang hanya memakai HP Pos tidak menerima notifikasi di HP-nya. Aturan titik dan status izin tampil langsung di layar Masuk shift HP Pos.

## 11. Letak kode dan tes

| Bagian | Berkas |
| --- | --- |
| Server | `supabase/migrations/0131_titik_lokasi_absen_satpam.sql`, `0132_selfie_absen_asli_jam_server.sql`, `0143_warga_lihat_wajah_satpam_bertugas.sql` |
| Layar pengurus | `lib/ui/features/pengurus/check_in_point_views.dart`, `recent_check_in_selfies.dart` |
| Layar satpam | `lib/ui/features/auth/check_in_point_card.dart`, `check_in_selfie_notes.dart`, `login_and_pin_views.dart` |
| Tes server | `supabase/tests/84_titik_lokasi_absen_satpam_test.sql` (69 pemeriksaan), `85_selfie_absen_asli_test.sql` (29 pemeriksaan), `96_wajah_satpam_bertugas_test.sql` (6 pemeriksaan) |
| Tes layar | `test/ui/titik_absen_satpam_test.dart` |
| Uji manual | `docs/skenario-uat-dan-golive.md`: UAT-S01, UAT-S04 sampai UAT-S09 |
