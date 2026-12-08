import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/device_media_ocr_service.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

/// W01-Masuk: Google login for residents/committee + Satpam PIN entry + quick demo switcher.
class LoginView extends StatelessWidget {
  const LoginView({super.key, required this.repository, required this.nav});

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    final accounts = repository.demoAccounts;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: MobileResponsiveFrame(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[
                        AppColors.brandGreen,
                        AppColors.brandGreenDeep,
                      ],
                    ),
                    borderRadius: BorderRadius.circular(AppSpacing.heroRadius),
                    boxShadow: AppShadows.heroGreen,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              color: Colors.white.withAlpha(32),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(
                              Icons.shield_rounded,
                              color: Colors.white,
                              size: 25,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                const Text(
                                  'Jaga Komplek',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.3,
                                  ),
                                ),
                                Text(
                                  repository.config.complexName,
                                  style: const TextStyle(
                                    color: AppColors.brandGreenTint,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Patroli satpam terpantau, iuran tercatat, warga tenang.',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.brandGreenTint,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                AppSurfaceCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Text(
                        'Masuk sebagai Warga / Pengurus',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Gunakan akun Google tanpa kata sandi tambahan.',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 14),
                      AppPrimaryButton(
                        key: const ValueKey<String>('login_google_btn'),
                        label: 'Lanjutkan dengan Google',
                        icon: Icons.login,
                        onPressed: () {
                          final budi = accounts.firstWhere(
                            (u) =>
                                u.primaryRole == AppRole.warga &&
                                !u.hasCommitteeRole,
                            orElse: () => accounts.first,
                          );
                          repository.switchDemoAccount(
                            budi,
                            mode: AppMode.warga,
                          );
                          nav.go(AppRoute.wargaHome);
                        },
                      ),
                      const SizedBox(height: 10),
                      AppSecondaryButton(
                        key: const ValueKey<String>('login_satpam_link'),
                        label: 'Masuk sebagai Satpam (PIN 6 digit)',
                        icon: Icons.badge_outlined,
                        onPressed: () {
                          final satpam = accounts.firstWhere(
                            (u) => u.primaryRole == AppRole.satpam,
                            orElse: () => accounts.last,
                          );
                          repository.switchDemoAccount(
                            satpam,
                            mode: AppMode.warga,
                          );
                          nav.push(AppRoute.satpamMasukShift);
                        },
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: TextButton.icon(
                              key: const ValueKey<String>(
                                'login_register_link',
                              ),
                              onPressed: () => nav.push(AppRoute.wargaDaftar),
                              icon: const Icon(
                                Icons.home_work_outlined,
                                size: 16,
                              ),
                              label: const Text('Daftarkan rumah'),
                            ),
                          ),
                          Expanded(
                            child: TextButton.icon(
                              onPressed: () => nav.push(AppRoute.wargaPasang),
                              icon: const Icon(
                                Icons.install_mobile_outlined,
                                size: 16,
                              ),
                              label: const Text('Pasang aplikasi'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                const Text(
                  'Coba peran uji coba pilot',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                for (final account in accounts) ...<Widget>[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: AppPressable(
                      key: ValueKey<String>('demo_account_${account.id}'),
                      borderRadius: BorderRadius.circular(18),
                      onTap: () {
                        if (account.primaryRole == AppRole.satpam) {
                          repository.switchDemoAccount(
                            account,
                            mode: AppMode.warga,
                          );
                          nav.push(AppRoute.satpamMasukShift);
                        } else if (account.hasCommitteeRole) {
                          repository.switchDemoAccount(
                            account,
                            mode: AppMode.pengurus,
                          );
                          nav.go(AppRoute.pengurusDashboard);
                        } else {
                          repository.switchDemoAccount(
                            account,
                            mode: AppMode.warga,
                          );
                          nav.go(AppRoute.wargaHome);
                        }
                      },
                      child: AppSurfaceCard(
                        child: Row(
                          children: <Widget>[
                            CircleAvatar(
                              backgroundColor: AppColors.brandGreenSoft,
                              foregroundColor: AppColors.brandGreen,
                              child: Text(
                                account.fullName.characters
                                    .take(2)
                                    .toString()
                                    .toUpperCase(),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    account.fullName,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    account.hasCommitteeRole
                                        ? 'Pengurus (${account.committeePositions.first.label}) · Rumah ${account.houseIds.first.replaceAll('house_', '')}'
                                        : account.primaryRole == AppRole.satpam
                                        ? 'Satpam · PIN demo 123456'
                                        : 'Warga · Rumah ${account.houseIds.first.replaceAll('house_', '')}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.chevron_right,
                              color: AppColors.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// S01-Masuk-shift: Guard 6-digit PIN + mandatory selfie check-in.
class GuardShiftCheckInView extends StatefulWidget {
  const GuardShiftCheckInView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<GuardShiftCheckInView> createState() => _GuardShiftCheckInViewState();
}

class _GuardShiftCheckInViewState extends State<GuardShiftCheckInView> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _pinController = TextEditingController();
  late String? _selectedGuardId = widget.repository.currentGuard?.id;
  bool _selfieCaptured = false;
  bool _isCapturingSelfie = false;
  Uint8List? _selfieBytes;
  String? _errorMessage;

  Future<void> _captureSelfie() async {
    if (_isCapturingSelfie) return;
    setState(() {
      _isCapturingSelfie = true;
      _errorMessage = null;
    });
    try {
      final result = await widget.repository.mediaOcrService.capturePhoto(
        preferFrontCamera: true,
        maxDimension: DeviceMediaOcrService.patrolMaxDimension,
        jpegQuality: DeviceMediaOcrService.patrolJpegQuality,
      );
      if (!mounted) return;
      if (result == null) {
        setState(() => _isCapturingSelfie = false);
        return;
      }
      setState(() {
        _selfieBytes = result.bytes;
        _selfieCaptured = true;
        _isCapturingSelfie = false;
      });
    } on MediaOcrException catch (e) {
      if (!mounted) return;
      if (e.isPluginUnavailable && widget.repository.isDemoMode) {
        // Demo only (web/desktop without native camera).
        setState(() {
          _selfieCaptured = true;
          _isCapturingSelfie = false;
        });
        return;
      }
      setState(() {
        _isCapturingSelfie = false;
        _errorMessage = e.message;
      });
    }
  }

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? true)) {
      return;
    }
    final guardId = _selectedGuardId;
    if (guardId == null) {
      setState(() => _errorMessage = 'Pilih nama Anda dulu.');
      return;
    }
    final result = widget.repository.startGuardShift(
      guardId: guardId,
      enteredPin: _pinController.text.trim(),
      selfieCaptured: _selfieCaptured,
    );
    if (result.isFailure) {
      setState(() => _errorMessage = result.errorOrNull!.message);
      return;
    }
    setState(() => _errorMessage = null);
    unawaited(
      Future<void>.microtask(() {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Shift dimulai. Selamat bertugas di pos!'),
          ),
        );
      }),
    );
    widget.nav.go(AppRoute.satpamHome);
  }

  @override
  Widget build(BuildContext context) {
    final guards = widget.repository.guards;
    final selectedId = _selectedGuardId;
    final pinRecord = selectedId == null
        ? null
        : widget.repository.pinAuthService.recordFor(selectedId);
    final assignment = selectedId == null
        ? null
        : widget.repository.checkInAssignmentFor(selectedId);
    final shiftTitle = selectedId == null
        ? 'Pilih nama Anda di bawah'
        : assignment == null
        ? 'Belum ada jadwal Anda saat ini'
        : '${assignment.shiftConfig.label} · ${WibDateTime.formatClock(assignment.startWib)}–${WibDateTime.formatClock(assignment.endWib)} WIB';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Masuk shift satpam'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (!widget.nav.pop()) {
              widget.nav.go(AppRoute.login);
            }
          },
        ),
      ),
      body: MobileResponsiveFrame(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.darkInk,
                  borderRadius: BorderRadius.circular(AppSpacing.heroRadius),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const StatusPill(
                      label: 'HP Pos Komplek Terdaftar',
                      tone: SemanticTone.success,
                      icon: Icons.verified_user_outlined,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      shiftTitle,
                      style: Theme.of(
                        context,
                      ).textTheme.titleLarge?.copyWith(color: Colors.white),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Minimal 3 ronde patroli (setiap 3 jam · toleransi 15 mnt)',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textOnDarkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              AppSurfaceCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'Pilih nama satpam',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: guards.map((g) {
                        final selected = g.id == _selectedGuardId;
                        return ChoiceChip(
                          label: Text(g.fullName),
                          selected: selected,
                          onSelected: (_) {
                            setState(() {
                              _selectedGuardId = g.id;
                              _errorMessage = null;
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'PIN 6 digit',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Form(
                      key: _formKey,
                      autovalidateMode: AutovalidateMode.onUserInteraction,
                      child: TextFormField(
                        key: const ValueKey<String>('guard_pin_field'),
                        controller: _pinController,
                        keyboardType: TextInputType.number,
                        inputFormatters: <TextInputFormatter>[
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(6),
                        ],
                        validator: AppInputValidators.validatePin,
                        obscureText: true,
                        maxLength: 6,
                        decoration: const InputDecoration(
                          hintText: 'Masukkan 6 digit PIN',
                          counterText: '',
                          prefixIcon: Icon(Icons.lock_outline),
                        ),
                      ),
                    ),
                    if (pinRecord != null && pinRecord.isLocked) ...<Widget>[
                      const SizedBox(height: 8),
                      const StatusPill(
                        label: 'PIN terkunci (5x salah) — hubungi koordinator',
                        tone: SemanticTone.danger,
                      ),
                    ],
                    const SizedBox(height: 12),
                    if (_selfieBytes != null) ...<Widget>[
                      AppPhotoThumbnail(
                        height: 148,
                        imageBytes: _selfieBytes,
                        label: 'Selfie awal shift',
                        subtitle: 'Ketuk untuk perbesar',
                        badgeLabel: 'Selfie pos',
                        onTap: () => AppPhotoViewerDialog.show(
                          context,
                          items: <PhotoGalleryItem>[
                            PhotoGalleryItem(
                              title: 'Selfie masuk shift',
                              subtitle: 'Bukti kehadiran satpam di pos komplek',
                              imageBytes: _selfieBytes,
                              badgeLabel: 'Terlampir',
                              accentIcon: Icons.camera_front_rounded,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    OutlinedButton.icon(
                      key: const ValueKey<String>('capture_selfie_btn'),
                      onPressed: _isCapturingSelfie ? null : _captureSelfie,
                      icon: const Icon(Icons.camera_front_rounded, size: 18),
                      label: Text(
                        _isCapturingSelfie
                            ? 'Membuka kamera depan...'
                            : _selfieBytes != null
                            ? 'Ambil ulang selfie di pos'
                            : 'Ambil selfie di pos (Kamera depan)',
                      ),
                    ),
                    const SizedBox(height: 6),
                    StatusPill(
                      key: const ValueKey<String>('selfie_status_pill'),
                      label: _selfieCaptured
                          ? 'Selfie awal shift tersimpan'
                          : 'Selfie wajib diambil langsung di pos',
                      tone: _selfieCaptured
                          ? SemanticTone.success
                          : SemanticTone.warning,
                      icon: _selfieCaptured
                          ? Icons.check_circle_outline
                          : Icons.camera_front_outlined,
                    ),
                    if (_errorMessage != null) ...<Widget>[
                      const SizedBox(height: 8),
                      StatusPill(
                        label: _errorMessage!,
                        tone: SemanticTone.danger,
                      ),
                    ],
                    const SizedBox(height: 16),
                    AppPrimaryButton(
                      key: const ValueKey<String>('start_shift_btn'),
                      label: 'Mulai shift',
                      icon: Icons.play_arrow_rounded,
                      onPressed: _submit,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
