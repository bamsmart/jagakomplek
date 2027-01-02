import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/patrol_qr_code.dart';
import 'package:jaga_komplek/core/utils/sensitive_redactor.dart';
import 'package:jaga_komplek/core/utils/server_clock.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/services/device_location_service.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/domain/models/check_in_point_models.dart';
import 'package:jaga_komplek/domain/models/committee_access.dart';
import 'package:jaga_komplek/domain/models/committee_handover.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/content_safety.dart';
import 'package:jaga_komplek/domain/models/guard_analytics_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/legacy_migration_models.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// Pesan untuk kode galat serah terima jabatan (0078). Dicek sebelum
/// [SupabaseErrorMapper] karena beberapa kode (mis. INVALID_ROLE,
/// ACCOUNT_NOT_FOUND) di sana punya arti lain.
final class HandoverErrorMapper {
  const HandoverErrorMapper._();

  static const List<(String, String)> _messages = <(String, String)>[
    ('INVALID_ROLE', 'Anda tidak memegang jabatan ini lagi. Muat ulang data.'),
    (
      'INVALID_SUCCESSOR',
      'Pilih warga yang terdaftar di komplek ini, bukan diri sendiri atau satpam.',
    ),
    ('ALREADY_HOLDS_ROLE', 'Warga ini sudah memegang jabatan yang sama.'),
    (
      'AUDITOR_CONFLICT',
      'Pengurus pengelola tidak boleh merangkap pemeriksa kas.',
    ),
    (
      'HANDOVER_IN_PROGRESS',
      'Masih ada serah terima yang berjalan. Selesaikan atau batalkan dulu.',
    ),
    (
      'HANDOVER_EXPIRED',
      'Tawaran sudah lewat 7 hari. Minta pengurus mengirim ulang.',
    ),
    ('NOT_PENDING', 'Tawaran ini sudah dijawab atau dibatalkan.'),
    ('NOT_ACCEPTED', 'Penerus belum menerima jabatan ini.'),
    (
      'BALANCE_NOT_SETTLED',
      'Saldo belum dipindahkan dan dikonfirmasi penerus.',
    ),
    (
      'VARIANCE_UNEXPLAINED',
      'Ada selisih saldo yang belum dijelaskan pengurus lama.',
    ),
    (
      'BALANCE_MOVED',
      'Sebagian saldo sudah dipindahkan. Lanjutkan serah terima sampai selesai.',
    ),
    ('ALREADY_CONFIRMED', 'Saldo rekening ini sudah dikonfirmasi.'),
    (
      'TRANSFER_NOT_RECORDED',
      'Pengurus lama belum mencatat pemindahan saldo rekening ini.',
    ),
    ('INVALID_TARGET_ACCOUNT', 'Pilih rekening milik penerus sebagai tujuan.'),
    (
      'INVALID_PROOF_PATH',
      'Unggah foto bukti transfer atau berita acara hitung kas.',
    ),
    (
      'INSUFFICIENT_BALANCE',
      'Nominal lebih besar dari saldo rekening di aplikasi.',
    ),
    (
      'INVALID_ACCOUNT',
      'Periksa rekening: nama bank, nama pemilik, dan nomor 6 sampai 20 angka.',
    ),
    ('DUPLICATE_ACCOUNT', 'Nomor rekening ini sudah terdaftar.'),
    ('ACCOUNT_NOT_FOUND', 'Rekening ini tidak termasuk serah terima.'),
    ('INVALID_AMOUNT', 'Isi nominal 0 atau lebih.'),
    ('INVALID_REASON', 'Tulis penjelasan 5 sampai 300 huruf.'),
    ('SAME_OFFICER', 'Serah terima diselesaikan penerus atau pengurus lain.'),
    (
      'LAST_KETUA',
      'Komplek tidak boleh tanpa ketua. Serahkan jabatan ketua dulu.',
    ),
    ('NOT_ACTIVE', 'Serah terima ini sudah tidak berjalan. Muat ulang data.'),
    ('NOT_FOUND', 'Serah terima tidak ditemukan. Muat ulang data.'),
  ];

  /// Null bila galat bukan kode serah terima.
  static AppException? map(Object error) {
    final upper = error.toString().toUpperCase();
    if (upper.contains('PGRST202') ||
        upper.contains('COULD NOT FIND THE FUNCTION')) {
      return null;
    }
    for (final (code, message) in _messages) {
      if (RegExp('(?<![A-Z_])$code(?![A-Z_])').hasMatch(upper)) {
        return AppException(code: code, message: message);
      }
    }
    return null;
  }
}

/// Translates Postgres, Supabase RLS, Firebase Auth, and network errors into
/// clear, consistent Indonesian messages for residents, guards, and committee
/// (F4.12 / P2.4).
final class SupabaseErrorMapper {
  const SupabaseErrorMapper._();

  /// Matches a status code reported by PostgREST / FunctionsException, e.g.
  /// `statusCode: 401`, `code: 503` or `status 540`.
  static final RegExp _httpStatus = RegExp(
    r'\b(http|status(code)?|code)\s*[:=]?\s*"?(401|413|503|540)\b',
    caseSensitive: false,
  );

  /// Whole word only, so `SELF_CLAIM_FORBIDDEN` keeps its own explanation.
  static final RegExp _wholeForbidden = RegExp(
    r'(?<![A-Z0-9_-])(42501|FORBIDDEN)(?![A-Z0-9_-])',
  );

  static const List<(String, String)> _formErrors = <(String, String)>[
    // AB-15 (0099).
    (
      'INVALID_PHOTO_PATH',
      'Foto tidak bisa dipakai. Ambil foto lagi dari aplikasi lalu kirim ulang.',
    ),
    // AB-18 (0102).
    (
      'INVALID_PUSH_TOKEN',
      'Notifikasi belum bisa diaktifkan. Coba lagi nanti.',
    ),
    // AB-16/AB-17 (0100+).
    (
      'PHOTO_TOO_OLD',
      'Foto sudah terlalu lama. Ambil foto baru lalu kirim lagi.',
    ),
    // AB-21 (0105). Harus sebelum TOO_NEW milik undangan pengurus.
    (
      'APPROVER_TOO_NEW',
      'Persetujuan ini hanya dari pengurus yang sudah menjabat minimal 30 hari.',
    ),
    (
      'INVITED_BY_PROPOSER',
      'Anda baru diundang oleh pengusul, jadi persetujuan harus dari pengurus lain.',
    ),
    ('ALREADY_APPROVED', 'Anda sudah menyetujui usulan ini.'),
    // AB-27 (0106).
    ('PIN_REQUIRED', 'Masukkan PIN satpam dulu untuk melanjutkan.'),
    // AB-22 (0107).
    ('INVALID_MONTH', 'Penilaian satpam hanya untuk bulan berjalan.'),
    (
      'RATING_NOT_OPEN',
      'Penilaian satpam dibuka tanggal 20 sampai akhir bulan.',
    ),
    ('ALREADY_RATED', 'Rumah Anda sudah mengirim penilaian untuk bulan ini.'),
    ('RATING_LOCKED', 'Penilaian bulan ini sudah ditutup pengurus.'),
    // AB-23 (0108).
    (
      'ATTENDANCE_TOO_OLD',
      '"Bukan saya" hanya untuk absen yang masih berjalan atau selesai kurang dari 12 jam lalu. Hubungi koordinator keamanan.',
    ),
    // AB-19 (0103).
    (
      'DISPUTE_EXISTS',
      'Sanggahan untuk pembayaran ini sudah dikirim. Tunggu jawaban pengurus.',
    ),
    ('INVALID_RATING', 'Pilih nilai 1 sampai 5.'),
    (
      'INVALID_COMPLAINT',
      'Ceritakan keluhan minimal 10 huruf supaya petugas paham masalahnya.',
    ),
    (
      'COMPLAINT_NOT_CLOSED',
      'Keluhan ini masih diproses, jadi belum perlu dibuka ulang.',
    ),
    (
      'REOPEN_LIMIT',
      'Keluhan ini sudah dibuka ulang 3 kali. Buat keluhan baru atau hubungi pengurus.',
    ),
    (
      'REOPEN_TOO_LATE',
      'Keluhan yang selesai lebih dari 14 hari tidak bisa dibuka ulang. Buat keluhan baru.',
    ),
    // AB-06..AB-31 (0084+).
    (
      'DUPLICATE_PROOF',
      'Foto bukti ini sudah pernah dipakai. Kirim bukti transfer yang baru.',
    ),
    (
      'DUPLICATE_BANK_REFERENCE',
      'Nomor referensi transfer ini sudah dipakai untuk pembayaran lain.',
    ),
    (
      'DUPLICATE_REVIEW_REQUIRED',
      'Bukti ini mirip bukti lama. Tulis alasan kenapa tetap disetujui.',
    ),
    (
      'MONTH_NOT_BILLED',
      'Belum ada tagihan untuk bulan yang dipilih. Muat ulang tagihan lalu pilih lagi.',
    ),
    ('PROOF_REQUIRED', 'Lampirkan foto bukti transfer dulu.'),
    ('TOO_MANY_MONTHS', 'Maksimal 24 bulan dalam satu kiriman.'),
    (
      'AMOUNT_OUT_OF_RANGE',
      'Nominal transfer jauh di atas tagihan. Periksa lagi nominalnya.',
    ),
    (
      'TOO_MANY_PENDING',
      'Masih ada 3 bukti yang menunggu dicek bendahara. Tunggu salah satunya selesai dulu.',
    ),
    (
      'UNKNOWN_CONFIG_KEY',
      'Pengaturan ini tidak dikenal server. Perbarui aplikasi lalu coba lagi.',
    ),
    (
      'CONFIG_OUT_OF_RANGE',
      'Angka pengaturan di luar batas yang wajar. Periksa lagi nilainya.',
    ),
    ('CONFIG_TOO_LARGE', 'Isi pengaturan terlalu panjang.'),
    (
      'INVITE_IN_USE',
      'Link ini sudah dibuka di HP lain. Minta link baru ke koordinator keamanan.',
    ),
    ('REQUEST_NOT_FOUND', 'Permintaan ini sudah diproses. Muat ulang halaman.'),
    (
      'SELF_HOUSE',
      'Ini rumah Anda sendiri. Minta pengurus lain yang mencatat atau mengubahnya.',
    ),
    (
      'AMOUNT_TOO_HIGH',
      'Nominal kasbon terlalu besar. Paling banyak setengah gaji pokok.',
    ),
    (
      'ADVANCE_ALREADY_ACTIVE',
      'Masih ada kasbon yang berjalan atau menunggu persetujuan. Selesaikan dulu sebelum mengajukan lagi.',
    ),
    (
      'APPROVAL_ALREADY_PENDING',
      'Permintaan yang sama masih menunggu persetujuan pengurus lain.',
    ),
    (
      'APPROVAL_EXPIRED',
      'Permintaan ini sudah lewat 7 hari. Minta diajukan ulang.',
    ),
    // Perapian server (0112, 0115).
    (
      'PENDING_TRANSFER_OTHER_MONTHS',
      'Warga sudah mengirim bukti transfer untuk beberapa bulan termasuk bulan ini. Periksa bukti di antrean verifikasi dulu.',
    ),
    (
      'ALREADY_CLOSED',
      'Keluhan ini sudah ditutup. Buka lagi keluhannya bila masih perlu ditangani.',
    ),
    ('CHECKPOINT_REQUIRED', 'Pilih titik patroli dulu, lalu ambil foto lagi.'),
    ('QR_REQUIRED', 'Pindai QR di titik patroli dulu, lalu ambil foto.'),
    (
      'QR_INVALID',
      'QR atau kode ini bukan milik pos yang dipilih. Scan QR yang tertempel di pos itu.',
    ),
    (
      'POS_THROTTLED',
      'Terlalu banyak PIN salah dari HP ini. Coba lagi nanti atau minta pengurus memeriksa HP ini.',
    ),
    // AB-01..AB-05 (0079-0083).
    (
      'EMERGENCY_NEEDS_CONFIRMATION',
      'Alarm dicatat, tapi tidak dibunyikan karena tombol sudah ditekan berkali-kali. Pengurus diberi tahu.',
    ),
    (
      'ANONYMOUS_NOT_ALLOWED',
      'Masuk dulu dengan akun Google untuk melanjutkan.',
    ),
    (
      'INVALID_TARGET_PHONE',
      'Nomor WhatsApp belum benar. Contoh: 0812 3456 7890.',
    ),
    ('INVALID_TARGET', 'Link ini tidak bisa dipakai untuk akun Anda sendiri.'),
    (
      'INVITE_LIMIT',
      'Masih ada 4 link pengurus yang belum dibuka. Tunggu 10 menit sampai link itu kedaluwarsa, atau batalkan dulu.',
    ),
    (
      'JOIN_REQUEST_CLOSED',
      'Permintaan ini sudah disetujui atau ditolak pengurus lain.',
    ),
    (
      'JOIN_REQUEST_EXPIRED',
      'Permintaan ini sudah lebih dari 24 jam. Kirim link undangan baru.',
    ),
    (
      'TOO_NEW',
      'Pengurus baru bisa mengundang pengurus lain setelah 7 hari menjabat. Minta ketua yang mengundang.',
    ),
    (
      'CHANGE_PENDING',
      'Masih ada perubahan rekening yang menunggu. Selesaikan atau batalkan dulu.',
    ),
    // Alur satpam inti (0032).
    ('INVALID_RATE', 'Isi gaji dan tarif per shift dengan angka yang wajar.'),
    ('SHIFT_PASSED', 'Shift ini sudah selesai, tidak bisa diganti.'),
    (
      'SHIFT_STARTED',
      'Satpam sudah masuk di shift ini. Minta dia mengakhiri shift dulu.',
    ),
    // IPL dan tarif (0031).
    (
      'RATE_BACKDATE',
      'Tarif baru hanya bisa berlaku mulai bulan depan, tidak bisa untuk bulan ini atau bulan lalu.',
    ),
    (
      'DUES_PERIOD_SHORTER',
      'Sudah ada warga yang membayar bulan sesudahnya. Masa berlaku tidak bisa dipendekkan.',
    ),
    ('DUES_PERIOD_TOO_LONG', 'Masa berlaku iuran paling lama 24 bulan.'),
    ('DUES_PERIOD_INVALID', 'Pilih bulan terakhir mulai bulan ini.'),
    ('INVALID_PHONE', 'Isi nomor WhatsApp yang aktif.'),
    ('INVALID_ADDRESS', 'Isi blok dan nomor rumah.'),
    (
      'HOUSE_EXISTS',
      'Rumah dengan blok dan nomor itu sudah ada. Gabungkan rumahnya bila memang sama.',
    ),
    ('INVALID_HOUSE_STATUS', 'Pilih status rumah: dihuni atau disewa.'),
    (
      'INVALID_ACCOUNT',
      'Periksa rekening: nama bank, nama pemilik, dan nomor 6 sampai 20 angka.',
    ),
    ('INVALID_FEE', 'Iuran bulanan harus lebih dari Rp0.'),
    ('INVALID_NAME', 'Periksa nama: minimal 3 huruf.'),
    // Undangan v2 (0018).
    (
      'INVITE_REVOKED',
      'Link ini sudah dibatalkan. Minta link baru ke pengurus.',
    ),
    (
      'TOO_MANY_ATTEMPTS',
      'Terlalu banyak kode yang salah. Coba lagi satu jam lagi, atau minta link baru.',
    ),
    (
      'SELF_APPROVAL',
      'Ini harus disetujui pengurus lain, bukan oleh Anda sendiri.',
    ),
    ('ALREADY_MEMBER', 'Anda sudah memegang jabatan ini di komplek tersebut.'),
    // PIN satpam (F-09, 0069).
    (
      'PIN_IN_USE',
      'PIN ini sudah dipakai satpam lain di komplek ini. Pilih 6 angka lain.',
    ),
    // Akses pengurus (F-11, 0068).
    (
      'TARGET_CANNOT_DECIDE',
      'Usulan tentang Anda sendiri harus diputuskan pengurus lain.',
    ),
    ('SAME_OFFICER', 'Persetujuan ini harus dari pengurus lain.'),
    (
      'USE_RESIGN',
      'Untuk berhenti sendiri, pakai tombol Mundur dari pengurus.',
    ),
    ('INVALID_REASON', 'Tulis alasan 5 sampai 300 huruf.'),
    // Harus sebelum NOT_COMMITTEE (pencocokan berbasis substring).
    (
      'NOT_COMMITTEE_PAYMENT',
      'Hanya pembayaran yang dicatat oleh pengurus yang dapat dibatalkan lewat menu ini.',
    ),
    ('NOT_COMMITTEE', 'Orang ini sudah bukan pengurus aktif.'),
    (
      'REMOVAL_PENDING',
      'Sudah ada usulan untuk pengurus ini yang menunggu persetujuan.',
    ),
    (
      'REQUEST_EXPIRED',
      'Usulan sudah lewat 7 hari. Buat usulan baru kalau masih perlu.',
    ),
    ('ALREADY_DECIDED', 'Usulan ini sudah diputuskan.'),
    (
      'ALREADY_REVIEWED',
      'Pendaftaran ini sudah diproses pengurus lain. Muat ulang daftarnya.',
    ),
    ('EMPTY_ANNOUNCEMENT', 'Isi judul dan isi pengumuman dulu.'),
    (
      'ANNOUNCEMENT_TIME_PAST',
      'Waktu acara sudah lewat. Pilih waktu yang akan datang.',
    ),
    (
      'ANNOUNCEMENT_BLOCK_UNKNOWN',
      'Blok yang dipilih tidak ada di komplek ini. Muat ulang lalu pilih lagi.',
    ),
    ('ANNOUNCEMENT_GONE', 'Pengumuman ini sudah tidak ada.'),
    (
      'ANNOUNCEMENT_NOTIFY_LIMIT',
      'Notifikasi ulang paling banyak 5 kali per hari. Simpan tanpa mengirim notifikasi lagi.',
    ),
    ('INVALID_EXPENSE', 'Periksa lagi nominal, kategori, dan keterangannya.'),
    (
      'LAST_KETUA',
      'Komplek tidak boleh tanpa ketua. Serahkan jabatan ketua dulu lewat serah terima.',
    ),
    (
      'HANDOVER_IN_PROGRESS',
      'Selesaikan atau batalkan serah terima jabatan Anda dulu.',
    ),
    (
      'LAST_COMMITTEE',
      'Anda pengurus terakhir yang bisa mengatur. Undang pengurus lain dulu sebelum mundur.',
    ),
    (
      'RESERVED_CONFIG_KEY',
      'Pengaturan ini diubah lewat kartu Akses pengurus.',
    ),
    (
      'GUARD_ALREADY_LINKED',
      'Data satpam ini sudah terhubung ke akun Google lain. Hubungi koordinator keamanan.',
    ),
    (
      'ACCOUNT_IN_USE',
      'Akun Google ini sudah dipakai sebagai warga atau pengurus di komplek ini. Pakai akun Google lain untuk satpam.',
    ),
    ('INVALID_ROLE', 'Pilih jabatan yang diundang.'),
    // Satpam siap bekerja (0019).
    (
      'GPS_INACCURATE',
      'Sinyal GPS kurang tepat (lebih dari 50 m). Pindah ke tempat terbuka, tunggu sebentar, lalu simpan lagi.',
    ),
    ('INVALID_LOCATION', 'Lokasi belum terbaca. Nyalakan GPS lalu coba lagi.'),
    ('DUPLICATE_CHECKPOINT', 'Nama titik ini sudah dipakai.'),
    ('NO_GUARDS', 'Tambah minimal 1 satpam dulu sebelum membuat jadwal.'),
    (
      'NO_CHECKPOINTS',
      'Simpan minimal 1 titik patroli dulu sebelum membuat jadwal.',
    ),
    (
      'INVALID_GUARD',
      'Ada satpam yang sudah tidak aktif di jadwal. Muat ulang lalu buat lagi.',
    ),
    ('INVALID_SCHEDULE', 'Ada tanggal atau shift yang tidak sesuai.'),
    ('MONTH_PASSED', 'Bulan itu sudah lewat. Pilih bulan berjalan atau depan.'),
    ('EMPTY_SCHEDULE', 'Jadwal masih kosong.'),
    // Persiapan shift (0023).
    (
      'INVALID_SHIFTS',
      'Periksa jam shift: 2 atau 3 shift yang berurutan dan menutup 24 jam.',
    ),
    // Kesiapan komplek (0020).
    (
      'LAST_ACCOUNT',
      'Ini rekening aktif terakhir. Tambah rekening lain dulu sebelum menonaktifkan.',
    ),
    ('DUPLICATE_ACCOUNT', 'Nomor rekening ini sudah terdaftar.'),
    (
      'INVALID_ACCOUNT',
      'Lengkapi nama bank, nomor rekening (angka saja), dan nama pemilik.',
    ),
    ('INVALID_AMOUNT', 'Isi saldo 0 atau lebih.'),
    (
      'INVALID_DATE',
      'Tanggal tidak boleh di masa depan. Periksa lagi tanggalnya.',
    ),
    ('BALANCE_LOCKED', 'Saldo awal sudah dikunci dan tidak bisa diubah.'),
    (
      'INVALID_LINK',
      'Periksa lagi isiannya. Link harus diawali https:// dan judul wajib diisi.',
    ),
    ('INVALID_SETUP_ITEM', 'Item ini wajib dan tidak bisa dilewati.'),
    // Alur warga (0021).
    (
      'REGISTRATION_PENDING',
      'Pendaftaran Anda masih menunggu persetujuan pengurus.',
    ),
    (
      'OTHER_REGISTRATION_PENDING',
      'Anda masih memiliki pendaftaran menunggu di komplek lain. Batalkan pendaftaran tersebut terlebih dahulu.',
    ),
    ('CANNOT_CANCEL', 'Pendaftaran yang sudah diproses tidak bisa dibatalkan.'),
    (
      'REJECT_REASON_REQUIRED',
      'Tulis alasan penolakan supaya warga tahu yang harus diperbaiki.',
    ),
    ('INVALID_REGISTRATION', 'Periksa lagi nama, peran, dan status rumah.'),
    (
      'NOTHING_TO_PAY',
      'Semua tagihan pada bulan tersebut sudah lunas atau dibatalkan. Anda dapat menolak bukti ini atau menyimpannya sebagai saldo rumah.',
    ),
    (
      'HAS_PENDING_BILLS',
      'Masih ada tagihan aktif pada bulan tersebut; gunakan verifikasi pembayaran normal.',
    ),
    ('INVALID_PROOF_URL', 'Format path bukti transfer tidak valid.'),
    (
      'INVALID_PROOF_PATH',
      'Path bukti transfer harus berada di folder komplek dan rumah Anda.',
    ),
    (
      'PROOF_NOT_FOUND',
      'Foto bukti transfer belum ditemukan di server. Coba unggah ulang.',
    ),
    ('PROOF_OWNER_MISMATCH', 'Bukti transfer ini tercatat milik akun lain.'),
    (
      'REVERSAL_WINDOW_EXPIRED',
      'Pembatalan pencatatan tunai hanya bisa dilakukan dalam 24 jam setelah dicatat.',
    ),
    (
      'CREDIT_ALREADY_USED',
      'Sebagian saldo kredit dari pembayaran ini sudah terpakai untuk tagihan lain sehingga tidak dapat dibatalkan otomatis.',
    ),
    ('REASON_REQUIRED', 'Isi alasan pembatalan minimal 3 huruf.'),
    (
      'NOT_CASH_PAYMENT',
      'Hanya pencatatan bayar tunai yang dapat dibatalkan lewat menu ini.',
    ),
    (
      'ALREADY_REVERSED',
      'Pencatatan pembayaran ini sudah dibatalkan sebelumnya.',
    ),
    ('NO_UNPAID_BILLS', 'Tidak ada tagihan belum lunas untuk bulan ini.'),
    // Catat iuran oleh pengurus (CI-03..CI-04, 0126).
    (
      'PROOF_OR_REF_REQUIRED',
      'Untuk transfer bank, lampirkan foto bukti transfer dari warga atau isi nomor referensi mutasi bank.',
    ),
    (
      'DATE_BEFORE_OPENING_BALANCE',
      'Tanggal mutasi lebih awal dari tanggal Saldo Awal rekening ini. Jika dananya sudah masuk Saldo Awal, catat sebagai Lunas Pra-Aplikasi agar saldo tidak terhitung ganda.',
    ),
    (
      'BOOK_CLOSED',
      'Buku kas bulan tersebut sudah ditutup. Catat pada bulan yang masih terbuka dan tuliskan tanggal mutasi asli di catatan.',
    ),
    ('ALREADY_PAID', 'Seluruh tagihan pada bulan yang dipilih sudah lunas.'),
    (
      'SECOND_OFFICER_REQUIRED',
      'Pembatalan lewat 24 jam butuh persetujuan pengurus inti kedua. Undang satu pengurus lagi terlebih dahulu.',
    ),
    (
      'INVALID_BANK_ACCOUNT',
      'Rekening bank atau kas tujuan tidak valid atau sudah tidak aktif.',
    ),
    (
      'INVALID_PAYMENT_METHOD',
      'Pilih metode pembayaran transfer bank atau tunai.',
    ),
    ('HOUSE_MERGED', 'Rumah ini sudah digabungkan ke rumah lain.'),
    ('CROSS_COMPLEX', 'Rumah tidak ditemukan di komplek ini.'),
    ('PAYMENT_NOT_FOUND', 'Data pembayaran tidak ditemukan.'),
    ('INVALID_STATE', 'Status pembayaran saat ini tidak dapat dibatalkan.'),
    // Titip rumah (F-10, 0070).
    (
      'WATCH_OVERLAP',
      'Rumah ini sudah dititipkan pada tanggal yang sama. Cek daftar titipan Anda.',
    ),
    (
      'DURATION_TOO_LONG',
      'Titip rumah paling lama 60 hari. Kirim titipan baru untuk sisa harinya.',
    ),
    ('NO_ACTIVE_WATCH', 'Rumah ini tidak sedang dititipkan hari ini.'),
    ('NOTE_REQUIRED', 'Tulis apa yang janggal, minimal 5 huruf.'),
    (
      'NOT_ON_DUTY',
      'Cek rumah titipan hanya bisa dicatat saat Anda sedang bertugas.',
    ),
    (
      'CONTACT_LOCKED',
      'Kontak darurat terbuka setelah Anda menandai ada kejanggalan.',
    ),
    ('INVALID_RESULT', 'Pilih hasil cek: aman atau ada kejanggalan.'),
    // HP Pos (D-07, 0071).
    (
      'POS_LIMIT',
      'Sudah ada 5 HP Pos aktif. Cabut HP Pos yang tidak dipakai dulu.',
    ),
    ('INVALID_LABEL', 'Nama HP Pos 2 sampai 40 huruf.'),
    ('POS_NOT_FOUND', 'HP Pos ini tidak ditemukan. Muat ulang daftarnya.'),
    (
      'DEVICE_IN_USE',
      'HP ini sudah dipakai akun pribadi. Gunakan HP lain sebagai HP Pos.',
    ),
    (
      'POS_PAIRING_EXPIRED',
      'Waktu persetujuan sudah lewat. Buat QR baru dan pindai lagi.',
    ),
    (
      'GUARD_EXISTS',
      'Satpam dengan nama dan nomor HP ini sudah terdaftar. Lihat daftar satpam.',
    ),
    // Kelola satpam di server (0128).
    ('DUPLICATE_PHONE', 'Nomor HP ini sudah dipakai satpam lain.'),
    (
      'GUARD_HAS_HISTORY',
      'Satpam ini punya jadwal atau riwayat tugas. Nonaktifkan saja supaya riwayatnya tetap tersimpan.',
    ),
    ('GUARD_NOT_FOUND', 'Data satpam tidak ditemukan. Muat ulang daftarnya.'),
  ];

