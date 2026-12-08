# Upgrade Flutter (P2.5)

Status per 9 Desember 2026: CI dikunci ke **Flutter 3.38.x**. Stable terbaru **3.50.2**.

## Hasil uji di 3.50.2

- `flutter analyze`: 0 error, 0 warning. Sisa hanya info `deprecated_member_use`
  (impor `package:flutter/material.dart`, `cupertino.dart`, dan
  `GlobalMaterialLocalizations` dari `flutter_localizations`).
- `flutter test`: semua lulus (hapus folder `build/` dulu bila sebelumnya dibangun
  dengan versi lama; shader `ink_sparkle.frag` lama membuat 2 tes gagal).
- Satu error kompilasi sudah diperbaiki di repo: `CupertinoPageTransitionsBuilder`
  pindah dari pustaka material ke cupertino di 3.50, jadi `app_theme.dart` kini
  mengimpor keduanya (aman di 3.38 maupun 3.50).

CI menjalankan job **Canary - Latest Flutter Stable** (tidak memblokir PR) agar
kerusakan baru di versi stable berikutnya terlihat lebih awal.

## Langkah upgrade (setelah pilot stabil)

1. Ganti `flutter-version: '3.38.x'` menjadi `'3.50.x'` di
   `.github/workflows/ci.yml` dan `deploy.yml`; naikkan `environment.sdk` di
   `pubspec.yaml` ke `^3.14.0`.
2. Migrasi impor desain (Material & Cupertino kini paket terpisah):

   ```sh
   dart fix --apply --code=migrate_design_widgets
   flutter pub add material_ui cupertino_ui
   dart fix --apply
   ```

3. Lokalisasi: `flutter_localizations` masih mengekspor delegate lama.
   - `lib/core/l10n/regional_localizations_delegates.dart`: ganti
     `GlobalMaterialLocalizations` / `GlobalCupertinoLocalizations` ke versi dari
     `material_ui` / `cupertino_ui`; impor `flutter_localizations` dengan
     `show GlobalWidgetsLocalizations` bila masih perlu.
   - `MaterialApp.localizationsDelegates`: pakai
     `[AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates]`,
     bukan `AppLocalizations.localizationsDelegates` (di 3.50 bahasa selain
     Inggris gagal untuk widget Material bila memakai delegate lama).
   - Tambah `header: '// ignore_for_file: deprecated_member_use'` di `l10n.yaml`
     sampai perbaikan gen-l10n (flutter/flutter#191072) masuk stable.
4. Cek paket pihak ketiga yang menerima tipe Material di API-nya (mis. `ColorScheme`,
   `TextTheme`); bila belum migrasi, bungkus app dengan
   `MaterialUiCompatibilityBridge` di `MaterialApp.builder` untuk sementara.
5. `flutter analyze && flutter test`, lalu uji manual 3 bahasa daerah (JV/SU/BEW)
   karena delegate regional paling rawan.

Referensi: https://docs.flutter.dev/release/breaking-changes/material-ui-and-cupertino-ui
