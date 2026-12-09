# Aset brand JagaKomplek (Melati Asri)

Sumber vektor ikon launcher dan ilustrasi slide intro. Warna: navy `#021141`/`#1A2756`, emas `#D9A144`, alabaster `#FCF9F2`, motif kawung.

| File | Dipakai untuk |
| --- | --- |
| `app_icon.svg` | `android/.../mipmap-*/ic_launcher*.png`, `web/icons/Icon-*.png`, `web/favicon.png` |
| `app_icon_foreground.svg` | `mipmap-*/ic_launcher_foreground.png` (ikon adaptif Android 8+ dan splash Android 12+) |
| `app_icon_maskable.svg` | `web/icons/Icon-maskable-*.png` (PWA) |
| `intro_*.svg` | `assets/illustrations/intro_*.png` (1200×900) di `IntroSplashView` |

Ekspor ulang ke PNG dengan browser headless (mis. Playwright, latar transparan) lalu kecilkan ke ukuran tiap folder mipmap: 48/72/96/144/192 px untuk ikon, 108/162/216/324/432 px untuk foreground.