  static AppException map(Object error) {
    if (error is AppException) return error;
    final raw = error.toString();
    final upper = raw.toUpperCase();
    final httpStatus = _httpStatus.firstMatch(raw)?.group(3);

    // The app is newer than the database: a migration was not applied yet.
    if (upper.contains('PGRST202') ||
        upper.contains('COULD NOT FIND THE FUNCTION')) {
      return AppException(
        code: 'SERVER_NOT_UPDATED',
        message: _withDebugDetail(
          'Fitur ini belum aktif di server. Server sedang diperbarui, '
          'coba lagi nanti atau hubungi admin aplikasi.',
          raw,
        ),
      );
    }

    // HTTP status codes are matched as whole numbers only: a bare
    // `contains('401')` also matched UUIDs, amounts and hints in the message
    // and turned real server errors into "session expired".
    if (httpStatus == '540' ||
        httpStatus == '503' ||
        upper.contains('PROJECT_PAUSED') ||
        upper.contains('SERVICE UNAVAILABLE')) {
      return const AppException(
        code: 'SUPABASE_PAUSED',
        message:
            'Server komplek sedang bersiap atau sementara tidak tersedia. Data tetap aman di HP dan akan disinkronkan otomatis.',
      );
    }
    if (error is TimeoutException ||
        (error is! PostgrestException &&
            (upper.contains('SOCKETEXCEPTION') ||
                upper.contains('CLIENTEXCEPTION') ||
                upper.contains('FAILED HOST LOOKUP') ||
                upper.contains('NETWORK') ||
                upper.contains('TIMED OUT') ||
                upper.contains('TIMEOUTEXCEPTION')))) {
      return const AppException(
        code: 'NETWORK_OFFLINE',
        message:
            'Koneksi internet terputus atau lambat. Coba lagi saat sinyal stabil.',
      );
    }
    if (upper.contains('NOT_SIGNED_IN') ||
        upper.contains('JWT EXPIRED') ||
        httpStatus == '401') {
      return const AppException(
        code: 'SESSION_EXPIRED',
        message: 'Sesi masuk Anda sudah habis. Silakan masuk kembali.',
      );
    }
    if (upper.contains('POS_REVOKED') || upper.contains('DEVICE_REVOKED')) {
      return const AppException(
        code: 'POS_REVOKED',
        message:
            'Akses HP Pos ini sudah berakhir (dicabut pengurus atau 3 hari tidak dipakai). Minta QR baru dari pengurus.',
      );
    }
    if (upper.contains('EMAIL_NOT_ALLOWED')) {
      return const AppException(
        code: 'EMAIL_NOT_ALLOWED',
        message:
            'Akun email ini belum diizinkan di server. Ganti akun, lalu masuk dengan Google.',
      );
    }
    if (upper.contains('STORAGE_QUOTA')) {
      return const AppException(
        code: 'STORAGE_QUOTA',
        message:
            'Batas unggah foto hari ini sudah tercapai. Coba lagi besok atau hubungi pengurus.',
      );
    }
    if (upper.contains('FORBIDDEN_ROLE')) {
      return const AppException(
        code: 'FORBIDDEN_ROLE',
        message:
            'Hanya pengurus komplek yang dapat mencatat atau membatalkan pembayaran warga.',
      );
    }
    if (_wholeForbidden.hasMatch(upper) ||
        upper.contains('ROW-LEVEL SECURITY')) {
      return const AppException(
        code: 'FORBIDDEN',
        message:
            'Anda tidak memiliki izin untuk melakukan tindakan ini. Hubungi pengurus komplek.',
      );
    }
    if (upper.contains('ANON_LIMIT_REACHED')) {
      return const AppException(
        code: 'ANON_LIMIT_REACHED',
        message: 'Batas keluhan tanpa nama (2 kali/bulan) sudah tercapai.',
      );
    }
    if (upper.contains('RATE_LIMITED')) {
      // AB-15..AB-27: server memberi petunjuk yang lebih jelas lewat HINT
      // (mis. "Batas 5 keluhan per hari sudah tercapai").
      final hint = error is PostgrestException ? error.hint?.trim() : null;
      return AppException(
        code: 'RATE_LIMITED',
        message: (hint != null && hint.isNotEmpty)
            ? hint
            : 'Terlalu banyak permintaan. Coba lagi beberapa saat lagi.',
      );
    }
    if (upper.contains('PIN_LOCKED')) {
      return const AppException(
        code: 'PIN_LOCKED',
        message:
            'PIN terkunci karena 5x salah. Minta koordinator keamanan mereset PIN.',
      );
    }
    if (upper.contains('WEAK_PIN')) {
      return const AppException(
        code: 'WEAK_PIN',
        message:
            'PIN terlalu mudah ditebak. Pilih 6 angka lain yang tidak berurutan.',
      );
    }
    if (upper.contains('INVALID_PIN_FORMAT')) {
      return const AppException(
        code: 'INVALID_PIN_FORMAT',
        message: 'PIN harus berupa tepat 6 angka.',
      );
    }
    if (upper.contains('INVALID_PIN')) {
      return const AppException(
        code: 'INVALID_PIN',
        message: 'PIN satpam tidak sesuai. Periksa kembali 6 angka PIN Anda.',
      );
    }
    if (upper.contains('NO_ELIGIBLE_SHIFT')) {
      return const AppException(
        code: 'NO_ELIGIBLE_SHIFT',
        message:
            'Belum waktunya masuk shift atau tidak ada jadwal aktif (paling cepat 30 menit sebelum mulai).',
      );
    }
    if (upper.contains('ALREADY_SUBMITTED')) {
      return const AppException(
        code: 'ALREADY_SUBMITTED',
        message:
            'Bukti bayar untuk bulan ini sudah dikirim anggota rumah lain dan sedang/selesai diverifikasi.',
      );
    }
    if (upper.contains('PROOF_NOT_RECEIPT')) {
      return const AppException(
        code: 'PROOF_NOT_RECEIPT',
        message:
            'Foto yang diunggah sepertinya bukan bukti transfer. Mohon unggah tangkapan layar/struk dari m-banking atau ATM.',
      );
    }
    if (upper.contains('MAXIMUM ALLOWED SIZE') ||
        upper.contains('PAYLOAD TOO LARGE') ||
        upper.contains('ENTITYTOOLARGE') ||
        httpStatus == '413') {
      return const AppException(
        code: 'FILE_TOO_LARGE',
        message: 'Ukuran foto terlalu besar. Pilih atau ambil ulang foto.',
      );
    }
    if (upper.contains('ALREADY_CHECKED_IN')) {
      return const AppException(
        code: 'ALREADY_CHECKED_IN',
        message: 'Anda sudah tercatat masuk pada shift ini.',
      );
    }
    if (upper.contains('DUPLICATE_PATROL_PHOTO')) {
      return const AppException(
        code: 'DUPLICATE_PATROL_PHOTO',
        message:
            'Foto ini sudah pernah dikirim. Ambil foto baru di titik patroli.',
      );
    }
    if (upper.contains('ROUND_NOT_FOUND')) {
      return const AppException(
        code: 'ROUND_NOT_FOUND',
        message:
            'Ronde patroli tidak ditemukan di server. Muat ulang jadwal shift satpam.',
      );
    }
    if (upper.contains('PAIR_CODE_EXPIRED')) {
      return const AppException(
        code: 'PAIR_CODE_EXPIRED',
        message: 'Kode QR HP pos sudah kedaluwarsa (3 menit). Buat kode baru.',
      );
    }
    if (upper.contains('PAIR_CODE_USED')) {
      return const AppException(
        code: 'PAIR_CODE_USED',
        message: 'Kode QR ini sudah dipakai. Buat kode baru dari HP pengurus.',
      );
    }
    if (upper.contains('PAIR_CODE_INVALID')) {
      return const AppException(
        code: 'PAIR_CODE_INVALID',
        message: 'Kode QR tidak dikenal. Periksa ulang kode dari pengurus.',
      );
    }
    // INVALID_DATE is raised by several RPCs (opening balance, extra
    // activity in 0106); the server hint says which date is wrong.
    if (upper.contains('INVALID_DATE') && !upper.contains('INVALID_DATES')) {
      final hint = error is PostgrestException ? error.hint?.trim() : null;
      if (hint != null && hint.isNotEmpty) {
        return AppException(code: 'INVALID_DATE', message: hint);
      }
      // 0126 puts the reason in the message: "INVALID_DATE: Tanggal ...".
      final detail = RegExp(
        r'INVALID_DATE:\s*([^,)\n]+)',
      ).firstMatch(raw)?.group(1)?.trim();
      if (detail != null && detail.isNotEmpty) {
        return AppException(code: 'INVALID_DATE', message: detail);
      }
    }
    // 0118: the server hint names the house (and, for the committee, who
    // uses it) or says why a request is closed, so it is shown as is.
    for (final (code, fallback) in _hintFirstErrors) {
      if (upper.contains(code)) {
        final hint = error is PostgrestException ? error.hint?.trim() : null;
        return AppException(
          code: code,
          message: (hint != null && hint.isNotEmpty) ? hint : fallback,
        );
      }
    }
    // Form validation raised by onboarding RPCs (0017, 0018).
    // The same code is raised by several RPCs, so the server's own hint is
    // more accurate than the fixed text whenever it is sent.
    final serverText = _serverText(error);
    for (final (code, message) in _formErrors) {
      if (upper.contains(code)) {
        return AppException(
          code: code,
          message: serverText?.code == code ? serverText!.message : message,
        );
      }
    }
    if (upper.contains('INVITE_EXPIRED')) {
      return const AppException(
        code: 'INVITE_EXPIRED',
        message:
            'Link undangan sudah kedaluwarsa. Minta link baru ke pengurus.',
      );
    }
    if (upper.contains('INVITE_USED')) {
      return const AppException(
        code: 'INVITE_USED',
        message:
            'Link undangan ini sudah dipakai. Minta link baru ke pengurus.',
      );
    }
    if (upper.contains('INVITE_REVOKED')) {
      return const AppException(
        code: 'INVITE_REVOKED',
        message:
            'Link undangan ini sudah dibatalkan. Minta link baru ke pengurus.',
      );
    }
    if (upper.contains('INVITE_NOT_FOUND') ||
        upper.contains('INVITE_INVALID')) {
      return const AppException(
        code: 'INVITE_NOT_FOUND',
        message: 'Link undangan tidak ditemukan atau sudah dibatalkan.',
      );
    }
    if (upper.contains('COMPLEX_NOT_FOUND')) {
      return const AppException(
        code: 'COMPLEX_NOT_FOUND',
        message: 'Kode komplek tidak ditemukan. Periksa kembali kodenya.',
      );
    }
    if (upper.contains('HOUSE_LIMIT')) {
      return const AppException(
        code: 'HOUSE_LIMIT',
        message: 'Komplek sudah mencapai batas 999 rumah.',
      );
    }
    if (upper.contains('NO_ACTIVE_ATTENDANCE')) {
      return const AppException(
        code: 'NO_ACTIVE_ATTENDANCE',
        message: 'Tidak ada sesi masuk shift aktif yang dapat disanggah.',
      );
    }
    if (upper.contains('HOUSE_ACCESS_DENIED')) {
      return const AppException(
        code: 'HOUSE_ACCESS_DENIED',
        message: 'Anda belum terdaftar sebagai penghuni aktif pada rumah ini.',
      );
    }
    if (upper.contains('ACCOUNT_NOT_FOUND')) {
      return const AppException(
        code: 'ACCOUNT_NOT_FOUND',
        message: 'Rekening tujuan komplek tidak ditemukan atau tidak aktif.',
      );
    }
    if (upper.contains('INVALID_CAPTURE_TIME')) {
      return const AppException(
        code: 'INVALID_CAPTURE_TIME',
        message:
            'Jam di HP tidak sesuai. Nyalakan "Waktu otomatis" di pengaturan HP lalu ulangi.',
      );
    }
    if (upper.contains('CHECKPOINT_NOT_FOUND')) {
      return const AppException(
        code: 'CHECKPOINT_NOT_FOUND',
        message: 'Titik patroli tidak ditemukan. Muat ulang data komplek.',
      );
    }
    if (upper.contains('NO_ACTIVE_SHIFT')) {
      return const AppException(
        code: 'NO_ACTIVE_SHIFT',
        message:
            'Masuk shift dulu. Ini hanya untuk satpam yang sedang bertugas.',
      );
    }
    if (upper.contains('ALERT_NOT_FOUND')) {
      return const AppException(
        code: 'ALERT_NOT_FOUND',
        message: 'Alarm darurat ini sudah tidak aktif.',
      );
    }
    if (upper.contains('HOUSE_NOT_FOUND')) {
      return const AppException(
        code: 'HOUSE_NOT_FOUND',
        message: 'Rumah tidak ditemukan di komplek ini.',
      );
    }
    if (upper.contains('NO_MONTH_SELECTED')) {
      return const AppException(
        code: 'NO_MONTH_SELECTED',
        message: 'Pilih minimal satu bulan tagihan yang dibayar.',
      );
    }
    if (raw.contains('firebase_auth/')) {
      return _mapFirebaseAuth(raw);
    }
    // Kode baru yang belum dikenal aplikasi tetap menampilkan penjelasan
    // server, bukan "terjadi kendala".
    if (serverText != null) {
      return AppException(code: serverText.code, message: serverText.message);
    }
    // Keep the real cause visible while testing on a physical phone: it is
    // printed to the `flutter run` console and, in debug builds only, shown
    // after the friendly message.
    if (kDebugMode) {
      final safe = SensitiveRedactor.redact(raw, singleLine: true);
      debugPrint('SupabaseErrorMapper SERVER_ERROR: $safe');
    }
    return AppException(
      code: 'SERVER_ERROR',
      message: _withDebugDetail(
        'Terjadi kendala pada server. Silakan coba beberapa saat lagi.',
        raw,
      ),
    );
  }

  static final RegExp _raisedCode = RegExp(
    r'^([A-Z][A-Z0-9_]{3,})(?::\s*(.+))?$',
    dotAll: true,
  );

  /// Code and readable text of an error raised by our own RPCs: either
  /// `RAISE EXCEPTION 'CODE' USING HINT = '...'` or `'CODE: ...'`.
  static ({String code, String message})? _serverText(Object error) {
    if (error is! PostgrestException || error.code != 'P0001') return null;
    final match = _raisedCode.firstMatch(error.message.trim());
    if (match == null) return null;
    final hint = error.hint?.trim() ?? '';
    final text = hint.isNotEmpty ? hint : (match.group(2)?.trim() ?? '');
    if (text.isEmpty) return null;
    return (code: match.group(1)!, message: text);
  }

  static AppException _mapFirebaseAuth(String raw) {
    if (kDebugMode) {
      final safe = SensitiveRedactor.redact(raw, singleLine: true);
      debugPrint('SupabaseErrorMapper FIREBASE_AUTH: $safe');
    }
    final lower = raw.toLowerCase();
    if (lower.contains('canceled') ||
        lower.contains('cancelled') ||
        lower.contains('web-context-canceled')) {
      return const AppException(
        code: 'SIGN_IN_CANCELLED',
        message: 'Masuk dengan Google dibatalkan.',
      );
    }
    if (lower.contains('operation-not-allowed')) {
      return const AppException(
        code: 'GOOGLE_SIGN_IN_DISABLED',
        message:
            'Login Google belum diaktifkan di Firebase (Authentication → Sign-in method).',
      );
    }
    if (lower.contains('unauthorized-domain')) {
      return const AppException(
        code: 'UNAUTHORIZED_DOMAIN',
        message:
            'Domain ini belum diizinkan untuk login. Tambahkan di Firebase → Authentication → Settings → Authorized domains.',
      );
    }
    return AppException(
      code: 'GOOGLE_SIGN_IN_FAILED',
      message: _withDebugDetail('Login Google gagal. Coba lagi sebentar.', raw),
    );
  }

  /// Codes whose server hint is clearer than a fixed message (0118).
  static const List<(String, String)> _hintFirstErrors = <(String, String)>[
    // 0141: rumah pengurus sudah punya pemilik lain.
    ('OWNER_EXISTS', 'Rumah ini sudah punya pemilik terdaftar.'),
    // 0134: moderasi foto keluhan, lapor, blokir.
    ('PHOTO_NOT_AVAILABLE', 'Foto keluhan ini sudah tidak ada.'),
    ('REPORT_TARGET_GONE', 'Kiriman ini sudah tidak ada.'),
    ('SELF_REPORT', 'Ini kiriman Anda sendiri.'),
    ('INVALID_REPORT', 'Pilih alasan laporan dulu.'),
    // REASON_REQUIRED is raised by several RPCs (cancel, legacy correction,
    // dispute, dispute rejection) with a hint that names the right minimum;
    // REJECT_REASON_REQUIRED contains it, so it must be matched first.
    (
      'REJECT_REASON_REQUIRED',
      'Tulis alasan penolakan supaya warga tahu yang harus diperbaiki.',
    ),
    ('REASON_REQUIRED', 'Isi alasan pembatalan minimal 3 huruf.'),
    // Pengeluaran menunggu, rekening, dan rumah kosong (0137).
    ('ALREADY_REJECTED', 'Pengeluaran ini sudah ditolak atau dibatalkan.'),
    ('BALANCE_NOT_ZERO', 'Rekening ini masih bersaldo. Pindahkan dulu.'),
    (
      'ACCOUNT_IN_USE',
      'Masih ada pembayaran atau pengeluaran di rekening ini yang menunggu diperiksa.',
    ),
    ('INVALID_VACANT_MODE', 'Pilih iuran untuk rumah kosong dulu.'),
    // Selfie absen (0132).
    ('SELFIE_REQUIRED', 'Selfie awal shift wajib diambil sebelum masuk jaga.'),
    ('TOO_MANY_SELFIES', 'Terlalu banyak selfie. Tunggu 10 menit.'),
    // Titik lokasi absen satpam (0131).
    ('FAKE_GPS', 'Lokasi palsu terdeteksi. Matikan aplikasinya dulu.'),
    ('INVALID_RADIUS', 'Jarak absen harus antara 20 dan 200 meter.'),
    ('DUPLICATE_POINT', 'Nama titik ini sudah dipakai.'),
    ('TOO_MANY_POINTS', 'Paling banyak 5 titik absen.'),
    ('CHECK_EXPIRED', 'Coba Mulai shift sekali lagi, lalu minta izin.'),
    ('PERMIT_LIMIT', 'Izin sudah diminta 3 kali. Hubungi pengurus langsung.'),
    ('SHIFT_ENDED', 'Shift ini sudah selesai.'),
    ('NOT_REQUIRED', 'Absen sudah tidak harus di titik tertentu.'),
    // Migrasi komplek & tunggakan lama (ML-01..ML-08, 0127).
    (
      'PENDING_LEGACY_DISPUTES',
      'Masih ada sanggahan tunggakan lama yang belum dijawab. Selesaikan dulu sebelum mengunci data awal.',
    ),
    (
      'LEGACY_LOCKED',
      'Data awal sudah dikunci. Koreksi tunggakan lama sekarang lewat "Bebaskan / ubah" dengan persetujuan pengurus kedua.',
    ),
    (
      'LEGACY_DATA_EXISTS',
      'Masih ada tunggakan lama yang tercatat. Hapus dulu kalau memang tidak ada tunggakan.',
    ),
    (
      'LEGACY_MONTH_NOT_PAST',
      'Tunggakan lama hanya untuk bulan sebelum bulan mulai aplikasi.',
    ),
    (
      'PREPAID_MONTH_PAST',
      'Bayar di muka hanya untuk bulan mulai aplikasi atau sesudahnya.',
    ),
    (
      'INVALID_LEGACY_AMOUNT',
      'Nominal tunggakan lama harus lebih dari 0 dan masuk akal (maksimal Rp50 juta).',
    ),
    (
      'DUPLICATE_BILL_MONTH',
      'Bulan yang sama tercatat dua kali untuk rumah ini. Hapus salah satunya.',
    ),
    (
      'CUTOFF_CONFLICT',
      'Sudah ada pembayaran di bulan sebelum bulan mulai yang dipilih. Pilih bulan yang lebih awal.',
    ),
    (
      'CUTOFF_LOCKED',
      'Bulan mulai aplikasi tidak bisa diubah setelah data awal dikunci.',
    ),
    (
      'BILL_NOT_UNPAID',
      'Tagihan ini sudah dibayar atau sedang dicek. Muat ulang data.',
    ),
    (
      'BILL_ALREADY_PROCESSED',
      'Tagihan ini sudah diproses pengurus lain. Muat ulang data.',
    ),
    (
      'DISPUTE_ALREADY_PENDING',
      'Sanggahan untuk bulan ini sudah dikirim. Tunggu jawaban pengurus.',
    ),
    (
      'DISPUTE_WINDOW_CLOSED',
      'Masa sanggah data awal sudah lewat. Hubungi pengurus langsung.',
    ),
    (
      'NOT_LEGACY_BILL',
      'Hanya tunggakan lama (sebelum aplikasi) yang bisa disanggah atau diubah di sini.',
    ),
    ('EMPTY_IMPORT', 'Belum ada baris tunggakan yang bisa disimpan.'),
    (
      'IMPORT_TOO_LARGE',
      'Terlalu banyak baris sekali simpan. Pecah menjadi beberapa bagian.',
    ),
    (
      'INVALID_DEADLINE',
      'Batas sanggah warga tidak boleh tanggal yang sudah lewat.',
    ),
    ('INVALID_COMPLEX_NAME', 'Nama perumahan 3 sampai 80 huruf.'),
    (
      'HOUSE_HAS_COMMITTEE',
      'Rumah ini sudah dipakai pengurus lain. Satu rumah hanya boleh satu pengurus.',
    ),
    (
      'JOIN_REQUEST_CLOSED',
      'Permintaan ini sudah disetujui, ditolak, atau dibatalkan.',
    ),
    (
      'JOIN_REQUEST_EXPIRED',
      'Permintaan ini sudah lebih dari 24 jam. Kirim link undangan baru.',
    ),
  ];

