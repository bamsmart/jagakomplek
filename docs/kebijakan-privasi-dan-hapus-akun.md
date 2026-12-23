# Kebijakan Privasi & Hapus Akun — Jaga Komplek

Teks resminya ada di halaman web. Ubah di sana, bukan di dokumen ini, dan perbarui tanggal berlakunya.

| Halaman | File | Alamat (isi di Play Console) |
|---|---|---|
| Kebijakan privasi | `web/kebijakan-privasi.html` | https://jaga-komplek-pwa.bamsmart-id.workers.dev/kebijakan-privasi |
| Hapus akun | `web/hapus-akun.html` | https://jaga-komplek-pwa.bamsmart-id.workers.dev/hapus-akun |

Keduanya ikut terbit bersama web lewat `deploy.yml`. Link kebijakan privasi di aplikasi ada di layar masuk, profil rumah, dan profil satpam (`PrivacyPolicyLink`).

Perbarui halaman kebijakan bila aplikasi mulai mengumpulkan data baru, meminta izin HP baru, memakai penyedia layanan baru, atau mengubah lama simpan data.

## Yang belum otomatis di server
- Selfie absen belum punya jadwal hapus. `archive-photos` hanya memproses foto patroli, dan hanya bila `DRIVE_OAUTH_*` diisi. Karena itu halaman kebijakan tidak menjanjikan batas 90 hari untuk foto.
- `request_account_deletion` menganonimkan profil, tetapi tidak menghapus foto yang pernah dikirim maupun akun di Firebase Authentication.
- Akun satpam belum punya tombol hapus akun; permintaannya lewat email.
