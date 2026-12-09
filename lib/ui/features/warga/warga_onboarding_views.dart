import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/features/onboarding/onboarding_views.dart';
import 'package:jaga_komplek/ui/features/warga/warga_shell.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// W02-Daftar-rumah: Self-registration after Google sign-in.
class RegisterHouseView extends StatefulWidget {
  const RegisterHouseView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<RegisterHouseView> createState() => _RegisterHouseViewState();
}

class _RegisterHouseViewState extends State<RegisterHouseView> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _joinCodeController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _blockController = TextEditingController();
  final TextEditingController _numberController = TextEditingController();
  HouseMemberType _memberType = HouseMemberType.owner;
  bool _prefilledFromSession = false;
  bool _submitting = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_prefilledFromSession) return;
    _prefilledFromSession = true;
    final session = AppSessionScope.maybeOf(context);
    if (session != null && !widget.repository.isDemoMode) {
      final code = session.activeJoinCode ?? widget.repository.joinCode;
      if (_joinCodeController.text.isEmpty && code.isNotEmpty) {
        _joinCodeController.text = code;
      }
      final firebaseUser = session.cloudAuth?.currentFirebaseUser;
      if (firebaseUser != null) {
        if (_nameController.text.isEmpty &&
            (firebaseUser.displayName ?? '').trim().isNotEmpty) {
          _nameController.text = firebaseUser.displayName!.trim();
        }
        if (_emailController.text.isEmpty &&
            (firebaseUser.email ?? '').trim().isNotEmpty) {
          _emailController.text = firebaseUser.email!.trim();
        }
      }
    }
  }

  @override
  void dispose() {
    _joinCodeController.dispose();
    _blockController.dispose();
    _numberController.dispose();
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  String _memberTypeCode(HouseMemberType type) => switch (type) {
    HouseMemberType.owner => 'owner',
    HouseMemberType.tenant => 'tenant',
    HouseMemberType.family => 'family',
    HouseMemberType.heirRepresentative => 'heir_representative',
  };

  Future<void> _submitRegistration() async {
    if (_submitting) return;
    if (!_formKey.currentState!.validate()) return;
    final session = AppSessionScope.maybeOf(context);
    final cloudAuth = session?.cloudAuth;

    if (!widget.repository.isDemoMode && cloudAuth != null) {
      final joinCode = _joinCodeController.text.trim().toUpperCase();
      if (joinCode.length < 4) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Masukkan kode komplek dari pengurus terlebih dahulu.',
            ),
          ),
        );
        return;
      }
      setState(() => _submitting = true);
      try {
        final remoteRes = await cloudAuth.rpcGateway
            .submitRegistrationByAddress(
              joinCode: joinCode,
              fullName: _nameController.text.trim(),
              phone: _phoneController.text.trim(),
              block: _blockController.text.trim(),
              number: _numberController.text.trim(),
              memberType: _memberTypeCode(_memberType),
            );
        if (!mounted) return;
        if (remoteRes.isFailure) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(remoteRes.errorOrNull!.message)),
          );
          return;
        }
        session!.activeJoinCode = joinCode;
        await session.refreshCloudMemberships();
        if (!mounted) return;
      } finally {
        if (mounted) {
          setState(() => _submitting = false);
        }
      }
    }

    final res = widget.repository.submitResidentRegistrationByAddress(
      fullName: _nameController.text,
      phone: _phoneController.text,
      email: _emailController.text,
      block: _blockController.text,
      number: _numberController.text,
      memberType: _memberType,
    );
    if (res.isFailure) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(res.errorOrNull!.message)));
      return;
    }
    widget.nav.push(AppRoute.wargaMenunggu);
  }

  @override
  Widget build(BuildContext context) {
    final typed = KomplekOnboarding.normalizeAddress(
      _blockController.text,
      _numberController.text,
    );
    final match = typed == null
        ? null
        : widget.repository.findHouseByAddress(typed.block, typed.number);
    final addressHint = typed == null
        ? 'Ketik blok dan nomor rumah Anda.'
        : match != null
        ? 'Rumah ${match.displayLabel} (${match.gang}) ada di daftar komplek.'
        : 'Rumah ${typed.block}-${typed.number} belum ada di daftar. Otomatis ditambahkan setelah pengurus menyetujui.';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Daftarkan rumah Anda'),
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
          child: Form(
            key: _formKey,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                AppSurfaceCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        widget.repository.config.complexName,
                        style: AppTypography.title(17, weight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Isi blok dan nomor rumah sendiri. Pengurus tinggal menyetujui.',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (!widget.repository.isDemoMode &&
                          AppSessionScope.maybeOf(context)?.cloudAuth !=
                              null) ...<Widget>[
                        TextFormField(
                          key: const ValueKey<String>('reg_join_code_field'),
                          controller: _joinCodeController,
                          textCapitalization: TextCapitalization.characters,
                          inputFormatters: AppInputFormatters.shortText,
                          validator: (v) => (v ?? '').trim().length < 4
                              ? 'Kode komplek minimal 4 karakter.'
                              : null,
                          decoration: const InputDecoration(
                            labelText: 'Kode komplek',
                            hintText: 'Contoh: MELATI',
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        key: const ValueKey<String>('reg_name_field'),
                        controller: _nameController,
                        inputFormatters: AppInputFormatters.personName,
                        textCapitalization: TextCapitalization.words,
                        validator: AppInputValidators.validateFullName,
                        decoration: const InputDecoration(
                          labelText: 'Nama lengkap sesuai KTP',
                          hintText: 'Contoh: Hendro Kusuma',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        key: const ValueKey<String>('reg_phone_field'),
                        controller: _phoneController,
                        inputFormatters: AppInputFormatters.phone,
                        keyboardType: TextInputType.phone,
                        validator: (v) =>
                            AppInputValidators.validateIndonesianPhone(
                              v,
                              fieldName: 'Nomor WhatsApp',
                            ),
                        decoration: const InputDecoration(
                          labelText: 'Nomor WhatsApp aktif',
                          hintText: 'Contoh: 0812-8899-8737',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        key: const ValueKey<String>('reg_email_field'),
                        controller: _emailController,
                        inputFormatters: AppInputFormatters.email,
                        keyboardType: TextInputType.emailAddress,
                        validator: (v) => AppInputValidators.validateEmail(v),
                        decoration: const InputDecoration(
                          labelText: 'Email aktif (opsional)',
                          hintText: 'nama@email.com',
                        ),
                      ),
                      const SizedBox(height: 12),
                      AddressFields(
                        block: _blockController,
                        number: _numberController,
                        keyPrefix: 'reg',
                        helper: addressHint,
                        onChanged: () => setState(() {}),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Status di rumah',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children:
                            <HouseMemberType>[
                              HouseMemberType.owner,
                              HouseMemberType.tenant,
                              HouseMemberType.family,
                            ].map((t) {
                              final label = switch (t) {
                                HouseMemberType.owner => 'Pemilik',
                                HouseMemberType.tenant => 'Penyewa',
                                HouseMemberType.family => 'Anggota keluarga',
                                HouseMemberType.heirRepresentative =>
                                  'Ahli waris',
                              };
                              return ChoiceChip(
                                label: Text(label),
                                selected: _memberType == t,
                                onSelected: (_) =>
                                    setState(() => _memberType = t),
                              );
                            }).toList(),
                      ),
                      const SizedBox(height: 18),
                      AppPrimaryButton(
                        key: const ValueKey<String>('reg_submit_btn'),
                        label: _submitting
                            ? 'Mengirim pendaftaran...'
                            : 'Kirim pendaftaran',
                        icon: Icons.how_to_reg_outlined,
                        onPressed: _submitting ? null : _submitRegistration,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// W03-Menunggu-persetujuan: Waiting state after self-registration.
class PendingApprovalView extends StatelessWidget {
  const PendingApprovalView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    final latest = repository.registrationRequests.isNotEmpty
        ? repository.registrationRequests.first
        : null;
    final ketua = repository.demoAccounts
        .where((u) => u.committeePositions.contains(CommitteePosition.ketua))
        .firstOrNull;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Menunggu persetujuan'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => nav.go(AppRoute.login),
        ),
      ),
      body: MobileResponsiveFrame(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              AppSurfaceCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const StatusPill(
                      label: 'Menunggu persetujuan pengurus',
                      tone: SemanticTone.warning,
                      icon: Icons.hourglass_top_outlined,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      latest != null
                          ? '${latest.fullName} · Rumah ${latest.houseLabel}'
                          : 'Pendaftaran rumah terkirim',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Ketua atau Sekretaris akan memeriksa data Anda. Jika disetujui, semua fitur iuran dan keamanan langsung aktif.',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (ketua != null && ketua.phone.isNotEmpty) ...<Widget>[
                      AppSecondaryButton(
                        label:
                            'Hubungi Ketua (${AppInputValidators.formatIndonesianPhone(ketua.phone)})',
                        icon: Icons.call_outlined,
                        onPressed: () {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Menghubungi ${ketua.fullName}...'),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 10),
                    ],
                    AppPrimaryButton(
                      label: 'Kembali ke Masuk / Uji coba demo',
                      onPressed: () => nav.go(AppRoute.login),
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

/// W05-Daftarkan-penyewa: Homeowner registers a tenant with lease end date.
class RegisterTenantView extends StatefulWidget {
  const RegisterTenantView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  State<RegisterTenantView> createState() => _RegisterTenantViewState();
}

class _RegisterTenantViewState extends State<RegisterTenantView> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  int _leaseMonths = 12;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final house = widget.repository.currentHouse;
    final endDate = widget.repository.nowWib.add(
      Duration(days: _leaseMonths * 30),
    );

    return WargaShell(
      nav: widget.nav,
      title: 'Daftarkan penyewa',
      titleBadge: house.displayLabel,
      showBackButton: true,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              AppSurfaceCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Selama masa sewa aktif, penyewa dapat melihat tagihan bulanan dan mengakses tombol darurat pos satpam.',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _nameController,
                      inputFormatters: AppInputFormatters.personName,
                      textCapitalization: TextCapitalization.words,
                      validator: (v) => AppInputValidators.validateFullName(
                        v,
                        fieldName: 'Nama penyewa',
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Nama penyewa',
                        hintText: 'Contoh: Mas Rizky',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _phoneController,
                      inputFormatters: AppInputFormatters.phone,
                      keyboardType: TextInputType.phone,
                      validator: (v) =>
                          AppInputValidators.validateIndonesianPhone(
                            v,
                            fieldName: 'Nomor HP penyewa',
                          ),
                      decoration: const InputDecoration(
                        labelText: 'Nomor HP / WhatsApp penyewa',
                        hintText: 'Contoh: 0812-8899-8737',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _emailController,
                      inputFormatters: AppInputFormatters.email,
                      keyboardType: TextInputType.emailAddress,
                      validator: (v) => AppInputValidators.validateEmail(v),
                      decoration: const InputDecoration(
                        labelText: 'Email penyewa (opsional)',
                        hintText: 'penyewa@email.com',
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Masa sewa berlaku',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: <int>[6, 12, 24].map((m) {
                        return ChoiceChip(
                          label: Text('$m bulan'),
                          selected: _leaseMonths == m,
                          onSelected: (_) => setState(() => _leaseMonths = m),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Berakhir sekitar: ${WibDateTime.formatDayMonthYear(endDate)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    AppPrimaryButton(
                      label: 'Daftarkan penyewa',
                      icon: Icons.person_add_outlined,
                      onPressed: () {
                        if (!_formKey.currentState!.validate()) return;
                        final res = widget.repository.registerTenantByOwner(
                          tenantName: _nameController.text,
                          tenantPhone: _phoneController.text,
                          tenantEmail: _emailController.text,
                          leaseEndDateWib: endDate,
                        );
                        if (res.isFailure) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(res.errorOrNull!.message)),
                          );
                          return;
                        }
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Penyewa diajukan dan menunggu persetujuan pengurus.',
                            ),
                          ),
                        );
                        widget.nav.pop();
                      },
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

/// W06-Notifikasi: Granular push/WhatsApp notification preferences.
class NotificationSettingsView extends StatelessWidget {
  const NotificationSettingsView({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    final pref = repository.notificationPreference;

    return WargaShell(
      nav: nav,
      title: 'Pengaturan notifikasi',
      showBackButton: true,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (!repository.isDemoMode &&
                AppSessionScope.maybeOf(context)?.cloudAuth !=
                    null) ...<Widget>[
              _PushActivationCard(session: AppSessionScope.maybeOf(context)!),
              const SizedBox(height: 12),
            ],
            AppSurfaceCard(
              child: Column(
                children: <Widget>[
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: pref.whatsappReminder,
                    onChanged: (v) => repository.updateNotificationPreferences(
                      pref.copyWith(whatsappReminder: v),
                    ),
                    title: const Text(
                      'Pengingat iuran bulanan',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Tanggal 1 terbit tagihan & pengingat mendekati tanggal 10',
                    ),
                  ),
                  const Divider(height: 1),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: pref.announcements,
                    onChanged: (v) => repository.updateNotificationPreferences(
                      pref.copyWith(announcements: v),
                    ),
                    title: const Text(
                      'Pengumuman pengurus komplek',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Kerja bakti, rapat warga, dan info penting',
                    ),
                  ),
                  if (repository.config.featureFlags.bukuTamu) ...<Widget>[
                    const Divider(height: 1),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      value: pref.guestAlerts,
                      onChanged: (v) =>
                          repository.updateNotificationPreferences(
                            pref.copyWith(guestAlerts: v),
                          ),
                      title: const Text(
                        'Persetujuan tamu di gerbang',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: const Text(
                        'Konfirmasi 1 ketukan saat tamu menuju rumah Anda',
                      ),
                    ),
                  ],
                  const Divider(height: 1),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: pref.packages,
                    onChanged: (v) => repository.updateNotificationPreferences(
                      pref.copyWith(packages: v),
                    ),
                    title: const Text(
                      'Titipan paket di pos satpam',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Kode ambil paket saat kurir menitipkan di pos',
                    ),
                  ),
                  const Divider(height: 1),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: pref.patrolReports,
                    onChanged: (v) => repository.updateNotificationPreferences(
                      pref.copyWith(patrolReports: v),
                    ),
                    title: const Text(
                      'Ringkasan patroli malam',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Notifikasi ringkas setiap pagi jam 07.00 WIB',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// W42-Pasang-aplikasi: iPhone Safari PWA & Android Chrome installation steps.
class InstallAppGuideView extends StatelessWidget {
  const InstallAppGuideView({super.key, required this.nav});

  final AppNavigationController nav;

  @override
  Widget build(BuildContext context) {
    return WargaShell(
      nav: nav,
      title: 'Pasang aplikasi ke layar utama',
      showBackButton: true,
      body: const SingleChildScrollView(
        padding: EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppSurfaceCard(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  StatusPill(
                    label: 'Pengguna iPhone (Safari · iOS 16.4+)',
                    tone: SemanticTone.success,
                  ),
                  SizedBox(height: 10),
                  Text(
                    '1. Buka halaman Jaga Komplek di browser Safari.\n'
                    '2. Ketuk ikon Bagikan (kotak dengan panah ke atas) di bagian bawah.\n'
                    '3. Pilih "Tambah ke Layar Utama" (Add to Home Screen).\n'
                    '4. Ketuk "Tambah" di pojok kanan atas.\n'
                    '5. Buka aplikasi dari ikon di Layar Utama, lalu masuk ke Profil → Pengaturan Notifikasi → ketuk "Aktifkan notifikasi" agar alarm darurat & verifikasi iuran masuk.',
                    style: TextStyle(fontSize: 13, height: 1.5),
                  ),
                ],
              ),
            ),
            SizedBox(height: 12),
            AppSurfaceCard(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  StatusPill(
                    label: 'Pengguna Android (Play Store / Chrome)',
                    tone: SemanticTone.neutral,
                  ),
                  SizedBox(height: 10),
                  Text(
                    '1. Unduh aplikasi Jaga Komplek dari Play Store, atau\n'
                    '2. Buka di Google Chrome lalu ketuk menu ⋮ -> "Tambahkan ke layar utama".',
                    style: TextStyle(fontSize: 13, height: 1.5),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PushActivationCard extends StatefulWidget {
  const _PushActivationCard({required this.session});

  final AppSession session;

  @override
  State<_PushActivationCard> createState() => _PushActivationCardState();
}

class _PushActivationCardState extends State<_PushActivationCard> {
  bool _busy = false;
  bool _enabled = false;

  Future<void> _activate() async {
    if (_busy) return;
    final cloudAuth = widget.session.cloudAuth;
    if (cloudAuth == null) return;
    setState(() => _busy = true);
    try {
      final res = await cloudAuth.pushService.requestPermissionAndRegister();
      if (!mounted) return;
      if (res.isSuccess) {
        setState(() => _enabled = true);
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.isSuccess
                ? 'Notifikasi perangkat aktif! Info darurat & iuran akan langsung masuk.'
                : res.errorOrNull!.message,
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final active =
        _enabled ||
        (widget.session.cloudAuth?.pushService.registeredToken != null);
    return AppSurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          StatusPill(
            label: active ? 'Notifikasi perangkat aktif' : 'Belum diaktifkan',
            tone: active ? SemanticTone.success : SemanticTone.warning,
            icon: active
                ? Icons.notifications_active_outlined
                : Icons.notifications_off_outlined,
          ),
          const SizedBox(height: 8),
          Text(
            'Aktifkan notifikasi supaya alarm darurat, status verifikasi iuran, dan jadwal patroli masuk langsung ke HP Anda.',
            style: TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          AppPrimaryButton(
            key: const ValueKey<String>('activate_push_btn'),
            label: _busy
                ? 'Mengaktifkan notifikasi...'
                : active
                ? 'Perbarui token notifikasi'
                : 'Aktifkan notifikasi di perangkat ini',
            icon: Icons.notifications_active_rounded,
            onPressed: _busy ? null : _activate,
          ),
        ],
      ),
    );
  }
}