  static String _withDebugDetail(String message, String raw) {
    if (!kDebugMode) return message;
    final clean = SensitiveRedactor.redact(raw, singleLine: true);
    final detail = clean.length <= 200 ? clean : '${clean.substring(0, 200)}…';
    return '$message\n[debug] $detail';
  }
}

@immutable
class RemoteCreatedComplex {
  const RemoteCreatedComplex({
    required this.complexId,
    required this.joinCode,
    required this.founderUserId,
    this.founderHouseId,
  });

  factory RemoteCreatedComplex.fromJson(Map<String, dynamic> json) {
    return switch (json) {
      {
        'complex_id': final String complexId,
        'join_code': final String joinCode,
        'founder_user_id': final String founderUserId,
      } =>
        RemoteCreatedComplex(
          complexId: complexId,
          joinCode: joinCode,
          founderUserId: founderUserId,
          founderHouseId: json['house_id'] as String?,
        ),
      _ => throw const FormatException(
        'Format respon create_complex tidak valid',
      ),
    };
  }

  final String complexId;
  final String joinCode;
  final String founderUserId;

  /// The ketua's own house (`create_complex_v2`, migration 0017).
  final String? founderHouseId;
}

/// Satu HP Pos di halaman HP Pos (D-07, `0071`).
@immutable
class RemotePosDevice {
  const RemotePosDevice({
    required this.id,
    required this.label,
    required this.isActive,
    this.pairedByName,
    this.pairedAtUtc,
    this.lastSeenAtUtc,
  });

  factory RemotePosDevice.fromJson(Map<String, dynamic> json) {
    DateTime? ts(Object? v) =>
        v is String ? DateTime.tryParse(v)?.toUtc() : null;
    return RemotePosDevice(
      id: json['id'] as String? ?? '',
      label: (json['label'] as String?)?.trim().isNotEmpty == true
          ? (json['label'] as String).trim()
          : 'HP Pos',
      isActive: json['is_active'] == true,
      pairedByName: json['paired_by_name'] as String?,
      pairedAtUtc: ts(json['paired_at']),
      lastSeenAtUtc: ts(json['last_seen_at']),
    );
  }

  final String id;
  final String label;
  final bool isActive;
  final String? pairedByName;
  final DateTime? pairedAtUtc;
  final DateTime? lastSeenAtUtc;
}

@immutable
class RemotePosPairingCode {
  const RemotePosPairingCode({required this.code, required this.expiresAtUtc});

  factory RemotePosPairingCode.fromJson(Map<String, dynamic> json) {
    return switch (json) {
      {'code': final String code, 'expires_at': final String expiresAt} =>
        RemotePosPairingCode(
          code: code,
          expiresAtUtc: DateTime.parse(expiresAt).toUtc(),
        ),
      _ => throw const FormatException(
        'Format respon create_pos_pairing_code tidak valid',
      ),
    };
  }

  final String code;
  final DateTime expiresAtUtc;
}

/// HP satpam yang membuka link dan menunggu konfirmasi pengurus (AB-14).
@immutable
class RemoteGuardLinkRequest {
  const RemoteGuardLinkRequest({
    required this.inviteId,
    required this.guardId,
    required this.guardName,
    this.email,
    this.requestedAtUtc,
  });

  factory RemoteGuardLinkRequest.fromJson(Map<String, dynamic> json) {
    final at = json['requested_at'];
    return RemoteGuardLinkRequest(
      inviteId: '${json['invite_id'] ?? ''}',
      guardId: '${json['guard_id'] ?? ''}',
      guardName: (json['guard_name'] as String?) ?? '',
      email: json['email'] as String?,
      requestedAtUtc: at is String ? DateTime.tryParse(at)?.toUtc() : null,
    );
  }

  final String inviteId;
  final String guardId;
  final String guardName;
  final String? email;
  final DateTime? requestedAtUtc;
}

/// Permintaan yang menunggu persetujuan pengurus lain (AB-26).
@immutable
class RemoteFinanceApproval {
  const RemoteFinanceApproval({
    required this.approvalId,
    required this.kind,
    required this.summary,
    required this.requestedByName,
    required this.canDecide,
    this.requestedAtUtc,
    this.unpaidIdr = 0,
  });

  factory RemoteFinanceApproval.fromJson(Map<String, dynamic> json) {
    final at = json['requested_at'];
    final unpaid = json['unpaid_idr'];
    return RemoteFinanceApproval(
      approvalId: '${json['approval_id'] ?? ''}',
      kind: (json['kind'] as String?) ?? '',
      summary: (json['summary'] as String?) ?? '',
      requestedByName: (json['requested_by_name'] as String?) ?? '',
      canDecide: json['can_decide'] == true,
      requestedAtUtc: at is String ? DateTime.tryParse(at)?.toUtc() : null,
      unpaidIdr: unpaid is num ? unpaid.toInt() : 0,
    );
  }

  final String approvalId;
  final String kind;
  final String summary;
  final String requestedByName;
  final bool canDecide;
  final DateTime? requestedAtUtc;
  final int unpaidIdr;

  bool get isHouseMerge => kind == 'merge_houses';
  bool get isReverseCommitteePayment => kind == 'reverse_committee_payment';
}

/// Hasil RPC `record_committee_payment` (`0126` / `CI-03`, `CI-09`).
@immutable
class RemoteCommitteePaymentResult {
  const RemoteCommitteePaymentResult({
    required this.paymentId,
    required this.status,
    required this.paymentChannel,
    required this.receiptNumber,
    required this.amountIdr,
    required this.allocatedIdr,
    required this.surplusIdr,
    required this.creditStatus,
    this.creditApprovalId,
    required this.bankAccountId,
    this.paidAtDateIso,
    this.billingMonthsIso = const <String>[],
  });

  factory RemoteCommitteePaymentResult.fromJson(Map<String, dynamic> json) {
    final rawMonths = json['billing_months'];
    return RemoteCommitteePaymentResult(
      paymentId: '${json['payment_id'] ?? ''}',
      status: (json['status'] as String?) ?? 'approved',
      paymentChannel:
          (json['payment_channel'] as String?) ?? 'committee_transfer',
      receiptNumber: (json['receipt_number'] as String?) ?? '',
      amountIdr: (json['amount_idr'] as num?)?.toInt() ?? 0,
      allocatedIdr: (json['allocated_idr'] as num?)?.toInt() ?? 0,
      surplusIdr: (json['surplus_idr'] as num?)?.toInt() ?? 0,
      creditStatus: (json['credit_status'] as String?) ?? 'none',
      creditApprovalId: json['credit_approval_id']?.toString(),
      bankAccountId: (json['bank_account_id'] as String?) ?? '',
      paidAtDateIso: json['paid_at_date']?.toString(),
      billingMonthsIso: rawMonths is List
          ? rawMonths.map((e) => e.toString()).toList()
          : const <String>[],
    );
  }

  final String paymentId;
  final String status;
  final String paymentChannel;
  final String receiptNumber;
  final int amountIdr;
  final int allocatedIdr;
  final int surplusIdr;
  final String creditStatus;
  final String? creditApprovalId;
  final String bankAccountId;
  final String? paidAtDateIso;
  final List<String> billingMonthsIso;

  bool get isCreditPendingApproval => creditStatus == 'pending_approval';
}

/// Hasil RPC `reverse_committee_payment` (`0126` / `CI-04`, `CI-09`).
@immutable
class RemoteReverseCommitteePaymentResult {
  const RemoteReverseCommitteePaymentResult({
    required this.success,
    required this.pendingApproval,
    this.approvalId,
    required this.paymentId,
    required this.status,
    required this.reversedAmountIdr,
  });

  factory RemoteReverseCommitteePaymentResult.fromJson(
    Map<String, dynamic> json,
  ) {
    return RemoteReverseCommitteePaymentResult(
      success: json['success'] == true,
      pendingApproval: json['pending_approval'] == true,
      approvalId: json['approval_id']?.toString(),
      paymentId: '${json['payment_id'] ?? ''}',
      status: (json['status'] as String?) ?? 'reversed',
      reversedAmountIdr: (json['reversed_amount_idr'] as num?)?.toInt() ?? 0,
    );
  }

  final bool success;
  final bool pendingApproval;
  final String? approvalId;
  final String paymentId;
  final String status;
  final int reversedAmountIdr;
}

/// Status QR pemasangan HP Pos di layar pengurus (AB-11).
@immutable
class RemotePosPairingStatus {
  const RemotePosPairingStatus({
    required this.status,
    this.posDeviceId,
    this.label,
    this.scannedAtUtc,
  });

  factory RemotePosPairingStatus.fromJson(Map<String, dynamic> json) {
    final scanned = json['scanned_at'];
    return RemotePosPairingStatus(
      status: json['status'] as String? ?? 'waiting',
      posDeviceId: json['pos_device_id'] as String?,
      label: json['label'] as String?,
      scannedAtUtc: scanned is String
          ? DateTime.tryParse(scanned)?.toUtc()
          : null,
    );
  }

  /// `waiting`, `scanned`, `approved`, `rejected` atau `expired`.
  final String status;
  final String? posDeviceId;
  final String? label;
  final DateTime? scannedAtUtc;

  bool get isScanned => status == 'scanned';
}

@immutable
class RemotePairedPosDevice {
  const RemotePairedPosDevice({
    required this.posDeviceId,
    required this.complexId,
    required this.complexName,
  });

  factory RemotePairedPosDevice.fromJson(Map<String, dynamic> json) {
    return switch (json) {
      {
        'pos_device_id': final String posDeviceId,
        'complex_id': final String complexId,
        'complex_name': final String complexName,
      } =>
        RemotePairedPosDevice(
          posDeviceId: posDeviceId,
          complexId: complexId,
          complexName: complexName,
        ),
      _ => throw const FormatException(
        'Format respon pair_pos_device tidak valid',
      ),
    };
  }

  final String posDeviceId;
  final String complexId;
  final String complexName;
}

@immutable
class RemoteGuardCheckInOutcome {
  const RemoteGuardCheckInOutcome({
    required this.ok,
    this.attendanceId,
    this.assignmentId,
    this.shiftLabel,
    this.errorCode,
    this.message,
    this.serverTime,
  });

  factory RemoteGuardCheckInOutcome.fromJson(Map<String, dynamic> json) {
    final ok = json['ok'] == true;
    return RemoteGuardCheckInOutcome(
      ok: ok,
      attendanceId: json['attendance_id'] as String?,
      assignmentId: json['assignment_id'] as String?,
      shiftLabel: json['shift_label'] as String?,
      errorCode: json['code'] as String?,
      message: json['message'] as String?,
      serverTime: DateTime.tryParse(json['server_time'] as String? ?? ''),
    );
  }

  final bool ok;
  final DateTime? serverTime;
  final String? attendanceId;
  final String? assignmentId;
  final String? shiftLabel;
  final String? errorCode;
  final String? message;
}

@immutable
class RemoteSystemCapacityMetrics {
  const RemoteSystemCapacityMetrics({
    required this.dbSizeBytes,
    required this.dbFreeLimitBytes,
    required this.complexCount,
    required this.activeUsersCount,
    required this.pendingNotifications,
    required this.patrolPhotosUnarchived,
  });

  factory RemoteSystemCapacityMetrics.fromJson(Map<String, dynamic> json) {
    return switch (json) {
      {
        'db_size_bytes': final num dbSize,
        'db_free_limit_bytes': final num dbLimit,
        'complex_count': final num complexes,
        'active_users_count': final num activeUsers,
        'pending_notifications': final num pendingNotifs,
        'patrol_photos_unarchived': final num unarchivedPhotos,
      } =>
        RemoteSystemCapacityMetrics(
          dbSizeBytes: dbSize.toInt(),
          dbFreeLimitBytes: dbLimit.toInt(),
          complexCount: complexes.toInt(),
          activeUsersCount: activeUsers.toInt(),
          pendingNotifications: pendingNotifs.toInt(),
          patrolPhotosUnarchived: unarchivedPhotos.toInt(),
        ),
      _ => throw const FormatException(
        'Format respon get_system_capacity_metrics tidak valid',
      ),
    };
  }

  final int dbSizeBytes;
  final int dbFreeLimitBytes;
  final int complexCount;
  final int activeUsersCount;
  final int pendingNotifications;
  final int patrolPhotosUnarchived;

  double get dbUsagePercent =>
      dbFreeLimitBytes <= 0 ? 0 : (dbSizeBytes / dbFreeLimitBytes) * 100.0;

  bool get isWarning80Percent => dbUsagePercent >= 80.0;
}

/// Typed gateway wrapping all Supabase RPCs from migrations `0005`–`0008`
/// (F4.2, F3.1–F3.2, F6.3, F10.11).
class SupabaseRpcGateway {
  const SupabaseRpcGateway(this._transport);

  final SupabaseRpcTransport _transport;

  Future<AppResult<RemoteCreatedComplex>> createComplex({
    required String complexName,
    required String founderName,
    String founderPhone = '',
    int securityFeeIdr = 100000,
    int cleaningFeeIdr = 100000,
  }) async {
    return _guard(() async {
      final res = await _transport.callRpc('create_complex', <String, dynamic>{
        'p_complex_name': complexName,
        'p_founder_name': founderName,
        'p_founder_phone': founderPhone,
        'p_security_fee_idr': securityFeeIdr,
        'p_cleaning_fee_idr': cleaningFeeIdr,
      });
      return RemoteCreatedComplex.fromJson(res);
    });
  }

  /// Langkah 1 (migration 0017): complex + the ketua's own house + the
  /// destination bank account + this month's bill, in one transaction.
  /// [clientOperationId] makes a resend return the same complex.
  Future<AppResult<RemoteCreatedComplex>> createComplexWithHouse({
    required String complexName,
    required String founderName,
    required String founderPhone,
    required String houseBlock,
    required String houseNumber,
    required bool houseRented,
    required String bankName,
    required String bankAccountNumber,
    required String bankAccountHolder,
    required int securityFeeIdr,
    required int cleaningFeeIdr,
    required String clientOperationId,
  }) async {
    return _guard(() async {
      final res = await _transport
          .callRpc('create_complex_v2', <String, dynamic>{
            'p_complex_name': complexName,
            'p_founder_name': founderName,
            'p_founder_phone': founderPhone,
            'p_house_block': houseBlock,
            'p_house_number': houseNumber,
            'p_house_status': houseRented ? 'rented' : 'occupied',
            'p_bank_name': bankName,
            'p_bank_account_number': bankAccountNumber,
            'p_bank_account_holder': bankAccountHolder,
            'p_security_fee_idr': securityFeeIdr,
            'p_cleaning_fee_idr': cleaningFeeIdr,
            'p_client_op_id': clientOperationId,
          });
      return RemoteCreatedComplex.fromJson(res);
    });
  }

  Future<AppResult<RemotePosPairingCode>> createPosPairingCode() {
    return _guard(() async {
      final res = await _transport.callRpc(
        'create_pos_pairing_code',
        const <String, dynamic>{},
      );
      return RemotePosPairingCode.fromJson(res);
    });
  }

  Future<AppResult<RemotePairedPosDevice>> pairPosDevice({
    required String code,
    required String deviceFingerprint,
    String label = 'HP Pos',
  }) {
    return _guard(() async {
      final res = await _transport.callRpc('pair_pos_device', <String, dynamic>{
        'p_code': code,
        'p_device_fingerprint': deviceFingerprint,
        'p_label': label,
      });
      return RemotePairedPosDevice.fromJson(res);
    });
  }

  /// AB-11: pengurus melihat apakah QR sudah dipindai HP baru.
  Future<AppResult<RemotePosPairingStatus>> posPairingCodeStatus(String code) {
    return _guard(() async {
      final res = await _transport.callRpc(
        'pos_pairing_code_status',
        <String, dynamic>{'p_code': code},
      );
      return RemotePosPairingStatus.fromJson(res);
    });
  }

  /// AB-11: pengurus menyetujui HP yang baru memindai QR.
  Future<AppResult<void>> approvePosDevice(String posDeviceId) {
    return _guard(() async {
      await _transport.callRpc('approve_pos_device', <String, dynamic>{
        'p_pos_device_id': posDeviceId,
      });
    });
  }

  /// AB-11: HP Pos menanyakan apakah sudah disetujui pengurus.
  /// Hasil: `waiting`, `approved`, `rejected`, `expired` atau `none`.
  Future<AppResult<String>> myPosPairingStatus() {
    return _guard(() async {
      final res = await _transport.callRpc(
        'my_pos_pairing_status',
        const <String, dynamic>{},
      );
      return res['value'] as String? ?? 'none';
    });
  }

  /// 0132: tiket selfie, diminta tepat sebelum kamera dibuka. Umur selfie
  /// dihitung dari jam server. `null` bila server belum mengenal tiket.
  Future<AppResult<CheckInSelfieTicket?>> beginCheckInSelfie(String guardId) {
    return _guard(() async {
      try {
        final res = await _transport.callRpc(
          'begin_check_in_selfie',
          <String, dynamic>{'p_guard_id': guardId},
        );
        // Pengurus mematikan pemeriksaan selfie: tidak ada tiket.
        if (res['ticket_id'] == null) return null;
        return CheckInSelfieTicket(
          id: res['ticket_id'] as String,
          guardId: guardId,
          issuedAtUtc: DateTime.parse(res['server_time'] as String).toUtc(),
        );
      } catch (err) {
        if (SupabaseErrorMapper.map(err).code != 'SERVER_NOT_UPDATED') rethrow;
        return null;
      }
    });
  }

  /// 0132: wajah tidak terbaca, satpam tetap memakai fotonya. Pengurus
  /// diminta memeriksa saat absennya diterima.
  Future<AppResult<void>> flagCheckInSelfie(String ticketId) {
    return _guard(() async {
      await _transport.callRpc('flag_check_in_selfie', <String, dynamic>{
        'p_ticket_id': ticketId,
      });
    });
  }

  Future<AppResult<RemoteGuardCheckInOutcome>> guardCheckIn({
    required String guardId,
    required String pin,
    required String selfieUrl,
    required double? lat,
    required double? lng,
    required String clientOperationId,
    double? accuracyMeters,
    bool? isMockLocation,
    String? locationError,
  }) {
    return _guard(() async {
      final params = <String, dynamic>{
        'p_guard_id': guardId,
        'p_pin': pin,
        'p_selfie_url': selfieUrl,
        'p_lat': lat,
        'p_lng': lng,
        'p_client_operation_id': clientOperationId,
      };
      Map<String, dynamic> res;
      try {
        res = await _transport.callRpc('guard_check_in', <String, dynamic>{
          ...params,
          'p_accuracy_meters': accuracyMeters,
          'p_is_mock': isMockLocation,
          'p_location_error': locationError,
        });
      } catch (err) {
        // Server sebelum 0131 belum mengenal titik absen: satpam tetap harus
        // bisa masuk shift. Server baru menolak panggilan ini bila titik aktif.
        if (SupabaseErrorMapper.map(err).code != 'SERVER_NOT_UPDATED') rethrow;
        res = await _transport.callRpc('guard_check_in', params);
      }
      final outcome = RemoteGuardCheckInOutcome.fromJson(res);
      if (!outcome.ok) {
        if (CheckInLocationResult.rejectionCodes.contains(outcome.errorCode)) {
          throw CheckInLocationException(CheckInLocationResult.fromJson(res));
        }
        throw AppException(
          code: outcome.errorCode ?? 'CHECK_IN_FAILED',
          message: outcome.message ?? 'Gagal masuk shift.',
        );
      }
      return outcome;
    });
  }

  /// 0131: aturan titik absen untuk layar satpam, sekaligus penilaian posisi
  /// bila [fix] atau [locationError] dikirim. Tidak mencatat absen.
  Future<AppResult<CheckInPointStatus>> checkInPointStatus({
    String? guardId,
    LocationFix? fix,
    String? locationError,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('check_in_point_status', <String, dynamic>{
            'p_guard_id': guardId,
            'p_lat': fix?.latitude,
            'p_lng': fix?.longitude,
            'p_accuracy_meters': fix?.accuracyMeters,
            'p_is_mock': fix?.isMocked,
            'p_location_error': locationError,
          });
      return CheckInPointStatus.fromJson(res);
    });
  }

  /// 0131: minta pengurus mengizinkan absen setelah percobaan [checkId].
  Future<AppResult<void>> requestCheckInPermit({
    required String checkId,
    required String reason,
  }) {
    return _guard(() async {
      await _transport.callRpc('request_check_in_permit', <String, dynamic>{
        'p_check_id': checkId,
        'p_reason': reason,
      });
    });
  }

  Future<AppResult<CheckInPointSettings>> listCheckInPoints() {
    return _guard(() async {
      final res = await _transport.callRpc(
        'list_check_in_points',
        const <String, dynamic>{},
      );
      return CheckInPointSettings.fromJson(res);
    });
  }

  /// Tombol nyala/mati aturan absen, supaya masalah GPS atau kamera tidak
  /// menghentikan absen.
  Future<AppResult<void>> setCheckInRule(
    CheckInRule rule, {
    required bool enabled,
  }) {
    return _guard(() async {
      await _transport.callRpc('set_check_in_rule', <String, dynamic>{
        'p_rule': rule.code,
        'p_enabled': enabled,
      });
    });
  }

  /// Menyimpan titik absen. Lokasi dari [fix] (tempat pengurus berdiri) atau
  /// dari titik patroli [checkpointId]; tanpa keduanya, titik lama hanya ganti
  /// nama atau jarak.
  Future<AppResult<void>> saveCheckInPoint({
    String? pointId,
    required String name,
    required int radiusMeters,
    LocationFix? fix,
    String? checkpointId,
  }) {
    return _guard(() async {
      await _transport.callRpc('save_check_in_point', <String, dynamic>{
        'p_point_id': pointId,
        'p_name': name,
        'p_radius_meters': radiusMeters,
        'p_latitude': fix?.latitude,
        'p_longitude': fix?.longitude,
        'p_accuracy_meters': fix?.accuracyMeters,
        'p_is_mock': fix?.isMocked,
        'p_checkpoint_id': checkpointId,
      });
    });
  }

  Future<AppResult<void>> deleteCheckInPoint(String pointId) {
    return _guard(() async {
      await _transport.callRpc('delete_check_in_point', <String, dynamic>{
        'p_point_id': pointId,
      });
    });
  }

  Future<AppResult<List<CheckInPermitRequest>>> listCheckInPermits() {
    return _guard(() async {
      final rows = await _transport.callRpcList(
        'list_check_in_permits',
        const <String, dynamic>{},
      );
      return rows.map(CheckInPermitRequest.fromJson).toList();
    });
  }

  Future<AppResult<void>> decideCheckInPermit(
    String permitId, {
    required bool approve,
  }) {
    return _guard(() async {
      await _transport.callRpc('decide_check_in_permit', <String, dynamic>{
        'p_permit_id': permitId,
        'p_approve': approve,
      });
    });
  }

  Future<AppResult<List<CheckInLocationLog>>> listCheckInLocations() {
    return _guard(() async {
      final rows = await _transport.callRpcList(
        'list_check_in_locations',
        const <String, dynamic>{},
      );
      return rows.map(CheckInLocationLog.fromJson).toList();
    });
  }

  Future<AppResult<List<RemoteComplexMembership>>> myComplexes() {
    return _guard(() async {
      final rows = await _transport.callRpcList(
        'my_complexes',
        const <String, dynamic>{},
      );
      return rows.map(RemoteComplexMembership.fromJson).toList();
    });
  }

  Future<AppResult<void>> switchActiveComplex(String complexId) {
    return _guard(() async {
      await _transport.callRpc('switch_active_complex', <String, dynamic>{
        'p_complex_id': complexId,
      });
    });
  }

  /// Committee invite (AB-01 / 0123): it lasts 10 minutes, works once, and
  /// the person who opens it becomes a committee member after approval.
  /// [targetPhone] is optional; when provided it pre-fills their phone.
  Future<AppResult<String>> createCommitteeInvite(
    String roleCode, {
    String? targetPhone,
  }) {
    return _guard(() async {
      final cleanPhone = targetPhone?.trim() ?? '';
      final res = await _transport
          .callRpc('create_committee_invite', <String, dynamic>{
            'p_role_code': roleCode,
            if (cleanPhone.isNotEmpty) 'p_target_phone': cleanPhone,
          });
      final value = res['value'] ?? res['code'];
      if (value is! String || value.isEmpty) {
        throw const FormatException(
          'Format respon create_committee_invite tidak valid',
        );
      }
      return value;
    });
  }

  /// Tahap 2.1: what a code opens and whether it is still valid.
  Future<AppResult<RemoteInvitePreview>> previewInvite(String code) {
    return _guard(() async {
      final res = await _transport.callRpc('preview_invite', <String, dynamic>{
        'p_code': code,
      });
      return RemoteInvitePreview.fromJson(res);
    });
  }

  Future<AppResult<List<RemoteInviteRow>>> listInvites() {
    return _guard(() async {
      final rows = await _transport.callRpcList(
        'list_invites',
        const <String, dynamic>{},
      );
      return rows.map(RemoteInviteRow.fromJson).toList();
    });
  }

  Future<AppResult<void>> revokeInvite(String code) {
    return _guard(() async {
      await _transport.callRpc('revoke_invite', <String, dynamic>{
        'p_code': code,
      });
    });
  }

  Future<AppResult<List<RemoteCommitteeMember>>> listCommitteeMembers() {
    return _guard(() async {
      final rows = await _transport.callRpcList(
        'list_committee_members',
        const <String, dynamic>{},
      );
      return rows.map(RemoteCommitteeMember.fromJson).toList();
    });
  }

  /// Stiker QR tiap titik patroli untuk dicetak pengurus (0098).
  Future<AppResult<List<CheckpointQrSticker>>> listCheckpointQrCodes() {
    return _guard(() async {
      final rows = await _transport.callRpcList(
        'list_checkpoint_qr_codes',
        const <String, dynamic>{},
      );
      return rows.map(CheckpointQrSticker.fromJson).toList();
    });
  }

  // ---------------------------------------------------------------------------
  // F-11: akses pengurus (0068)
  // ---------------------------------------------------------------------------

  /// Turns "pemeriksa kas ikut mengatur" on or off. Returns the stored value.
  Future<AppResult<bool>> setAuditorCanManage(bool enabled) {
    return _guard(() async {
      final res = await _transport.callRpc(
        'set_auditor_can_manage',
        <String, dynamic>{'p_enabled': enabled},
      );
      return res['value'] == true;
    });
  }

  /// Proposes stopping another pengurus' access. A second pengurus approves.
  Future<AppResult<String>> requestCommitteeRemoval({
    required String targetUserId,
    required String reason,
  }) {
    return _guard(() async {
      final res = await _transport.callRpc(
        'request_committee_removal',
        <String, dynamic>{'p_target_user_id': targetUserId, 'p_reason': reason},
      );
      return (res['value'] as String?) ?? '';
    });
  }

  Future<AppResult<void>> approveCommitteeRemoval(String requestId) {
    return _guard(() async {
      await _transport.callRpc('approve_committee_removal', <String, dynamic>{
        'p_request_id': requestId,
      });
    });
  }

  Future<AppResult<void>> cancelCommitteeRemoval(
    String requestId, {
    String? reason,
  }) {
    return _guard(() async {
      await _transport.callRpc('cancel_committee_removal', <String, dynamic>{
        'p_request_id': requestId,
        'p_reason': ?reason,
      });
    });
  }

  /// Ends the caller's own pengurus terms today. Refused when no other
  /// pengurus who can manage would be left.
  Future<AppResult<void>> resignFromCommittee({String? reason}) {
    return _guard(() async {
      await _transport.callRpc('resign_from_committee', <String, dynamic>{
        'p_reason': reason,
      });
    });
  }

  Future<AppResult<List<CommitteeRemovalRequest>>>
  listCommitteeRemovalRequests() {
    return _guard(() async {
      final rows = await _transport.callRpcList(
        'list_committee_removal_requests',
        const <String, dynamic>{},
      );
      return rows.map(CommitteeRemovalRequest.fromJson).toList();
    });
  }

  /// Tahap 2.5: a new committee member must link a house in the complex
  /// (decision 4). The house is approved by another committee member.
  Future<AppResult<RemoteAcceptedCommitteeInvite>> acceptCommitteeInviteV2({
    required String code,
    required String fullName,
    required String phone,
    required String houseBlock,
    required String houseNumber,
    required bool houseRented,
    String? memberType,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('accept_committee_invite_v2', <String, dynamic>{
            'p_code': code,
            'p_full_name': fullName,
            'p_phone': phone,
            'p_house_block': houseBlock,
            'p_house_number': houseNumber,
            'p_house_status': houseRented ? 'rented' : 'occupied',
            'p_member_type': ?memberType,
          });
      return RemoteAcceptedCommitteeInvite.fromJson(res);
    });
  }

  /// AB-01: people who opened a committee link and wait for approval.
  Future<AppResult<List<RemoteCommitteeJoinRequest>>>
  listCommitteeJoinRequests() {
    return _guard(() async {
      final rows = await _transport.callRpcList(
        'list_committee_join_requests',
        const <String, dynamic>{},
      );
      return rows.map(RemoteCommitteeJoinRequest.fromJson).toList();
    });
  }

  /// 0120: houses used by two or more active officers (read only). Officers
  /// who shared a house before 0118 are left as they were; the core
  /// committee sees them here and decides who stays.
  Future<AppResult<List<RemoteSharedCommitteeHouse>>>
  listSharedCommitteeHouses() {
    return _guard(() async {
      final rows = await _transport.callRpcList(
        'list_shared_committee_houses',
        const <String, dynamic>{},
      );
      return rows.map(RemoteSharedCommitteeHouse.fromJson).toList();
    });
  }

  /// AB-01: approve or reject one committee join request.
  Future<AppResult<void>> decideCommitteeJoinRequest(
    String requestId, {
    required bool approve,
  }) {
    return _guard(() async {
      await _transport.callRpc(
        'decide_committee_join_request',
        <String, dynamic>{'p_request_id': requestId, 'p_approve': approve},
      );
    });
  }

  /// 0118: the person who opened a committee link withdraws the request
  /// while it still waits for approval.
  Future<AppResult<void>> cancelMyCommitteeJoinRequest(String code) {
    return _guard(() async {
      await _transport.callRpc(
        'cancel_my_committee_join_request',
        <String, dynamic>{'p_code': code},
      );
    });
  }

  /// AB-14: makes a new 24-hour link for a guard's own phone; older unused
  /// links for that guard stop working.
  Future<AppResult<String>> renewGuardInvite(String guardId) {
    return _guard(() async {
      final res = await _transport.callRpc(
        'renew_guard_invite',
        <String, dynamic>{'p_guard_id': guardId},
      );
      final value = res['value'];
      if (value is String && value.isNotEmpty) return value;
      throw const FormatException(
        'Format respon renew_guard_invite tidak valid',
      );
    });
  }

  /// AB-14: guard phones that opened their link and wait for a committee
  /// member to confirm them.
  Future<AppResult<List<RemoteGuardLinkRequest>>> listGuardLinkRequests() {
    return _guard(() async {
      final rows = await _transport.callRpcList(
        'list_guard_link_requests',
        const <String, dynamic>{},
      );
      return rows.map(RemoteGuardLinkRequest.fromJson).toList();
    });
  }

  /// AB-14: confirms (or rejects) the phone that opened a guard link.
  Future<AppResult<void>> decideGuardLink(
    String inviteId, {
    required bool approve,
  }) {
    return _guard(() async {
      await _transport.callRpc('decide_guard_link', <String, dynamic>{
        'p_invite_id': inviteId,
        'p_approve': approve,
      });
    });
  }

  /// Tahap 3.3: patrol point saved on the server; GPS worse than 50 m is
  /// refused there.
  Future<AppResult<String>> upsertCheckpoint({
    String? checkpointId,
    required String name,
    required double latitude,
    required double longitude,
    required double accuracyMeters,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('upsert_checkpoint', <String, dynamic>{
            'p_checkpoint_id': checkpointId,
            'p_name': name,
            'p_latitude': latitude,
            'p_longitude': longitude,
            'p_accuracy_meters': accuracyMeters,
          });
      final value = res['value'] ?? res['id'];
      if (value is! String || value.isEmpty) {
        throw const FormatException(
          'Format respon upsert_checkpoint tidak valid',
        );
      }
      return value;
    });
  }

  Future<AppResult<void>> deactivateCheckpoint(String checkpointId) {
    return _guard(() async {
      await _transport.callRpc('deactivate_checkpoint', <String, dynamic>{
        'p_checkpoint_id': checkpointId,
      });
    });
  }

  /// Tahap 3.4: publishes schedule slots for one month. A partial list (one
  /// day) changes only those slots; started or past shifts are skipped.
  Future<AppResult<int>> publishShiftSchedule({
    required DateTime monthStart,
    required List<Map<String, dynamic>> assignments,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('publish_shift_schedule', <String, dynamic>{
            'p_month':
                '${monthStart.year.toString().padLeft(4, '0')}-'
                '${monthStart.month.toString().padLeft(2, '0')}-01',
            'p_assignments': assignments,
          });
      final saved = res['saved'];
      return saved is int ? saved : int.tryParse('$saved') ?? 0;
    });
  }

  /// 0032: monthly salary (permanent) and per-shift rate (reserve) of one
  /// guard, effective from this month.
  Future<AppResult<void>> setGuardRate({
    required String guardId,
    required int baseSalaryIdr,
    required int reserveShiftRateIdr,
  }) {
    return _guard(() async {
      await _transport.callRpc('set_guard_rate', <String, dynamic>{
        'p_guard_id': guardId,
        'p_base_salary_idr': baseSalaryIdr,
        'p_reserve_shift_rate_idr': reserveShiftRateIdr,
      });
    });
  }

  /// 0128: saves a guard's name, phone, phone mode, type and (optionally)
  /// pay on the server. Returns a new invite code when the guard moved to a
  /// personal phone and had no open invite, otherwise null.
  Future<AppResult<String?>> updateGuardProfile({
    required String guardId,
    required String fullName,
    required String phone,
    required String phoneMode,
    required String guardType,
    int? baseSalaryIdr,
    int? reserveShiftRateIdr,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('update_guard_profile', <String, dynamic>{
            'p_guard_id': guardId,
            'p_full_name': fullName,
            'p_phone': phone,
            'p_phone_mode': phoneMode,
            'p_guard_type': guardType,
            'p_base_salary_idr': ?baseSalaryIdr,
            'p_reserve_shift_rate_idr': ?reserveShiftRateIdr,
          });
      final code = res['invite_code'];
      return code is String && code.isNotEmpty ? code : null;
    });
  }

  /// 0128: deactivates ("sudah tidak bekerja") or reactivates a guard on the
  /// server. Returns how many future shifts were emptied for a stand-in.
  Future<AppResult<int>> setGuardActive({
    required String guardId,
    required bool active,
  }) {
    return _guard(() async {
      final res = await _transport.callRpc(
        'set_guard_active',
        <String, dynamic>{'p_guard_id': guardId, 'p_active': active},
      );
      return (res['released_shifts'] as num?)?.toInt() ?? 0;
    });
  }

  /// 0128: deletes a guard with no schedule or history from the server.
  Future<AppResult<void>> deleteGuard(String guardId) {
    return _guard(() async {
      await _transport.callRpc('delete_guard', <String, dynamic>{
        'p_guard_id': guardId,
      });
    });
  }

  /// 0032: puts another guard on one published shift (a stand-in), so that
  /// guard can check in for it.
  Future<AppResult<void>> assignShiftGuard({
    required String assignmentId,
    required String guardId,
  }) {
    return _guard(() async {
      await _transport.callRpc('assign_shift_guard', <String, dynamic>{
        'p_assignment_id': assignmentId,
        'p_guard_id': guardId,
      });
    });
  }

  /// 0032: ends the guard's open shift (fills `logout_at`).
  Future<AppResult<void>> guardEndShift(String guardId) {
    return _guard(() async {
      await _transport.callRpc('guard_end_shift', <String, dynamic>{
        'p_guard_id': guardId,
      });
    });
  }

  /// AB-27 (0106): checks the PIN of the guard on duty at this post phone
  /// before a cash advance, leave request or ending the shift. A correct PIN
  /// is good for one such action within 5 minutes.
  Future<AppResult<void>> confirmGuardPin({
    required String guardId,
    required String pin,
  }) {
    return _guard(() async {
      final res = await _transport.callRpc(
        'confirm_guard_pin',
        <String, dynamic>{'p_guard_id': guardId, 'p_pin': pin},
      );
      if (res['ok'] != true) {
        final code = res['code'];
        final message = res['message'];
        throw AppException(
          code: code is String ? code : 'INVALID_PIN',
          message: message is String && message.isNotEmpty
              ? message
              : 'PIN satpam tidak sesuai.',
        );
      }
    });
  }

  /// Number of guard shifts and their hours (0023). Returns the number of
  /// active shifts.
  Future<AppResult<int>> setShiftConfigs(List<ShiftConfig> plan) {
    return _guard(() async {
      final res = await _transport.callRpc(
        'set_shift_configs',
        <String, dynamic>{
          'p_shifts': plan.map((s) => s.toServerJson()).toList(),
        },
      );
      final v = res['value'];
      return v is int ? v : int.tryParse('$v') ?? plan.length;
    });
  }

  /// Tahap 4 + AB-02: saves a bank account. A new first account or a label
  /// change applies at once; changing the bank, number or holder of an
  /// existing account needs another executive's approval and takes effect
  /// 24 hours after approval.
  Future<AppResult<RemoteBankAccountChange>> upsertBankAccount({
    String? bankAccountId,
    required String bankName,
    required String accountNumber,
    required String holderName,
    String holderRoleLabel = 'Bendahara',
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('request_bank_account_change', <String, dynamic>{
            'p_bank_account_id': bankAccountId,
            'p_bank_name': bankName,
            'p_account_number': accountNumber,
            'p_holder_name': holderName,
            'p_holder_role_label': holderRoleLabel,
          });
      return RemoteBankAccountChange.fromJson(res);
    });
  }

  /// AB-02: open and recent bank account changes of the active complex.
  Future<AppResult<List<RemoteBankAccountChangeRow>>> listBankAccountChanges() {
    return _guard(() async {
      final rows = await _transport.callRpcList(
        'list_bank_account_changes',
        const <String, dynamic>{},
      );
      return rows.map(RemoteBankAccountChangeRow.fromJson).toList();
    });
  }

  /// AB-02: another executive approves or rejects a bank account change.
  Future<AppResult<void>> decideBankAccountChange({
    required String changeId,
    required bool approve,
    String? note,
  }) {
    return _guard(() async {
      await _transport.callRpc('decide_bank_account_change', <String, dynamic>{
        'p_change_id': changeId,
        'p_approve': approve,
        'p_note': note,
      });
    });
  }

  /// AB-02: cancels a bank account change before it takes effect.
  Future<AppResult<void>> cancelBankAccountChange(String changeId) {
    return _guard(() async {
      await _transport.callRpc('cancel_bank_account_change', <String, dynamic>{
        'p_change_id': changeId,
      });
    });
  }

  /// Fixes a house's block and number, and optionally its status (0027).
  Future<AppResult<Map<String, dynamic>>> updateHouseDetails({
    required String houseId,
    required String block,
    required String number,
    String? status,
    String? vacantFeeMode,
  }) {
    return _guard(
      () => _transport.callRpc('update_house_details', <String, dynamic>{
        'p_house_id': houseId,
        'p_block': block,
        'p_number': number,
        'p_status': status,
        // Hanya dikirim untuk rumah kosong.
        'p_vacant_fee_mode': ?vacantFeeMode,
      }),
    );
  }

  /// A committee member records or fixes their own house (0028). The
  /// result is `linked`, `updated`, or `pending` (waits for approval).
  Future<AppResult<Map<String, dynamic>>> setMyHouse({
    required String block,
    required String number,
    required bool rented,
    String? memberType,
  }) {
    return _guard(
      () => _transport.callRpc('set_my_house', <String, dynamic>{
        'p_block': block,
        'p_number': number,
        'p_status': rented ? 'rented' : 'occupied',
        'p_member_type': ?memberType,
      }),
    );
  }

  /// `set_fee_rate` (0031): new rate from [effectiveMonth] (next month or
  /// later). Unpaid bills from that month follow it; prepaid months get a
  /// separate difference bill.
  Future<AppResult<Map<String, dynamic>>> setFeeRate({
    required String componentId,
    required int amountIdr,
    required BillingMonth effectiveMonth,
  }) {
    return _guard(
      () => _transport.callRpc('set_fee_rate', <String, dynamic>{
        'p_component_id': componentId,
        'p_amount_idr': amountIdr,
        'p_effective_month': '${effectiveMonth.isoMonth}-01',
      }),
    );
  }

  /// `set_dues_period` (0031): extends how far ahead IPL bills are issued.
  Future<AppResult<Map<String, dynamic>>> setDuesPeriod({
    required String complexId,
    required BillingMonth untilMonth,
  }) {
    return _guard(
      () => _transport.callRpc('set_dues_period', <String, dynamic>{
        'p_complex_id': complexId,
        'p_until_month': '${untilMonth.isoMonth}-01',
      }),
    );
  }

  Future<AppResult<void>> deactivateBankAccount(String bankAccountId) {
    return _guard(() async {
      await _transport.callRpc('deactivate_bank_account', <String, dynamic>{
        'p_bank_account_id': bankAccountId,
      });
    });
  }

  Future<AppResult<String>> setOpeningBalance({
    required String bankAccountId,
    required int amountIdr,
    DateTime? balanceDate,
    bool isEstimated = false,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('set_opening_balance', <String, dynamic>{
            'p_bank_account_id': bankAccountId,
            'p_amount_idr': amountIdr,
            'p_balance_date': balanceDate == null
                ? null
                : '${balanceDate.year.toString().padLeft(4, '0')}-'
                      '${balanceDate.month.toString().padLeft(2, '0')}-'
                      '${balanceDate.day.toString().padLeft(2, '0')}',
            'p_is_estimated': isEstimated,
          });
      return _idFrom(res, 'set_opening_balance');
    });
  }

  Future<AppResult<String>> upsertComplexLink({
    String? linkId,
    required String category,
    required String title,
    required String targetValue,
    String? subtitle,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('upsert_complex_link', <String, dynamic>{
            'p_link_id': linkId,
            'p_category': category,
            'p_title': title,
            'p_target_value': targetValue,
            'p_subtitle': subtitle,
          });
      return _idFrom(res, 'upsert_complex_link');
    });
  }

  Future<AppResult<void>> deleteComplexLink(String linkId) {
    return _guard(() async {
      await _transport.callRpc('delete_complex_link', <String, dynamic>{
        'p_link_id': linkId,
      });
    });
  }

  Future<AppResult<void>> setSetupItemDismissed(
    String item, {
    bool dismissed = true,
  }) {
    return _guard(() async {
      await _transport.callRpc('set_setup_item_dismissed', <String, dynamic>{
        'p_item': item,
        'p_dismissed': dismissed,
      });
    });
  }

  Future<AppResult<void>> markResidentLinkShared() {
    return _guard(() async {
      await _transport.callRpc(
        'mark_resident_link_shared',
        const <String, dynamic>{},
      );
    });
  }

  Future<AppResult<Map<String, dynamic>>> getComplexReadiness() {
    return _guard(
      () => _transport.callRpc(
        'get_complex_readiness',
        const <String, dynamic>{},
      ),
    );
  }

  /// Some RPCs answer `{"error": CODE}` instead of raising, so a wrong code
  /// still counts toward the server's attempt limit (AB-03).
  static void _throwIfErrorPayload(Map<String, dynamic> res) {
    final error = res['error'];
    if (error is String && error.isNotEmpty) {
      throw Exception(error);
    }
  }

  static String _idFrom(Map<String, dynamic> res, String fn) {
    final value = res['value'] ?? res['id'];
    if (value is! String || value.isEmpty) {
      throw FormatException('Format respon $fn tidak valid');
    }
    return value;
  }

  /// Tahap 5.1/5.2: registration with house status; email comes from the
  /// Google account on the server.
  Future<AppResult<RemoteSubmittedRegistration>> submitRegistrationV2({
    required String joinCode,
    required String fullName,
    required String phone,
    required String block,
    required String number,
    required String memberType,
    required bool houseRented,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('submit_registration_v2', <String, dynamic>{
            'p_join_code': joinCode,
            'p_full_name': fullName,
            'p_phone': phone,
            'p_block': block,
            'p_number': number,
            'p_member_type': memberType,
            'p_house_status': houseRented ? 'rented' : 'occupied',
          });
      _throwIfErrorPayload(res);
      return RemoteSubmittedRegistration.fromJson(res);
    });
  }

  /// Tahap 5.4: "Ajukan ulang" after a rejection, in the active complex.
  Future<AppResult<RemoteSubmittedRegistration>> resubmitRegistration({
    required String fullName,
    required String phone,
    required String block,
    required String number,
    required String memberType,
    required bool houseRented,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('resubmit_registration', <String, dynamic>{
            'p_full_name': fullName,
            'p_phone': phone,
            'p_block': block,
            'p_number': number,
            'p_member_type': memberType,
            'p_house_status': houseRented ? 'rented' : 'occupied',
          });
      _throwIfErrorPayload(res);
      return RemoteSubmittedRegistration.fromJson(res);
    });
  }

  Future<AppResult<RemoteOnboardingState>> getMyOnboardingState() {
    return _guard(() async {
      final res = await _transport.callRpc(
        'get_my_onboarding_state',
        const <String, dynamic>{},
      );
      return RemoteOnboardingState.fromJson(res);
    });
  }

  /// KA-01: cancels a pending or rejected resident registration so the user
  /// can join or create a different complex cleanly.
  Future<AppResult<void>> cancelMyRegistration({
    required String registrationId,
  }) {
    return _guard(() async {
      await _transport.callRpc('cancel_my_registration', <String, dynamic>{
        'p_registration_id': registrationId,
      });
    });
  }

  /// Tahap 5.6: returns true when a new WhatsApp number was sent to the
  /// committee for approval instead of being saved right away.
  Future<AppResult<bool>> updateMyProfile({
    String? fullName,
    String? newPhone,
    String? emergencyName,
    String? emergencyPhone,
    bool? whatsappReminder,
    bool markComplete = true,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('update_my_profile', <String, dynamic>{
            'p_full_name': fullName,
            'p_new_phone': newPhone,
            'p_emergency_name': emergencyName,
            'p_emergency_phone': emergencyPhone,
            'p_whatsapp_reminder': whatsappReminder,
            'p_mark_complete': markComplete,
          });
      return res['phone_change_requested'] == true;
    });
  }

  /// 0125: pengurus pengelola mengubah nama perumahan. Returns the saved
  /// (tidied) name.
  Future<AppResult<String>> renameComplex(String name) {
    return _guard(() async {
      final res = await _transport.callRpc('rename_complex', <String, dynamic>{
        'p_name': name,
      });
      return (res['name'] as String?) ?? name.trim();
    });
  }

  Future<AppResult<void>> reviewPhoneChange({
    required String userId,
    required bool approve,
  }) {
    return _guard(() async {
      await _transport.callRpc('review_phone_change', <String, dynamic>{
        'p_user_id': userId,
        'p_approve': approve,
      });
    });
  }

  /// WhatsApp number changes waiting for the ketua or sekretaris (0024).
  Future<AppResult<List<RemotePhoneChangeRequest>>> listPhoneChangeRequests() {
    return _guard(() async {
      final rows = await _transport.callRpcList(
        'list_phone_change_requests',
        const <String, dynamic>{},
      );
      return rows.map(RemotePhoneChangeRequest.fromJson).toList();
    });
  }

  /// Tahap 6.3 (UC-10): new resident code; the old link stops working.
  Future<AppResult<String>> rotateJoinCode() {
    return _guard(() async {
      final res = await _transport.callRpc(
        'rotate_join_code',
        const <String, dynamic>{},
      );
      return _idFrom(res, 'rotate_join_code');
    });
  }

  Future<AppResult<RemoteAddedGuard>> addGuardQuick({
    required String fullName,
    String phone = '',
    String phoneMode = 'post_shared',
    String guardType = 'permanent',
    String? initialPin,
  }) {
    return _guard(() async {
      final cleanPin = initialPin?.trim();
      final res = await _transport.callRpc('add_guard_quick', <String, dynamic>{
        'p_full_name': fullName,
        'p_phone': phone,
        'p_phone_mode': phoneMode,
        'p_guard_type': guardType,
        if (cleanPin != null && cleanPin.isNotEmpty) 'p_initial_pin': cleanPin,
      });
      return RemoteAddedGuard.fromJson(res);
    });
  }

  /// TA-03: tambah satpam dan gajinya dalam satu transaksi. Kunci operasi
  /// yang sama mengembalikan satpam yang sama (tanpa PIN).
  Future<AppResult<RemoteAddedGuard>> addGuard({
    required String fullName,
    String phone = '',
    String phoneMode = 'post_shared',
    String guardType = 'permanent',
    String? initialPin,
    int? baseSalaryIdr,
    int? reserveShiftRateIdr,
    required String clientOperationId,
  }) {
    return _guard(() async {
      final cleanPin = initialPin?.trim();
      final res = await _transport.callRpc('add_guard', <String, dynamic>{
        'p_full_name': fullName,
        'p_phone': phone,
        'p_phone_mode': phoneMode,
        'p_guard_type': guardType,
        if (cleanPin != null && cleanPin.isNotEmpty) 'p_initial_pin': cleanPin,
        'p_base_salary_idr': ?baseSalaryIdr,
        'p_reserve_shift_rate_idr': ?reserveShiftRateIdr,
        'p_client_operation_id': clientOperationId,
      });
      return RemoteAddedGuard.fromJson(res);
    });
  }

  Future<AppResult<String>> acceptGuardInvite({
    required String code,
    required String newPin,
    required String deviceFingerprint,
  }) {
    return _guard(() async {
      final res = await _transport.callRpc(
        'accept_guard_invite',
        <String, dynamic>{
          'p_code': code,
          'p_new_pin': newPin,
          'p_device_fingerprint': deviceFingerprint,
        },
      );
      final value = res['value'] ?? res['guard_id'];
      if (value is! String || value.isEmpty) {
        throw const FormatException(
          'Format respon accept_guard_invite tidak valid',
        );
      }
      return value;
    });
  }

  Future<AppResult<String>> resetGuardPin(String guardId, {String? newPin}) {
    return _guard(() async {
      final cleanPin = newPin?.trim();
      final res = await _transport.callRpc('reset_guard_pin', <String, dynamic>{
        'p_guard_id': guardId,
        if (cleanPin != null && cleanPin.isNotEmpty) 'p_new_pin': cleanPin,
      });
      final value = res['value'] ?? res['new_pin'];
      if (value is! String || value.isEmpty) {
        throw const FormatException(
          'Format respon reset_guard_pin tidak valid',
        );
      }
      return value;
    });
  }

  Future<AppResult<String?>> approveRegistration({
    required String requestId,
    required bool approve,
    String? note,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('approve_registration', <String, dynamic>{
            'p_request_id': requestId,
            'p_approve': approve,
            if (note != null && note.trim().isNotEmpty) 'p_note': note.trim(),
          });
      // AB-09: pemilik ganda perlu pengurus kedua.
      _throwIfSentForApproval(res);
      final value = _resultMap(res)['house_id'] ?? res['value'];
      return value is String && value.isNotEmpty ? value : null;
    });
  }

  Future<AppResult<RemotePatrolPhotoReceipt>> submitPatrolPhotoIdempotent({
    required String clientOperationId,
    required String roundId,
    // Null for a "Keliling komplek" photo taken before any patrol point was
    // saved (patrol_photos.checkpoint_id is nullable since 0077).
    required String? checkpointId,
    required String guardId,
    required String photoUrl,
    required String photoSha256,
    required String photoDhash,
    required double latitude,
    required double longitude,
    required double gpsAccuracyMeters,
    required bool isMockLocation,
    required int deviceUptimeMs,
    required DateTime clientCapturedAtUtc,
    bool isOfflineQueued = false,
    String? assignmentId,
    int? roundNumber,
    // Isi QR titik patroli bila modul QR titik menyala (AB-28).
    String? qrToken,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('submit_patrol_photo_idempotent', <String, dynamic>{
            'p_client_operation_id': clientOperationId,
            'p_round_id': roundId,
            'p_checkpoint_id': checkpointId,
            'p_guard_id': guardId,
            'p_photo_url': photoUrl,
            'p_photo_sha256': photoSha256,
            'p_photo_dhash': photoDhash,
            'p_latitude': latitude,
            'p_longitude': longitude,
            'p_gps_accuracy_meters': gpsAccuracyMeters,
            'p_is_mock_location': isMockLocation,
            'p_device_uptime_ms': deviceUptimeMs,
            'p_client_captured_at': clientCapturedAtUtc.toIso8601String(),
            'p_is_offline_queued': isOfflineQueued,
            if (assignmentId != null && assignmentId.trim().isNotEmpty)
              'p_assignment_id': assignmentId.trim(),
            if (roundNumber != null && roundNumber > 0)
              'p_round_number': roundNumber,
            if (qrToken != null && qrToken.trim().isNotEmpty)
              'p_qr_token': qrToken.trim(),
          });
      return RemotePatrolPhotoReceipt.fromJson(res);
    });
  }

  /// Syncs queued offline gate/activity records (`extra_activity`, `guest_visit`,
  /// `logbook`) idempotently via `0012` RPC (`F4.9`).
  Future<AppResult<Map<String, dynamic>>> submitOfflineGateEventIdempotent({
    required String clientOperationId,
    required String eventType,
    required Map<String, dynamic> payload,
    required DateTime clientRecordedAtUtc,
  }) {
    return _guard(() async {
      return _transport
          .callRpc('submit_offline_gate_event_idempotent', <String, dynamic>{
            'p_client_operation_id': clientOperationId,
            'p_event_type': eventType,
            'p_payload': payload,
            'p_client_recorded_at': clientRecordedAtUtc.toIso8601String(),
          });
    });
  }

  Future<AppResult<RemotePaymentVerificationResult>> verifyPaymentIdempotent({
    required String paymentId,
    required bool approve,
    String? rejectionReason,
    String? overrideReason,
    String? clientOperationId,
  }) {
    return _guard(() async {
      final res = await _transport.callRpc(
        'verify_payment_idempotent',
        <String, dynamic>{
          'p_payment_id': paymentId,
          'p_approve': approve,
          if (rejectionReason != null && rejectionReason.trim().isNotEmpty)
            'p_rejection_reason': rejectionReason.trim(),
          if (overrideReason != null && overrideReason.trim().isNotEmpty)
            'p_override_reason': overrideReason.trim(),
          if (clientOperationId != null && clientOperationId.trim().isNotEmpty)
            'p_client_operation_id': clientOperationId.trim(),
        },
      );
      return RemotePaymentVerificationResult.fromJson(res);
    });
  }

  Future<AppResult<RemotePaymentVerificationResult>>
  creditOverpaymentWithoutBill({
    required String paymentId,
    String? clientOperationId,
  }) {
    return _guard(() async {
      final res = await _transport.callRpc(
        'credit_overpayment_without_bill',
        <String, dynamic>{
          'p_payment_id': paymentId,
          if (clientOperationId != null && clientOperationId.trim().isNotEmpty)
            'p_client_operation_id': clientOperationId.trim(),
        },
      );
      if (res['success'] is bool) {
        final success = res['success'] as bool;
        final credit = (res['credit_amount_idr'] as num?)?.toInt() ?? 0;
        final receipt = res['receipt_number'] as String? ?? '';
        return RemotePaymentVerificationResult(
          success: success,
          message:
              'Transfer Rp$credit disimpan sebagai saldo rumah (${receipt.isEmpty ? 'kuitansi diterbitkan' : receipt}).',
        );
      }
      throw const FormatException(
        'Format respon credit_overpayment_without_bill tidak valid',
      );
    });
  }

  Future<AppResult<void>> upsertPushToken({
    required String token,
    required String platform,
  }) {
    return _guard(() async {
      await _transport.callRpc('upsert_push_token', <String, dynamic>{
        'p_token': token,
        'p_platform': platform,
      });
    });
  }

  Future<AppResult<void>> deletePushToken(String token) {
    return _guard(() async {
      await _transport.callRpc('delete_push_token', <String, dynamic>{
        'p_token': token,
      });
    });
  }

  Future<AppResult<RemoteSystemCapacityMetrics>> getSystemCapacityMetrics() {
    return _guard(() async {
      final res = await _transport.callRpc(
        'get_system_capacity_metrics',
        const <String, dynamic>{},
      );
      return RemoteSystemCapacityMetrics.fromJson(res);
    });
  }

  /// Requests account deletion & PII anonymization while keeping complex
  /// financial audit history intact (Google Play & UU PDP — F10.8).
  Future<AppResult<void>> requestAccountDeletion() {
    return _guard(() async {
      await _transport.callRpc(
        'request_account_deletion',
        const <String, dynamic>{},
      );
    });
  }

  /// Lowest Android `versionCode` still allowed to run (`0145`); 0 = no limit.
  /// Callable before sign-in.
  Future<AppResult<int>> getMinAppBuild(String platform) {
    return _guard(() async {
      final res = await _transport.callRpc(
        'get_min_app_build',
        <String, dynamic>{'p_platform': platform},
      );
      return switch (res) {
        {'min_build': final num minBuild} => minBuild.toInt(),
        _ => throw const FormatException('get_min_app_build tidak valid'),
      };
    });
  }

  /// Persists lightweight client runtime errors to `client_errors` (`F10.10`).
  Future<AppResult<void>> logClientError({
    required String platform,
    required String appVersion,
    required String route,
    required String errorMessage,
    String? stackTrace,
  }) {
    return _guard(() async {
      await _transport.callRpc('log_client_error', <String, dynamic>{
        'p_platform': platform,
        'p_app_version': appVersion,
        'p_route': route,
        'p_error_message': errorMessage,
        if (stackTrace != null && stackTrace.isNotEmpty)
          'p_stack_trace': stackTrace,
      });
    });
  }

  /// Hydrates the authenticated user/POS profile & active complex context (`F4.3`–`F4.7`).
  Future<AppResult<RemoteSessionProfile>> getMySessionProfile() {
    return _guard(() async {
      final res = await _transport.callRpc(
        'get_my_session_profile',
        const <String, dynamic>{},
      );
      return RemoteSessionProfile.fromJson(res);
    });
  }

  /// Reports an unauthorized shift check-in ("Bukan saya") and locks the guard
  /// PIN immediately (`F3.7`).
  Future<AppResult<RemoteShiftHijackReport>> reportUnauthorizedShiftCheckIn({
    String? attendanceId,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('report_unauthorized_shift_checkin', <String, dynamic>{
            if (attendanceId != null && attendanceId.trim().isNotEmpty)
              'p_attendance_id': attendanceId.trim(),
          });
      return RemoteShiftHijackReport.fromJson(res);
    });
  }

  /// Offline-queue-safe, idempotent citizen payment submission (`F4.4` & `F4.9`).
  Future<AppResult<RemoteSubmittedPayment>> submitPaymentIdempotent({
    required String clientOperationId,
    required String houseId,
    required String bankAccountId,
    required List<String> billingMonthsIso,
    required int baseAmountIdr,
    required int uniqueCodeIdr,
    required int totalTransferIdr,
    String? proofUrl,
    String? proofSha256,
    String? proofDhash,
    String? bankReference,
    int? ocrAmountIdr,
    String? ocrDateIso,
    String? ocrStatusKeyword,
    DateTime? clientRecordedAtUtc,
    int? proofCheckScore,
    String? proofCheckVerdict,
    List<String>? proofCheckReasons,
  }) {
    return _guard(() async {
      final params = <String, dynamic>{
        'p_client_operation_id': clientOperationId,
        'p_house_id': houseId,
        'p_bank_account_id': bankAccountId,
        'p_billing_months': billingMonthsIso,
        'p_base_amount_idr': baseAmountIdr,
        'p_unique_code_idr': uniqueCodeIdr,
        'p_total_transfer_idr': totalTransferIdr,
        if (proofUrl != null && proofUrl.isNotEmpty) 'p_proof_url': proofUrl,
        if (proofSha256 != null && proofSha256.isNotEmpty)
          'p_proof_sha256': proofSha256,
        if (proofDhash != null && proofDhash.isNotEmpty)
          'p_proof_dhash': proofDhash,
        if (bankReference != null && bankReference.isNotEmpty)
          'p_bank_reference': bankReference,
        if (ocrDateIso != null && ocrDateIso.isNotEmpty)
          'p_ocr_date': ocrDateIso,
        if (ocrStatusKeyword != null && ocrStatusKeyword.isNotEmpty)
          'p_ocr_status_keyword': ocrStatusKeyword,
        if (clientRecordedAtUtc != null)
          'p_client_recorded_at': clientRecordedAtUtc.toIso8601String(),
        if (proofCheckVerdict != null && proofCheckVerdict.isNotEmpty)
          'p_proof_check_verdict': proofCheckVerdict,
        if (proofCheckReasons != null && proofCheckReasons.isNotEmpty)
          'p_proof_check_reasons': proofCheckReasons,
      };
      if (ocrAmountIdr != null) {
        params['p_ocr_amount_idr'] = ocrAmountIdr;
      }
      if (proofCheckScore != null) {
        params['p_proof_check_score'] = proofCheckScore;
      }
      final res = await _transport.callRpc('submit_payment_idempotent', params);
      return RemoteSubmittedPayment.fromJson(res);
    });
  }

  /// Resolves dedicated vs shared Supabase server metadata for a join code (`F5.8`).
  Future<AppResult<void>> attachPaymentProofs({
    required String paymentId,
    required List<({String path, String? sha256})> proofs,
  }) {
    return _guard(() async {
      await _transport.callRpc('attach_payment_proofs', <String, dynamic>{
        'p_payment_id': paymentId,
        'p_items': <Map<String, dynamic>>[
          for (final proof in proofs)
            <String, dynamic>{'path': proof.path, 'sha256': ?proof.sha256},
        ],
      });
    });
  }

  Future<AppResult<RemoteComplexDirectoryEntry>> lookupComplexServer(
    String joinCode,
  ) {
    return _guard(() async {
      final res = await _transport.callRpc(
        'lookup_complex_server',
        <String, dynamic>{'p_join_code': joinCode.trim().toUpperCase()},
      );
      return RemoteComplexDirectoryEntry.fromJson(res);
    });
  }

  /// HP Pos komplek untuk halaman HP Pos (D-07, `0071`).
  Future<AppResult<List<RemotePosDevice>>> listPosDevices() {
    return _guard(() async {
      final rows = await _transport.callRpcList(
        'list_pos_devices',
        const <String, dynamic>{},
      );
      return rows.map(RemotePosDevice.fromJson).toList();
    });
  }

  /// Ganti nama HP Pos (D-07, `0071`).
  Future<AppResult<void>> renamePosDevice({
    required String posDeviceId,
    required String label,
  }) {
    return _guard(() async {
      await _transport.callRpc('rename_pos_device', <String, dynamic>{
        'p_pos_device_id': posDeviceId,
        'p_label': label,
      });
    });
  }

  /// Heartbeat HP Pos; server menulis paling sering sekali per 10 menit.
  Future<AppResult<void>> touchPosDevice() {
    return _guard(() async {
      await _transport.callRpc('touch_pos_device', const <String, dynamic>{});
    });
  }

  /// Revokes a paired guard post device immediately (committee only — `0013`).
  Future<AppResult<void>> revokePosDevice(String posDeviceId) {
    return _guard(() async {
      await _transport.callRpc('revoke_pos_device', <String, dynamic>{
        'p_pos_device_id': posDeviceId,
      });
    });
  }

  /// Persists an urgent citizen emergency alert (fires `0009` push outbox trigger).
  static final Random _secureRandom = Random.secure();

  static String _newUuidV4() {
    final bytes = List<int>.generate(16, (_) => _secureRandom.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final h = bytes.map(hex).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  Future<AppResult<String>> triggerEmergencyAlert({
    required String houseId,
    required String incidentType,
    String? clientOperationId,
  }) {
    final opId = clientOperationId ?? _newUuidV4();
    return _guard(() async {
      final res = await _transport
          .callRpc('trigger_emergency_alert', <String, dynamic>{
            'p_house_id': houseId,
            'p_incident_type': incidentType,
            'p_client_operation_id': opId,
          });
      final alertId = res['alert_id'] ?? res['value'];
      if (alertId is! String || alertId.isEmpty) {
        throw const FormatException(
          'Format respon trigger_emergency_alert tidak valid',
        );
      }
      // AB-05: recorded, but not sounded after many presses. The resident
      // sees the direct call buttons instead.
      if (res['needs_confirmation'] == true) {
        throw Exception('EMERGENCY_NEEDS_CONFIRMATION');
      }
      return alertId;
    });
  }

  /// Marks an active emergency alert as `resolved` or `false_alarm_cancelled`.
  Future<AppResult<void>> resolveEmergencyAlert({
    required String alertId,
    required String status,
    String? resolutionNote,
  }) {
    return _guard(() async {
      await _transport.callRpc('resolve_emergency_alert', <String, dynamic>{
        'p_alert_id': alertId,
        'p_status': status,
        if (resolutionNote != null && resolutionNote.trim().isNotEmpty)
          'p_resolution_note': resolutionNote.trim(),
      });
    });
  }

  /// Publishes a complex announcement (fires `0009` push outbox trigger).
  /// AB-24: one with a link or long number may wait for a second pengurus.
  Future<AppResult<PublishedAnnouncement>> publishAnnouncement({
    required String title,
    required String body,
    bool isImportant = false,
    DateTime? eventAtWib,
    List<String> targetBlocks = const <String>[],
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('publish_announcement', <String, dynamic>{
            'p_title': title,
            'p_body': body,
            'p_is_important': isImportant,
            if (eventAtWib != null)
              'p_event_at': WibDateTime.wibToUtc(eventAtWib).toIso8601String(),
            if (targetBlocks.isNotEmpty) 'p_target_blocks': targetBlocks,
          });
      final id = res['announcement_id'] ?? res['value'];
      if (id is! String || id.isEmpty) {
        throw const FormatException(
          'Format respon publish_announcement tidak valid',
        );
      }
      return PublishedAnnouncement(
        id: id,
        needsApproval: res['needs_approval'] == true,
      );
    });
  }

  /// Changes an existing announcement. Quiet unless [notifyAgain].
  Future<AppResult<AnnouncementUpdateResult>> updateAnnouncement({
    required String announcementId,
    required String title,
    required String body,
    bool isImportant = false,
    DateTime? eventAtWib,
    List<String> targetBlocks = const <String>[],
    bool notifyAgain = false,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('update_announcement', <String, dynamic>{
            'p_announcement_id': announcementId,
            'p_title': title,
            'p_body': body,
            'p_is_important': isImportant,
            if (eventAtWib != null)
              'p_event_at': WibDateTime.wibToUtc(eventAtWib).toIso8601String(),
            if (targetBlocks.isNotEmpty) 'p_target_blocks': targetBlocks,
            'p_notify': notifyAgain,
          });
      return AnnouncementUpdateResult(
        needsApproval: res['needs_approval'] == true,
        pushSent: res['push_sent'] == true,
      );
    });
  }

  /// Removes an announcement for every resident.
  Future<AppResult<void>> deleteAnnouncement({required String announcementId}) {
    return _guard(() async {
      await _transport.callRpc('delete_announcement', <String, dynamic>{
        'p_announcement_id': announcementId,
      });
    });
  }

  /// Submits a resident complaint with server-enforced monthly anonymous cap.
  Future<AppResult<String>> submitComplaint({
    required String houseId,
    required String category,
    required String description,
    bool isAnonymous = false,
    String? locationLabel,
    String? beforePhotoUrl,
    String? clientOperationId,
  }) {
    final opId = clientOperationId ?? _newUuidV4();
    return _guard(() async {
      final res = await _transport
          .callRpc('submit_complaint', <String, dynamic>{
            'p_house_id': houseId,
            'p_category': category,
            'p_description': description,
            'p_is_anonymous': isAnonymous,
            if (locationLabel != null && locationLabel.trim().isNotEmpty)
              'p_location_label': locationLabel.trim(),
            if (beforePhotoUrl != null && beforePhotoUrl.trim().isNotEmpty)
              'p_before_photo_url': beforePhotoUrl.trim(),
            'p_client_operation_id': opId,
          });
      final id = res['complaint_id'] ?? res['value'];
      if (id is! String || id.isEmpty) {
        throw const FormatException(
          'Format respon submit_complaint tidak valid',
        );
      }
      return id;
    });
  }

  /// Records a committee cash expense idempotently & updates account balance.
  Future<AppResult<String>> recordExpenseIdempotent({
    required String clientOperationId,
    required String bankAccountId,
    required String category,
    required int amountIdr,
    required String description,
    required String txDateIso,
    String? proofUrl,
    String? linkedComponentId,
  }) {
    return _guard(() async {
      final res = await _transport.callRpc(
        'record_expense_idempotent',
        <String, dynamic>{
          'p_client_operation_id': clientOperationId,
          'p_bank_account_id': bankAccountId,
          'p_category': category,
          'p_amount_idr': amountIdr,
          'p_description': description,
          'p_tx_date': txDateIso,
          if (proofUrl != null && proofUrl.trim().isNotEmpty)
            'p_proof_url': proofUrl.trim(),
          if (linkedComponentId != null && linkedComponentId.trim().isNotEmpty)
            'p_linked_component_id': linkedComponentId.trim(),
        },
      );
      final id = res['transaction_id'] ?? res['value'];
      if (id is! String || id.isEmpty) {
        throw const FormatException(
          'Format respon record_expense_idempotent tidak valid',
        );
      }
      return id;
    });
  }

  /// Sets or clears a guard's face photo URL.
  Future<AppResult<void>> setGuardPhoto({
    required String guardId,
    String? photoUrl,
  }) {
    return _guard(() async {
      await _transport.callRpc('set_guard_photo', <String, dynamic>{
        'p_guard_id': guardId,
        'p_photo_url': photoUrl,
      });
    });
  }

  /// Assigns a resident complaint to a guard.
  Future<AppResult<void>> assignComplaint({
    required String complaintId,
    required String guardId,
    String? note,
  }) {
    return _guard(() async {
      await _transport.callRpc('assign_complaint', <String, dynamic>{
        'p_complaint_id': complaintId,
        'p_guard_id': guardId,
        'p_note': note,
      });
    });
  }

  /// Resolves a complaint by guard with required after photo URL.
  Future<AppResult<void>> resolveComplaint({
    required String complaintId,
    required String afterPhotoUrl,
    String? note,
  }) {
    return _guard(() async {
      await _transport.callRpc('resolve_complaint', <String, dynamic>{
        'p_complaint_id': complaintId,
        'p_after_photo_url': afterPhotoUrl,
        'p_note': note,
      });
    });
  }

  /// Reopens a complaint.
  Future<AppResult<void>> reopenComplaint({
    required String complaintId,
    String? reason,
  }) {
    return _guard(() async {
      await _transport.callRpc('reopen_complaint', <String, dynamic>{
        'p_complaint_id': complaintId,
        'p_reason': reason,
      });
    });
  }

  /// 0134: menampilkan foto keluhan ke warga, atau menolaknya.
  Future<AppResult<void>> moderateComplaintPhoto({
    required String complaintId,
    required bool approve,
  }) {
    return _guard(() async {
      await _transport.callRpc('moderate_complaint_photo', <String, dynamic>{
        'p_complaint_id': complaintId,
        'p_approve': approve,
      });
    });
  }

  /// 0134: melaporkan keluhan, pengirimnya, atau pengumuman ke pengurus.
  Future<AppResult<void>> submitContentReport({
    required ContentReportTarget target,
    required String targetId,
    required ContentReportReason reason,
    String note = '',
  }) {
    return _guard(() async {
      await _transport.callRpc('submit_content_report', <String, dynamic>{
        'p_target_type': target.serverCode,
        'p_target_id': targetId,
        'p_reason': reason.serverCode,
        'p_note': note,
      });
    });
  }

  Future<AppResult<List<ContentReport>>> listContentReports() {
    return _guard(() async {
      final rows = await _transport.callRpcList(
        'list_content_reports',
        const <String, dynamic>{},
      );
      return rows.map(ContentReport.fromJson).toList();
    });
  }

  Future<AppResult<void>> decideContentReport({
    required String reportId,
    required bool remove,
  }) {
    return _guard(() async {
      await _transport.callRpc('decide_content_report', <String, dynamic>{
        'p_report_id': reportId,
        'p_remove': remove,
      });
    });
  }

  /// Menampilkan lagi keluhan yang disembunyikan (0134).
  Future<AppResult<void>> restoreComplaint(String complaintId) {
    return _guard(() async {
      await _transport.callRpc('restore_complaint', <String, dynamic>{
        'p_complaint_id': complaintId,
      });
    });
  }

  Future<AppResult<void>> blockComplaintAuthor(String complaintId) {
    return _guard(() async {
      await _transport.callRpc('block_complaint_author', <String, dynamic>{
        'p_complaint_id': complaintId,
      });
    });
  }

  Future<AppResult<void>> unblockUser(String userId) {
    return _guard(() async {
      await _transport.callRpc('unblock_user', <String, dynamic>{
        'p_user_id': userId,
      });
    });
  }

  Future<AppResult<void>> acceptTerms(String version) {
    return _guard(() async {
      await _transport.callRpc('accept_terms', <String, dynamic>{
        'p_version': version,
      });
    });
  }

  Future<AppResult<ContentSafetyState>> getMyContentSafety() {
    return _guard(() async {
      final res = await _transport.callRpc(
        'get_my_content_safety',
        const <String, dynamic>{},
      );
      return ContentSafetyState.fromJson(res);
    });
  }

  /// Submits an extra activity performed by guard with evidence photos.
  Future<AppResult<String>> submitExtraActivityIdempotent({
    required String clientOperationId,
    required String guardId,
    required String activityType,
    required String notes,
    required String beforePhotoUrl,
    required String afterPhotoUrl,
    DateTime? clientCapturedAt,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('submit_extra_activity_idempotent', <String, dynamic>{
            'p_client_operation_id': clientOperationId,
            'p_guard_id': guardId,
            'p_activity_type': activityType,
            'p_notes': notes,
            'p_before_photo_url': beforePhotoUrl,
            'p_after_photo_url': afterPhotoUrl,
            if (clientCapturedAt != null)
              'p_client_captured_at': clientCapturedAt.toIso8601String(),
          });
      final id = res['activity_id'] ?? res['value'];
      if (id is! String || id.isEmpty) {
        throw const FormatException(
          'Format respon submit_extra_activity_idempotent tidak valid',
        );
      }
      return id;
    });
  }

  /// Decides an extra activity (approve/reject).
  Future<AppResult<void>> decideExtraActivity({
    required String activityId,
    required bool approve,
    String? note,
  }) {
    return _guard(() async {
      await _transport.callRpc('decide_extra_activity', <String, dynamic>{
        'p_id': activityId,
        'p_approve': approve,
        'p_note': note,
      });
    });
  }

  /// Fetches guard schedule analytics rows for a given month.
  Future<AppResult<List<GuardShiftAnalyticsRow>>> guardScheduleAnalytics(
    DateTime month,
  ) {
    return _guard(() async {
      final monthIso =
          '${month.year.toString().padLeft(4, '0')}-'
          '${month.month.toString().padLeft(2, '0')}-01';
      final rows = await _transport.callRpcList(
        'guard_schedule_analytics',
        <String, dynamic>{'p_month': monthIso},
      );
      return rows.map(GuardShiftAnalyticsRow.fromJson).toList();
    });
  }

  /// Registers a vehicle for a house (`0041_vehicles_rpcs.sql`).
  Future<AppResult<String>> addVehicle({
    required String houseId,
    required String plateNumber,
    required String vehicleType,
    required String label,
  }) {
    return _guard(() async {
      final res = await _transport.callRpc('add_vehicle', <String, dynamic>{
        'p_house_id': houseId,
        'p_plate_number': plateNumber,
        'p_vehicle_type': vehicleType,
        'p_label': label,
      });
      final id = res['value'];
      if (id is! String || id.isEmpty) {
        throw const FormatException('Format respon add_vehicle tidak valid');
      }
      return id;
    });
  }

  /// Removes a registered vehicle (`0041_vehicles_rpcs.sql`).
  Future<AppResult<void>> removeVehicle({required String vehicleId}) {
    return _guard(() async {
      await _transport.callRpc('remove_vehicle', <String, dynamic>{
        'p_vehicle_id': vehicleId,
      });
    });
  }

  /// Registers a tenant invitation by the house owner (`0042`).
  Future<AppResult<String>> registerTenant({
    required String houseId,
    required String tenantName,
    required String tenantPhone,
    required DateTime leaseEndDateWib,
    String? tenantEmail,
  }) {
    return _guard(() async {
      final dateIso =
          '${leaseEndDateWib.year.toString().padLeft(4, '0')}-'
          '${leaseEndDateWib.month.toString().padLeft(2, '0')}-'
          '${leaseEndDateWib.day.toString().padLeft(2, '0')}';
      final res = await _transport.callRpc('register_tenant', <String, dynamic>{
        'p_house_id': houseId,
        'p_tenant_name': tenantName,
        'p_tenant_phone': tenantPhone,
        'p_lease_end_date': dateIso,
        if (tenantEmail != null && tenantEmail.isNotEmpty)
          'p_tenant_email': tenantEmail,
      });
      final id = res['value'];
      if (id is! String || id.isEmpty) {
        throw const FormatException(
          'Format respon register_tenant tidak valid',
        );
      }
      return id;
    });
  }

  /// Updates house occupancy status (`0042`).
  Future<AppResult<void>> updateHouseStatus({
    required String houseId,
    required String status,
    String? vacantFeeMode,
    bool? heirProcess,
    String? agreementNote,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('update_house_status', <String, dynamic>{
            'p_house_id': houseId,
            'p_status': status,
            'p_vacant_fee_mode': ?vacantFeeMode,
            'p_heir_process': ?heirProcess,
            'p_agreement_note': ?agreementNote,
          });
      _throwIfSentForApproval(res);
    });
  }

  /// Takes a resident out of a house (`0142`). True when the person still has
  /// access to the complex through another house or a role.
  Future<AppResult<bool>> removeHouseMember({
    required String houseId,
    required String userId,
    required String reason,
  }) {
    return _guard(() async {
      final res = await _transport.callRpc(
        'remove_house_member',
        <String, dynamic>{
          'p_house_id': houseId,
          'p_user_id': userId,
          'p_reason': reason,
        },
      );
      return _resultMap(res)['keeps_access'] == true;
    });
  }

  /// Merges a child house into a target house (`0042`).
  Future<AppResult<void>> mergeHouses({
    required String childHouseId,
    required String targetHouseId,
  }) {
    return _guard(() async {
      final res = await _transport.callRpc('merge_houses', <String, dynamic>{
        'p_child_house_id': childHouseId,
        'p_target_house_id': targetHouseId,
      });
      _throwIfSentForApproval(res);
    });
  }

  /// Bulk-imports houses from Excel/CSV (`0042`).
  Future<AppResult<int>> importHouses(List<Map<String, dynamic>> rows) {
    return _guard(() async {
      final res = await _transport.callRpc('import_houses', <String, dynamic>{
        'p_rows': rows,
      });
      final val = res['value'];
      return val is num ? val.toInt() : 0;
    });
  }

  /// Marks a guard's monthly payroll as paid (`0043`).
  Future<AppResult<String>> recordPayrollPaid({
    required String guardId,
    required DateTime month,
    required int netPayIdr,
    int baseSalaryIdr = 0,
    double scheduledShifts = 0,
    double attendedShifts = 0,
    int bonusIdr = 0,
    int patrolDeductionIdr = 0,
    int cashAdvanceDeductionIdr = 0,
  }) {
    return _guard(() async {
      final monthIso =
          '${month.year.toString().padLeft(4, '0')}-'
          '${month.month.toString().padLeft(2, '0')}-01';
      final res = await _transport
          .callRpc('record_payroll_paid', <String, dynamic>{
            'p_guard_id': guardId,
            'p_month': monthIso,
            'p_net_pay_idr': netPayIdr,
            'p_base_salary_idr': baseSalaryIdr,
            'p_scheduled_shifts': scheduledShifts,
            'p_attended_shifts': attendedShifts,
            'p_bonus_idr': bonusIdr,
            'p_patrol_deduction_idr': patrolDeductionIdr,
            'p_cash_advance_deduction_idr': cashAdvanceDeductionIdr,
          });
      final id = res['value'];
      return id is String ? id : '';
    });
  }

  /// Requests a guard cash advance (`0043`).
  Future<AppResult<String>> requestCashAdvance({
    required String guardId,
    required int amountIdr,
    required String reason,
    String? clientOperationId,
  }) {
    final opId = clientOperationId ?? _newUuidV4();
    return _guard(() async {
      final res = await _transport
          .callRpc('request_cash_advance', <String, dynamic>{
            'p_guard_id': guardId,
            'p_amount_idr': amountIdr,
            'p_reason': reason,
            'p_client_operation_id': opId,
          });
      final id = res['value'];
      return id is String ? id : '';
    });
  }

  /// Approves a pending cash advance (`0043`).
  Future<AppResult<void>> approveCashAdvance({required String cashAdvanceId}) {
    return _guard(() async {
      await _transport.callRpc('approve_cash_advance', <String, dynamic>{
        'p_cash_advance_id': cashAdvanceId,
      });
    });
  }

  /// Rejects a pending cash advance (`0129`).
  Future<AppResult<void>> rejectCashAdvance({
    required String cashAdvanceId,
    required String reason,
  }) {
    return _guard(() async {
      await _transport.callRpc('reject_cash_advance', <String, dynamic>{
        'p_cash_advance_id': cashAdvanceId,
        'p_reason': reason,
      });
    });
  }

  /// Requests leave or shift swap (`0043`).
  Future<AppResult<String>> requestLeaveOrSwap({
    required String guardId,
    required String assignmentId,
    required String requestType,
    required String reason,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('request_leave_or_swap', <String, dynamic>{
            'p_guard_id': guardId,
            'p_assignment_id': assignmentId,
            'p_request_type': requestType,
            'p_reason': reason,
          });
      final id = res['value'];
      return id is String ? id : '';
    });
  }

  /// Claims an open shift offer atomically (`0043`).
  Future<AppResult<void>> claimShiftOffer({
    required String offerId,
    required String guardId,
  }) {
    return _guard(() async {
      await _transport.callRpc('claim_shift_offer_v2', <String, dynamic>{
        'p_offer_id': offerId,
        'p_guard_id': guardId,
      });
    });
  }

  /// Approves a claimed shift offer (`0043`).
  Future<AppResult<void>> approveShiftOffer({required String offerId}) {
    return _guard(() async {
      await _transport.callRpc('approve_shift_offer', <String, dynamic>{
        'p_offer_id': offerId,
      });
    });
  }

  /// Submits resident ratings for eligible guards (`0043`).
  Future<AppResult<int>> submitGuardRatings({
    required DateTime month,
    required List<Map<String, dynamic>> ratings,
  }) {
    return _guard(() async {
      final monthIso =
          '${month.year.toString().padLeft(4, '0')}-'
          '${month.month.toString().padLeft(2, '0')}-01';
      final res = await _transport.callRpc(
        'submit_guard_ratings',
        <String, dynamic>{'p_month': monthIso, 'p_ratings': ratings},
      );
      final val = res['value'];
      return val is num ? val.toInt() : 0;
    });
  }

  /// Updates coordinator rating for a guard (`0043`).
  Future<AppResult<void>> updateCoordinatorRating({
    required String guardId,
    required DateTime month,
    required double stars,
  }) {
    return _guard(() async {
      final monthIso =
          '${month.year.toString().padLeft(4, '0')}-'
          '${month.month.toString().padLeft(2, '0')}-01';
      await _transport.callRpc('update_coordinator_rating', <String, dynamic>{
        'p_guard_id': guardId,
        'p_month': monthIso,
        'p_stars': stars,
      });
    });
  }

  /// Locks monthly guard ratings (`0043`).
  Future<AppResult<void>> lockMonthlyGuardRatings({required DateTime month}) {
    return _guard(() async {
      final monthIso =
          '${month.year.toString().padLeft(4, '0')}-'
          '${month.month.toString().padLeft(2, '0')}-01';
      await _transport.callRpc('lock_monthly_guard_ratings', <String, dynamic>{
        'p_month': monthIso,
      });
    });
  }

  /// Records a cash payment by committee (`0044`/`0064`).
  Future<AppResult<String>> recordCashPayment({
    required String houseId,
    required DateTime month,
    int? amountIdr,
    DateTime? paidAtDate,
    String? receiverLabel,
    String? notes,
    String? clientOperationId,
  }) {
    final opId = clientOperationId ?? _newUuidV4();
    return _guard(() async {
      final monthIso =
          '${month.year.toString().padLeft(4, '0')}-'
          '${month.month.toString().padLeft(2, '0')}-01';
      final paidIso = paidAtDate == null
          ? null
          : '${paidAtDate.year.toString().padLeft(4, '0')}-'
                '${paidAtDate.month.toString().padLeft(2, '0')}-'
                '${paidAtDate.day.toString().padLeft(2, '0')}';
      final res = await _transport.callRpc(
        'record_cash_payment',
        <String, dynamic>{
          'p_house_id': houseId,
          'p_month': monthIso,
          'p_amount_idr': ?amountIdr,
          'p_paid_at_date': ?paidIso,
          if (receiverLabel != null && receiverLabel.trim().isNotEmpty)
            'p_receiver_label': receiverLabel.trim(),
          if (notes != null && notes.trim().isNotEmpty) 'p_notes': notes.trim(),
          'p_client_operation_id': opId,
        },
      );
      final val = res['value'];
      return val is String ? val : '';
    });
  }

  /// Reverses a cash payment within 24 hours (`0064`).
  Future<AppResult<void>> reverseCashPayment({
    required String paymentId,
    required String reason,
    String? clientOperationId,
  }) {
    final opId = clientOperationId ?? _newUuidV4();
    return _guard(() async {
      await _transport.callRpc('reverse_cash_payment', <String, dynamic>{
        'p_payment_id': paymentId,
        'p_reason': reason.trim(),
        'p_client_operation_id': opId,
      });
    });
  }

  /// Records a resident payment (WhatsApp bank transfer or cash) directly by
  /// executive committee (`0126` / `CI-03`, `CI-09`).
  Future<AppResult<RemoteCommitteePaymentResult>> recordCommitteePayment({
    required String houseId,
    required List<DateTime> billingMonths,
    required String paymentMethod,
    String? bankAccountId,
    int? amountIdr,
    DateTime? paidAtDate,
    String? proofUrl,
    String? proofSha256,
    String? proofDhash,
    String? bankReference,
    String? senderName,
    String? receiverLabel,
    String? notes,
    String? clientOperationId,
  }) {
    final opId = clientOperationId ?? _newUuidV4();
    return _guard(() async {
      final monthsIso = billingMonths
          .map(
            (m) =>
                '${m.year.toString().padLeft(4, '0')}-'
                '${m.month.toString().padLeft(2, '0')}-01',
          )
          .toList();
      final paidIso = paidAtDate == null
          ? null
          : '${paidAtDate.year.toString().padLeft(4, '0')}-'
                '${paidAtDate.month.toString().padLeft(2, '0')}-'
                '${paidAtDate.day.toString().padLeft(2, '0')}';
      final cleanProofUrl = proofUrl?.trim();
      final cleanSha256 = proofSha256?.trim();
      final cleanDhash = proofDhash?.trim();
      final cleanRef = bankReference?.trim();
      final cleanSender = senderName?.trim();
      final cleanReceiver = receiverLabel?.trim();
      final cleanNotes = notes?.trim();
      final res = await _transport
          .callRpc('record_committee_payment', <String, dynamic>{
            'p_house_id': houseId,
            'p_billing_months': monthsIso,
            'p_payment_method': paymentMethod.trim().toLowerCase(),
            if (bankAccountId != null && bankAccountId.trim().isNotEmpty)
              'p_bank_account_id': bankAccountId.trim(),
            'p_amount_idr': ?amountIdr,
            'p_paid_at_date': ?paidIso,
            if (cleanProofUrl != null && cleanProofUrl.isNotEmpty)
              'p_proof_url': cleanProofUrl,
            if (cleanSha256 != null && cleanSha256.isNotEmpty)
              'p_proof_sha256': cleanSha256,
            if (cleanDhash != null && cleanDhash.isNotEmpty)
              'p_proof_dhash': cleanDhash,
            if (cleanRef != null && cleanRef.isNotEmpty)
              'p_bank_reference': cleanRef,
            if (cleanSender != null && cleanSender.isNotEmpty)
              'p_sender_name': cleanSender,
            if (cleanReceiver != null && cleanReceiver.isNotEmpty)
              'p_receiver_label': cleanReceiver,
            if (cleanNotes != null && cleanNotes.isNotEmpty)
              'p_notes': cleanNotes,
            'p_client_operation_id': opId,
          });
      return RemoteCommitteePaymentResult.fromJson(res);
    });
  }

  /// Reverses a committee-recorded payment directly within 24 hours, or queues
  /// an `AB-26` second-officer approval after 24 hours (`0126` / `CI-04`, `CI-09`).
  Future<AppResult<RemoteReverseCommitteePaymentResult>>
  reverseCommitteePayment({
    required String paymentId,
    required String reason,
    String? clientOperationId,
  }) {
    final opId = clientOperationId ?? _newUuidV4();
    return _guard(() async {
      final res = await _transport
          .callRpc('reverse_committee_payment', <String, dynamic>{
            'p_payment_id': paymentId,
            'p_reason': reason.trim(),
            'p_client_operation_id': opId,
          });
      return RemoteReverseCommitteePaymentResult.fromJson(res);
    });
  }

  /// Records other income transaction (`0044`).
  Future<AppResult<String>> recordOtherIncome({
    required String bankAccountId,
    required String category,
    required int amountIdr,
    required String description,
    String? clientOperationId,
  }) {
    final opId = clientOperationId ?? _newUuidV4();
    return _guard(() async {
      final res = await _transport
          .callRpc('record_other_income', <String, dynamic>{
            'p_bank_account_id': bankAccountId,
            'p_category': category,
            'p_amount_idr': amountIdr,
            'p_description': description,
            'p_client_operation_id': opId,
          });
      final val = res['value'];
      return val is String ? val : '';
    });
  }

  /// Creates an internal transfer between bank accounts (`0044`, `0053`).
  Future<AppResult<void>> createAccountTransfer({
    required String fromAccountId,
    required String toAccountId,
    required int amountIdr,
    required String note,
    String? clientOperationId,
  }) {
    final opId = clientOperationId ?? _newUuidV4();
    return _guard(() async {
      await _transport.callRpc('create_account_transfer', <String, dynamic>{
        'p_from_account_id': fromAccountId,
        'p_to_account_id': toAccountId,
        'p_amount_idr': amountIdr,
        'p_note': note,
        'p_client_operation_id': opId,
      });
    });
  }

  /// Second committee approval for a large expense (`0044`).
  Future<AppResult<void>> approveSecondExpense({required String txId}) {
    return _guard(() async {
      await _transport.callRpc('approve_second_expense', <String, dynamic>{
        'p_tx_id': txId,
      });
    });
  }

  /// Rejects or cancels an expense still waiting for its second approval
  /// (`0137`).
  Future<AppResult<void>> rejectSecondExpense({
    required String txId,
    required String reason,
  }) {
    return _guard(() async {
      await _transport.callRpc('reject_second_expense', <String, dynamic>{
        'p_tx_id': txId,
        'p_reason': reason,
      });
    });
  }

  /// Submits bank account reconciliation (`0044`).
  Future<AppResult<String>> submitReconciliation({
    required String accountId,
    required int statementBalanceIdr,
    String? varianceNote,
    String? photoPath,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('submit_reconciliation', <String, dynamic>{
            'p_account_id': accountId,
            'p_bank_statement_balance_idr': statementBalanceIdr,
            'p_variance_note': ?varianceNote,
            'p_photo_path': ?photoPath,
          });
      final val = res['value'];
      return val is String ? val : '';
    });
  }

  /// Marks reconciliation as audited (`0044`).
  Future<AppResult<void>> markReconciliationAudited({required String recId}) {
    return _guard(() async {
      await _transport.callRpc('mark_reconciliation_audited', <String, dynamic>{
        'p_rec_id': recId,
      });
    });
  }

  /// Closes monthly book and publishes financial report (`0044`).
  Future<AppResult<String>> closeMonthlyBook({
    required DateTime month,
    String? notes,
  }) {
    return _guard(() async {
      final monthIso =
          '${month.year.toString().padLeft(4, '0')}-'
          '${month.month.toString().padLeft(2, '0')}-01';
      final res = await _transport.callRpc(
        'close_monthly_book',
        <String, dynamic>{'p_month': monthIso, 'p_notes': ?notes},
      );
      final val = res['value'];
      return val is String ? val : '';
    });
  }

  /// Marks published report as audited (`0044`).
  Future<AppResult<void>> markReportAudited({required String reportId}) {
    return _guard(() async {
      await _transport.callRpc('mark_report_audited', <String, dynamic>{
        'p_report_id': reportId,
      });
    });
  }

  /// Submits a resident payment rejection dispute (`0044`).
  Future<AppResult<String>> submitPaymentDispute({
    required String paymentId,
    required String reason,
  }) {
    return _guard(() async {
      final res = await _transport.callRpc(
        'submit_payment_dispute',
        <String, dynamic>{'p_payment_id': paymentId, 'p_reason': reason},
      );
      final val = res['value'];
      return val is String ? val : '';
    });
  }

  /// Answers a resident's dispute about a rejected payment proof (`0129`).
  Future<AppResult<void>> decidePaymentDispute({
    required String disputeId,
    required bool accept,
    String? decisionNote,
  }) {
    return _guard(() async {
      await _transport.callRpc('decide_payment_dispute', <String, dynamic>{
        'p_dispute_id': disputeId,
        'p_accept': accept,
        'p_note': ?decisionNote,
      });
    });
  }

  /// Submits a guard patrol deduction dispute (`0044`).
  Future<AppResult<String>> submitPatrolDispute({
    required String roundId,
    required String guardId,
    required String reasonCategory,
    required String explanation,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('submit_patrol_dispute', <String, dynamic>{
            'p_round_id': roundId,
            'p_guard_id': guardId,
            'p_reason_category': reasonCategory,
            'p_explanation': explanation,
          });
      final val = res['value'];
      return val is String ? val : '';
    });
  }

  /// Decides a guard patrol deduction dispute (`0044`).
  Future<AppResult<void>> decidePatrolDispute({
    required String disputeId,
    required bool accept,
    String? decisionNote,
  }) {
    return _guard(() async {
      await _transport.callRpc('decide_patrol_dispute', <String, dynamic>{
        'p_dispute_id': disputeId,
        'p_accept': accept,
        'p_decision_note': ?decisionNote,
      });
    });
  }

  /// Creates an ad-hoc fee component and generates installment bills (`0044`).
  Future<AppResult<String>> createAdHocFee({
    required String name,
    required int monthlyAmountIdr,
    required DateTime startMonth,
    required int installmentMonths,
    required List<String> targetStatuses,
  }) {
    return _guard(() async {
      final monthIso =
          '${startMonth.year.toString().padLeft(4, '0')}-'
          '${startMonth.month.toString().padLeft(2, '0')}-01';
      final res = await _transport
          .callRpc('create_ad_hoc_fee', <String, dynamic>{
            'p_name': name,
            'p_monthly_amount_idr': monthlyAmountIdr,
            'p_start_month': monthIso,
            'p_installment_months': installmentMonths,
            'p_target_statuses': targetStatuses,
          });
      _throwIfSentForApproval(res);
      final val = _resultMap(res)['component_id'] ?? res['value'];
      return val is String ? val : '';
    });
  }

  /// AB-26: pending second-approval requests for the committee home card.
  Future<AppResult<List<RemoteFinanceApproval>>> listFinanceApprovals() {
    return _guard(() async {
      final rows = await _transport.callRpcList(
        'list_finance_approvals',
        const <String, dynamic>{},
      );
      return rows
          .map(RemoteFinanceApproval.fromJson)
          .where((r) => r.approvalId.isNotEmpty)
          .toList();
    });
  }

  /// AB-26: another committee member approves or rejects a request.
  Future<AppResult<void>> decideFinanceApproval({
    required String approvalId,
    required bool approve,
    bool writeoffUnpaid = false,
  }) {
    return _guard(() async {
      await _transport.callRpc('decide_finance_approval', <String, dynamic>{
        'p_approval_id': approvalId,
        'p_approve': approve,
        'p_writeoff_unpaid': writeoffUnpaid,
      });
    });
  }

  /// AB-08: a resident asks the committee to re-open proof revisions for
  /// [month]. Returns true when a new request was sent, false when one is
  /// already waiting.
  Future<AppResult<bool>> requestPaymentRevisionReset({
    required String houseId,
    required DateTime month,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('request_payment_revision_reset', <String, dynamic>{
            'p_house_id': houseId,
            'p_billing_month':
                '${month.year.toString().padLeft(4, '0')}-'
                '${month.month.toString().padLeft(2, '0')}-01',
          });
      final map = _resultMap(res);
      return map['requested'] == true && map['already_pending'] != true;
    });
  }

  /// AB-08: the committee re-opens proof revisions for [month] directly.
  Future<AppResult<int>> resetPaymentRevisionLimit({
    required String houseId,
    required DateTime month,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('reset_payment_revision_limit', <String, dynamic>{
            'p_house_id': houseId,
            'p_billing_month':
                '${month.year.toString().padLeft(4, '0')}-'
                '${month.month.toString().padLeft(2, '0')}-01',
          });
      final val = res['value'];
      return val is num ? val.toInt() : 0;
    });
  }

  static Map<String, dynamic> _resultMap(Map<String, dynamic> res) {
    final value = res['value'];
    if (value is Map) return Map<String, dynamic>.from(value);
    return res;
  }

  /// AB-26: the server queued the change for another committee member.
  static void _throwIfSentForApproval(Map<String, dynamic> res) {
    if (_resultMap(res)['pending_approval'] == true) {
      throw const AppException(
        code: sentForApprovalCode,
        message: sentForApprovalMessage,
      );
    }
  }

  static const String sentForApprovalCode = 'SENT_FOR_APPROVAL';
  static const String sentForApprovalMessage =
      'Sudah dikirim ke pengurus lain. Perubahan berlaku setelah disetujui.';

  /// Updates complex configuration and feature flags (`0045`).
  Future<AppResult<void>> updateComplexConfig(Map<String, dynamic> entries) {
    return _guard(() async {
      await _transport.callRpc('update_complex_config', <String, dynamic>{
        'p_entries': entries,
      });
    });
  }

  /// Locks initial setup (`0045`).
  Future<AppResult<void>> lockInitialSetup() {
    return _guard(() async {
      await _transport.callRpc('lock_initial_setup', <String, dynamic>{});
    });
  }

  // ---------------------------------------------------------------------------
  // Pergantian pengurus v2 (0078)
  // ---------------------------------------------------------------------------

  /// Serah terima yang melibatkan saya (atau semua, bila saya pengurus).
  Future<AppResult<List<CommitteeHandover>>> listMyHandovers() {
    return _handoverGuard(() async {
      final rows = await _transport.callRpcList(
        'list_my_handovers',
        const <String, dynamic>{},
      );
      return rows.map(CommitteeHandover.fromJson).toList();
    });
  }

  Future<AppResult<List<HandoverCandidate>>> listHandoverCandidates(
    String roleCode,
  ) {
    return _handoverGuard(() async {
      final rows = await _transport.callRpcList(
        'list_handover_candidates',
        <String, dynamic>{'p_role_code': roleCode},
      );
      return rows.map(HandoverCandidate.fromJson).toList();
    });
  }

  /// Mulai serah terima satu jabatan ke warga terdaftar. Mengembalikan id.
  Future<AppResult<String>> initiateCommitteeHandoverV2({
    required String roleCode,
    required String toUserId,
    String? note,
  }) {
    return _handoverGuard(() async {
      final res = await _transport.callRpc(
        'initiate_committee_handover_v2',
        <String, dynamic>{
          'p_role_code': roleCode,
          'p_to_user_id': toUserId,
          'p_note': note,
        },
      );
      return (res['handover_id'] as String?) ?? '';
    });
  }

  /// Penerus menerima atau menolak. Mengembalikan status baru.
  Future<AppResult<String>> respondCommitteeHandover({
    required String handoverId,
    required bool accept,
    String? reason,
  }) {
    return _handoverGuard(() async {
      final res = await _transport.callRpc(
        'respond_committee_handover',
        <String, dynamic>{
          'p_handover_id': handoverId,
          'p_accept': accept,
          'p_reason': reason,
        },
      );
      return (res['status'] as String?) ?? '';
    });
  }

  Future<AppResult<String>> addHandoverSuccessorAccount({
    required String handoverId,
    required String bankName,
    required String accountNumber,
    required String holderName,
  }) {
    return _handoverGuard(() async {
      final res = await _transport
          .callRpc('add_handover_successor_account', <String, dynamic>{
            'p_handover_id': handoverId,
            'p_bank_name': bankName,
            'p_account_number': accountNumber,
            'p_holder_name': holderName,
          });
      return (res['status'] as String?) ?? '';
    });
  }

  Future<AppResult<String>> recordHandoverBalanceTransfer({
    required String handoverId,
    required String fromAccountId,
    String? toAccountId,
    required int amountIdr,
    required String proofPath,
  }) {
    return _handoverGuard(() async {
      final res = await _transport
          .callRpc('record_handover_balance_transfer', <String, dynamic>{
            'p_handover_id': handoverId,
            'p_from_account_id': fromAccountId,
            'p_to_account_id': toAccountId,
            'p_amount_idr': amountIdr,
            'p_proof_path': proofPath,
          });
      return (res['status'] as String?) ?? '';
    });
  }

  Future<AppResult<String>> confirmHandoverBalance({
    required String handoverId,
    required String accountId,
    required int receivedIdr,
  }) {
    return _handoverGuard(() async {
      final res = await _transport
          .callRpc('confirm_handover_balance', <String, dynamic>{
            'p_handover_id': handoverId,
            'p_account_id': accountId,
            'p_received_idr': receivedIdr,
          });
      return (res['status'] as String?) ?? '';
    });
  }

  Future<AppResult<String>> explainHandoverVariance({
    required String handoverId,
    required String accountId,
    required String note,
  }) {
    return _handoverGuard(() async {
      final res = await _transport.callRpc(
        'explain_handover_variance',
        <String, dynamic>{
          'p_handover_id': handoverId,
          'p_account_id': accountId,
          'p_note': note,
        },
      );
      return (res['status'] as String?) ?? '';
    });
  }

  /// Selesaikan serah terima (penerus, atau pengurus lain atas namanya).
  Future<AppResult<void>> completeCommitteeHandover({
    required String handoverId,
  }) {
    return _handoverGuard(() async {
      await _transport.callRpc('complete_committee_handover', <String, dynamic>{
        'p_handover_id': handoverId,
      });
    });
  }

  Future<AppResult<void>> cancelCommitteeHandover({
    required String handoverId,
    String? reason,
  }) {
    return _handoverGuard(() async {
      await _transport.callRpc('cancel_committee_handover', <String, dynamic>{
        'p_handover_id': handoverId,
        'p_reason': reason,
      });
    });
  }

  Future<AppResult<T>> _handoverGuard<T>(Future<T> Function() action) async {
    try {
      return AppSuccess<T>(await action());
    } catch (err) {
      return AppFailure<T>(
        HandoverErrorMapper.map(err) ?? SupabaseErrorMapper.map(err),
      );
    }
  }

  /// Updates user WhatsApp reminder preference (`0045`).
  Future<AppResult<void>> updateNotificationPreferences({
    required bool whatsappReminder,
  }) {
    return _guard(() async {
      await _transport.callRpc(
        'update_notification_preferences',
        <String, dynamic>{'p_whatsapp_reminder': whatsappReminder},
      );
    });
  }

  /// Menyimpan pilihan sendiri: pengumuman dikirim ke HP atau tidak (`0136`).
  Future<AppResult<void>> setAnnouncementPush({required bool enabled}) {
    return _guard(() async {
      await _transport.callRpc('set_announcement_push', <String, dynamic>{
        'p_enabled': enabled,
      });
    });
  }

  /// Marks an announcement as read (`0045`).
  Future<AppResult<void>> markAnnouncementRead({
    required String announcementId,
  }) {
    return _guard(() async {
      await _transport.callRpc('mark_announcement_read', <String, dynamic>{
        'p_announcement_id': announcementId,
      });
    });
  }

  /// Acknowledges a shift schedule change (`0045`).
  Future<AppResult<void>> acknowledgeScheduleChange({
    required String assignmentId,
  }) {
    return _guard(() async {
      await _transport.callRpc('acknowledge_schedule_change', <String, dynamic>{
        'p_assignment_id': assignmentId,
      });
    });
  }

  /// Submits app feedback (`0045`).
  Future<AppResult<String>> submitAppFeedback({
    required int rating,
    required String category,
    required String message,
  }) {
    return _guard(() async {
      final res = await _transport.callRpc(
        'submit_app_feedback',
        <String, dynamic>{
          'p_rating': rating,
          'p_category': category,
          'p_message': message,
        },
      );
      final val = res['value'];
      return val is String ? val : '';
    });
  }

  /// Allows a guest visit (`0046`).
  Future<AppResult<void>> allowGuestVisit({required String visitId}) {
    return _guard(() async {
      await _transport.callRpc('allow_guest_visit', <String, dynamic>{
        'p_visit_id': visitId,
      });
    });
  }

  /// Marks a package as picked up (`0046`).
  Future<AppResult<void>> markPackagePickedUp({
    required String packageId,
    required String pickerName,
  }) {
    return _guard(() async {
      await _transport.callRpc('mark_package_picked_up', <String, dynamic>{
        'p_package_id': packageId,
        'p_picker_name': pickerName,
      });
    });
  }

  /// Creates a guard logbook entry (`0046`).
  Future<AppResult<String>> createLogbookEntry({
    String? guardId,
    required String notes,
    required String inventorySummary,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('create_logbook_entry', <String, dynamic>{
            'p_guard_id': ?guardId,
            'p_notes': notes,
            'p_inventory_summary': inventorySummary,
          });
      final val = res['value'];
      return val is String ? val : '';
    });
  }

  /// Records paper patrol logbook fallback (`0046`).
  Future<AppResult<void>> recordPaperLogbookFallback({
    required String roundId,
    required String note,
  }) {
    return _guard(() async {
      await _transport.callRpc(
        'record_paper_logbook_fallback',
        <String, dynamic>{'p_round_id': roundId, 'p_note': note},
      );
    });
  }

  /// Submits a house-watch notice ("Titip Rumah", migration `0058`).
  Future<AppResult<String>> submitHouseWatch({
    required String houseId,
    required DateTime startDateWib,
    required DateTime endDateWib,
    String notes = '',
    String emergencyContact = '',
    String? clientOperationId,
  }) {
    String formatDateOnly(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';

    return _guard(() async {
      final res = await _transport
          .callRpc('submit_house_watch', <String, dynamic>{
            'p_house_id': houseId,
            'p_start_date': formatDateOnly(startDateWib),
            'p_end_date': formatDateOnly(endDateWib),
            'p_notes': notes,
            'p_emergency_contact': emergencyContact,
            'p_client_operation_id': ?clientOperationId,
          });
      return _idFrom(res, 'submit_house_watch');
    });
  }

  /// Marks an active house watch completed ("Sudah pulang") or cancelled (`0058`).
  Future<AppResult<void>> cancelHouseWatch({
    required String watchId,
    String newStatus = 'cancelled',
  }) {
    return _guard(() async {
      await _transport.callRpc('cancel_house_watch', <String, dynamic>{
        'p_watch_id': watchId,
        'p_new_status': newStatus,
      });
    });
  }

  /// Marks an entrusted house as checked (`0046` / `0058`).
  Future<AppResult<String>> markEntrustedChecked({
    required String houseId,
    required String note,
    String? photoUrl,
    bool suspicious = false,
    String? clientOperationId,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('mark_entrusted_checked', <String, dynamic>{
            'p_house_id': houseId,
            'p_note': note,
            'p_photo_url': ?photoUrl,
            'p_result': suspicious ? 'kejanggalan' : 'aman',
            'p_client_operation_id': ?clientOperationId,
          });
      final val = res['value'];
      return val is String ? val : '';
    });
  }

  /// Emergency contact of a house watch (`0070`). For a guard on duty it only
  /// opens after that house was marked "ada kejanggalan"; every guard read is
  /// written to the audit log.
  Future<AppResult<String>> getHouseWatchContact({required String watchId}) {
    return _guard(() async {
      final res = await _transport.callRpc(
        'get_house_watch_contact',
        <String, dynamic>{'p_watch_id': watchId},
      );
      final val = res['value'];
      return val is String ? val : '';
    });
  }

  /// Queries changed tables & slices since [sinceUtc] (`0066` / TA-02).
  Future<AppResult<RemoteDeltaSummary>> getChangesSince(DateTime sinceUtc) {
    return _guard(() async {
      final res = await _transport.callRpc(
        'get_changes_since',
        <String, dynamic>{'p_since': sinceUtc.toUtc().toIso8601String()},
      );
      return RemoteDeltaSummary.fromJson(res);
    });
  }

  // ---------------------------------------------------------------------------
  // Migrasi komplek & tunggakan lama (ML-10, 0127).
  // ---------------------------------------------------------------------------

  static String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// Sets the first month billed by the app (cut-off).
  Future<AppResult<Map<String, dynamic>>> setComplexCutoffMonth({
    required BillingMonth startMonth,
    int? defaultLegacyRateIdr,
    DateTime? disputeDeadline,
  }) {
    return _guard(
      () => _transport.callRpc('set_complex_cutoff_month', <String, dynamic>{
        'p_start_month': '${startMonth.isoMonth}-01',
        'p_default_legacy_rate_idr': defaultLegacyRateIdr,
        'p_dispute_deadline': disputeDeadline == null
            ? null
            : _isoDate(disputeDeadline),
      }),
    );
  }

  Future<AppResult<void>> confirmNoLegacyArrears() {
    return _guard(() async {
      await _transport.callRpc(
        'confirm_no_legacy_arrears',
        const <String, dynamic>{},
      );
    });
  }

  Future<AppResult<LegacySaveResult>> upsertHouseLegacyBills({
    required String houseId,
    required List<LegacyBillInput> items,
    bool replace = false,
    String? clientOperationId,
  }) {
    return _guard(() async {
      final res = await _transport.callRpc(
        'upsert_house_legacy_bills',
        <String, dynamic>{
          'p_house_id': houseId,
          'p_items': <Map<String, dynamic>>[for (final i in items) i.toJson()],
          'p_replace': replace,
          'p_client_operation_id': clientOperationId,
        },
      );
      return LegacySaveResult.fromJson(res);
    });
  }

  Future<AppResult<LegacySaveResult>> batchSaveLegacyArrears({
    required List<LegacyHouseEntry> entries,
    bool replaceExisting = false,
    String? clientOperationId,
  }) {
    return _guard(() async {
      final res = await _transport.callRpc(
        'batch_save_legacy_arrears',
        <String, dynamic>{
          'p_entries': <Map<String, dynamic>>[
            for (final e in entries) e.toJson(),
          ],
          'p_mode': replaceExisting ? 'replace_legacy_unpaid' : 'skip_existing',
          'p_client_operation_id': clientOperationId,
        },
      );
      return LegacySaveResult.fromJson(res);
    });
  }

  Future<AppResult<LegacyAdjustOutcome>> exemptOrAdjustLegacyBill({
    required String billId,
    required LegacyAdjustAction action,
    int? newAmountIdr,
    required String reason,
    String? clientOperationId,
  }) {
    return _guard(() async {
      final res = await _transport
          .callRpc('exempt_or_adjust_legacy_bill', <String, dynamic>{
            'p_bill_id': billId,
            'p_action': action.apiValue,
            'p_new_amount_idr': newAmountIdr,
            'p_reason': reason,
            'p_client_operation_id': clientOperationId,
          });
      return LegacyAdjustOutcome.fromJson(res);
    });
  }

  Future<AppResult<String?>> submitLegacyDispute({
    required String billId,
    required String reason,
    String? proofPath,
  }) {
    return _guard(() async {
      final res = await _transport.callRpc(
        'submit_legacy_dispute',
        <String, dynamic>{
          'p_bill_id': billId,
          'p_reason': reason,
          'p_proof_path': proofPath,
        },
      );
      return res['dispute_id'] as String?;
    });
  }

  Future<AppResult<void>> decideLegacyDispute({
    required String disputeId,
    required bool approve,
    String? note,
  }) {
    return _guard(() async {
      await _transport.callRpc('decide_legacy_dispute', <String, dynamic>{
        'p_dispute_id': disputeId,
        'p_approve': approve,
        'p_note': note,
      });
    });
  }

  Future<AppResult<List<YearlyHouseStatusRow>>> fetchYearlyHouseStatusMatrix(
    int year,
  ) {
    return _guard(() async {
      final rows = await _transport.callRpcList(
        'get_yearly_house_status_matrix',
        <String, dynamic>{'p_year': year},
      );
      return <YearlyHouseStatusRow>[
        for (final r in rows) ?YearlyHouseStatusRow.fromJson(r),
      ];
    });
  }

  Future<AppResult<T>> _guard<T>(Future<T> Function() action) async {
    try {
      return AppSuccess<T>(await action());
    } catch (err) {
      return AppFailure<T>(SupabaseErrorMapper.map(err));
    }
  }
}

@immutable
class RemoteComplexMembership {
  const RemoteComplexMembership({
    required this.complexId,
    required this.complexName,
    required this.isActiveChoice,
  });

  factory RemoteComplexMembership.fromJson(Map<String, dynamic> json) {
    return switch (json) {
      {
        'complex_id': final String complexId,
        'complex_name': final String complexName,
        'is_active_choice': final bool isActiveChoice,
      } =>
        RemoteComplexMembership(
          complexId: complexId,
          complexName: complexName,
          isActiveChoice: isActiveChoice,
        ),
      _ => throw const FormatException(
        'Format respon my_complexes tidak valid',
      ),
    };
  }

  final String complexId;
  final String complexName;
  final bool isActiveChoice;
}

@immutable
class RemoteDeltaSummary {
  const RemoteDeltaSummary({
    required this.serverTimeUtc,
    required this.changedTables,
    required this.changedSlices,
  });

  factory RemoteDeltaSummary.fromJson(Map<String, dynamic> json) {
    final rawTime = json['server_time'] as String?;
    final parsed = rawTime == null ? null : DateTime.tryParse(rawTime)?.toUtc();
    final rawTables = json['changed_tables'];
    final rawSlices = json['changed_slices'];
    return RemoteDeltaSummary(
      serverTimeUtc: parsed ?? ServerClock.nowUtc(),
      changedTables: rawTables is List
          ? rawTables.whereType<String>().toSet()
          : const <String>{},
      changedSlices: rawSlices is List
          ? rawSlices.whereType<String>().toSet()
          : const <String>{},
    );
  }

  final DateTime serverTimeUtc;
  final Set<String> changedTables;
  final Set<String> changedSlices;
}

@immutable
class RemoteAddedGuard {
  const RemoteAddedGuard({
    required this.guardId,
    this.initialPin,
    this.inviteCode,
  });

  factory RemoteAddedGuard.fromJson(Map<String, dynamic> json) {
    return switch (json) {
      {'guard_id': final String guardId} => RemoteAddedGuard(
        guardId: guardId,
        initialPin: json['initial_pin'] as String?,
        inviteCode: json['invite_code'] as String?,
      ),
      _ => throw const FormatException(
        'Format respon add_guard_quick tidak valid',
      ),
    };
  }

  final String guardId;
  final String? initialPin;
  final String? inviteCode;
}

@immutable
class RemotePatrolPhotoReceipt {
  const RemotePatrolPhotoReceipt({
    required this.photoId,
    required this.serverReceivedAtUtc,
    required this.isFlagged,
    this.flagReason,
  });

  factory RemotePatrolPhotoReceipt.fromJson(Map<String, dynamic> json) {
    return switch (json) {
      {
        'photo_id': final String photoId,
        'server_received_at': final String serverReceivedAt,
      } =>
        RemotePatrolPhotoReceipt(
          photoId: photoId,
          serverReceivedAtUtc: DateTime.parse(serverReceivedAt).toUtc(),
          isFlagged: json['is_flagged'] == true,
          flagReason: json['flag_reason'] as String?,
        ),
      _ => throw const FormatException(
        'Format respon submit_patrol_photo_idempotent tidak valid',
      ),
    };
  }

  final String photoId;
  final DateTime serverReceivedAtUtc;
  final bool isFlagged;

  /// Alasan server menandai foto (AB-17), misalnya jarak dari titik patroli.
  final String? flagReason;
}

@immutable
class RemotePaymentVerificationResult {
  const RemotePaymentVerificationResult({
    required this.success,
    required this.message,
  });

  factory RemotePaymentVerificationResult.fromJson(Map<String, dynamic> json) {
    return switch (json) {
      {'success': final bool success, 'message': final String message} =>
        RemotePaymentVerificationResult(success: success, message: message),
      _ => throw const FormatException(
        'Format respon verify_payment_idempotent tidak valid',
      ),
    };
  }

  final bool success;
  final String message;
}

@immutable
class RemoteSessionProfile {
  const RemoteSessionProfile({
    required this.hasActiveComplex,
    this.complexId,
    this.complexName,
    this.joinCode = '',
    this.isSetupLocked = false,
    this.isPosDevice = false,
    this.posLabel,
    this.userId,
    this.fullName = 'Warga',
    this.phone = '',
    this.email,
    this.primaryRole = 'warga',
    this.isApproved = false,
    this.whatsappReminderEnabled = true,
    this.announcementPushEnabled = true,
    this.houseIds = const <String>[],
    this.committeeRoles = const <String>[],
    this.guardId,
    this.registrationStatus = 'none',
    this.registrationRequestId,
    this.registrationComplexId,
    this.registrationComplexName,
    this.registrationJoinCode = '',
    this.registrationBlock,
    this.registrationNumber,
    this.registrationMemberType,
    this.registrationHouseStatus,
    this.registrationRejectionNote,
    this.registrationOwnerConflict = false,
  });

  factory RemoteSessionProfile.fromJson(Map<String, dynamic> json) {
    final hasActive = json['has_active_complex'] == true;
    final regStatus =
        (json['registration_status'] as String?) ??
        (hasActive ? 'approved' : 'none');
    if (!hasActive) {
      return RemoteSessionProfile(
        hasActiveComplex: false,
        isPosDevice: json['is_pos_device'] == true,
        fullName: (json['full_name'] as String?) ?? 'Warga',
        phone: (json['phone'] as String?) ?? '',
        email: json['email'] as String?,
        registrationStatus: regStatus,
        registrationRequestId: json['registration_request_id'] as String?,
        registrationComplexId: json['registration_complex_id'] as String?,
        registrationComplexName: json['registration_complex_name'] as String?,
        registrationJoinCode: (json['registration_join_code'] as String?) ?? '',
        registrationBlock: json['registration_block'] as String?,
        registrationNumber: json['registration_number'] as String?,
        registrationMemberType: json['registration_member_type'] as String?,
        registrationHouseStatus: json['registration_house_status'] as String?,
        registrationRejectionNote:
            json['registration_rejection_note'] as String?,
        registrationOwnerConflict: json['registration_owner_conflict'] == true,
      );
    }
    final rawHouses = json['house_ids'];
    final rawRoles = json['committee_roles'];
    return RemoteSessionProfile(
      hasActiveComplex: true,
      complexId: json['complex_id'] as String?,
      complexName: json['complex_name'] as String?,
      joinCode: (json['join_code'] as String?) ?? '',
      isSetupLocked: json['is_setup_locked'] == true,
      isPosDevice: json['is_pos_device'] == true,
      posLabel: json['pos_label'] as String?,
      userId: json['user_id'] as String?,
      fullName: (json['full_name'] as String?) ?? 'Warga',
      phone: (json['phone'] as String?) ?? '',
      email: json['email'] as String?,
      primaryRole: (json['primary_role'] as String?) ?? 'warga',
      isApproved: json['is_approved'] == true,
      whatsappReminderEnabled: json['whatsapp_reminder_enabled'] != false,
      announcementPushEnabled: json['announcement_push_enabled'] != false,
      houseIds: rawHouses is List
          ? rawHouses.whereType<String>().toList()
          : const <String>[],
      committeeRoles: rawRoles is List
          ? rawRoles.whereType<String>().toList()
          : const <String>[],
      guardId: json['guard_id'] as String?,
      registrationStatus: regStatus,
    );
  }

  final bool hasActiveComplex;
  final String? complexId;
  final String? complexName;
  final String joinCode;
  final bool isSetupLocked;
  final bool isPosDevice;
  final String? posLabel;
  final String? userId;
  final String fullName;
  final String phone;
  final String? email;
  final String primaryRole;
  final bool isApproved;
  final bool whatsappReminderEnabled;
  final bool announcementPushEnabled;
  final List<String> houseIds;
  final List<String> committeeRoles;
  final String? guardId;
  final String registrationStatus;
  final String? registrationRequestId;
  final String? registrationComplexId;
  final String? registrationComplexName;
  final String registrationJoinCode;
  final String? registrationBlock;
  final String? registrationNumber;
  final String? registrationMemberType;
  final String? registrationHouseStatus;
  final String? registrationRejectionNote;
  final bool registrationOwnerConflict;

  bool get hasPendingOrRejectedRegistration =>
      registrationStatus == 'pending' || registrationStatus == 'rejected';
}

@immutable
class RemoteShiftHijackReport {
  const RemoteShiftHijackReport({
    required this.ok,
    required this.attendanceId,
    required this.guardId,
    required this.pinLocked,
  });

  factory RemoteShiftHijackReport.fromJson(Map<String, dynamic> json) {
    return switch (json) {
      {
        'ok': final bool ok,
        'attendance_id': final String attendanceId,
        'guard_id': final String guardId,
      } =>
        RemoteShiftHijackReport(
          ok: ok,
          attendanceId: attendanceId,
          guardId: guardId,
          pinLocked: json['pin_locked'] != false,
        ),
      _ => throw const FormatException(
        'Format respon report_unauthorized_shift_checkin tidak valid',
      ),
    };
  }

  final bool ok;
  final String attendanceId;
  final String guardId;
  final bool pinLocked;
}

@immutable
class RemoteSubmittedPayment {
  const RemoteSubmittedPayment({
    required this.paymentId,
    required this.status,
    required this.isFlaggedSuspicious,
  });

  factory RemoteSubmittedPayment.fromJson(Map<String, dynamic> json) {
    return switch (json) {
      {'payment_id': final String paymentId, 'status': final String status} =>
        RemoteSubmittedPayment(
          paymentId: paymentId,
          status: status,
          isFlaggedSuspicious: json['is_flagged_suspicious'] == true,
        ),
      _ => throw const FormatException(
        'Format respon submit_payment_idempotent tidak valid',
      ),
    };
  }

  final String paymentId;
  final String status;
  final bool isFlaggedSuspicious;
}

@immutable
class RemoteComplexDirectoryEntry {
  const RemoteComplexDirectoryEntry({
    required this.found,
    this.joinCode = '',
    this.complexId,
    this.complexName = '',
    this.supabaseUrl = '',
    this.supabasePublishableKey = '',
    this.isDedicatedServer = false,
  });

  factory RemoteComplexDirectoryEntry.fromJson(Map<String, dynamic> json) {
    if (json['found'] != true) {
      return const RemoteComplexDirectoryEntry(found: false);
    }
    return RemoteComplexDirectoryEntry(
      found: true,
      joinCode: (json['join_code'] as String?) ?? '',
      complexId: json['complex_id'] as String?,
      complexName: (json['complex_name'] as String?) ?? '',
      supabaseUrl: (json['supabase_url'] as String?) ?? '',
      supabasePublishableKey:
          (json['supabase_publishable_key'] as String?) ?? '',
      isDedicatedServer: json['is_dedicated_server'] == true,
    );
  }

  final bool found;
  final String joinCode;
  final String? complexId;
  final String complexName;
  final String supabaseUrl;
  final String supabasePublishableKey;
  final bool isDedicatedServer;
}

/// Status of an invite code as reported by `preview_invite` (0018, 0123).
enum RemoteInviteStatus {
  active,
  used,
  expired,
  revoked,
  notFound,

  /// The caller opened this committee link and waits for approval (0079).
  pendingApproval,

  /// The caller's committee join request was approved (0123).
  approved,

  /// The caller's request on this committee link was rejected (0079), ran
  /// out after 24 hours or was withdrawn (0118, see [RemoteInvitePreview.requestStatus]).
  rejected,
}

/// Why a committee request is no longer waiting (0118 `request_status`).
enum JoinRequestOutcome { rejected, expired, cancelled }

/// What a code opens, before the person fills in anything (Tahap 2.1).
@immutable
class RemoteInvitePreview {
  const RemoteInvitePreview({
    required this.status,
    required this.code,
    this.kind,
    this.complexId,
    this.complexName,
    this.roleCode,
    this.guardName,
    this.inviterName,
    this.targetPhone,
    this.expiresAt,
    this.requestOutcome,
    this.myStatus,
  });

  factory RemoteInvitePreview.fromJson(Map<String, dynamic> json) {
    final status = switch (json['status']) {
      'active' => RemoteInviteStatus.active,
      'used' => RemoteInviteStatus.used,
      'expired' => RemoteInviteStatus.expired,
      'revoked' => RemoteInviteStatus.revoked,
      'not_found' => RemoteInviteStatus.notFound,
      'pending_approval' => RemoteInviteStatus.pendingApproval,
      'approved' => RemoteInviteStatus.approved,
      'rejected' => RemoteInviteStatus.rejected,
      _ => throw const FormatException(
        'Format respon preview_invite tidak valid',
      ),
    };
    final kind = switch (json['kind']) {
      'warga' => InviteKind.warga,
      'pengurus' => InviteKind.pengurus,
      'satpam' => InviteKind.satpam,
      _ => null,
    };
    final expires = json['expires_at'];
    return RemoteInvitePreview(
      status: status,
      code: (json['code'] as String?) ?? '',
      kind: kind,
      complexId: json['complex_id'] as String?,
      complexName: json['complex_name'] as String?,
      roleCode: json['role_code'] as String?,
      guardName: json['guard_name'] as String?,
      inviterName: json['inviter_name'] as String?,
      targetPhone: json['target_phone'] as String?,
      expiresAt: expires is String ? DateTime.tryParse(expires) : null,
      myStatus: switch (json['my_status']) {
        'approved' => RemoteRegistrationStatus.approved,
        'pending' => RemoteRegistrationStatus.pending,
        _ => null,
      },
      requestOutcome: switch (json['request_status']) {
        'kedaluwarsa' => JoinRequestOutcome.expired,
        'dibatalkan' => JoinRequestOutcome.cancelled,
        'ditolak' => JoinRequestOutcome.rejected,
        _ =>
          status == RemoteInviteStatus.rejected
              ? JoinRequestOutcome.rejected
              : null,
      },
    );
  }

  final RemoteInviteStatus status;
  final String code;
  final InviteKind? kind;
  final String? complexId;
  final String? complexName;
  final String? roleCode;
  final String? guardName;
  final String? inviterName;
  final String? targetPhone;
  final DateTime? expiresAt;

  /// Set when [status] is [RemoteInviteStatus.rejected].
  final JoinRequestOutcome? requestOutcome;

  /// Resident links only (0140): this account is already accepted in the
  /// complex, or its registration there is still waiting. Null otherwise.
  final RemoteRegistrationStatus? myStatus;

  bool get isActive => status == RemoteInviteStatus.active;
}

/// One row of `list_invites` (0018).
@immutable
class RemoteInviteRow {
  const RemoteInviteRow({
    required this.code,
    required this.kind,
    required this.createdAt,
    required this.expiresAt,
    required this.inviterName,
    this.roleCode,
    this.guardId,
    this.guardName,
    this.usedByName,
    this.isRevoked = false,
    this.joinRequestId,
    this.joinRequestStatus,
    this.joinRequestName,
    this.pendingAt,
  });

  factory RemoteInviteRow.fromJson(Map<String, dynamic> json) {
    final code = json['code'];
    final kind = switch (json['kind']) {
      'pengurus' => InviteKind.pengurus,
      'satpam' => InviteKind.satpam,
      _ => null,
    };
    if (code is! String || kind == null) {
      throw const FormatException('Format respon list_invites tidak valid');
    }
    final now = ServerClock.nowUtc();
    final used = json['used_at'] != null;
    return RemoteInviteRow(
      code: code,
      kind: kind,
      createdAt: DateTime.tryParse('${json['created_at']}') ?? now,
      expiresAt: DateTime.tryParse('${json['expires_at']}') ?? now,
      inviterName: (json['inviter_name'] as String?) ?? 'Pengurus',
      roleCode: json['role_code'] as String?,
      guardId: json['guard_id'] as String?,
      guardName: json['guard_name'] as String?,
      // A committee link that was opened but not approved yet has no name
      // (AB-01): an empty name marks "waiting for approval".
      usedByName: used
          ? ((json['used_by_name'] as String?) ??
                (kind == InviteKind.pengurus ? '' : 'Sudah'))
          : null,
      isRevoked: json['revoked_at'] != null,
      joinRequestId: json['join_request_id'] as String?,
      joinRequestStatus: json['join_request_status'] as String?,
      joinRequestName: json['join_request_name'] as String?,
      pendingAt: json['pending_at'] is String
          ? DateTime.tryParse(json['pending_at'] as String)
          : null,
    );
  }

  final String code;
  final InviteKind kind;
  final DateTime createdAt;
  final DateTime expiresAt;
  final String inviterName;
  final String? roleCode;
  final String? guardId;
  final String? guardName;
  final String? usedByName;
  final bool isRevoked;

  /// 0118: the committee request made from this link, if any.
  final String? joinRequestId;

  /// `menunggu`, `disetujui`, `ditolak`, `kedaluwarsa` or `dibatalkan`.
  final String? joinRequestStatus;
  final String? joinRequestName;

  /// AB-14: a guard's phone opened this link and waits for confirmation.
  final DateTime? pendingAt;

  ComplexInvite toComplexInvite() => ComplexInvite(
    code: code,
    kind: kind,
    createdAtWib: WibDateTime.toWib(createdAt),
    expiresAtWib: WibDateTime.toWib(expiresAt),
    createdByName: inviterName,
    position: CommitteePosition.fromServerCode(roleCode),
    guardId: guardId,
    usedByName: usedByName,
    isRevoked: isRevoked,
    joinRequestId: joinRequestId,
    joinRequestStatus: joinRequestStatus,
    joinRequestName: joinRequestName,
    guardPhonePending: pendingAt != null && usedByName == null,
  );
}

/// One committee member from `list_committee_members` (0018).
@immutable
class RemoteCommitteeMember {
  const RemoteCommitteeMember({
    required this.userId,
    required this.fullName,
    required this.phone,
    required this.roleCodes,
    this.hasHouse = false,
    this.housePending = false,
    this.isMe = false,
    this.canManage = true,
  });

  factory RemoteCommitteeMember.fromJson(Map<String, dynamic> json) {
    final id = json['user_id'];
    if (id is! String) {
      throw const FormatException(
        'Format respon list_committee_members tidak valid',
      );
    }
    final roles = json['role_codes'];
    return RemoteCommitteeMember(
      userId: id,
      fullName: (json['full_name'] as String?) ?? 'Pengurus',
      phone: (json['phone'] as String?) ?? '',
      roleCodes: roles is List
          ? roles.whereType<String>().toList()
          : const <String>[],
      hasHouse: json['has_house'] == true,
      housePending: json['house_pending'] == true,
      isMe: json['is_me'] == true,
      // Older servers (before 0068) send no flag: treat every pengurus except
      // a lone Pemeriksa Kas as able to manage.
      canManage: json['can_manage'] is bool
          ? json['can_manage'] as bool
          : !(roles is List &&
                roles.length == 1 &&
                roles.first == 'pemeriksa_kas'),
    );
  }

  final String userId;
  final String fullName;
  final String phone;
  final List<String> roleCodes;
  final bool hasHouse;
  final bool housePending;

  /// F-11 (0068): this row is the signed-in user.
  final bool isMe;

  /// F-11 (0068): this person may manage every pengurus feature.
  final bool canManage;

  CommitteeAccessMember toAccessMember() => CommitteeAccessMember(
    userId: userId,
    fullName: fullName,
    positions: roleCodes
        .map(CommitteePosition.fromServerCode)
        .whereType<CommitteePosition>()
        .toList(),
    canManage: canManage,
    isMe: isMe,
  );
}

/// Result of `submit_registration_v2` / `resubmit_registration` (0021).
@immutable
class RemoteSubmittedRegistration {
  const RemoteSubmittedRegistration({
    required this.requestId,
    this.ownerConflict = false,
  });

  factory RemoteSubmittedRegistration.fromJson(Map<String, dynamic> json) {
    final id = json['request_id'];
    if (id is! String || id.isEmpty) {
      throw const FormatException('Format respon pendaftaran tidak valid');
    }
    return RemoteSubmittedRegistration(
      requestId: id,
      ownerConflict: json['owner_conflict'] == true,
    );
  }

  final String requestId;

  /// Another active owner is already on this house; the committee sees a
  /// warning when reviewing.
  final bool ownerConflict;
}

enum RemoteRegistrationStatus { pending, approved, rejected, cancelled }

/// The signed-in user's own registration, from `get_my_onboarding_state`.
@immutable
class RemoteMyRegistration {
  const RemoteMyRegistration({
    required this.requestId,
    required this.status,
    required this.block,
    required this.number,
    required this.memberType,
    this.houseRented = false,
    this.rejectionNote,
    this.ownerConflict = false,
    this.removed = false,
    this.complexName,
    this.joinCode,
    this.fullName,
    this.phone,
  });

  factory RemoteMyRegistration.fromJson(Map<String, dynamic> json) {
    return RemoteMyRegistration(
      requestId: (json['request_id'] as String?) ?? '',
      status: switch (json['status']) {
        'approved' => RemoteRegistrationStatus.approved,
        'rejected' => RemoteRegistrationStatus.rejected,
        'cancelled' => RemoteRegistrationStatus.cancelled,
        _ => RemoteRegistrationStatus.pending,
      },
      block: (json['block'] as String?) ?? '',
      number: (json['number'] as String?) ?? '',
      memberType: (json['member_type'] as String?) ?? 'owner',
      houseRented: json['house_status'] == 'rented',
      rejectionNote: json['rejection_note'] as String?,
      ownerConflict: json['owner_conflict'] == true,
      removed: json['removed'] == true,
      complexName: json['complex_name'] as String?,
      joinCode: json['join_code'] as String?,
    );
  }

  final String requestId;
  final RemoteRegistrationStatus status;
  final String block;
  final String number;
  final String memberType;
  final bool houseRented;
  final String? rejectionNote;
  final bool ownerConflict;

  /// The committee took this person out of the house (0142); not a refused
  /// registration.
  final bool removed;
  final String? complexName;
  final String? joinCode;

  /// What the person typed in this registration, so correcting it does not
  /// start from an empty name and phone number.
  final String? fullName;
  final String? phone;

  RemoteMyRegistration withContact({String? fullName, String? phone}) {
    String? pick(String? next, String? old) =>
        next == null || next.trim().isEmpty ? old : next;
    return RemoteMyRegistration(
      requestId: requestId,
      status: status,
      block: block,
      number: number,
      memberType: memberType,
      houseRented: houseRented,
      rejectionNote: rejectionNote,
      ownerConflict: ownerConflict,
      removed: removed,
      complexName: complexName,
      joinCode: joinCode,
      fullName: pick(fullName, this.fullName),
      phone: pick(phone, this.phone),
    );
  }

  String get houseLabel => '$block-$number';
}

/// `get_my_onboarding_state()` (0021): registration status and whether the
/// "Lengkapi data diri" page is still due.
@immutable
class RemoteOnboardingState {
  const RemoteOnboardingState({
    this.registration,
    this.isApproved = false,
    this.hasHouse = false,
    this.profileCompleted = true,
    this.missing = const <String>[],
    this.fullName = '',
    this.phone = '',
    this.email,
    this.emergencyContactName,
    this.emergencyContactPhone,
    this.pendingPhone,
    this.whatsappReminderEnabled = true,
  });

  factory RemoteOnboardingState.fromJson(Map<String, dynamic> json) {
    final reg = json['registration'];
    final missing = json['missing'];
    return RemoteOnboardingState(
      registration: reg is Map
          ? RemoteMyRegistration.fromJson(Map<String, dynamic>.from(reg))
          : null,
      isApproved: json['is_approved'] == true,
      hasHouse: json['has_house'] == true,
      profileCompleted: json['profile_completed'] != false,
      missing: <String>[if (missing is List) ...missing.whereType<String>()],
      fullName: (json['full_name'] as String?) ?? '',
      phone: (json['phone'] as String?) ?? '',
      email: json['email'] as String?,
      emergencyContactName: json['emergency_contact_name'] as String?,
      emergencyContactPhone: json['emergency_contact_phone'] as String?,
      pendingPhone: json['pending_phone'] as String?,
      whatsappReminderEnabled: json['whatsapp_reminder_enabled'] != false,
    );
  }

  final RemoteMyRegistration? registration;
  final bool isApproved;
  final bool hasHouse;
  final bool profileCompleted;

  /// Required fields still empty (`full_name`, `phone`): the page cannot be
  /// skipped while this is not empty.
  final List<String> missing;
  final String fullName;
  final String phone;
  final String? email;
  final String? emergencyContactName;
  final String? emergencyContactPhone;
  final String? pendingPhone;
  final bool whatsappReminderEnabled;

  /// The "Lengkapi data diri" page shows once after approval.
  bool get needsProfilePage => isApproved && !profileCompleted;
}

/// Result of `accept_committee_invite_v2` (0018).
@immutable
class RemoteAcceptedCommitteeInvite {
  const RemoteAcceptedCommitteeInvite({
    required this.complexId,
    this.housePending = false,
    this.pendingApproval = false,
  });

  factory RemoteAcceptedCommitteeInvite.fromJson(Map<String, dynamic> json) {
    final id = json['complex_id'];
    if (id is! String || id.isEmpty) {
      throw const FormatException(
        'Format respon accept_committee_invite_v2 tidak valid',
      );
    }
    return RemoteAcceptedCommitteeInvite(
      complexId: id,
      housePending: json['house_pending'] == true,
      pendingApproval: json['status'] == 'pending_approval',
    );
  }

  final String complexId;
  final bool housePending;

  /// AB-01: the request waits for an executive's approval; the person has no
  /// committee access yet.
  final bool pendingApproval;
}

/// One row of `list_phone_change_requests()` (0024).
@immutable
class RemotePhoneChangeRequest {
  const RemotePhoneChangeRequest({
    required this.userId,
    required this.fullName,
    required this.currentPhone,
    required this.pendingPhone,
    this.houseLabel,
  });

  factory RemotePhoneChangeRequest.fromJson(Map<String, dynamic> json) =>
      RemotePhoneChangeRequest(
        userId: '${json['user_id'] ?? ''}',
        fullName: (json['full_name'] as String?) ?? '-',
        houseLabel: json['house_label'] as String?,
        currentPhone: (json['current_phone'] as String?) ?? '',
        pendingPhone: (json['pending_phone'] as String?) ?? '',
      );

  final String userId;
  final String fullName;
  final String? houseLabel;
  final String currentPhone;
  final String pendingPhone;
}

/// What happened to a bank account save (AB-02, 0080).
enum BankAccountChangeStatus {
  /// Applied right away (first account, or only the label changed).
  applied,

  /// Waiting for another executive's approval.
  pending,

  /// Approved; takes effect at [RemoteBankAccountChange.effectiveAt].
  approved,
}

@immutable
class RemoteBankAccountChange {
  const RemoteBankAccountChange({
    required this.status,
    this.changeId,
    this.bankAccountId,
    this.effectiveAt,
  });

  factory RemoteBankAccountChange.fromJson(Map<String, dynamic> json) {
    final status = switch (json['status']) {
      'berlaku' => BankAccountChangeStatus.applied,
      'menunggu' => BankAccountChangeStatus.pending,
      'disetujui' => BankAccountChangeStatus.approved,
      _ => throw const FormatException(
        'Format respon request_bank_account_change tidak valid',
      ),
    };
    final effective = json['effective_at'];
    return RemoteBankAccountChange(
      status: status,
      changeId: json['change_id'] as String?,
      bankAccountId: json['bank_account_id'] as String?,
      effectiveAt: effective is String ? DateTime.tryParse(effective) : null,
    );
  }

  final BankAccountChangeStatus status;
  final String? changeId;
  final String? bankAccountId;
  final DateTime? effectiveAt;
}

/// One row of `list_bank_account_changes` (AB-02, 0080).
@immutable
class RemoteBankAccountChangeRow {
  const RemoteBankAccountChangeRow({
    required this.id,
    required this.status,
    required this.newBankName,
    required this.newAccountNumber,
    required this.newHolderName,
    required this.requestedByName,
    required this.requestedByMe,
    this.bankAccountId,
    this.oldBankName,
    this.oldAccountMasked,
    this.oldHolderName,
    this.decidedByName,
    this.effectiveAt,
  });

  factory RemoteBankAccountChangeRow.fromJson(Map<String, dynamic> json) {
    final effective = json['effective_at'];
    return RemoteBankAccountChangeRow(
      id: (json['id'] as String?) ?? '',
      status: (json['status'] as String?) ?? '',
      bankAccountId: json['bank_account_id'] as String?,
      oldBankName: json['old_bank_name'] as String?,
      oldAccountMasked: json['old_account_masked'] as String?,
      oldHolderName: json['old_holder_name'] as String?,
      newBankName: (json['new_bank_name'] as String?) ?? '',
      newAccountNumber: (json['new_account_number'] as String?) ?? '',
      newHolderName: (json['new_holder_name'] as String?) ?? '',
      requestedByName: (json['requested_by_name'] as String?) ?? '',
      requestedByMe: json['requested_by_me'] == true,
      decidedByName: json['decided_by_name'] as String?,
      effectiveAt: effective is String ? DateTime.tryParse(effective) : null,
    );
  }

  final String id;

  /// `menunggu`, `disetujui`, `ditolak`, `dibatalkan` or `berlaku`.
  final String status;
  final String? bankAccountId;
  final String? oldBankName;
  final String? oldAccountMasked;
  final String? oldHolderName;
  final String newBankName;
  final String newAccountNumber;
  final String newHolderName;
  final String requestedByName;
  final bool requestedByMe;
  final String? decidedByName;
  final DateTime? effectiveAt;

  bool get isOpen => status == 'menunggu' || status == 'disetujui';
}

/// One row of `list_shared_committee_houses()` (0120): a house used by two
/// or more active officers.
@immutable
class RemoteSharedCommitteeHouse {
  const RemoteSharedCommitteeHouse({
    required this.houseLabel,
    required this.officers,
  });

  factory RemoteSharedCommitteeHouse.fromJson(Map<String, dynamic> json) {
    final raw = json['officers'];
    return RemoteSharedCommitteeHouse(
      houseLabel: (json['house_label'] as String?) ?? '-',
      officers: <RemoteSharedHouseOfficer>[
        if (raw is List)
          for (final item in raw)
            if (item is Map)
              RemoteSharedHouseOfficer(
                userId: '${item['user_id'] ?? ''}',
                fullName: (item['full_name'] as String?) ?? '-',
                roleLabel: (item['role_label'] as String?) ?? '',
              ),
      ],
    );
  }

  /// For example "A-01".
  final String houseLabel;

  /// The ketua first, then by name.
  final List<RemoteSharedHouseOfficer> officers;
}

/// One officer in [RemoteSharedCommitteeHouse.officers].
@immutable
class RemoteSharedHouseOfficer {
  const RemoteSharedHouseOfficer({
    required this.userId,
    required this.fullName,
    required this.roleLabel,
  });

  final String userId;
  final String fullName;
  final String roleLabel;
}

/// One row of `list_committee_join_requests()` (AB-01, 0079).
@immutable
class RemoteCommitteeJoinRequest {
  const RemoteCommitteeJoinRequest({
    required this.id,
    required this.roleCode,
    required this.roleLabel,
    required this.fullName,
    required this.status,
    this.email,
    this.phone,
    this.houseLabel,
    this.invitedByName,
    this.requestedAt,
    this.houseConflict,
  });

  factory RemoteCommitteeJoinRequest.fromJson(Map<String, dynamic> json) {
    final requested = json['requested_at'];
    final role = (json['role_code'] as String?) ?? '';
    return RemoteCommitteeJoinRequest(
      id: '${json['id'] ?? ''}',
      roleCode: role,
      roleLabel: (json['role_label'] as String?) ?? role,
      fullName: (json['full_name'] as String?) ?? '-',
      status: (json['status'] as String?) ?? 'menunggu',
      email: json['email'] as String?,
      phone: json['phone'] as String?,
      houseLabel: json['house_label'] as String?,
      invitedByName: json['invited_by_name'] as String?,
      requestedAt: requested is String ? DateTime.tryParse(requested) : null,
      houseConflict: json['house_conflict'] as String?,
    );
  }

  final String id;
  final String roleCode;
  final String roleLabel;
  final String fullName;

  /// `menunggu`, `disetujui`, `ditolak`, `kedaluwarsa` or `dibatalkan`.
  final String status;
  final String? email;
  final String? phone;
  final String? houseLabel;
  final String? invitedByName;
  final DateTime? requestedAt;

  /// 0118: set when the house is already used by another officer, e.g.
  /// "Rumah A-02 sudah dipakai Budi (Bendahara)."
  final String? houseConflict;

  bool get isOpen => status == 'menunggu';
}
