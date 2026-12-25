import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/idempotency_key.dart';
import 'package:jaga_komplek/core/utils/indonesian_banks.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/device_location_service.dart';
import 'package:jaga_komplek/data/services/share_service.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/guard_models.dart';
import 'package:jaga_komplek/domain/models/onboarding_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/formatters/rupiah_input_formatter.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/bank_name_field.dart';
import 'package:jaga_komplek/ui/core/widgets/contact_picker_button.dart';
import 'package:jaga_komplek/ui/core/widgets/dispose_on_unmount.dart';
import 'package:jaga_komplek/ui/core/widgets/house_has_committee_dialog.dart';
import 'package:jaga_komplek/ui/core/widgets/note_dialog.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/features/pengurus/admin_legacy_migration_view.dart';
import 'package:jaga_komplek/ui/features/pengurus/check_in_point_views.dart';
import 'package:jaga_komplek/ui/features/pengurus/guard_readiness_actions.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Tahap 4: "Kesiapan komplek". One card that says what is still missing
/// before residents, guards and the treasurer can rely on the app. Required
/// items are ticked from real data on the server; optional items can be
/// skipped. On the home screen it hides once every required item is done, and
/// it always stays reachable from "Pengurus & pengaturan".
class ComplexReadinessCard extends StatelessWidget {
  const ComplexReadinessCard({
    super.key,
    required this.repository,
    required this.nav,
  });

  final KomplekRepository repository;
  final AppNavigationController nav;

  /// Whether the home screen still needs the card.
  static bool shouldShowOnHome(KomplekRepository repository) =>
      repository.currentUser.hasCommitteeRole &&
      !repository.readiness.allRequiredDone;

  /// The guided steps after "Komplek siap" are still open: the ketua has no
  /// other pengurus yet, or the ketua or koordinator keamanan has no guard
  /// schedule yet.
  static bool showSetupButton(KomplekRepository repository) {
    final user = repository.currentUser;
    if (!user.canManageCommitteeFeatures) return false;
    final r = repository.readiness;
    return !r.isDone(ReadinessItem.pengurusBergabung) ||
        !r.isDone(ReadinessItem.jadwalShift);
  }

  @override
  Widget build(BuildContext context) {
    final readiness = repository.readiness;
    final done = readiness.requiredDoneCount;
    final total = readiness.requiredTotal;
    final optional = ReadinessItem.values.where((i) => i.isOptional).toList();
    final optionalOpen = optional.where((i) => !readiness.isSettled(i)).length;
    return AppSurfaceCard(
      key: const ValueKey<String>('readiness_card'),
      padding: const EdgeInsets.all(16),
      borderColor: readiness.allRequiredDone ? null : AppColors.primary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Kesiapan komplek',
                  style: TextStyle(
                    fontFamily: AppTypography.displayFont,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              StatusPill(
                key: const ValueKey<String>('readiness_count'),
                label: '$done dari $total wajib',
                tone: readiness.allRequiredDone
                    ? SemanticTone.success
                    : SemanticTone.warning,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            readiness.allRequiredDone
                ? 'Semua yang wajib sudah siap. Yang opsional bisa dilengkapi kapan saja.'
                : 'Ketuk tiap baris untuk melengkapinya. Centang muncul sendiri setelah datanya tersimpan.',
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          if (showSetupButton(repository)) ...<Widget>[
            const SizedBox(height: 12),
            AppPrimaryButton(
              key: const ValueKey<String>('readiness_setup_btn'),
              label: 'Lanjutkan persiapan: pengurus, shift, satpam',
              icon: Icons.playlist_add_check_rounded,
              onPressed: () => nav.push(AppRoute.pengurusPersiapan),
            ),
          ],
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: total == 0 ? 1 : done / total,
              minHeight: 6,
              backgroundColor: AppColors.border,
              color: AppColors.primary,
            ),
          ),
          for (final section in ReadinessSection.values)
            if (section != ReadinessSection.opsional) ...<Widget>[
              const SizedBox(height: 14),
              Text(
                section.title,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
              for (final item in ReadinessItem.values.where(
                (i) => i.section == section,
              ))
                _ReadinessRow(
                  item: item,
                  readiness: readiness,
                  action: _actionFor(context, item),
                ),
            ],
          const SizedBox(height: 8),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: const ValueKey<String>('readiness_optional'),
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              title: Text(
                optionalOpen == 0
                    ? 'Opsional (selesai)'
                    : 'Opsional ($optionalOpen belum)',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                'Tidak menghalangi warga dan satpam memakai aplikasi.',
                style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
              ),
              children: <Widget>[
                for (final item in optional)
                  _ReadinessRow(
                    item: item,
                    readiness: readiness,
                    action: _actionFor(context, item),
                    onSkip:
                        repository.currentUser.isReadOnlyCommittee ||
                            readiness.isSettled(item)
                        ? null
                        : () => unawaited(
                            skipReadinessItem(context, repository, item),
                          ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  (String, VoidCallback)? _actionFor(BuildContext context, ReadinessItem item) {
    final user = repository.currentUser;
    if (!user.canManageCommitteeFeatures) return null;
    final done = repository.readiness.isDone(item);
    return switch (item) {
      ReadinessItem.pengurusBergabung => (
        done ? 'Lihat' : 'Kirim link',
        () => showInviteCommitteeSheet(context, repository),
      ),
      // Jadwal shift diterbitkan dari halaman Terbitkan Jadwal terpisah.
      ReadinessItem.jadwalShift => (
        done ? 'Ubah' : 'Atur',
        done
            ? () => nav.push(AppRoute.pengurusTerbitkanJadwal)
            : () => showShiftSetupSheet(context, repository),
      ),
      ReadinessItem.satpamTerdaftar => (
        done ? 'Lihat' : 'Tambah',
        done
            ? () => nav.selectAdminSection('Jadwal & patroli', subTab: 'satpam')
            : () => nav.push(AppRoute.pengurusTambahSatpam),
      ),
      ReadinessItem.hpSatpamAktif || ReadinessItem.masukShiftPertama => (
        done ? 'Lihat' : 'Buat QR',
        () => nav.push(AppRoute.pengurusQrHpPos),
      ),
      ReadinessItem.titikPatroli => (
        done ? 'Lihat' : 'Atur',
        () => showCheckpointSheet(context, repository),
      ),
      ReadinessItem.rekening => (
        done ? 'Ubah' : 'Isi',
        () => showBankAccountSheet(context, repository),
      ),
      ReadinessItem.saldoAwal => (
        done ? 'Ubah' : 'Isi',
        () => showOpeningBalanceSheet(context, repository),
      ),
      ReadinessItem.linkWarga => (
        'Bagikan',
        () => showInviteResidentsSheet(context, repository),
      ),
      ReadinessItem.wargaPertama => (
        'Buka',
        () => nav.selectAdminSection('Rumah & warga'),
      ),
      ReadinessItem.titikAbsen => (
        done ? 'Lihat' : 'Atur',
        () => showCheckInPointSheet(context, repository),
      ),
      ReadinessItem.tunggakanLama => (
        'Buka',
        () => openLegacyMigrationView(context, repository),
      ),
      ReadinessItem.infoKomplek => (
        done ? 'Tambah' : 'Isi',
        () => showComplexInfoSheet(context, repository),
      ),
      ReadinessItem.aturanPoin => (
        'Buka',
        () => nav.selectAdminSection('Jadwal & patroli'),
      ),
      ReadinessItem.imporExcel => (
        'Buka',
        () => nav.selectAdminSection('Sistem & setup'),
      ),
    };
  }
}

class _ReadinessRow extends StatelessWidget {
  const _ReadinessRow({
    required this.item,
    required this.readiness,
    this.action,
    this.onSkip,
  });

  final ReadinessItem item;
  final ComplexReadiness readiness;
  final (String, VoidCallback)? action;
  final VoidCallback? onSkip;

  @override
  Widget build(BuildContext context) {
    final isDone = readiness.isDone(item);
    final isSkipped = readiness.isSkipped(item);
    return Padding(
      key: ValueKey<String>('readiness_row_${item.name}'),
      padding: const EdgeInsets.only(top: 6),
      child: InkWell(
        onTap: action?.$2,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Row(
            children: <Widget>[
              Icon(
                isDone
                    ? Icons.check_circle_rounded
                    : isSkipped
                    ? Icons.remove_circle_outline_rounded
                    : Icons.radio_button_unchecked,
                size: 22,
                color: isDone ? AppColors.successText : AppColors.textMuted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      item.title,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      isSkipped ? 'Dilewati. ${item.hint}' : item.hint,
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (onSkip != null)
                TextButton(
                  key: ValueKey<String>('readiness_skip_${item.name}'),
                  onPressed: onSkip,
                  child: const Text('Lewati'),
                ),
              if (action != null)
                TextButton(
                  key: ValueKey<String>('readiness_open_${item.name}'),
                  onPressed: action!.$2,
                  child: Text(action!.$1),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

SupabaseRpcGateway? _cloudRpc(
  BuildContext context,
  KomplekRepository repository,
) => repository.isDemoMode
    ? null
    : AppSessionScope.maybeOf(context)?.effectiveRpcGateway;

/// 0118: approval cards used to load once, when first built. A ketua who
/// already had the home screen or "Ajak pengurus" open when the invitee
/// opened the link never saw Setujui. Cards with this mixin load again when
/// the part of the complex they depend on changes (complex_invites is live,
/// so the change arrives by realtime) and when the app comes back to the
/// foreground.
mixin _ReloadWhenChanged<T extends StatefulWidget> on State<T> {
  KomplekRepository get reloadRepository;

  /// What the card depends on. A new value starts a reload.
  Object? reloadKey();

  Future<void> reloadFromServer();

  static const Duration _minGap = Duration(seconds: 2);

  bool _reloadStarted = false;
  bool _reloading = false;
  Object? _lastKey;
  DateTime? _lastReload;
  Timer? _reloadTimer;
  AppLifecycleListener? _lifecycle;

  /// Call from didChangeDependencies; loads now and starts listening.
  void startReloading() {
    if (_reloadStarted) return;
    _reloadStarted = true;
    _lastKey = reloadKey();
    reloadRepository.addListener(_onRepositoryChanged);
    _lifecycle = AppLifecycleListener(onResume: _scheduleReload);
    _scheduleReload();
  }

  void _onRepositoryChanged() {
    if (!mounted) return;
    final key = reloadKey();
    if (key == _lastKey) return;
    _lastKey = key;
    if (!_reloading) _scheduleReload();
  }

  void _scheduleReload() {
    if (!mounted || (_reloadTimer?.isActive ?? false)) return;
    final last = _lastReload;
    final since = last == null ? _minGap : DateTime.now().difference(last);
    _reloadTimer = Timer(
      since >= _minGap ? Duration.zero : _minGap - since,
      () => unawaited(_runReload()),
    );
  }

  Future<void> _runReload() async {
    if (!mounted) return;
    _lastReload = DateTime.now();
    _reloading = true;
    try {
      await reloadFromServer();
    } finally {
      _reloading = false;
      if (mounted) _lastKey = reloadKey();
    }
  }

  @override
  void dispose() {
    _reloadTimer?.cancel();
    _lifecycle?.dispose();
    if (_reloadStarted) reloadRepository.removeListener(_onRepositoryChanged);
    super.dispose();
  }
}

/// True when this is a real (cloud) complex but the server connection is
/// missing. Saving on the phone alone would be lost on the next start and
/// never reach the other phones, so the form refuses instead.
bool _cloudWriteUnavailable(BuildContext context, KomplekRepository repo) =>
    !repo.isDemoMode && _cloudRpc(context, repo) == null;

/// Reloads the whole complex after a cloud write, so lists and the readiness
/// card show what the server stored.
Future<void> _reloadCloud(BuildContext context) async {
  final session = AppSessionScope.maybeOf(context);
  await session?.hydrateActiveCloudComplex(
    preserveRoute: true,
    inPlaceIfSameComplex: true,
  );
}

/// Only the readiness status, for writes that change nothing else.
Future<void> _refreshReadiness(
  SupabaseRpcGateway rpc,
  KomplekRepository repository,
) async {
  final res = await rpc.getComplexReadiness();
  final json = res.valueOrNull;
  if (json != null && json.isNotEmpty) {
    repository.applyServerReadiness(ComplexReadiness.fromJson(json));
  }
}

void _snack(ScaffoldMessengerState? messenger, String text) {
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// "Lewati" on an optional readiness item.
Future<void> skipReadinessItem(
  BuildContext context,
  KomplekRepository repository,
  ReadinessItem item,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final rpc = _cloudRpc(context, repository);
  if (rpc == null) {
    final res = repository.dismissReadinessItemLocally(item);
    if (res.isFailure) _snack(messenger, res.errorOrNull!.message);
    return;
  }
  final res = await rpc.setSetupItemDismissed(item.serverKey);
  if (res.isFailure) {
    _snack(messenger, res.errorOrNull!.message);
    return;
  }
  await _refreshReadiness(rpc, repository);
}

/// The resident link went out (share button), so "Link warga dibagikan" is
/// ticked even before the first registration arrives.
Future<void> markResidentLinkShared(
  BuildContext context,
  KomplekRepository repository,
) async {
  if (repository.readiness.isDone(ReadinessItem.linkWarga)) return;
  final rpc = _cloudRpc(context, repository);
  if (rpc == null) {
    repository.markResidentLinkSharedLocally();
    return;
  }
  final res = await rpc.markResidentLinkShared();
  if (res.isSuccess) await _refreshReadiness(rpc, repository);
}

// -----------------------------------------------------------------------------
// Sheets
// -----------------------------------------------------------------------------

Future<void> _share(BuildContext context, String text) async {
  unawaited(HapticFeedback.lightImpact());
  final messenger = ScaffoldMessenger.maybeOf(context);
  final copied = context.l10n.inviteCopiedPasteWa;
  final opened = await ShareService.shareText(text);
  if (!opened) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(copied)));
  }
}

/// Closes the sheet or dialog after a successful save and confirms it with a
/// snackbar on the screen underneath, so nothing stays open once the work is
/// done. Errors keep the sheet open so the person can fix the input.
void _closeAfterSave(BuildContext context, String message) {
  unawaited(HapticFeedback.mediumImpact());
  final messenger = ScaffoldMessenger.maybeOf(context);
  Navigator.of(context).maybePop();
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

Future<void> _showSheet(BuildContext context, WidgetBuilder builder) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: AppColors.surface,
    // `useSafeArea` only keeps the sheet below the status bar; the bottom is
    // left to the content. SafeArea(top: false) keeps the last button above
    // the Android gesture/3-button navigation bar, and the keyboard inset
    // lifts it above the keyboard (Flutter zeroes padding.bottom while the
    // keyboard is open, so the two never add up).
    builder: (ctx) => SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: builder(ctx),
        ),
      ),
    ),
  );
}

class _SheetTitle extends StatelessWidget {
  const _SheetTitle(this.title, this.subtitle);

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          title,
          style: TextStyle(
            fontFamily: AppTypography.displayFont,
            fontSize: 19,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: TextStyle(
            fontSize: 14,
            color: AppColors.textSecondary,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

/// Big, readable code with the link underneath.
class _CodeBox extends StatelessWidget {
  const _CodeBox({required this.code, required this.link});

  final String code;
  final String link;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: <Widget>[
          SelectableText(
            code,
            key: const ValueKey<String>('invite_code_text'),
            style: AppTypography.mono(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          SelectableText(
            link,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// Langkah 2: ketua picks a position and sends the link over WhatsApp.
Future<void> showInviteCommitteeSheet(
  BuildContext context,
  KomplekRepository repository,
) {
  return _showSheet(context, (_) => InviteCommitteePanel(repository));
}

/// Pick a position, make a one-person link, and send it over WhatsApp. Used
/// in the "Ajak pengurus" sheet and in the "Persiapan komplek" page.
class InviteCommitteePanel extends StatefulWidget {
  const InviteCommitteePanel(
    this.repository, {
    super.key,
    this.showTitle = true,
  });

  final KomplekRepository repository;
  final bool showTitle;

  @override
  State<InviteCommitteePanel> createState() => _InviteCommitteePanelState();
}

class _InviteCommitteePanelState extends State<InviteCommitteePanel> {
  static const List<CommitteePosition> _positions = <CommitteePosition>[
    CommitteePosition.bendahara,
    CommitteePosition.koordinatorKeamanan,
    CommitteePosition.sekretaris,
    CommitteePosition.pemeriksaKas,
  ];

  CommitteePosition _position = CommitteePosition.bendahara;
  ComplexInvite? _invite;
  String? _error;
  bool _busy = false;
  bool _loadedFromServer = false;
  Timer? _expiryTick;

  KomplekRepository get _repo => widget.repository;

  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    // 0118: the list of links shows "menunggu persetujuan" as soon as the
    // invitee opens one (complex_invites is live), and reloads on resume.
    _repo.addListener(_onRepositoryChanged);
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(_refreshFromServer()),
    );
  }

  void _onRepositoryChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _repo.removeListener(_onRepositoryChanged);
    _expiryTick?.cancel();
    super.dispose();
  }

  /// Cloud mode: invites live on the server (Tahap 2.3), not on this phone.
  SupabaseRpcGateway? get _rpc {
    if (_repo.isDemoMode) return null;
    return AppSessionScope.maybeOf(context)?.effectiveRpcGateway;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loadedFromServer) return;
    _loadedFromServer = true;
    if (_rpc != null) unawaited(_refreshFromServer());
  }

  Future<void> _refreshFromServer() async {
    final rpc = _rpc;
    if (rpc == null) return;
    final res = await rpc.listInvites();
    if (!mounted) return;
    final rows = res.valueOrNull;
    if (rows == null) return;
    _repo.replaceInvitesFromServer(
      rows.map((r) => r.toComplexInvite()).toList(),
    );
    setState(() {});
  }

  String _message(ComplexInvite i) {
    return 'Halo, Anda diundang menjadi ${i.position?.label ?? 'pengurus'} di '
        '${_repo.config.complexName} lewat aplikasi Jaga Komplek. '
        'Buka link ini dalam 10 menit, lalu masuk dengan akun Google: ${i.link} '
        'Link hanya bisa dipakai sekali. Mohon jangan diteruskan ke orang lain.';
  }

  /// Demo mode: make a 10-minute link and show Copy / Share in-app.
  void _createDemo() {
    final res = _repo.createCommitteeInvite(_position);
    setState(() {
      _invite = res.valueOrNull;
      _error = res.errorOrNull?.message;
    });
  }

  /// Cloud mode: make a 10-minute one-person invite link directly in-app
  /// without requiring a phone number, then copy or share it cleanly.
  Future<void> _createCloud({bool replacePrevious = false}) async {
    if (_busy) return;
    final rpc = _rpc;
    if (rpc == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final old = _invite;
      if (replacePrevious && old != null && old.isUsableAt(_repo.nowWib)) {
        await rpc.revokeInvite(old.code);
      }
      final res = await rpc.createCommitteeInvite(_position.serverCode);
      if (!mounted) return;
      if (res.isFailure) {
        setState(() => _error = res.errorOrNull!.message);
        return;
      }
      final now = _repo.nowWib;
      final invite = ComplexInvite(
        code: res.valueOrNull!,
        kind: InviteKind.pengurus,
        position: _position,
        createdAtWib: now,
        expiresAtWib: now.add(ComplexInvite.committeeValidity),
        createdByName: _repo.currentUser.fullName,
      );
      setState(() => _invite = invite);
      _watchExpiry(invite);
      unawaited(HapticFeedback.mediumImpact());
      await _refreshFromServer();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyLink(BuildContext context, ComplexInvite invite) async {
    unawaited(HapticFeedback.lightImpact());
    final messenger = ScaffoldMessenger.maybeOf(context);
    final copied = context.l10n.inviteLinkCopied;
    await Clipboard.setData(ClipboardData(text: invite.link));
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(copied)));
  }

  /// Redraws once the link passes 10 minutes, so "Buat link baru" shows.
  void _watchExpiry(ComplexInvite invite) {
    _expiryTick?.cancel();
    final left = invite.expiresAtWib.difference(_repo.nowWib);
    if (left.isNegative) return;
    _expiryTick = Timer(left + const Duration(seconds: 1), () {
      if (mounted) setState(() {});
    });
  }

  void _startOver() {
    _expiryTick?.cancel();
    setState(() {
      _invite = null;
      _error = null;
    });
  }

  Future<void> _revoke(ComplexInvite i) async {
    if (_busy) return;
    final rpc = _rpc;
    if (rpc == null && !_repo.isDemoMode) {
      // The invite lives on the server: revoking it only on this phone would
      // leave the link usable.
      setState(() => _error = BackendEnvironment.serverNotReadyMessage);
      return;
    }
    if (rpc == null) {
      _repo.revokeInvite(i.code);
      setState(() {
        if (_invite?.code == i.code) _invite = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await rpc.revokeInvite(i.code);
      if (!mounted) return;
      if (res.isFailure) {
        setState(() => _error = res.errorOrNull!.message);
        return;
      }
      setState(() {
        if (_invite?.code == i.code) _invite = null;
      });
      await _refreshFromServer();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decideInvite(ComplexInvite i, {required bool approve}) async {
    final requestId = i.joinRequestId;
    final rpc = _rpc;
    if (_busy || rpc == null || requestId == null || requestId.isEmpty) return;
    final l10n = context.l10n;
    final displayName = (i.joinRequestName ?? '').trim().isNotEmpty
        ? i.joinRequestName!.trim()
        : (i.position?.label ?? 'Pengurus');
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await rpc.decideCommitteeJoinRequest(
        requestId,
        approve: approve,
      );
      if (!mounted) return;
      if (res.isFailure) {
        final error = res.errorOrNull!;
        setState(() => _error = error.message);
        if (error.code == 'HOUSE_HAS_COMMITTEE') {
          unawaited(
            showHouseHasCommitteeDialog(context, message: error.message),
          );
        }
        await _refreshFromServer();
        return;
      }
      unawaited(HapticFeedback.mediumImpact());
      _snack(
        messenger,
        approve
            ? l10n.joinRequestApproved(displayName)
            : l10n.joinRequestRejected(displayName),
      );
      await _refreshFromServer();
      if (approve && mounted) {
        unawaited(_reloadCloud(context));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Warns before a second link goes out for the same position.
  String? _warningFor(AppLocalizations l10n, CommitteePosition p) {
    final holders = <String>[
      if (_repo.currentUser.committeePositions.contains(p))
        _repo.currentUser.fullName,
      for (final u in _repo.otherCommitteeMembers)
        if (u.committeePositions.contains(p)) u.fullName,
    ];
    if (holders.isNotEmpty) {
      return l10n.inviteWarnPositionHeld(p.label, holders.join(', '));
    }
    final now = _repo.nowWib;
    final active = _repo.invites.where(
      (i) =>
          i.kind == InviteKind.pengurus && i.position == p && i.isUsableAt(now),
    );
    if (active.isNotEmpty) {
      return l10n.inviteWarnActiveLink(p.label, active.first.code);
    }
    return null;
  }

  List<Widget> _buildShareInviteBlock(
    BuildContext context,
    ComplexInvite invite, {
    required bool cloud,
  }) {
    final l10n = context.l10n;
    final now = _repo.nowWib;
    final expired = !now.isBefore(invite.expiresAtWib);
    return <Widget>[
      const SizedBox(height: 14),
      _CodeBox(code: invite.code, link: invite.link),
      const SizedBox(height: 10),
      Container(
        key: const ValueKey<String>('invite_sent_card'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: expired ? AppColors.warningBg : AppColors.successBg,
          borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
        ),
        child: Text(
          expired
              ? l10n.inviteExpiredMakeNew
              : l10n.inviteLinkActiveUntil(
                  WibDateTime.formatClockZone(invite.expiresAtWib),
                ),
          style: TextStyle(
            fontSize: 14,
            height: 1.4,
            color: expired ? AppColors.warningText : AppColors.successText,
          ),
        ),
      ),
      const SizedBox(height: 12),
      Row(
        children: <Widget>[
          Expanded(
            child: AppPrimaryButton(
              key: const ValueKey<String>('invite_copy_btn'),
              label: l10n.inviteCopyLinkBtn,
              icon: Icons.copy_rounded,
              onPressed: _busy
                  ? null
                  : () => unawaited(_copyLink(context, invite)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: AppSecondaryButton(
              key: const ValueKey<String>('invite_share_btn'),
              label: l10n.inviteShareLinkBtn,
              icon: Icons.share_rounded,
              onPressed: _busy
                  ? null
                  : () => unawaited(_share(context, _message(invite))),
            ),
          ),
        ],
      ),
      if (cloud && expired) ...<Widget>[
        const SizedBox(height: 6),
        TextButton.icon(
          key: const ValueKey<String>('invite_renew_btn'),
          onPressed: _busy
              ? null
              : () => unawaited(_createCloud(replacePrevious: true)),
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: Text(l10n.inviteRenewLinkBtn),
        ),
      ],
      const SizedBox(height: 4),
      TextButton(
        key: const ValueKey<String>('invite_other_position_btn'),
        onPressed: _busy ? null : _startOver,
        child: Text(l10n.inviteMakeAnotherBtn),
      ),
    ];
  }

  List<Widget> _cloudForm(BuildContext context) {
    final l10n = context.l10n;
    final invite = _invite;
    if (invite != null) {
      return _buildShareInviteBlock(context, invite, cloud: true);
    }
    return <Widget>[
      const SizedBox(height: 10),
      Text(
        l10n.inviteApprovalNote,
        key: const ValueKey<String>('invite_bound_note'),
        style: TextStyle(
          color: AppColors.textSecondary,
          fontSize: 14,
          height: 1.4,
        ),
      ),
      const SizedBox(height: 16),
      AppPrimaryButton(
        key: const ValueKey<String>('invite_create_btn'),
        label: l10n.inviteCreateLinkBtn(_position.label),
        icon: Icons.link_rounded,
        onPressed: _busy ? null : () => unawaited(_createCloud()),
      ),
    ];
  }

  Widget _buildInviteHistoryCard(
    BuildContext context,
    ComplexInvite i,
    DateTime now,
  ) {
    final l10n = context.l10n;
    final name = (i.joinRequestName ?? '').trim();
    final usedBy = (i.usedByName ?? '').trim();
    final isJoined = usedBy.isNotEmpty || i.joinRequestStatus == 'disetujui';
    final isPendingApproval =
        !isJoined &&
        (i.waitsForCommitteeApproval ||
            (i.isUsed && i.joinRequestStatus == null));
    final isRejected = !isJoined && i.joinRequestStatus == 'ditolak';
    final isCancelledByPerson =
        !isJoined && i.joinRequestStatus == 'dibatalkan';
    final isRequestExpired = !isJoined && i.joinRequestStatus == 'kedaluwarsa';
    final isRevoked =
        !isJoined &&
        !isPendingApproval &&
        !isRejected &&
        !isCancelledByPerson &&
        !isRequestExpired &&
        i.isRevoked;
    final isLinkExpired =
        !isJoined &&
        !isPendingApproval &&
        !isRejected &&
        !isCancelledByPerson &&
        !isRequestExpired &&
        !isRevoked &&
        !now.isBefore(i.expiresAtWib);

    String withName(String base) => name.isEmpty ? base : '$name · $base';

    final (
      IconData statusIcon,
      Color statusIconColor,
      SemanticTone badgeTone,
      String badgeKey,
      String detailText,
    ) = switch (true) {
      _ when isJoined => (
        Icons.check_circle_rounded,
        AppColors.successText,
        SemanticTone.success,
        'joined',
        l10n.inviteRowJoined(usedBy.isNotEmpty ? usedBy : name),
      ),
      _ when isPendingApproval => (
        Icons.hourglass_top_rounded,
        AppColors.warningText,
        SemanticTone.warning,
        'pending',
        l10n.inviteRowWaiting(name.isEmpty ? '-' : name),
      ),
      _ when isRejected => (
        Icons.cancel_outlined,
        AppColors.dangerText,
        SemanticTone.danger,
        'rejected',
        withName(l10n.inviteRowRejected),
      ),
      _ when isCancelledByPerson => (
        Icons.block_rounded,
        AppColors.textMuted,
        SemanticTone.neutral,
        'cancelled',
        withName(l10n.inviteRowCancelled),
      ),
      _ when isRequestExpired => (
        Icons.timer_off_outlined,
        AppColors.textMuted,
        SemanticTone.neutral,
        'expired',
        withName(l10n.inviteRowExpired),
      ),
      _ when isRevoked => (
        Icons.block_rounded,
        AppColors.textMuted,
        SemanticTone.neutral,
        'revoked',
        l10n.inviteRowRevoked,
      ),
      _ when isLinkExpired => (
        Icons.timer_off_outlined,
        AppColors.textMuted,
        SemanticTone.neutral,
        'expired',
        l10n.inviteRowLinkExpired,
      ),
      _ => (
        Icons.schedule_rounded,
        AppColors.primary,
        SemanticTone.neutral,
        'active',
        l10n.inviteRowWaitingOpen(WibDateTime.formatClockZone(i.expiresAtWib)),
      ),
    };

    final canRevoke = i.isUsableAt(now);
    final canDecideInline =
        isPendingApproval &&
        _rpc != null &&
        (i.joinRequestId ?? '').isNotEmpty &&
        CommitteeJoinRequestsCard.canReview(_repo);

    return AppSurfaceCard(
      key: ValueKey<String>('invite_row_${i.code}'),
      borderColor: isPendingApproval ? AppColors.warningBorder : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(statusIcon, size: 20, color: statusIconColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${i.position?.label ?? 'Pengurus'} · ${i.code}',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    fontFeatures: AppTypography.tabular,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              StatusPill(
                label: l10n.inviteRowBadge(badgeKey),
                tone: badgeTone,
                showIcon: false,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            detailText,
            style: TextStyle(
              fontSize: 14,
              color: AppColors.textPrimary,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            l10n.inviteTimestampWib(
              WibDateTime.formatMomentDate(i.createdAtWib),
              WibDateTime.formatClockZone(i.createdAtWib),
            ),
            key: ValueKey<String>('invite_time_${i.code}'),
            style: TextStyle(
              fontSize: 14,
              color: AppColors.textSecondary,
              fontFeatures: AppTypography.tabular,
            ),
          ),
          if (canRevoke || canDecideInline) ...<Widget>[
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                if (canRevoke)
                  OutlinedButton(
                    key: ValueKey<String>('invite_revoke_${i.code}'),
                    onPressed: _busy ? null : () => unawaited(_revoke(i)),
                    child: Text(l10n.inviteRevokeAction),
                  ),
                if (canDecideInline) ...<Widget>[
                  TextButton(
                    key: ValueKey<String>('invite_reject_${i.code}'),
                    onPressed: _busy
                        ? null
                        : () => unawaited(_decideInvite(i, approve: false)),
                    child: Text(l10n.joinRequestReject),
                  ),
                  FilledButton(
                    key: ValueKey<String>('invite_approve_${i.code}'),
                    onPressed: _busy
                        ? null
                        : () => unawaited(_decideInvite(i, approve: true)),
                    child: Text(l10n.joinRequestApprove),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final invite = _invite;
    final cloud = _rpc != null;
    final warning = invite == null ? _warningFor(l10n, _position) : null;
    final now = _repo.nowWib;
    final committeeInvites = _repo.invites
        .where((i) => i.kind == InviteKind.pengurus)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (widget.showTitle)
          _SheetTitle(l10n.inviteSheetTitle, l10n.inviteSheetSubtitle),
        if (cloud) CommitteeJoinRequestsCard(repository: _repo),
        Wrap(
          spacing: 8,
          children: <Widget>[
            for (final p in _positions)
              ChoiceChip(
                key: ValueKey<String>('invite_pos_${p.name}'),
                label: Text(p.label),
                selected: _position == p,
                onSelected: (_) => setState(() {
                  _position = p;
                  _invite = null;
                  _error = null;
                }),
              ),
          ],
        ),
        if (warning != null) ...<Widget>[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.warningBg,
              borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
              border: Border.all(color: AppColors.warningBorder),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  Icons.info_outline_rounded,
                  size: 18,
                  color: AppColors.warningText,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    warning,
                    key: const ValueKey<String>('invite_warning_text'),
                    style: TextStyle(
                      color: AppColors.warningText,
                      fontSize: 14,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (cloud)
          ..._cloudForm(context)
        else ...<Widget>[
          const SizedBox(height: 16),
          if (invite == null)
            AppPrimaryButton(
              key: const ValueKey<String>('invite_create_btn'),
              label: l10n.inviteCreateLinkBtn(_position.label),
              icon: Icons.link_rounded,
              onPressed: _createDemo,
            )
          else
            ..._buildShareInviteBlock(context, invite, cloud: false),
        ],
        if (_error != null) ...<Widget>[
          const SizedBox(height: 10),
          Text(
            _error!,
            key: const ValueKey<String>('invite_error_text'),
            style: TextStyle(color: AppColors.dangerText),
          ),
        ],
        if (committeeInvites.isNotEmpty) ...<Widget>[
          const SizedBox(height: 20),
          const Divider(height: 1),
          const SizedBox(height: 16),
          AppSectionHeader(title: l10n.inviteHistoryTitle),
          const SizedBox(height: 12),
          for (var idx = 0; idx < committeeInvites.length; idx++) ...<Widget>[
            if (idx > 0) const SizedBox(height: 10),
            _buildInviteHistoryCard(context, committeeInvites[idx], now),
          ],
        ],
      ],
    );
  }
}

/// Sheet helper for adding guards (Add Guard only — QR HP Pos & schedule
/// publishing live on their own dedicated pages).
Future<void> showGuardSetupSheet(
  BuildContext context,
  KomplekRepository repository,
) {
  return _showSheet(
    context,
    (_) => GuardSetupPanel(repository, title: 'Tambah satpam', isSheet: true),
  );
}

/// Sheet helper for pairing HP Pos via QR code.
Future<void> showPosQrSheet(
  BuildContext context,
  KomplekRepository repository,
) {
  return _showSheet(context, (_) => PosDeviceQrPanel(repository));
}

/// Default pay for an extra shift of a permanent guard (stand-in duty).
const int defaultExtraShiftRateIdr = 100000;

/// "Tetap · Rp2.600.000/bulan", "Cadangan · Rp100.000/shift", or a reminder
/// when the pay is not set yet.
String guardTypeAndPayLabel(GuardProfile g) {
  if (g.guardType == GuardType.permanent) {
    return g.baseSalaryIdr > 0
        ? 'Tetap · ${RupiahFormatter.format(g.baseSalaryIdr)}/bulan'
        : 'Tetap · gaji belum diatur';
  }
  return g.reserveShiftRateIdr > 0
      ? 'Cadangan · ${RupiahFormatter.format(g.reserveShiftRateIdr)}/shift'
      : 'Cadangan · upah belum diatur';
}

/// Salary of one guard: monthly pay and pay per extra (stand-in) shift.
/// Saved on the server in production.
Future<void> showGuardRateDialog(
  BuildContext context,
  KomplekRepository repository,
  GuardProfile guard,
) {
  final base = TextEditingController(
    text: guard.baseSalaryIdr > 0
        ? RupiahFormatter.formatDigits(guard.baseSalaryIdr)
        : '',
  );
  final perShift = TextEditingController(
    text: guard.reserveShiftRateIdr > 0
        ? RupiahFormatter.formatDigits(guard.reserveShiftRateIdr)
        : '',
  );
  final session = AppSessionScope.maybeOf(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  var saving = false;
  String? error;
  return showDialog<void>(
    context: context,
    builder: (ctx) => DisposeOnUnmount(
      notifiers: <ChangeNotifier>[base, perShift],
      child: StatefulBuilder(
        builder: (ctx, setDialogState) {
          final isPermanent = guard.guardType == GuardType.permanent;
          return AlertDialog(
            scrollable: true,
            title: AppDialogTitle(title: 'Gaji ${guard.fullName}'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (isPermanent) ...<Widget>[
                  TextField(
                    key: const ValueKey<String>('guard_rate_base_field'),
                    controller: base,
                    keyboardType: TextInputType.number,
                    inputFormatters: const <TextInputFormatter>[
                      RupiahInputFormatter(),
                    ],
                    decoration: InputDecoration(
                      labelText: ctx.l10n.fieldGuardMonthlySalary,
                      prefixText: 'Rp ',
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                TextField(
                  key: const ValueKey<String>('guard_rate_shift_field'),
                  controller: perShift,
                  keyboardType: TextInputType.number,
                  inputFormatters: const <TextInputFormatter>[
                    RupiahInputFormatter(),
                  ],
                  decoration: InputDecoration(
                    labelText: isPermanent
                        ? 'Upah per shift tambahan (menggantikan)'
                        : 'Upah per shift',
                    prefixText: 'Rp ',
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Berlaku mulai bulan ini. Slip bulan lalu tidak berubah.',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
                if (error != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    error!,
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.dangerText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Batal'),
              ),
              FilledButton(
                key: const ValueKey<String>('guard_rate_save_btn'),
                onPressed: saving
                    ? null
                    : () async {
                        final baseIdr = isPermanent
                            ? RupiahFormatter.tryParseDigits(base.text) ?? 0
                            : 0;
                        final shiftIdr =
                            RupiahFormatter.tryParseDigits(perShift.text) ?? 0;
                        if ((isPermanent && baseIdr <= 0) ||
                            (!isPermanent && shiftIdr <= 0)) {
                          setDialogState(
                            () => error = isPermanent
                                ? 'Isi gaji pokok per bulan.'
                                : 'Isi upah per shift.',
                          );
                          return;
                        }
                        setDialogState(() {
                          saving = true;
                          error = null;
                        });
                        final res = await saveGuardRates(
                          repository: repository,
                          session: session,
                          guardId: guard.id,
                          baseSalaryIdr: baseIdr,
                          reserveShiftRateIdr: shiftIdr,
                        );
                        if (!ctx.mounted) return;
                        if (res.isFailure) {
                          setDialogState(() {
                            saving = false;
                            error = res.errorOrNull!.message;
                          });
                          return;
                        }
                        Navigator.of(ctx).pop();
                        messenger?.showSnackBar(
                          SnackBar(
                            content: Text('Gaji ${guard.fullName} tersimpan.'),
                          ),
                        );
                      },
                child: Text(saving ? 'Menyimpan...' : 'Simpan'),
              ),
            ],
          );
        },
      ),
    ),
  );
}

/// Edit satpam profile info (fullName, phone, phoneMode, guardType, salary rates).
Future<void> showEditGuardDialog(
  BuildContext context,
  KomplekRepository repository,
  GuardProfile guard,
) {
  final nameController = TextEditingController(text: guard.fullName);
  final phoneController = TextEditingController(text: guard.phone);
  final payController = TextEditingController(
    text: guard.guardType == GuardType.permanent
        ? (guard.baseSalaryIdr > 0
              ? RupiahFormatter.formatDigits(guard.baseSalaryIdr)
              : '')
        : (guard.reserveShiftRateIdr > 0
              ? RupiahFormatter.formatDigits(guard.reserveShiftRateIdr)
              : ''),
  );
  GuardType type = guard.guardType;
  GuardPhoneMode mode = guard.phoneMode;

  // The pay field is a monthly salary for a permanent guard and a rate per
  // shift for a reserve one. Switching the type never carries one over as the
  // other: a salary of 3 million would become 3 million per shift.
  final payByType = <GuardType, String>{
    GuardType.permanent: guard.baseSalaryIdr > 0
        ? RupiahFormatter.formatDigits(guard.baseSalaryIdr)
        : '',
    GuardType.reserve: guard.reserveShiftRateIdr > 0
        ? RupiahFormatter.formatDigits(guard.reserveShiftRateIdr)
        : '',
  };
  void switchType(GuardType next) {
    if (next == type) return;
    payByType[type] = payController.text;
    type = next;
    payController.text = payByType[next] ?? '';
  }

  final session = AppSessionScope.maybeOf(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  var saving = false;
  String? error;

  return showDialog<void>(
    context: context,
    builder: (ctx) => DisposeOnUnmount(
      notifiers: <ChangeNotifier>[
        nameController,
        phoneController,
        payController,
      ],
      child: StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            scrollable: true,
            title: AppDialogTitle(title: 'Ubah satpam: ${guard.fullName}'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                TextField(
                  key: const ValueKey<String>('edit_guard_name_field'),
                  controller: nameController,
                  textCapitalization: TextCapitalization.words,
                  inputFormatters: AppInputFormatters.personName,
                  decoration: InputDecoration(
                    labelText: ctx.l10n.fieldGuardName,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  children: <Widget>[
                    ChoiceChip(
                      key: const ValueKey<String>('edit_guard_type_permanent'),
                      label: const Text('Tetap'),
                      selected: type == GuardType.permanent,
                      onSelected: (_) =>
                          setDialogState(() => switchType(GuardType.permanent)),
                    ),
                    ChoiceChip(
                      key: const ValueKey<String>('edit_guard_type_reserve'),
                      label: const Text('Cadangan'),
                      selected: type == GuardType.reserve,
                      onSelected: (_) =>
                          setDialogState(() => switchType(GuardType.reserve)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey<String>('edit_guard_pay_field'),
                  controller: payController,
                  keyboardType: TextInputType.number,
                  inputFormatters: const <TextInputFormatter>[
                    RupiahInputFormatter(),
                  ],
                  decoration: InputDecoration(
                    labelText: type == GuardType.permanent
                        ? 'Gaji pokok per bulan'
                        : 'Upah per shift',
                    prefixText: 'Rp ',
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Satpam masuk shift lewat',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  children: <Widget>[
                    ChoiceChip(
                      key: const ValueKey<String>('edit_guard_mode_post'),
                      label: const Text('Pakai HP pos'),
                      selected: mode == GuardPhoneMode.postShared,
                      onSelected: (_) => setDialogState(
                        () => mode = GuardPhoneMode.postShared,
                      ),
                    ),
                    ChoiceChip(
                      key: const ValueKey<String>('edit_guard_mode_personal'),
                      label: const Text('HP pribadi satpam'),
                      selected: mode == GuardPhoneMode.personal,
                      onSelected: (_) =>
                          setDialogState(() => mode = GuardPhoneMode.personal),
                    ),
                  ],
                ),
                if (mode == GuardPhoneMode.personal) ...<Widget>[
                  const SizedBox(height: 10),
                  TextField(
                    key: const ValueKey<String>('edit_guard_phone_field'),
                    controller: phoneController,
                    keyboardType: TextInputType.phone,
                    inputFormatters: AppInputFormatters.phone,
                    decoration: InputDecoration(
                      labelText: ctx.l10n.fieldGuardWhatsappOptional,
                    ),
                  ),
                ],
                if (error != null) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    error!,
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.dangerText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed: saving ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Batal'),
              ),
              FilledButton(
                key: const ValueKey<String>('edit_guard_save_btn'),
                onPressed: saving
                    ? null
                    : () async {
                        final pay =
                            RupiahFormatter.tryParseDigits(
                              payController.text,
                            ) ??
                            0;
                        final basePay = type == GuardType.permanent ? pay : 0;
                        // Pay for an extra shift is set under "Gaji": saving a
                        // new name here must not put it back to the default.
                        final reservePay = type == GuardType.reserve
                            ? pay
                            : guard.reserveShiftRateIdr > 0
                            ? guard.reserveShiftRateIdr
                            : defaultExtraShiftRateIdr;

                        setDialogState(() {
                          saving = true;
                          error = null;
                        });

                        // Saved on the server first, so every phone
                        // (and the guard's own) sees the change.
                        final res = await saveGuardProfileEverywhere(
                          repository: repository,
                          session: session,
                          guardId: guard.id,
                          fullName: nameController.text,
                          phone: phoneController.text,
                          phoneMode: mode,
                          guardType: type,
                          baseSalaryIdr: basePay,
                          reserveShiftRateIdr: reservePay,
                        );

                        if (!ctx.mounted) return;
                        if (res.isFailure) {
                          setDialogState(() {
                            saving = false;
                            error = res.errorOrNull!.message;
                          });
                          return;
                        }

                        Navigator.of(ctx).pop();
                        final needsLink = res.valueOrNull != null;
                        messenger?.showSnackBar(
                          SnackBar(
                            content: Text(
                              needsLink
                                  ? 'Data satpam ${nameController.text.trim()} tersimpan. '
                                        'Kirim link HP satpam dari daftar satpam supaya bisa masuk dari HP pribadi.'
                                  : 'Data satpam ${nameController.text.trim()} berhasil diperbarui.',
                            ),
                          ),
                        );
                      },
                child: Text(saving ? 'Menyimpan...' : 'Simpan'),
              ),
            ],
          );
        },
      ),
    ),
  );
}

/// Deletes or deactivates a guard profile with a confirmation dialog.
Future<void> showDeleteOrDeactivateGuardDialog(
  BuildContext context,
  KomplekRepository repository,
  GuardProfile guard,
) async {
  final hasSchedule = repository.hasActiveGuardSchedule(guard.id);
  final isInactive = !guard.isActive;
  final session = AppSessionScope.maybeOf(context);
  Future<String> activate(bool active) async {
    final res = await setGuardActiveEverywhere(
      repository: repository,
      session: session,
      guardId: guard.id,
      active: active,
    );
    if (res.isFailure) return res.errorOrNull!.message;
    if (active) return 'Satpam ${guard.fullName} aktif kembali.';
    final released = res.valueOrNull ?? 0;
    return released > 0
        ? 'Satpam ${guard.fullName} berhasil dinonaktifkan. '
              '$released jadwal ke depan perlu satpam pengganti.'
        : 'Satpam ${guard.fullName} berhasil dinonaktifkan.';
  }

  Future<String> delete() async {
    final res = await deleteGuardEverywhere(
      repository: repository,
      session: session,
      guardId: guard.id,
    );
    return res.isFailure
        ? res.errorOrNull!.message
        : 'Satpam ${guard.fullName} berhasil dihapus.';
  }

  final messenger = ScaffoldMessenger.maybeOf(context);

  if (isInactive) {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: AppDialogTitle(title: 'Kelola Satpam ${guard.fullName}'),
        content: Text(
          'Satpam ${guard.fullName} saat ini berstatus nonaktif.\n\n'
          '${hasSchedule ? "Satpam ini memiliki riwayat tugas." : "Anda dapat menghapus data satpam ini secara permanen atau mengaktifkannya kembali."}',
          style: TextStyle(fontSize: 14, color: AppColors.textPrimary),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('cancel'),
            child: const Text('Batal'),
          ),
          if (!hasSchedule)
            TextButton(
              key: const ValueKey<String>('confirm_delete_guard_btn'),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.dangerText,
              ),
              onPressed: () => Navigator.of(ctx).pop('delete'),
              child: const Text('Hapus Permanen'),
            ),
          FilledButton(
            key: const ValueKey<String>('confirm_reactivate_guard_btn'),
            onPressed: () => Navigator.of(ctx).pop('reactivate'),
            child: const Text('Aktifkan Kembali'),
          ),
        ],
      ),
    );

    if (!context.mounted || choice == null || choice == 'cancel') return;
    if (choice == 'reactivate') {
      final message = await activate(true);
      messenger?.showSnackBar(SnackBar(content: Text(message)));
    } else if (choice == 'delete') {
      final message = await delete();
      messenger?.showSnackBar(SnackBar(content: Text(message)));
    }
    return;
  }

  if (hasSchedule) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const AppDialogTitle(title: 'Nonaktifkan Satpam?'),
        content: Text(
          'Satpam ${guard.fullName} memiliki jadwal aktif atau riwayat tugas. '
          'Satpam tidak dapat dihapus permanen agar riwayat absensi tetap tersimpan, '
          'tetapi dapat dinonaktifkan sehingga tidak muncul di jadwal baru.',
          style: TextStyle(fontSize: 14, color: AppColors.textPrimary),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            key: const ValueKey<String>('confirm_deactivate_guard_btn'),
            style: AppButtonStyles.destructiveFilled(),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Nonaktifkan Satpam'),
          ),
        ],
      ),
    );

    if (ok != true || !context.mounted) return;
    final message = await activate(false);
    messenger?.showSnackBar(SnackBar(content: Text(message)));
  } else {
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: AppDialogTitle(title: 'Kelola Satpam ${guard.fullName}'),
        content: Text(
          'Satpam ${guard.fullName} belum memiliki jadwal aktif.\n\n'
          'Pilih aksi:\n'
          '• Hapus: Menghapus data satpam secara permanen.\n'
          '• Nonaktifkan: Menonaktifkan satpam tanpa menghapus data.',
          style: TextStyle(fontSize: 14, color: AppColors.textPrimary),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('cancel'),
            child: const Text('Batal'),
          ),
          OutlinedButton(
            key: const ValueKey<String>('confirm_deactivate_guard_btn'),
            onPressed: () => Navigator.of(ctx).pop('deactivate'),
            child: const Text('Nonaktifkan'),
          ),
          FilledButton(
            key: const ValueKey<String>('confirm_delete_guard_btn'),
            style: AppButtonStyles.destructiveFilled(),
            onPressed: () => Navigator.of(ctx).pop('delete'),
            child: const Text('Hapus Permanen'),
          ),
        ],
      ),
    );

    if (!context.mounted || action == null || action == 'cancel') return;
    if (action == 'delete') {
      final message = await delete();
      messenger?.showSnackBar(SnackBar(content: Text(message)));
    } else if (action == 'deactivate') {
      final message = await activate(false);
      messenger?.showSnackBar(SnackBar(content: Text(message)));
    }
  }
}

/// Dedicated panel for pairing or enabling the shared guard post phone (HP Pos).
/// Separated from [GuardSetupPanel] (Tambah satpam) and [GuardScheduleCard].
class PosDeviceQrPanel extends StatefulWidget {
  const PosDeviceQrPanel(this.repository, {super.key, this.showTitle = true});

  final KomplekRepository repository;
  final bool showTitle;

  @override
  State<PosDeviceQrPanel> createState() => _PosDeviceQrPanelState();
}

class _PosDeviceQrPanelState extends State<PosDeviceQrPanel> {
  RemotePosPairingCode? _posPairingCode;
  bool _busy = false;
  String? _error;

  /// AB-11: status QR (sudah dipindai atau belum) dan pesan hasil.
  RemotePosPairingStatus? _scan;
  String? _info;
  Timer? _poll;

  /// Jeda antar-cek status QR.
  static const Duration pollInterval = Duration(seconds: 3);

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  void _startPolling(String code) {
    _poll?.cancel();
    _poll = Timer.periodic(pollInterval, (_) => _checkScan(code));
  }

  Future<void> _checkScan(String code) async {
    final cloudAuth = AppSessionScope.maybeOf(context)?.cloudAuth;
    if (cloudAuth == null || !mounted) return;
    final res = await cloudAuth.rpcGateway.posPairingCodeStatus(code);
    if (!mounted || _posPairingCode?.code != code) return;
    final status = res.valueOrNull;
    if (status == null) return;
    if (status.status == 'expired') {
      _poll?.cancel();
      setState(() {
        _posPairingCode = null;
        _scan = null;
        _info = context.l10n.posQrExpiredMessage;
      });
      return;
    }
    if (status.status != 'waiting') _poll?.cancel();
    setState(() => _scan = status);
  }

  Future<void> _decide({required bool approve}) async {
    final scan = _scan;
    final id = scan?.posDeviceId;
    final cloudAuth = AppSessionScope.maybeOf(context)?.cloudAuth;
    if (_busy || id == null || cloudAuth == null) return;
    final l10n = context.l10n;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = approve
          ? await cloudAuth.rpcGateway.approvePosDevice(id)
          : await cloudAuth.rpcGateway.revokePosDevice(id);
      if (!mounted) return;
      if (res.isFailure) {
        setState(() => _error = res.errorOrNull!.message);
        return;
      }
      setState(() {
        _posPairingCode = null;
        _scan = null;
        _info = approve ? l10n.posApprovedMessage : l10n.posRejectedMessage;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _generatePosQrCode() async {
    if (_busy) return;
    final cloudAuth = AppSessionScope.maybeOf(context)?.cloudAuth;
    if (cloudAuth == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await cloudAuth.rpcGateway.createPosPairingCode();
      if (!mounted) return;
      if (res.isFailure) {
        setState(() => _error = res.errorOrNull!.message);
        return;
      }
      final pairing = res.valueOrNull!;
      setState(() {
        _posPairingCode = pairing;
        _scan = null;
        _info = null;
      });
      _startPolling(pairing.code);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final isCloudMode =
        !repo.isDemoMode && AppSessionScope.maybeOf(context)?.cloudAuth != null;
    final pairing = _posPairingCode;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (widget.showTitle)
          const _SheetTitle(
            'Buat QR HP Pos',
            'Pasangkan satu HP khusus di pos satpam supaya satpam bisa masuk shift tanpa akun Google.',
          ),
        if (!isCloudMode)
          AppSurfaceCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: SwitchListTile(
              key: const ValueKey<String>('post_device_switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Jadikan HP ini HP pos',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                repo.isGuardPostDevice
                    ? 'Aktif. Taruh HP ini di pos satpam.'
                    : 'Nyalakan di HP yang akan ditaruh di pos.',
                style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
              ),
              value: repo.isGuardPostDevice,
              onChanged: (v) {
                final res = repo.setGuardPostDevice(v);
                setState(() => _error = res.errorOrNull?.message);
              },
            ),
          )
        else
          AppSurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Text(
                  'Pasangkan HP pos lewat QR',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  'Buat kode sekali pakai (berlaku 3 menit). Pindai QR-nya dengan kamera HP pos, atau ketik kodenya di layar Masuk shift HP pos. HP pos tidak perlu akun Google.',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                AppPrimaryButton(
                  key: const ValueKey<String>('generate_pos_qr_btn'),
                  label: _busy
                      ? 'Membuat kode QR...'
                      : 'Buat kode QR HP pos (3 mnt)',
                  icon: Icons.qr_code_2_rounded,
                  onPressed: _busy ? null : _generatePosQrCode,
                ),
                if (_info != null) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    _info!,
                    key: const ValueKey<String>('pos_pairing_info'),
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ],
                if (pairing != null && _scan?.isScanned == true) ...<Widget>[
                  const SizedBox(height: 12),
                  _PosScannedApproval(
                    scan: _scan!,
                    busy: _busy,
                    onApprove: () => _decide(approve: true),
                    onReject: () => _decide(approve: false),
                  ),
                ] else if (pairing != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    context.l10n.posQrPrivacyHint,
                    key: const ValueKey<String>('pos_qr_privacy_hint'),
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: QrImageView(
                        key: const ValueKey<String>('pos_pairing_qr'),
                        data: OnboardingLinks.posPairing(pairing.code),
                        size: 168,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Center(
                    child: SelectableText(
                      pairing.code,
                      key: const ValueKey<String>('pos_pairing_code_text'),
                      style: AppTypography.mono(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        if (_error != null) ...<Widget>[
          const SizedBox(height: 10),
          Text(_error!, style: TextStyle(color: AppColors.dangerText)),
        ],
      ],
    );
  }
}

/// AB-11: kartu "Ada HP yang memindai QR ini" dengan tombol Setujui / Tolak.
class _PosScannedApproval extends StatelessWidget {
  const _PosScannedApproval({
    required this.scan,
    required this.busy,
    required this.onApprove,
    required this.onReject,
  });

  final RemotePosPairingStatus scan;
  final bool busy;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final at = scan.scannedAtUtc;
    final time = at == null
        ? '-'
        : WibDateTime.formatClockZone(WibDateTime.toWib(at));
    return Column(
      key: const ValueKey<String>('pos_scanned_approval'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          l10n.posScannedTitle,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          l10n.posScannedBody(scan.label ?? 'HP Pos', time),
          style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 10),
        AppPrimaryButton(
          key: const ValueKey<String>('approve_pos_btn'),
          label: l10n.posApproveButton,
          icon: Icons.check_circle_outline_rounded,
          onPressed: busy ? null : onApprove,
        ),
        const SizedBox(height: 6),
        TextButton(
          key: const ValueKey<String>('reject_pos_btn'),
          onPressed: busy ? null : onReject,
          child: Text(l10n.posRejectButton),
        ),
      ],
    );
  }
}

/// Adding guards by name (and viewing/managing registered guards).
/// Dedicated purely to Tambah Satpam — QR HP Pos lives in [PosDeviceQrPanel]
/// and schedule publishing lives in [GuardScheduleCard] on separate pages.
class GuardSetupPanel extends StatefulWidget {
  const GuardSetupPanel(
    this.repository, {
    super.key,
    this.showTitle = true,
    this.title,
    this.onOpenPublishSchedule,
    this.showGuardList = true,
    this.isSheet = false,
  });

  final KomplekRepository repository;
  final bool showTitle;

  /// D-06: the "Tambah satpam" page shows only the add form; the list with
  /// Gaji / Atur PIN lives on the Satpam tab.
  final bool showGuardList;

  /// Replaces the default "Tambah satpam" title.
  final String? title;

  /// Optional callback to open the separate schedule publishing page when a
  /// new guard still needs to be included in the schedule.
  final VoidCallback? onOpenPublishSchedule;

  /// If true, pops the dialog / bottom sheet when guard addition succeeds.
  final bool isSheet;

  @override
  State<GuardSetupPanel> createState() => _GuardSetupPanelState();
}

class _GuardSetupPanelState extends State<GuardSetupPanel> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _pay = TextEditingController();
  final TextEditingController _pin = TextEditingController();
  GuardPhoneMode _mode = GuardPhoneMode.postShared;
  GuardType _type = GuardType.permanent;
  bool _scheduleStale = false;
  String? _pendingAddOpId;
  GuardEnrollment? _last;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _pay.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    if (_busy) return;
    final nameError = AppInputValidators.validateFullName(
      _name.text,
      fieldName: 'Nama satpam',
    );
    final phoneError =
        _mode == GuardPhoneMode.personal && _phone.text.trim().isNotEmpty
        ? AppInputValidators.validateIndonesianPhone(
            _phone.text,
            fieldName: 'Nomor WhatsApp',
          )
        : null;
    final customPin = _mode == GuardPhoneMode.postShared
        ? _pin.text.trim()
        : '';
    if (customPin.isNotEmpty) {
      final pinError = KomplekOnboarding.validateCustomGuardPin(
        customPin,
        phone: _phone.text,
      );
      if (pinError != null) {
        setState(() => _error = pinError);
        return;
      }
    }
    if (nameError != null || phoneError != null) {
      setState(() => _error = nameError ?? phoneError);
      return;
    }
    final cloudAuth = AppSessionScope.maybeOf(context)?.cloudAuth;
    if (!widget.repository.isDemoMode && cloudAuth != null) {
      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        final rates = _ratesFromForm();
        // TA-03: one call adds the guard and the pay together. The key stays
        // until it succeeds, so a retry after a lost reply never adds twice.
        final opId = _pendingAddOpId ??= IdempotencyKeyGenerator.next('grd');
        final remoteRes = await cloudAuth.rpcGateway.addGuard(
          fullName: _name.text.trim(),
          phone: _phone.text.trim(),
          phoneMode: _mode == GuardPhoneMode.personal
              ? 'personal'
              : 'post_shared',
          guardType: _type.name,
          initialPin: customPin.isEmpty ? null : customPin,
          baseSalaryIdr: rates?.base,
          reserveShiftRateIdr: rates?.reserve,
          clientOperationId: opId,
        );
        if (!mounted) return;
        if (remoteRes.isFailure) {
          setState(() => _error = remoteRes.errorOrNull!.message);
          return;
        }
        _pendingAddOpId = null;
        final added = remoteRes.valueOrNull!;
        // Reload from the server (Tahap 3.2): the guard keeps the server id,
        // so the PIN shown here is the one the post phone checks, and a
        // refresh never shows the same guard twice.
        if (!mounted) return;
        final session = AppSessionScope.maybeOf(context);
        await session?.hydrateActiveCloudComplex(
          preserveRoute: true,
          inPlaceIfSameComplex: true,
        );
        if (!mounted) return;
        final serverGuard = widget.repository.guards
            .where((g) => g.id == added.guardId)
            .firstOrNull;
        if (serverGuard == null) {
          setState(
            () => _error =
                'Satpam sudah tersimpan, tetapi daftar belum termuat ulang karena sinyal. '
                '${added.initialPin == null ? 'Link undangan: ${OnboardingLinks.join(added.inviteCode ?? '')}' : 'Catat PIN-nya: ${added.initialPin}'}',
          );
          return;
        }
        final addedName = serverGuard.fullName;
        setState(() {
          // A resend of an add that already went through brings no PIN back.
          _error = added.initialPin == null && added.inviteCode == null
              ? 'Satpam ini sudah tersimpan tadi. PIN hanya tampil sekali; '
                    'buat PIN baru lewat tombol Atur PIN di tab Satpam.'
              : null;
          _scheduleStale = _needsSchedule(added.guardId);
          _last = GuardEnrollment(
            guard: serverGuard,
            initialPin: added.initialPin,
            invite: added.inviteCode == null
                ? null
                : ComplexInvite(
                    code: added.inviteCode!,
                    kind: InviteKind.satpam,
                    createdAtWib: widget.repository.nowWib,
                    // AB-14: guard links last 24 hours on the server.
                    expiresAtWib: widget.repository.nowWib.add(
                      const Duration(hours: 24),
                    ),
                    createdByName: widget.repository.currentUser.fullName,
                    guardId: added.guardId,
                  ),
          );
          _name.clear();
          _phone.clear();
          _pay.clear();
          _pin.clear();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Satpam $addedName berhasil ditambahkan.')),
        );
        if (widget.isSheet && mounted) {
          Navigator.of(context).pop(true);
        }
        return;
      } finally {
        if (mounted) {
          setState(() => _busy = false);
        }
      }
    }
    if (!widget.repository.isDemoMode) {
      // A real complex without a server connection: never add a guard on
      // this phone only, it would be gone on the next start.
      setState(() => _error = BackendEnvironment.serverNotReadyMessage);
      return;
    }

    final addedName = _name.text.trim();
    final res = widget.repository.addGuardQuick(
      fullName: _name.text,
      phone: _phone.text,
      phoneMode: _mode,
      guardType: _type,
      initialPin: customPin.isEmpty ? null : customPin,
    );
    final rates = _ratesFromForm();
    if (res.isSuccess && rates != null) {
      widget.repository.setGuardRates(
        guardId: res.valueOrNull!.guard.id,
        baseSalaryIdr: rates.base,
        reserveShiftRateIdr: rates.reserve,
      );
    }
    setState(() {
      _error = res.errorOrNull?.message;
      _last = res.valueOrNull ?? _last;
      if (res.isSuccess) {
        _scheduleStale = _needsSchedule(res.valueOrNull!.guard.id);
        _name.clear();
        _phone.clear();
        _pay.clear();
        _pin.clear();
      }
    });
    if (res.isSuccess) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Satpam $addedName berhasil ditambahkan.')),
      );
      if (widget.isSheet && mounted) {
        Navigator.of(context).pop(true);
      }
    }
  }

  /// Salary from the form: monthly for Tetap, per shift for Cadangan. Null
  /// when left empty (it can be set later with the Gaji button).
  ({int base, int reserve})? _ratesFromForm() {
    final pay = RupiahFormatter.tryParseDigits(_pay.text);
    if (pay == null || pay <= 0) return null;
    return _type == GuardType.permanent
        ? (base: pay, reserve: defaultExtraShiftRateIdr)
        : (base: 0, reserve: pay);
  }

  /// A schedule exists, but the guard has no shift in it yet.
  bool _needsSchedule(String guardId) {
    final repo = widget.repository;
    if (!repo.hasGuardSchedule) return false;
    final now = repo.nowWib;
    return !repo.shiftAssignments.any(
      (a) => a.isPublished && a.guardId == guardId && a.endWib.isAfter(now),
    );
  }

  Future<void> _newPin(GuardProfile g) async {
    if (_busy) return;
    final res = await showSetGuardPinDialog(
      context,
      repository: widget.repository,
      guard: g,
    );
    if (!mounted || res == null) return;
    setState(() {
      _error = res.errorOrNull?.message;
      if (res.isSuccess) {
        _last = GuardEnrollment(guard: g, initialPin: res.valueOrNull);
      }
    });
  }

  String _pinMessage(GuardEnrollment e) =>
      'PIN masuk shift untuk ${e.guard.fullName} di '
      '${widget.repository.config.complexName}: ${e.initialPin}. '
      'Jangan dibagikan ke orang lain.';

  String _linkMessage(GuardEnrollment e) =>
      context.l10n.guardLinkMessage(e.guard.fullName, e.invite!.link);

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final last = _last;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (widget.showTitle)
          _SheetTitle(
            widget.title ?? 'Tambah satpam',
            'Masukkan nama satpam yang aktif bertugas. Jika belum ada PIN, PIN 6 angka dibuat otomatis.',
          ),
        TextField(
          key: const ValueKey<String>('guard_quick_name_field'),
          controller: _name,
          textCapitalization: TextCapitalization.words,
          inputFormatters: AppInputFormatters.personName,
          decoration: InputDecoration(labelText: context.l10n.fieldGuardName),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          children: <Widget>[
            ChoiceChip(
              key: const ValueKey<String>('guard_type_permanent'),
              label: const Text('Tetap'),
              selected: _type == GuardType.permanent,
              onSelected: (_) => setState(() => _type = GuardType.permanent),
            ),
            ChoiceChip(
              key: const ValueKey<String>('guard_type_reserve'),
              label: const Text('Cadangan'),
              selected: _type == GuardType.reserve,
              onSelected: (_) => setState(() => _type = GuardType.reserve),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey<String>('guard_quick_pay_field'),
          controller: _pay,
          keyboardType: TextInputType.number,
          inputFormatters: const <TextInputFormatter>[RupiahInputFormatter()],
          decoration: InputDecoration(
            labelText: _type == GuardType.permanent
                ? 'Gaji pokok per bulan (boleh diisi nanti)'
                : 'Upah per shift (boleh diisi nanti)',
            prefixText: 'Rp ',
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Satpam masuk shift lewat',
          style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          children: <Widget>[
            ChoiceChip(
              key: const ValueKey<String>('guard_mode_post'),
              label: const Text('Pakai HP pos'),
              selected: _mode == GuardPhoneMode.postShared,
              onSelected: (_) =>
                  setState(() => _mode = GuardPhoneMode.postShared),
            ),
            ChoiceChip(
              key: const ValueKey<String>('guard_mode_personal'),
              label: const Text('HP pribadi satpam'),
              selected: _mode == GuardPhoneMode.personal,
              onSelected: (_) =>
                  setState(() => _mode = GuardPhoneMode.personal),
            ),
          ],
        ),
        if (_mode == GuardPhoneMode.postShared) ...<Widget>[
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey<String>('guard_quick_pin_field'),
            controller: _pin,
            keyboardType: TextInputType.number,
            maxLength: 6,
            inputFormatters: <TextInputFormatter>[
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            decoration: InputDecoration(
              labelText: context.l10n.fieldGuardPinOptional,
              hintMaxLines: 2,
              hintText: context.l10n.hintGuardPinExample,
              counterText: '',
            ),
          ),
        ] else ...<Widget>[
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey<String>('guard_quick_phone_field'),
            controller: _phone,
            keyboardType: TextInputType.phone,
            inputFormatters: AppInputFormatters.phone,
            decoration: InputDecoration(
              labelText: context.l10n.fieldGuardWhatsappOptional,
              suffixIcon: ContactPickerIconButton(
                mediaService: widget.repository.mediaOcrService,
                phoneController: _phone,
                nameController: _name,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Satpam membuat PIN sendiri lewat link. Pengingat patroli dan tawaran tukar shift masuk ke HP-nya. Tetap wajib selfie dan berada di area komplek saat masuk shift.',
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
        ],
        const SizedBox(height: 12),
        AppPrimaryButton(
          key: const ValueKey<String>('guard_quick_add_btn'),
          label: 'Tambah satpam',
          icon: Icons.person_add_alt_1_rounded,
          onPressed: _add,
        ),
        if (_error != null) ...<Widget>[
          const SizedBox(height: 10),
          Text(_error!, style: TextStyle(color: AppColors.dangerText)),
        ],
        if (last != null) ...<Widget>[
          const SizedBox(height: 14),
          if (last.initialPin != null) ...<Widget>[
            Text(
              'PIN ${last.guard.fullName}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.surfaceSubtle,
                borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
                border: Border.all(color: AppColors.border),
              ),
              child: Text(
                last.initialPin!,
                key: const ValueKey<String>('guard_new_pin_text'),
                style: AppTypography.mono(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Berikan langsung ke satpam. PIN ini hanya tampil sekali; kalau lupa, buat PIN baru.',
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 8),
            AppSecondaryButton(
              label: 'Kirim PIN ke WA satpam',
              icon: Icons.send_rounded,
              onPressed: () => unawaited(_share(context, _pinMessage(last))),
            ),
          ] else if (last.invite != null) ...<Widget>[
            _CodeBox(code: last.invite!.code, link: last.invite!.link),
            const SizedBox(height: 8),
            AppPrimaryButton(
              key: const ValueKey<String>('guard_share_link_btn'),
              label: context.l10n.guardShareLinkTo(last.guard.fullName),
              icon: Icons.send_rounded,
              onPressed: () => unawaited(_share(context, _linkMessage(last))),
            ),
            const SizedBox(height: 6),
            Text(
              context.l10n.guardLinkScanHint,
              key: const ValueKey<String>('guard_link_scan_hint'),
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
          ],
        ],
        if (_scheduleStale) ...<Widget>[
          const SizedBox(height: 14),
          AppSurfaceCard(
            key: const ValueKey<String>('guard_schedule_stale_card'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Text(
                  'Satpam baru belum masuk jadwal',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  'Setelah selesai menambah satpam, terbitkan ulang jadwal di halaman Terbitkan Jadwal supaya satpam baru ikut bergilir.',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
                if (widget.onOpenPublishSchedule != null) ...<Widget>[
                  const SizedBox(height: 8),
                  AppSecondaryButton(
                    key: const ValueKey<String>('guard_add_to_schedule_btn'),
                    label: 'Buka halaman Terbitkan Jadwal',
                    icon: Icons.calendar_month_rounded,
                    onPressed: widget.onOpenPublishSchedule,
                  ),
                ],
              ],
            ),
          ),
        ],
        if (widget.showGuardList && repo.guards.isNotEmpty) ...<Widget>[
          const SizedBox(height: 16),
          Text(
            'Satpam terdaftar (${repo.guards.length})',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          for (final g in repo.guards)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: CircleAvatar(
                backgroundColor: g.isActive
                    ? AppColors.iconPlate
                    : AppColors.surfaceSubtle,
                foregroundColor: g.isActive
                    ? AppColors.iconPlateInk
                    : AppColors.textSecondary,
                child: Text(g.initials),
              ),
              title: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                children: <Widget>[
                  Text(g.fullName),
                  if (!g.isActive)
                    const StatusPill(
                      label: 'Nonaktif',
                      tone: SemanticTone.neutral,
                    ),
                ],
              ),
              subtitle: Text(
                '${guardTypeAndPayLabel(g)} · '
                '${g.phoneMode == GuardPhoneMode.personal ? 'HP pribadi${g.phone.isEmpty ? '' : ' ${AppInputValidators.formatIndonesianPhone(g.phone)}'}' : 'HP pos'}',
              ),
              trailing: Wrap(
                spacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  TextButton(
                    key: ValueKey<String>('guard_edit_btn_${g.id}'),
                    onPressed: () => unawaited(
                      showEditGuardDialog(context, widget.repository, g),
                    ),
                    child: const Text('Ubah'),
                  ),
                  TextButton(
                    key: ValueKey<String>('guard_delete_btn_${g.id}'),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.dangerText,
                    ),
                    onPressed: () => unawaited(
                      showDeleteOrDeactivateGuardDialog(
                        context,
                        widget.repository,
                        g,
                      ),
                    ),
                    child: Text(
                      !g.isActive
                          ? 'Kelola'
                          : (widget.repository.hasActiveGuardSchedule(g.id)
                                ? 'Nonaktifkan'
                                : 'Hapus'),
                    ),
                  ),
                  TextButton(
                    key: ValueKey<String>('guard_rate_btn_${g.id}'),
                    onPressed: () => unawaited(
                      showGuardRateDialog(context, widget.repository, g),
                    ),
                    child: const Text('Gaji'),
                  ),
                  if (g.phoneMode == GuardPhoneMode.postShared)
                    TextButton(
                      key: ValueKey<String>('guard_new_pin_btn_${g.id}'),
                      onPressed: () => _newPin(g),
                      child: const Text('Atur PIN'),
                    ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

/// Dialog for any executive committee member to either set a custom 6-digit PIN
/// or auto-generate a safe random PIN for a guard.
Future<AppResult<String>?> showSetGuardPinDialog(
  BuildContext context, {
  required KomplekRepository repository,
  required GuardProfile guard,
}) {
  final pinCtrl = TextEditingController();
  final session = AppSessionScope.maybeOf(context);
  var busy = false;
  String? errorMsg;

  return showDialog<AppResult<String>>(
    context: context,
    builder: (ctx) => DisposeOnUnmount(
      notifiers: <ChangeNotifier>[pinCtrl],
      child: StatefulBuilder(
        builder: (ctx, setModalState) {
          Future<void> submit({required bool random}) async {
            if (busy) return;
            String? chosenPin;
            if (!random) {
              chosenPin = pinCtrl.text.trim();
              final err = KomplekOnboarding.validateCustomGuardPin(
                chosenPin,
                phone: guard.phone,
              );
              if (err != null) {
                setModalState(() => errorMsg = err);
                return;
              }
            }
            setModalState(() {
              busy = true;
              errorMsg = null;
            });
            final res = await resetGuardPinEverywhere(
              repository: repository,
              session: session,
              guardId: guard.id,
              newPin: chosenPin,
            );
            if (!ctx.mounted) return;
            if (res.isFailure) {
              setModalState(() {
                busy = false;
                errorMsg = res.errorOrNull!.message;
              });
              return;
            }
            Navigator.of(ctx).pop(res);
          }

          return AlertDialog(
            scrollable: true,
            title: AppDialogTitle(title: 'Atur PIN ${guard.fullName}'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  'Masukkan 6 angka pilihan pengurus, atau buat PIN acak otomatis. PIN lama tidak berlaku lagi dan status terkunci akan dibuka.',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey<String>('guard_custom_pin_field'),
                  controller: pinCtrl,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  decoration: InputDecoration(
                    labelText: ctx.l10n.fieldGuardNewPinSixDigits,
                    hintMaxLines: 2,
                    hintText: ctx.l10n.hintGuardPinExample,
                    counterText: '',
                  ),
                  onChanged: (_) {
                    if (errorMsg != null) {
                      setModalState(() => errorMsg = null);
                    }
                  },
                ),
                if (errorMsg != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    errorMsg!,
                    key: const ValueKey<String>('guard_custom_pin_error'),
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.dangerText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed: busy ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Batal'),
              ),
              OutlinedButton(
                key: const ValueKey<String>('guard_random_pin_btn'),
                onPressed: busy ? null : () => unawaited(submit(random: true)),
                child: const Text('Buat acak'),
              ),
              FilledButton(
                key: const ValueKey<String>('guard_save_custom_pin_btn'),
                onPressed: busy ? null : () => unawaited(submit(random: false)),
                child: Text(busy ? 'Menyimpan...' : 'Simpan PIN'),
              ),
            ],
          );
        },
      ),
    ),
  );
}

/// Langkah 4: one link (and a QR poster) for every resident.
Future<void> showInviteResidentsSheet(
  BuildContext context,
  KomplekRepository repository,
) {
  return _showSheet(context, (ctx) => _InviteResidentsSheet(repository));
}

class _InviteResidentsSheet extends StatefulWidget {
  const _InviteResidentsSheet(this.repository);

  final KomplekRepository repository;

  @override
  State<_InviteResidentsSheet> createState() => _InviteResidentsSheetState();
}

class _InviteResidentsSheetState extends State<_InviteResidentsSheet> {
  bool _rotating = false;

  KomplekRepository get repository => widget.repository;

  String get _message =>
      'Warga ${repository.config.complexName}, iuran, jadwal satpam, dan laporan '
      'kas sekarang lewat aplikasi Jaga Komplek. Pasang aplikasinya lalu buka '
      'link ini dan isi blok serta nomor rumah Anda: ${repository.joinLink} '
      '(kode: ${repository.joinCode}).';

  Future<void> _shareAndMark(BuildContext context) async {
    final mark = markResidentLinkShared(context, repository);
    await _share(context, _message);
    await mark;
  }

  /// Tahap 6.3 (UC-10): when the link reached people who should not join.
  Future<void> _rotate(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: AppDialogTitle(
          title: ctx.l10n.rotateCodeDialogTitle,
          closeResult: false,
        ),
        content: const Text(
          'Link dan poster QR lama langsung tidak berlaku. Pendaftaran yang sudah masuk tetap ada. Bagikan link baru ke grup WhatsApp warga.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            key: const ValueKey<String>('rotate_code_confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Ganti kode'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    setState(() => _rotating = true);
    final rpc = _cloudRpc(context, repository);
    String? error;
    if (rpc != null) {
      final res = await rpc.rotateJoinCode();
      error = res.errorOrNull?.message;
      final code = res.valueOrNull;
      if (code != null) repository.rotateJoinCodeLocally(newCode: code);
    } else if (!repository.isDemoMode) {
      // The join code lives on the server: a new code on this phone only
      // would leave the old link working while saying it no longer does.
      error = BackendEnvironment.serverNotReadyMessage;
    } else {
      error = repository.rotateJoinCodeLocally().errorOrNull?.message;
    }
    if (!mounted) return;
    setState(() => _rotating = false);
    _snack(
      messenger,
      error ?? 'Kode baru: ${repository.joinCode}. Link lama tidak berlaku.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final pending = repository.registrationRequests
        .where((r) => r.status == RegistrationStatus.pending)
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _SheetTitle(
          'Undang warga',
          'Bagikan satu link ke grup WhatsApp warga, atau cetak poster QR untuk pos dan papan pengumuman. Warga mengisi blok dan nomor rumahnya sendiri.',
        ),
        Center(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
              border: Border.all(color: AppColors.border),
            ),
            child: QrImageView(
              key: const ValueKey<String>('residents_qr'),
              data: repository.joinLink,
              size: 180,
              backgroundColor: Colors.white,
            ),
          ),
        ),
        const SizedBox(height: 12),
        _CodeBox(code: repository.joinCode, link: repository.joinLink),
        const SizedBox(height: 12),
        AppPrimaryButton(
          key: const ValueKey<String>('residents_share_btn'),
          label: 'Bagikan ke grup WhatsApp',
          icon: Icons.send_rounded,
          onPressed: () => unawaited(_shareAndMark(context)),
        ),
        if (repository.currentUser.canManageCommitteeFeatures) ...<Widget>[
          const SizedBox(height: 4),
          TextButton.icon(
            key: const ValueKey<String>('rotate_code_btn'),
            onPressed: _rotating ? null : () => unawaited(_rotate(context)),
            icon: const Icon(Icons.autorenew_rounded),
            label: const Text('Ganti kode komplek'),
          ),
        ],
        const SizedBox(height: 10),
        Text(
          pending == 0
              ? 'Pendaftaran yang masuk muncul di Perlu tindakan. Cukup ketuk Setujui; rumah yang belum ada otomatis ditambahkan.'
              : '$pending pendaftaran menunggu persetujuan di Rumah & warga.',
          style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
        ),
      ],
    );
  }
}

/// Tahap 3.4: make the rotating shift schedule once guards and patrol points
/// exist. The button says what is missing instead of failing.
class GuardScheduleCard extends StatefulWidget {
  const GuardScheduleCard({super.key, required this.repository});

  final KomplekRepository repository;

  @override
  State<GuardScheduleCard> createState() => _GuardScheduleCardState();
}

class _GuardScheduleCardState extends State<GuardScheduleCard> {
  bool _busy = false;
  String? _message;
  bool _isError = false;
  late DateTime _effectiveStartDate;
  List<String> _orderedGuardIds = <String>[];

  @override
  void initState() {
    super.initState();
    final now = widget.repository.nowWib;
    _effectiveStartDate = DateTime.utc(now.year, now.month, now.day);
    _syncOrderedGuards();
  }

  void _syncOrderedGuards() {
    final activeIds = widget.repository.guards
        .where((g) => g.isActive)
        .map((g) => g.id)
        .toList();
    final next = <String>[
      for (final id in _orderedGuardIds)
        if (activeIds.contains(id)) id,
      for (final id in activeIds)
        if (!_orderedGuardIds.contains(id)) id,
    ];
    _orderedGuardIds = next;
  }

  DateTime get _todayWib {
    final now = widget.repository.nowWib;
    return DateTime.utc(now.year, now.month, now.day);
  }

  Future<void> _pickStartDate() async {
    final today = _todayWib;
    final first = DateTime(today.year, today.month, today.day);
    final last = DateTime(today.year + 1, today.month, today.day);
    var initial = DateTime(
      _effectiveStartDate.year,
      _effectiveStartDate.month,
      _effectiveStartDate.day,
    );
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(last)) initial = last;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
      helpText: 'Pilih tanggal mulai berlaku',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _effectiveStartDate = DateTime.utc(picked.year, picked.month, picked.day);
    });
  }

  void _moveGuard(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _orderedGuardIds.length) return;
    setState(() {
      final item = _orderedGuardIds.removeAt(index);
      _orderedGuardIds.insert(target, item);
    });
  }

  Future<void> _publish() async {
    if (_busy) return;
    _syncOrderedGuards();
    setState(() {
      _busy = true;
      _message = null;
    });
    final repo = widget.repository;
    final today = _todayWib;
    if (_effectiveStartDate.isBefore(today)) {
      setState(() {
        _isError = true;
        _message = 'Tanggal mulai berlaku tidak boleh sebelum hari ini.';
        _busy = false;
      });
      return;
    }
    final months = scheduleMonthsFor(
      repo.nowWib,
      effectiveStart: _effectiveStartDate,
    );
    try {
      final res = await publishGuardSchedule(
        repository: repo,
        session: AppSessionScope.maybeOf(context),
        months: months,
        effectiveStartDate: _effectiveStartDate,
        orderedGuardIds: _orderedGuardIds,
      );
      if (!mounted) return;
      setState(() {
        _isError = res.isFailure;
        _message = res.isFailure
            ? res.errorOrNull!.message
            : 'Jadwal ${months.map((m) => m.fullName).join(' dan ')} terbit '
                  'mulai ${WibDateTime.formatDayMonthYear(_effectiveStartDate)} '
                  '(${res.valueOrNull} shift). Satpam bisa masuk shift sesuai jadwal.';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    _syncOrderedGuards();
    final today = _todayWib;
    if (_effectiveStartDate.isBefore(today)) {
      _effectiveStartDate = today;
    }
    final tomorrow = today.add(const Duration(days: 1));
    final blocker = repo.scheduleBlocker;
    final months = scheduleMonthsFor(
      repo.nowWib,
      effectiveStart: _effectiveStartDate,
    );
    final activeGuards = repo.guards.where((g) => g.isActive).toList();
    final guardById = <String, GuardProfile>{
      for (final g in activeGuards) g.id: g,
    };
    final shiftConfigs = repo.shiftConfigs;
    final publishedUntil = repo.scheduledUntilWib;

    String fairnessSummary = '';
    String? fairnessWarning;
    if (blocker == null && activeGuards.length > 1) {
      final preview = repo.draftFairScheduleForMonths(
        months,
        effectiveStartDate: _effectiveStartDate,
        orderedGuardIds: _orderedGuardIds,
      );
      if (preview.isSuccess) {
        final report = preview.valueOrNull!;
        final counts = <String, int>{for (final g in activeGuards) g.id: 0};
        for (final a in report.assignments) {
          if (a.guardId != null && counts.containsKey(a.guardId)) {
            counts[a.guardId!] = counts[a.guardId!]! + 1;
          }
        }
        final vals = counts.values.toList()..sort();
        final range = vals.first == vals.last
            ? '${vals.first}'
            : '${vals.first}–${vals.last}';
        fairnessSummary =
            'Perkiraan adil: $range shift/satpam · selisih malam ${report.nightShiftDiff} · selisih akhir pekan ${report.weekendShiftDiff}. '
            'Jatah dari jadwal sebelumnya ikut diseimbangkan.';
        if (report.requiresBalanceReview) {
          fairnessWarning = activeGuards.length == 2 && shiftConfigs.length == 2
              ? 'Dengan 2 satpam dan 2 shift, satu orang akan terus jaga malam '
                    'karena bertukar berarti jaga lebih dari 16 jam. Supaya '
                    'adil, pakai 3 shift atau tambah 1 satpam.'
              : 'Shift malam atau akhir pekan belum rata. Periksa lagi setelah '
                    'jadwal terbit.';
        }
      }
    }

    return AppSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Text(
            'Jadwal shift',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            blocker ??
                (activeGuards.length == 1
                    ? 'Baru 1 satpam: dia mendapat semua shift yang masih aman (paling lama 16 jam beruntun), sisanya kosong. Buat ulang jadwal setelah satpam bertambah.'
                    : 'Bergilir adil untuk ${activeGuards.length} satpam, ${months.map((m) => m.fullName).join(' dan ')}. Shift yang sudah lewat tidak diubah.'),
            key: const ValueKey<String>('schedule_hint_text'),
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          if (publishedUntil != null) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              publishedUntil.isBefore(today)
                  ? 'Jadwal habis ${WibDateTime.formatDayMonthYear(publishedUntil)}. Satpam belum bisa absen sampai jadwal baru terbit.'
                  : 'Jadwal sekarang terbit sampai ${WibDateTime.formatDayMonthYear(publishedUntil)}.',
              key: const ValueKey<String>('schedule_until_text'),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color:
                    publishedUntil.isBefore(today.add(const Duration(days: 4)))
                    ? AppColors.warningText
                    : AppColors.textSecondary,
              ),
            ),
          ],
          if (blocker == null) ...<Widget>[
            const SizedBox(height: 12),
            Text(
              'Mulai berlaku',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: <Widget>[
                ChoiceChip(
                  key: const ValueKey<String>('schedule_start_today_chip'),
                  label: Text(
                    'Hari ini (${WibDateTime.formatDayMonthYear(today)})',
                  ),
                  selected: _effectiveStartDate == today,
                  onSelected: (_) =>
                      setState(() => _effectiveStartDate = today),
                ),
                ChoiceChip(
                  key: const ValueKey<String>('schedule_start_tomorrow_chip'),
                  label: Text(
                    'Besok (${WibDateTime.formatDayMonthYear(tomorrow)})',
                  ),
                  selected: _effectiveStartDate == tomorrow,
                  onSelected: (_) =>
                      setState(() => _effectiveStartDate = tomorrow),
                ),
                ActionChip(
                  key: const ValueKey<String>('schedule_start_pick_btn'),
                  avatar: const Icon(Icons.event_rounded, size: 16),
                  label: Text(
                    _effectiveStartDate != today &&
                            _effectiveStartDate != tomorrow
                        ? WibDateTime.formatDayMonthYear(_effectiveStartDate)
                        : 'Pilih tanggal',
                  ),
                  onPressed: _pickStartDate,
                ),
              ],
            ),
            if (activeGuards.length > 1) ...<Widget>[
              const SizedBox(height: 12),
              Text(
                'Urutan giliran awal (sesuai shift)',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Atur mulai dari siapa lalu lanjut siapa. Setelah itu sistem membagi total shift, malam, dan akhir pekan secara adil.',
                style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 6),
              for (var i = 0; i < _orderedGuardIds.length; i++)
                if (guardById[_orderedGuardIds[i]] != null)
                  Container(
                    key: ValueKey<String>(
                      'schedule_order_row_${_orderedGuardIds[i]}',
                    ),
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      children: <Widget>[
                        StatusPill(
                          label: i < shiftConfigs.length
                              ? '${i + 1}. ${shiftConfigs[i].label}'
                              : 'Urutan ${i + 1}',
                          tone: i == 0
                              ? SemanticTone.success
                              : SemanticTone.neutral,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            guardById[_orderedGuardIds[i]]!.fullName,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          key: ValueKey<String>(
                            'schedule_order_up_${_orderedGuardIds[i]}',
                          ),
                          tooltip: 'Naikkan urutan',
                          onPressed: i == 0 ? null : () => _moveGuard(i, -1),
                          icon: const Icon(Icons.keyboard_arrow_up_rounded),
                          visualDensity: VisualDensity.compact,
                        ),
                        IconButton(
                          key: ValueKey<String>(
                            'schedule_order_down_${_orderedGuardIds[i]}',
                          ),
                          tooltip: 'Turunkan urutan',
                          onPressed: i == _orderedGuardIds.length - 1
                              ? null
                              : () => _moveGuard(i, 1),
                          icon: const Icon(Icons.keyboard_arrow_down_rounded),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                  ),
              if (fairnessSummary.isNotEmpty) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  fairnessSummary,
                  key: const ValueKey<String>('schedule_fairness_preview'),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.successText,
                  ),
                ),
              ],
              if (fairnessWarning != null) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  fairnessWarning,
                  key: const ValueKey<String>('schedule_fairness_warning'),
                  style: TextStyle(fontSize: 14, color: AppColors.warningText),
                ),
              ],
            ],
          ],
          const SizedBox(height: 10),
          AppSecondaryButton(
            key: const ValueKey<String>('schedule_publish_btn'),
            label: _busy ? 'Menerbitkan jadwal...' : 'Buat & terbitkan jadwal',
            icon: Icons.calendar_month_rounded,
            onPressed: _busy || blocker != null
                ? null
                : () => unawaited(_publish()),
          ),
          if (_message != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              _message!,
              key: const ValueKey<String>('schedule_result_text'),
              style: TextStyle(
                fontSize: 14,
                color: _isError ? AppColors.dangerText : AppColors.successText,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// "Simpan lokasi gang ini": stand at each gang and save it as a patrol point.
Future<void> showCheckpointSheet(
  BuildContext context,
  KomplekRepository repository,
) {
  return _showSheet(context, (_) => _CheckpointSheet(repository));
}

class _CheckpointSheet extends StatefulWidget {
  const _CheckpointSheet(this.repository);

  final KomplekRepository repository;

  @override
  State<_CheckpointSheet> createState() => _CheckpointSheetState();
}

class _CheckpointSheetState extends State<_CheckpointSheet> {
  final TextEditingController _name = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _saveHere() async {
    if (_busy) return;
    if (_cloudWriteUnavailable(context, widget.repository)) {
      setState(() => _error = BackendEnvironment.serverNotReadyMessage);
      return;
    }
    // Name first: no point waiting up to 15 s for GPS to then be told the
    // name is empty or already used.
    final nameProblem = widget.repository.checkpointNameProblem(_name.text);
    if (nameProblem != null) {
      setState(() => _error = nameProblem);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final fix = await widget.repository.locationService.currentFix();
      if (!mounted) return;
      final fixProblem = KomplekOnboarding.checkpointFixProblem(fix);
      if (fixProblem != null) {
        setState(() => _error = fixProblem);
        return;
      }
      final session = AppSessionScope.maybeOf(context);
      final rpc = widget.repository.isDemoMode
          ? null
          : session?.effectiveRpcGateway;
      if (rpc != null) {
        // Tahap 3.3: saved on the server, so the post phone and every
        // committee phone see the same points after a restart.
        final remote = await rpc.upsertCheckpoint(
          name: _name.text.trim(),
          latitude: fix.latitude,
          longitude: fix.longitude,
          accuracyMeters: fix.accuracyMeters,
        );
        if (!mounted) return;
        if (remote.isFailure) {
          setState(() => _error = remote.errorOrNull!.message);
          return;
        }
        await session!.hydrateActiveCloudComplex(
          preserveRoute: true,
          inPlaceIfSameComplex: true,
        );
        if (!mounted) return;
        _closeAfterSave(context, 'Titik ${_name.text.trim()} tersimpan.');
        return;
      }
      final res = widget.repository.saveCheckpointHere(
        name: _name.text,
        latitude: fix.latitude,
        longitude: fix.longitude,
      );
      if (res.isSuccess) {
        _closeAfterSave(context, 'Titik ${_name.text.trim()} tersimpan.');
        return;
      }
      setState(() => _error = res.errorOrNull?.message);
    } on LocationException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// A point saved at the wrong spot can be removed, then saved again there.
  Future<void> _remove(Checkpoint c) async {
    if (_busy) return;
    if (_cloudWriteUnavailable(context, widget.repository)) {
      setState(() => _error = BackendEnvironment.serverNotReadyMessage);
      return;
    }
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ok = await askConfirm(
      context,
      title: l10n.apDeleteTitle(c.name),
      message:
          'Satpam tidak lagi diminta foto di titik ini. Foto patroli yang sudah ada tetap tersimpan.',
      confirmLabel: l10n.apDelete,
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final rpc = _cloudRpc(context, widget.repository);
    final res = rpc == null
        ? widget.repository.removeCheckpointLocally(c.id)
        : await rpc.deactivateCheckpoint(c.id);
    if (res.isSuccess && rpc != null && mounted) await _reloadCloud(context);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = res.errorOrNull?.message;
    });
    if (res.isSuccess) _snack(messenger, 'Titik ${c.name} dihapus.');
  }

  @override
  Widget build(BuildContext context) {
    final saved = widget.repository.checkpoints
        .where((c) => !c.isWholeComplex)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _SheetTitle(
          'Titik patroli',
          'Berdiri di tiap gang, isi namanya, lalu ketuk Simpan. Sebelum ada titik, satpam tetap bisa patroli dengan foto "Keliling komplek".',
        ),
        TextField(
          key: const ValueKey<String>('checkpoint_name_field'),
          controller: _name,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) {
            if (!_busy) unawaited(_saveHere());
          },
          inputFormatters: AppInputFormatters.shortText,
          decoration: InputDecoration(
            labelText: context.l10n.fieldCheckpointName,
            hintMaxLines: 2,
            hintText: context.l10n.hintCheckpointName,
          ),
        ),
        const SizedBox(height: 12),
        AppPrimaryButton(
          key: const ValueKey<String>('checkpoint_save_btn'),
          label: _busy ? 'Mengambil lokasi...' : 'Simpan lokasi gang ini',
          icon: Icons.my_location_rounded,
          onPressed: _busy ? null : () => unawaited(_saveHere()),
        ),
        if (_error != null) ...<Widget>[
          const SizedBox(height: 10),
          Text(
            _error!,
            key: const ValueKey<String>('checkpoint_error_text'),
            style: TextStyle(color: AppColors.dangerText),
          ),
        ],
        if (saved.isNotEmpty) ...<Widget>[
          const SizedBox(height: 16),
          for (final c in saved)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(Icons.place_rounded, color: AppColors.primary),
              title: Text(c.name),
              subtitle: Text(
                '${c.latitude.toStringAsFixed(5)}, ${c.longitude.toStringAsFixed(5)} · radius ${c.radiusMeters} m',
              ),
              trailing: IconButton(
                key: ValueKey<String>('checkpoint_delete_${c.id}'),
                tooltip: 'Hapus titik',
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: _busy ? null : () => unawaited(_remove(c)),
              ),
            ),
        ],
      ],
    );
  }
}

/// Transfer account for dues. One account is enough to start; a second one is
/// only needed when more than one committee member verifies payments.
/// Adds a transfer account, or fixes [editAccount] when given.
Future<void> showBankAccountSheet(
  BuildContext context,
  KomplekRepository repository, {
  BankAccount? editAccount,
}) {
  return _showSheet(
    context,
    (_) => _BankAccountSheet(repository, editAccount: editAccount),
  );
}

class _BankAccountSheet extends StatefulWidget {
  const _BankAccountSheet(this.repository, {this.editAccount});

  final KomplekRepository repository;
  final BankAccount? editAccount;

  @override
  State<_BankAccountSheet> createState() => _BankAccountSheetState();
}

class _BankAccountSheetState extends State<_BankAccountSheet> {
  final TextEditingController _bank = TextEditingController();
  final TextEditingController _number = TextEditingController();
  late final TextEditingController _holder = TextEditingController(
    text: widget.repository.currentUser.fullName,
  );
  String? _error;
  String? _saved;

  /// Set while a saved account is being fixed instead of a new one added.
  String? _editingId;

  @override
  void initState() {
    super.initState();
    final a = widget.editAccount;
    if (a != null) {
      _editingId = a.id;
      _bank.text = a.bankName;
      _number.text = BankAccountNumber.display(a.accountNumberMasked);
      _holder.text = a.holderName;
    }
  }

  void _startEdit(BankAccount a) {
    setState(() {
      _editingId = a.id;
      _error = null;
      _bank.text = a.bankName;
      _number.text = BankAccountNumber.display(a.accountNumberMasked);
      _holder.text = a.holderName;
    });
  }

  void _cancelEdit() {
    setState(() {
      _editingId = null;
      _error = null;
      _bank.clear();
      _number.clear();
      _holder.text = widget.repository.currentUser.fullName;
    });
  }

  @override
  void dispose() {
    _bank.dispose();
    _number.dispose();
    _holder.dispose();
    super.dispose();
  }

  bool _busy = false;

  Future<void> _save() async {
    if (_busy) return;
    final rpc = _cloudRpc(context, widget.repository);
    if (rpc != null) {
      // Tahap 4: stored on the server, so every committee phone and every
      // resident sees the same transfer target after a restart.
      setState(() {
        _busy = true;
        _error = null;
      });
      final bank = IndonesianBanks.canonicalName(_bank.text);
      final number = BankAccountNumber.digitsOf(_number.text);
      final res = await rpc.upsertBankAccount(
        bankAccountId: _editingId,
        bankName: bank,
        accountNumber: number,
        holderName: _holder.text.trim(),
      );
      if (!mounted) return;
      if (res.isFailure) {
        setState(() {
          _busy = false;
          _error = res.errorOrNull!.message;
        });
        return;
      }
      final change = res.valueOrNull!;
      final l10n = context.l10n;
      await _reloadCloud(context);
      if (!mounted) return;
      final tail = number.length > 4
          ? number.substring(number.length - 4)
          : number;
      _closeAfterSave(context, switch (change.status) {
        BankAccountChangeStatus.pending => l10n.bankChangeSavedPending,
        BankAccountChangeStatus.approved => l10n.bankChangeSavedApproved,
        BankAccountChangeStatus.applied =>
          _editingId == null
              ? 'Rekening $bank ****$tail tersimpan.'
              : 'Rekening $bank ****$tail diperbarui.',
      });
      return;
    }
    if (_cloudWriteUnavailable(context, widget.repository)) {
      setState(() => _error = BackendEnvironment.serverNotReadyMessage);
      return;
    }
    final editingId = _editingId;
    final res = editingId == null
        ? widget.repository.addBankAccount(
            bankName: IndonesianBanks.canonicalName(_bank.text),
            accountNumber: BankAccountNumber.digitsOf(_number.text),
            holderName: _holder.text,
          )
        : widget.repository.updateBankAccount(
            bankAccountId: editingId,
            bankName: IndonesianBanks.canonicalName(_bank.text),
            accountNumber: BankAccountNumber.digitsOf(_number.text),
            holderName: _holder.text,
          );
    if (res.isSuccess) {
      final acc = res.valueOrNull!;
      _closeAfterSave(
        context,
        'Rekening ${acc.bankName} ${BankAccountNumber.display(acc.accountNumberMasked)} tersimpan.',
      );
      return;
    }
    setState(() => _error = res.errorOrNull?.message);
  }

  /// Residents stop seeing the account; its history stays in the reports.
  Future<void> _deactivate(BankAccount a) async {
    if (_busy) return;
    if (_cloudWriteUnavailable(context, widget.repository)) {
      setState(() => _error = BackendEnvironment.serverNotReadyMessage);
      return;
    }
    final label =
        '${a.bankName} ${BankAccountNumber.display(a.accountNumberMasked)}';
    if (a.balanceIdr != 0) {
      setState(
        () => _error =
            'Saldo $label masih ${RupiahFormatter.format(a.balanceIdr)}. Pindahkan dulu ke rekening lain, lalu nonaktifkan.',
      );
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ok = await askConfirm(
      context,
      title: 'Nonaktifkan $label?',
      message:
          'Warga tidak bisa memilih rekening ini lagi untuk membayar. Riwayat transaksinya tetap tersimpan.',
      confirmLabel: 'Nonaktifkan',
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final rpc = _cloudRpc(context, widget.repository);
    final res = rpc == null
        ? widget.repository.deactivateBankAccountLocally(a.id)
        : await rpc.deactivateBankAccount(a.id);
    if (res.isSuccess && rpc != null && mounted) await _reloadCloud(context);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = res.errorOrNull?.message;
    });
    if (res.isSuccess) {
      if (_editingId == a.id) _cancelEdit();
      _snack(messenger, 'Rekening $label dinonaktifkan.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final accounts = widget.repository.bankAccounts
        .where((a) => a.isActive && !a.isCashRegister)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _SheetTitle(
          'Rekening tujuan transfer',
          'Cukup satu rekening, misalnya rekening bendahara atau rekening komplek. Rekening kedua hanya perlu kalau ada dua pengurus yang memeriksa pembayaran.',
        ),
        BankNameField(
          fieldKey: const ValueKey<String>('account_bank_field'),
          controller: _bank,
          decoration: InputDecoration(
            labelText: context.l10n.fieldBankName,
            hintMaxLines: 2,
            hintText: context.l10n.hintBankName,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey<String>('account_number_field'),
          controller: _number,
          keyboardType: TextInputType.number,
          inputFormatters: const <TextInputFormatter>[
            BankAccountNumberInputFormatter(),
          ],
          decoration: InputDecoration(
            labelText: context.l10n.fieldAccountNumber,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey<String>('account_holder_field'),
          controller: _holder,
          textCapitalization: TextCapitalization.words,
          inputFormatters: AppInputFormatters.personName,
          decoration: InputDecoration(
            labelText: context.l10n.fieldAccountHolder,
          ),
        ),
        const SizedBox(height: 12),
        AppPrimaryButton(
          key: const ValueKey<String>('account_save_btn'),
          label: _busy
              ? 'Menyimpan...'
              : (_editingId == null ? 'Simpan rekening' : 'Simpan perubahan'),
          icon: Icons.account_balance_rounded,
          onPressed: _busy ? null : () => unawaited(_save()),
        ),
        if (_editingId != null)
          TextButton(
            key: const ValueKey<String>('account_cancel_edit_btn'),
            onPressed: _busy ? null : _cancelEdit,
            child: const Text('Batal ubah, tambah rekening baru'),
          ),
        if (_error != null) ...<Widget>[
          const SizedBox(height: 10),
          Text(_error!, style: TextStyle(color: AppColors.dangerText)),
        ],
        if (_saved != null) ...<Widget>[
          const SizedBox(height: 10),
          Text(_saved!, style: TextStyle(color: AppColors.successText)),
        ],
        if (_cloudRpc(context, widget.repository) case final rpc?)
          _BankChangeList(rpc: rpc),
        if (accounts.isNotEmpty) ...<Widget>[
          const SizedBox(height: 16),
          for (final a in accounts)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(
                Icons.account_balance_rounded,
                color: AppColors.primary,
              ),
              title: Text(
                '${a.bankName} ${BankAccountNumber.display(a.accountNumberMasked)}',
              ),
              subtitle: Text('a.n. ${a.holderName}'),
              selected: a.id == _editingId,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  IconButton(
                    key: ValueKey<String>('account_edit_${a.id}'),
                    tooltip: 'Ubah rekening',
                    icon: const Icon(Icons.edit_rounded),
                    onPressed: _busy ? null : () => _startEdit(a),
                  ),
                  if (accounts.length > 1)
                    IconButton(
                      key: ValueKey<String>('account_deactivate_${a.id}'),
                      tooltip: 'Nonaktifkan rekening',
                      icon: const Icon(Icons.block_rounded),
                      onPressed: _busy ? null : () => unawaited(_deactivate(a)),
                    ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

/// AB-02: open bank account changes. Another core officer approves or
/// rejects; the requester can cancel until the change takes effect.
class _BankChangeList extends StatefulWidget {
  const _BankChangeList({required this.rpc});

  final SupabaseRpcGateway rpc;

  @override
  State<_BankChangeList> createState() => _BankChangeListState();
}

class _BankChangeListState extends State<_BankChangeList> {
  List<RemoteBankAccountChangeRow> _rows = const <RemoteBankAccountChangeRow>[];
  bool _busy = false;
  String? _message;
  bool _messageIsError = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final res = await widget.rpc.listBankAccountChanges();
    if (!mounted) return;
    final rows = res.valueOrNull;
    if (rows == null) return;
    setState(() => _rows = rows.where((r) => r.isOpen).toList());
  }

  Future<void> _run(
    Future<AppResult<void>> Function() action,
    String doneMessage,
  ) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final res = await action();
    if (!mounted) return;
    if (res.isSuccess) {
      unawaited(HapticFeedback.mediumImpact());
      await _reloadCloud(context);
      if (!mounted) return;
    }
    setState(() {
      _busy = false;
      _messageIsError = res.isFailure;
      _message = res.isFailure ? res.errorOrNull!.message : doneMessage;
    });
    await _load();
  }

  String _accountLabel(String bank, String number) {
    final digits = BankAccountNumber.digitsOf(number);
    final tail = digits.length > 4
        ? digits.substring(digits.length - 4)
        : digits;
    return '$bank ****$tail';
  }

  @override
  Widget build(BuildContext context) {
    if (_rows.isEmpty && _message == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    return Column(
      key: const ValueKey<String>('bank_change_list'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(height: 16),
        Text(
          l10n.bankChangeListTitle,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        for (final r in _rows)
          Card(
            key: ValueKey<String>('bank_change_${r.id}'),
            margin: const EdgeInsets.only(top: 8),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    '${r.oldBankName ?? '-'} ${r.oldAccountMasked ?? ''} → '
                    '${_accountLabel(r.newBankName, r.newAccountNumber)} '
                    '(a.n. ${r.newHolderName})',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    r.status == 'menunggu'
                        ? '${l10n.bankChangeRequestedBy(r.requestedByName)}. '
                              '${l10n.bankChangeWaitingOther}'
                        : l10n.bankChangeEffectiveAt(
                            r.effectiveAt == null
                                ? '-'
                                : '${WibDateTime.formatMomentDate(WibDateTime.toWib(r.effectiveAt!))} '
                                      '${WibDateTime.formatClockZone(WibDateTime.toWib(r.effectiveAt!))}',
                          ),
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: <Widget>[
                      if (r.status == 'menunggu' &&
                          !r.requestedByMe) ...<Widget>[
                        FilledButton(
                          key: ValueKey<String>('bank_change_approve_${r.id}'),
                          onPressed: _busy
                              ? null
                              : () => unawaited(
                                  _run(
                                    () => widget.rpc.decideBankAccountChange(
                                      changeId: r.id,
                                      approve: true,
                                    ),
                                    l10n.bankChangeApproved,
                                  ),
                                ),
                          child: Text(l10n.bankChangeApprove),
                        ),
                        OutlinedButton(
                          key: ValueKey<String>('bank_change_reject_${r.id}'),
                          onPressed: _busy
                              ? null
                              : () => unawaited(
                                  _run(
                                    () => widget.rpc.decideBankAccountChange(
                                      changeId: r.id,
                                      approve: false,
                                    ),
                                    l10n.bankChangeRejected,
                                  ),
                                ),
                          child: Text(l10n.bankChangeReject),
                        ),
                      ] else
                        OutlinedButton(
                          key: ValueKey<String>('bank_change_cancel_${r.id}'),
                          onPressed: _busy
                              ? null
                              : () => unawaited(
                                  _run(
                                    () => widget.rpc.cancelBankAccountChange(
                                      r.id,
                                    ),
                                    l10n.bankChangeCancelled,
                                  ),
                                ),
                          child: Text(l10n.bankChangeCancel),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        if (_message != null) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            _message!,
            style: TextStyle(
              color: _messageIsError
                  ? AppColors.dangerText
                  : AppColors.successText,
            ),
          ),
        ],
      ],
    );
  }
}

/// Tahap 4: opening balance per account. An estimate is allowed and can be
/// corrected until the first month is closed.
Future<void> showOpeningBalanceSheet(
  BuildContext context,
  KomplekRepository repository,
) {
  return _showSheet(context, (_) => _OpeningBalanceSheet(repository));
}

class _OpeningBalanceSheet extends StatefulWidget {
  const _OpeningBalanceSheet(this.repository);

  final KomplekRepository repository;

  @override
  State<_OpeningBalanceSheet> createState() => _OpeningBalanceSheetState();
}

class _OpeningBalanceSheetState extends State<_OpeningBalanceSheet> {
  final TextEditingController _amount = TextEditingController();
  String? _accountId;
  bool _estimated = true;
  bool _busy = false;
  String? _error;
  String? _saved;

  List<BankAccount> get _accounts =>
      widget.repository.bankAccounts.where((a) => a.isActive).toList();

  @override
  void initState() {
    super.initState();
    final accounts = _accounts;
    if (accounts.isNotEmpty) _accountId = accounts.first.id;
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final accountId = _accountId;
    final amount = RupiahFormatter.tryParseDigits(_amount.text);
    if (accountId == null) {
      setState(() => _error = 'Tambah rekening dulu.');
      return;
    }
    if (amount == null) {
      setState(() => _error = 'Isi saldo 0 atau lebih.');
      return;
    }
    if (_cloudWriteUnavailable(context, widget.repository)) {
      setState(() => _error = BackendEnvironment.serverNotReadyMessage);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _saved = null;
    });
    final rpc = _cloudRpc(context, widget.repository);
    String? error;
    if (rpc != null) {
      final res = await rpc.setOpeningBalance(
        bankAccountId: accountId,
        amountIdr: amount,
        isEstimated: _estimated,
      );
      error = res.errorOrNull?.message;
      if (error == null && mounted) await _reloadCloud(context);
    } else {
      error = widget.repository
          .setOpeningBalanceLocally(bankAccountId: accountId, amountIdr: amount)
          .errorOrNull
          ?.message;
    }
    if (!mounted) return;
    if (error == null) {
      _closeAfterSave(
        context,
        _estimated
            ? 'Saldo awal tersimpan sebagai perkiraan. Bisa dikoreksi nanti.'
            : 'Saldo awal tersimpan.',
      );
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final accounts = _accounts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _SheetTitle(
          'Saldo awal kas',
          'Isi saldo tiap rekening hari ini, supaya laporan kas bulan ini dimulai dari angka yang benar. Boleh perkiraan dulu.',
        ),
        if (accounts.isEmpty)
          Text(
            'Belum ada rekening. Isi rekening tujuan transfer dulu.',
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          )
        else ...<Widget>[
          DropdownButtonFormField<String>(
            isExpanded: true,
            key: const ValueKey<String>('opening_account_field'),
            initialValue: _accountId,
            decoration: InputDecoration(
              labelText: context.l10n.fieldOpeningAccount,
            ),
            items: <DropdownMenuItem<String>>[
              for (final a in accounts)
                DropdownMenuItem<String>(
                  value: a.id,
                  child: Text(
                    a.isCashRegister
                        ? 'Kas tunai'
                        : '${a.bankName} ${BankAccountNumber.display(a.accountNumberMasked)}',
                  ),
                ),
            ],
            onChanged: (v) => setState(() => _accountId = v),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey<String>('opening_amount_field'),
            controller: _amount,
            keyboardType: TextInputType.number,
            inputFormatters: const <TextInputFormatter>[RupiahInputFormatter()],
            decoration: InputDecoration(
              labelText: context.l10n.fieldOpeningAmount,
              prefixText: 'Rp ',
              hintMaxLines: 2,
              hintText: context.l10n.hintOpeningAmount,
            ),
          ),
          CheckboxListTile(
            key: const ValueKey<String>('opening_estimated_toggle'),
            contentPadding: EdgeInsets.zero,
            value: _estimated,
            onChanged: (v) => setState(() => _estimated = v ?? true),
            title: Text(context.l10n.openingEstimatedTitle),
            subtitle: const Text('Ditandai di laporan sampai dikoreksi.'),
          ),
          const SizedBox(height: 4),
          AppPrimaryButton(
            key: const ValueKey<String>('opening_save_btn'),
            label: _busy ? 'Menyimpan...' : 'Simpan saldo awal',
            icon: Icons.savings_rounded,
            onPressed: _busy ? null : () => unawaited(_save()),
          ),
        ],
        if (_error != null) ...<Widget>[
          const SizedBox(height: 10),
          Text(_error!, style: TextStyle(color: AppColors.dangerText)),
        ],
        if (_saved != null) ...<Widget>[
          const SizedBox(height: 10),
          Text(_saved!, style: TextStyle(color: AppColors.successText)),
        ],
      ],
    );
  }
}

/// Tahap 4: "Info komplek": CCTV, WhatsApp group, social media and important
/// phone numbers shown to residents.
Future<void> showComplexInfoSheet(
  BuildContext context,
  KomplekRepository repository,
) {
  return _showSheet(context, (_) => _ComplexInfoSheet(repository));
}

class _ComplexInfoSheet extends StatefulWidget {
  const _ComplexInfoSheet(this.repository);

  final KomplekRepository repository;

  @override
  State<_ComplexInfoSheet> createState() => _ComplexInfoSheetState();
}

class _ComplexInfoSheetState extends State<_ComplexInfoSheet> {
  static const List<(String, String)> _categories = <(String, String)>[
    ('whatsapp', 'Grup WhatsApp'),
    ('cctv', 'CCTV'),
    ('sosmed', 'Sosmed'),
    ('emergency_number', 'Nomor penting'),
  ];

  final TextEditingController _title = TextEditingController();
  final TextEditingController _target = TextEditingController();
  String _category = 'whatsapp';
  String? _editingId;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _target.dispose();
    super.dispose();
  }

  bool get _isPhone => _category == 'emergency_number';

  void _startEdit(ComplexLink l) => setState(() {
    _editingId = l.id;
    _category = l.category;
    _title.text = l.title;
    _target.text = l.targetValue;
    _error = null;
  });

  void _cancelEdit() => setState(() {
    _editingId = null;
    _title.clear();
    _target.clear();
    _error = null;
  });

  Future<void> _remove(ComplexLink l) async {
    if (_busy) return;
    if (_cloudWriteUnavailable(context, widget.repository)) {
      setState(() => _error = BackendEnvironment.serverNotReadyMessage);
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ok = await askConfirm(
      context,
      title: 'Hapus ${l.title}?',
      message: 'Warga tidak melihat info ini lagi.',
      confirmLabel: 'Hapus',
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final rpc = _cloudRpc(context, widget.repository);
    final res = rpc == null
        ? widget.repository.removeComplexLinkLocally(l.id)
        : await rpc.deleteComplexLink(l.id);
    if (res.isSuccess && rpc != null && mounted) await _reloadCloud(context);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = res.errorOrNull?.message;
      if (res.isSuccess && _editingId == l.id) {
        _editingId = null;
        _title.clear();
        _target.clear();
      }
    });
    if (res.isSuccess) _snack(messenger, '${l.title} dihapus.');
  }

  Future<void> _save() async {
    if (_cloudWriteUnavailable(context, widget.repository)) {
      setState(() => _error = BackendEnvironment.serverNotReadyMessage);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final rpc = _cloudRpc(context, widget.repository);
    String? error;
    if (rpc != null) {
      final res = await rpc.upsertComplexLink(
        linkId: _editingId,
        category: _category,
        title: _title.text.trim(),
        targetValue: _target.text.trim(),
      );
      error = res.errorOrNull?.message;
      if (error == null && mounted) await _reloadCloud(context);
    } else {
      error = widget.repository
          .addComplexLinkLocally(
            linkId: _editingId,
            category: _category,
            title: _title.text,
            targetValue: _target.text,
          )
          .errorOrNull
          ?.message;
    }
    if (!mounted) return;
    if (error == null) {
      _closeAfterSave(context, '${_title.text.trim()} tersimpan.');
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final links = widget.repository.links;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const _SheetTitle(
          'Info komplek',
          'Yang Anda isi di sini muncul di menu warga: link CCTV, grup WhatsApp, sosmed, dan nomor penting.',
        ),
        Wrap(
          spacing: 8,
          children: <Widget>[
            for (final (value, label) in _categories)
              ChoiceChip(
                key: ValueKey<String>('info_category_$value'),
                label: Text(label),
                selected: _category == value,
                onSelected: (_) => setState(() => _category = value),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey<String>('info_title_field'),
          controller: _title,
          textCapitalization: TextCapitalization.sentences,
          inputFormatters: AppInputFormatters.shortText,
          decoration: InputDecoration(
            labelText: context.l10n.fieldLinkTitle,
            hintMaxLines: 2,
            hintText: _isPhone ? 'Contoh: Polsek' : 'Contoh: Grup WA Warga',
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey<String>('info_target_field'),
          controller: _target,
          keyboardType: _isPhone ? TextInputType.phone : TextInputType.url,
          decoration: InputDecoration(
            labelText: _isPhone ? 'Nomor telepon' : 'Link (https://...)',
          ),
        ),
        const SizedBox(height: 12),
        AppPrimaryButton(
          key: const ValueKey<String>('info_save_btn'),
          label: _busy
              ? 'Menyimpan...'
              : _editingId == null
              ? 'Simpan'
              : 'Simpan perubahan',
          icon: _editingId == null
              ? Icons.add_link_rounded
              : Icons.save_outlined,
          onPressed: _busy ? null : () => unawaited(_save()),
        ),
        if (_editingId != null)
          TextButton(
            key: const ValueKey<String>('info_cancel_edit_btn'),
            onPressed: _busy ? null : _cancelEdit,
            child: const Text('Batal ubah'),
          ),
        if (_error != null) ...<Widget>[
          const SizedBox(height: 10),
          Text(_error!, style: TextStyle(color: AppColors.dangerText)),
        ],
        if (links.isNotEmpty) ...<Widget>[
          const SizedBox(height: 16),
          for (final l in links)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(
                l.category == 'emergency_number'
                    ? Icons.call_rounded
                    : Icons.link_rounded,
                color: AppColors.primary,
              ),
              title: Text(l.title),
              subtitle: Text(l.targetValue),
              selected: l.id == _editingId,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  IconButton(
                    key: ValueKey<String>('info_edit_${l.id}'),
                    tooltip: 'Ubah',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: _busy ? null : () => _startEdit(l),
                  ),
                  IconButton(
                    key: ValueKey<String>('info_delete_${l.id}'),
                    tooltip: 'Hapus',
                    icon: const Icon(Icons.delete_outline_rounded),
                    onPressed: _busy ? null : () => unawaited(_remove(l)),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

/// WhatsApp number changes residents asked for (0021/0024). Shown to the
/// ketua and sekretaris on the home screen only while requests are waiting;
/// approving switches the number, rejecting keeps the old one.
/// AB-01: people who opened a committee link wait here until a core officer
/// approves. One tap approves or rejects. Hidden when nothing waits.
class CommitteeJoinRequestsCard extends StatefulWidget {
  const CommitteeJoinRequestsCard({super.key, required this.repository});

  final KomplekRepository repository;

  /// Whether the current user may see the card at all.
  static bool canReview(KomplekRepository repository) =>
      repository.currentUser.canManageCommitteeFeatures;

  @override
  State<CommitteeJoinRequestsCard> createState() =>
      _CommitteeJoinRequestsCardState();
}

class _CommitteeJoinRequestsCardState extends State<CommitteeJoinRequestsCard>
    with _ReloadWhenChanged<CommitteeJoinRequestsCard> {
  List<RemoteCommitteeJoinRequest> _requests =
      const <RemoteCommitteeJoinRequest>[];
  String? _busyId;
  String? _error;
  StreamSubscription<Map<String, dynamic>>? _pushSub;
  bool _pushListened = false;

  /// The last list could not be loaded; shown instead of hiding the card.
  String? _loadError;

  @override
  KomplekRepository get reloadRepository => widget.repository;

  @override
  Object? reloadKey() => <String>[
    for (final i in widget.repository.invites)
      if (i.kind == InviteKind.pengurus)
        '${i.code}:${i.isUsed}:${i.joinRequestStatus}',
  ].join('|');

  @override
  Future<void> reloadFromServer() => _load();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    startReloading();
    if (!_pushListened) {
      _pushListened = true;
      final push = AppSessionScope.maybeOf(context)?.cloudAuth?.pushService;
      if (push != null) {
        _pushSub = push.foregroundMessages.listen((data) {
          final type = (data['type'] as String? ?? '').trim().toLowerCase();
          if (type == 'committee_join_request') {
            unawaited(_load());
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _pushSub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (!CommitteeJoinRequestsCard.canReview(widget.repository)) return;
    final rpc = _cloudRpc(context, widget.repository);
    if (rpc == null) return;
    final res = await rpc.listCommitteeJoinRequests();
    if (!mounted) return;
    final rows = res.valueOrNull;
    if (rows == null) {
      // Only worth showing when the invite list says someone is waiting.
      final waiting = widget.repository.invites.any(
        (i) => i.waitsForCommitteeApproval,
      );
      setState(
        () => _loadError = waiting
            ? context.l10n.joinRequestsLoadFailed(
                res.errorOrNull?.message ?? '',
              )
            : null,
      );
      return;
    }
    setState(() {
      _requests = rows.where((r) => r.isOpen).toList();
      _loadError = null;
    });
  }

  Future<void> _decide(
    RemoteCommitteeJoinRequest r, {
    required bool approve,
  }) async {
    final rpc = _cloudRpc(context, widget.repository);
    if (rpc == null || _busyId != null) return;
    final l10n = context.l10n;
    setState(() {
      _busyId = r.id;
      _error = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final res = await rpc.decideCommitteeJoinRequest(r.id, approve: approve);
      if (!mounted) return;
      if (res.isFailure) {
        final error = res.errorOrNull!;
        setState(() => _error = error.message);
        if (error.code == 'HOUSE_HAS_COMMITTEE') {
          unawaited(
            showHouseHasCommitteeDialog(context, message: error.message),
          );
        }
        unawaited(_load());
        return;
      }
      unawaited(HapticFeedback.mediumImpact());
      _snack(
        messenger,
        approve
            ? l10n.joinRequestApproved(r.fullName)
            : l10n.joinRequestRejected(r.fullName),
      );
      setState(() => _requests = _requests.where((x) => x.id != r.id).toList());
      if (approve) unawaited(_reloadCloud(context));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_requests.isEmpty && _error == null && _loadError == null) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: AppSurfaceCard(
        key: const ValueKey<String>('join_request_card'),
        padding: const EdgeInsets.all(16),
        borderColor: AppColors.warningText,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              l10n.joinRequestsTitle,
              style: TextStyle(
                fontFamily: AppTypography.displayFont,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.joinRequestsHint,
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
            for (final r in _requests)
              Padding(
                key: ValueKey<String>('join_request_row_${r.id}'),
                padding: const EdgeInsets.only(top: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      l10n.joinRequestWants(r.fullName, r.roleLabel),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      <String>[
                        if ((r.email ?? '').isNotEmpty) r.email!,
                        if ((r.phone ?? '').isNotEmpty)
                          'WA ${AppInputValidators.formatIndonesianPhone(r.phone!)}',
                        if (r.houseLabel != null) 'Rumah ${r.houseLabel}',
                      ].join(' · '),
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    if (r.houseConflict != null)
                      Padding(
                        key: ValueKey<String>('join_request_conflict_${r.id}'),
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          l10n.joinRequestHouseConflict(r.houseConflict!),
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.dangerText,
                          ),
                        ),
                      ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: <Widget>[
                        TextButton(
                          key: ValueKey<String>('join_request_reject_${r.id}'),
                          onPressed: _busyId == null
                              ? () => unawaited(_decide(r, approve: false))
                              : null,
                          child: Text(l10n.joinRequestReject),
                        ),
                        const SizedBox(width: 4),
                        FilledButton(
                          key: ValueKey<String>('join_request_approve_${r.id}'),
                          onPressed: _busyId == null
                              ? () => unawaited(_decide(r, approve: true))
                              : null,
                          child: Text(l10n.joinRequestApprove),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(_error!, style: TextStyle(color: AppColors.dangerText)),
            ],
            if (_loadError != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                _loadError!,
                key: const ValueKey<String>('join_request_load_error'),
                style: TextStyle(color: AppColors.dangerText),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: const ValueKey<String>('join_request_retry'),
                  onPressed: () => unawaited(_load()),
                  child: Text(l10n.joinRequestsRetry),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 0120: houses used by two or more officers, recorded before the
/// one-house-one-officer rule (0118). The list is read only: the core
/// committee decides who stays, then changes the other officer's house or
/// ends their term. Hidden when no house is shared.
class SharedCommitteeHousesCard extends StatefulWidget {
  const SharedCommitteeHousesCard({
    super.key,
    required this.repository,
    this.onOpenCommittee,
  });

  final KomplekRepository repository;

  /// Opens the officer list, where a term can be ended.
  final VoidCallback? onOpenCommittee;

  /// Whether the current user may see the card at all.
  static bool canReview(KomplekRepository repository) =>
      repository.currentUser.canManageCommitteeFeatures;

  @override
  State<SharedCommitteeHousesCard> createState() =>
      _SharedCommitteeHousesCardState();
}

class _SharedCommitteeHousesCardState extends State<SharedCommitteeHousesCard>
    with _ReloadWhenChanged<SharedCommitteeHousesCard> {
  List<RemoteSharedCommitteeHouse> _houses =
      const <RemoteSharedCommitteeHouse>[];

  @override
  KomplekRepository get reloadRepository => widget.repository;

  @override
  Object? reloadKey() => <String>[
    '${widget.repository.houses.length}',
    for (final i in widget.repository.invites)
      if (i.kind == InviteKind.pengurus) '${i.code}:${i.joinRequestStatus}',
  ].join('|');

  @override
  Future<void> reloadFromServer() => _load();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    startReloading();
  }

  Future<void> _load() async {
    if (!SharedCommitteeHousesCard.canReview(widget.repository)) return;
    final rpc = _cloudRpc(context, widget.repository);
    if (rpc == null) return;
    final res = await rpc.listSharedCommitteeHouses();
    if (!mounted) return;
    // A warning only: when it cannot be loaded, keep the last list.
    final rows = res.valueOrNull;
    if (rows == null) return;
    setState(() => _houses = rows);
  }

  @override
  Widget build(BuildContext context) {
    if (_houses.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: AppSurfaceCard(
        key: const ValueKey<String>('shared_houses_card'),
        padding: const EdgeInsets.all(16),
        borderColor: AppColors.dangerText,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              l10n.sharedHousesTitle,
              style: TextStyle(
                fontFamily: AppTypography.displayFont,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.sharedHousesHint,
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
            for (final h in _houses)
              Padding(
                key: ValueKey<String>('shared_house_row_${h.houseLabel}'),
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  l10n.sharedHousesRow(
                    h.houseLabel,
                    <String>[
                      for (final o in h.officers)
                        o.roleLabel.isEmpty
                            ? o.fullName
                            : '${o.fullName} (${o.roleLabel})',
                    ].join(', '),
                  ),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            if (widget.onOpenCommittee != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: const ValueKey<String>('shared_houses_open_committee'),
                  onPressed: widget.onOpenCommittee,
                  child: Text(l10n.sharedHousesOpenCommittee),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// AB-14: "Link baru" for a guard who uses their own phone. Older unused
/// links for the guard stop working; the new one lasts 24 hours and the
/// phone that opens it waits for a committee member to confirm it.
Future<void> showRenewGuardLinkDialog(
  BuildContext context,
  KomplekRepository repository,
  GuardProfile guard,
) async {
  final rpc = _cloudRpc(context, repository);
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (rpc == null) {
    _snack(messenger, context.l10n.guardLinkNeedsConnection);
    return;
  }
  final res = await rpc.renewGuardInvite(guard.id);
  if (!context.mounted) return;
  final code = res.valueOrNull;
  if (code == null) {
    _snack(messenger, res.errorOrNull?.message ?? '');
    return;
  }
  final link = OnboardingLinks.join(code);
  final message = context.l10n.guardLinkMessage(guard.fullName, link);
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: AppDialogTitle(title: ctx.l10n.guardNewLinkTitle(guard.fullName)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _CodeBox(code: code, link: link),
          const SizedBox(height: 8),
          AppPrimaryButton(
            key: const ValueKey<String>('guard_renew_share_btn'),
            label: ctx.l10n.guardShareLinkTo(guard.fullName),
            icon: Icons.send_rounded,
            onPressed: () => unawaited(_share(ctx, message)),
          ),
          const SizedBox(height: 6),
          Text(
            ctx.l10n.guardLinkScanHint,
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(ctx.l10n.close),
        ),
      ],
    ),
  );
}

/// AB-14: guard phones that opened their link wait here until a committee
/// member confirms them. Hidden when nothing waits.
class GuardLinkRequestsCard extends StatefulWidget {
  const GuardLinkRequestsCard({super.key, required this.repository});

  final KomplekRepository repository;

  static bool canReview(KomplekRepository repository) =>
      repository.currentUser.canManageCommitteeFeatures;

  @override
  State<GuardLinkRequestsCard> createState() => _GuardLinkRequestsCardState();
}

class _GuardLinkRequestsCardState extends State<GuardLinkRequestsCard>
    with _ReloadWhenChanged<GuardLinkRequestsCard> {
  List<RemoteGuardLinkRequest> _requests = const <RemoteGuardLinkRequest>[];
  String? _busyId;
  String? _error;

  @override
  KomplekRepository get reloadRepository => widget.repository;

  @override
  Object? reloadKey() => <String>[
    for (final i in widget.repository.invites)
      if (i.kind == InviteKind.satpam)
        '${i.code}:${i.isUsed}:${i.isRevoked}:${i.guardPhonePending}',
  ].join('|');

  @override
  Future<void> reloadFromServer() => _load();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    startReloading();
  }

  Future<void> _load() async {
    if (!GuardLinkRequestsCard.canReview(widget.repository)) return;
    final rpc = _cloudRpc(context, widget.repository);
    if (rpc == null) return;
    final res = await rpc.listGuardLinkRequests();
    if (!mounted) return;
    final rows = res.valueOrNull;
    if (rows == null) return;
    setState(() => _requests = rows);
  }

  Future<void> _decide(
    RemoteGuardLinkRequest r, {
    required bool approve,
  }) async {
    final rpc = _cloudRpc(context, widget.repository);
    if (rpc == null || _busyId != null) return;
    final l10n = context.l10n;
    setState(() {
      _busyId = r.inviteId;
      _error = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final res = await rpc.decideGuardLink(r.inviteId, approve: approve);
      if (!mounted) return;
      if (res.isFailure) {
        setState(() => _error = res.errorOrNull!.message);
        unawaited(_load());
        return;
      }
      unawaited(HapticFeedback.mediumImpact());
      _snack(
        messenger,
        approve
            ? l10n.guardLinkConfirmed(r.guardName)
            : l10n.guardLinkRejected(r.guardName),
      );
      setState(
        () => _requests = _requests
            .where((x) => x.inviteId != r.inviteId)
            .toList(),
      );
      if (approve) unawaited(_reloadCloud(context));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_requests.isEmpty && _error == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: AppSurfaceCard(
        key: const ValueKey<String>('guard_link_request_card'),
        padding: const EdgeInsets.all(16),
        borderColor: AppColors.warningText,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              l10n.guardLinkRequestsTitle,
              style: TextStyle(
                fontFamily: AppTypography.displayFont,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.guardLinkRequestsHint,
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
            for (final r in _requests)
              Padding(
                key: ValueKey<String>('guard_link_row_${r.inviteId}'),
                padding: const EdgeInsets.only(top: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      l10n.guardLinkRequestWho(r.guardName),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if ((r.email ?? '').isNotEmpty)
                      Text(
                        r.email!,
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: <Widget>[
                        TextButton(
                          key: ValueKey<String>(
                            'guard_link_reject_${r.inviteId}',
                          ),
                          onPressed: _busyId == null
                              ? () => unawaited(_decide(r, approve: false))
                              : null,
                          child: Text(l10n.guardLinkReject),
                        ),
                        const SizedBox(width: 4),
                        FilledButton(
                          key: ValueKey<String>(
                            'guard_link_approve_${r.inviteId}',
                          ),
                          onPressed: _busyId == null
                              ? () => unawaited(_decide(r, approve: true))
                              : null,
                          child: Text(l10n.guardLinkConfirm),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(_error!, style: TextStyle(color: AppColors.dangerText)),
            ],
          ],
        ),
      ),
    );
  }
}

/// AB-26: changes that wait for a second committee member (house merge,
/// house set to empty, big fee increases). Requests by others get
/// Setujui/Tolak; your own show that they wait for someone else.
class FinanceApprovalsCard extends StatefulWidget {
  const FinanceApprovalsCard({super.key, required this.repository});

  final KomplekRepository repository;

  static bool canReview(KomplekRepository repository) =>
      repository.currentUser.canManageCommitteeFeatures;

  @override
  State<FinanceApprovalsCard> createState() => _FinanceApprovalsCardState();
}

class _FinanceApprovalsCardState extends State<FinanceApprovalsCard> {
  List<RemoteFinanceApproval> _requests = const <RemoteFinanceApproval>[];
  final Set<String> _writeoff = <String>{};
  bool _loaded = false;
  String? _busyId;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    unawaited(_load());
  }

  Future<void> _load() async {
    if (!FinanceApprovalsCard.canReview(widget.repository)) return;
    final rpc = _cloudRpc(context, widget.repository);
    if (rpc == null) return;
    final res = await rpc.listFinanceApprovals();
    if (!mounted) return;
    final rows = res.valueOrNull;
    if (rows == null) return;
    setState(() => _requests = rows);
  }

  Future<void> _decide(RemoteFinanceApproval r, {required bool approve}) async {
    final rpc = _cloudRpc(context, widget.repository);
    if (rpc == null || _busyId != null) return;
    final l10n = context.l10n;
    setState(() {
      _busyId = r.approvalId;
      _error = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final res = await rpc.decideFinanceApproval(
        approvalId: r.approvalId,
        approve: approve,
        writeoffUnpaid: approve && _writeoff.contains(r.approvalId),
      );
      if (!mounted) return;
      if (res.isFailure) {
        setState(() => _error = res.errorOrNull!.message);
        unawaited(_load());
        return;
      }
      unawaited(HapticFeedback.mediumImpact());
      _snack(
        messenger,
        approve ? l10n.financeApprovalApproved : l10n.financeApprovalRejected,
      );
      setState(
        () => _requests = _requests
            .where((x) => x.approvalId != r.approvalId)
            .toList(),
      );
      if (approve) unawaited(_reloadCloud(context));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_requests.isEmpty && _error == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: AppSurfaceCard(
        key: const ValueKey<String>('finance_approval_card'),
        padding: const EdgeInsets.all(16),
        borderColor: AppColors.warningText,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              l10n.financeApprovalsTitle,
              style: TextStyle(
                fontFamily: AppTypography.displayFont,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.financeApprovalsHint,
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
            for (final r in _requests)
              Padding(
                key: ValueKey<String>('finance_approval_row_${r.approvalId}'),
                padding: const EdgeInsets.only(top: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (r.isReverseCommitteePayment ||
                        r.kind == 'overpayment_credit' ||
                        r.kind == 'legacy_bill_adjust') ...<Widget>[
                      StatusPill(
                        key: ValueKey<String>(
                          'finance_approval_badge_${r.approvalId}',
                        ),
                        label: r.isReverseCommitteePayment
                            ? l10n.cpApprovalBadgeReverseOver24h
                            : r.kind == 'legacy_bill_adjust'
                            ? l10n.lmApprovalBadgeLegacy
                            : l10n.cpApprovalBadgeOverpayment,
                        tone: SemanticTone.warning,
                        showIcon: false,
                      ),
                      const SizedBox(height: 6),
                    ],
                    Text(
                      r.summary,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      r.canDecide
                          ? l10n.financeApprovalFrom(r.requestedByName)
                          : l10n.financeApprovalWaitingOther,
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    if (r.canDecide && r.isHouseMerge && r.unpaidIdr > 0)
                      CheckboxListTile(
                        key: ValueKey<String>(
                          'finance_approval_writeoff_${r.approvalId}',
                        ),
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: _writeoff.contains(r.approvalId),
                        onChanged: (v) => setState(() {
                          if (v ?? false) {
                            _writeoff.add(r.approvalId);
                          } else {
                            _writeoff.remove(r.approvalId);
                          }
                        }),
                        title: Text(
                          l10n.financeApprovalWriteoff(
                            RupiahFormatter.format(r.unpaidIdr),
                          ),
                          style: const TextStyle(fontSize: 14),
                        ),
                      ),
                    if (r.canDecide)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: <Widget>[
                          TextButton(
                            key: ValueKey<String>(
                              'finance_approval_reject_${r.approvalId}',
                            ),
                            onPressed: _busyId == null
                                ? () => unawaited(_decide(r, approve: false))
                                : null,
                            child: Text(l10n.financeApprovalReject),
                          ),
                          const SizedBox(width: 4),
                          FilledButton(
                            key: ValueKey<String>(
                              'finance_approval_approve_${r.approvalId}',
                            ),
                            onPressed: _busyId == null
                                ? () => unawaited(_decide(r, approve: true))
                                : null,
                            child: Text(l10n.financeApprovalApprove),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(_error!, style: TextStyle(color: AppColors.dangerText)),
            ],
          ],
        ),
      ),
    );
  }
}

class PhoneChangeRequestsCard extends StatefulWidget {
  const PhoneChangeRequestsCard({super.key, required this.repository});

  final KomplekRepository repository;

  /// Whether the current user may review number changes at all.
  static bool canReview(KomplekRepository repository) =>
      repository.currentUser.canManageCommitteeFeatures;

  @override
  State<PhoneChangeRequestsCard> createState() =>
      _PhoneChangeRequestsCardState();
}

class _PhoneChangeRequestsCardState extends State<PhoneChangeRequestsCard> {
  List<RemotePhoneChangeRequest> _requests = const <RemotePhoneChangeRequest>[];
  bool _loaded = false;
  String? _busyUserId;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    unawaited(_load());
  }

  Future<void> _load() async {
    final rpc = _cloudRpc(context, widget.repository);
    if (rpc == null) return;
    final res = await rpc.listPhoneChangeRequests();
    if (!mounted) return;
    setState(() {
      _requests = res.valueOrNull ?? _requests;
      _error = res.errorOrNull?.message;
    });
  }

  Future<void> _review(
    RemotePhoneChangeRequest r, {
    required bool approve,
  }) async {
    final rpc = _cloudRpc(context, widget.repository);
    if (rpc == null || _busyUserId != null) return;
    setState(() {
      _busyUserId = r.userId;
      _error = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final res = await rpc.reviewPhoneChange(
        userId: r.userId,
        approve: approve,
      );
      if (!mounted) return;
      if (res.isFailure) {
        setState(() => _error = res.errorOrNull!.message);
        return;
      }
      unawaited(HapticFeedback.mediumImpact());
      _snack(
        messenger,
        approve
            ? 'Nomor WA ${r.fullName} diganti.'
            : 'Permintaan ganti nomor ${r.fullName} ditolak.',
      );
      setState(
        () => _requests = _requests.where((x) => x.userId != r.userId).toList(),
      );
      if (approve) unawaited(_reloadCloud(context));
    } finally {
      if (mounted) setState(() => _busyUserId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_requests.isEmpty && _error == null) return const SizedBox.shrink();
    final own = widget.repository.currentUser.id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: AppSurfaceCard(
        key: const ValueKey<String>('phone_change_card'),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Permintaan ganti nomor WA (${_requests.length})',
              style: TextStyle(
                fontFamily: AppTypography.displayFont,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Pastikan nomor baru memang milik warga itu, misalnya dengan '
              'menelepon nomor lamanya.',
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
            for (final r in _requests)
              Padding(
                key: ValueKey<String>('phone_change_row_${r.userId}'),
                padding: const EdgeInsets.only(top: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      r.houseLabel == null
                          ? r.fullName
                          : '${r.fullName} · Rumah ${r.houseLabel}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${AppInputValidators.formatIndonesianPhone(r.currentPhone)}'
                      ' menjadi '
                      '${AppInputValidators.formatIndonesianPhone(r.pendingPhone)}',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    if (r.userId == own)
                      Text(
                        'Nomor Anda sendiri disetujui pengurus lain.',
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.warningText,
                        ),
                      )
                    else
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: <Widget>[
                          TextButton(
                            key: ValueKey<String>(
                              'phone_change_reject_${r.userId}',
                            ),
                            onPressed: _busyUserId == null
                                ? () => unawaited(_review(r, approve: false))
                                : null,
                            child: const Text('Tolak'),
                          ),
                          const SizedBox(width: 4),
                          FilledButton(
                            key: ValueKey<String>(
                              'phone_change_approve_${r.userId}',
                            ),
                            onPressed: _busyUserId == null
                                ? () => unawaited(_review(r, approve: true))
                                : null,
                            child: Text(
                              _busyUserId == r.userId
                                  ? 'Menyimpan...'
                                  : 'Setujui',
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(_error!, style: TextStyle(color: AppColors.dangerText)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Modal sheet for configuring guard shifts (number of shifts & start hours).
Future<void> showShiftSetupSheet(
  BuildContext context,
  KomplekRepository repository,
) {
  return _showSheet(context, (_) => _ShiftSetupSheet(repository));
}

class _ShiftSetupSheet extends StatefulWidget {
  const _ShiftSetupSheet(this.repository);

  final KomplekRepository repository;

  @override
  State<_ShiftSetupSheet> createState() => _ShiftSetupSheetState();
}

class _ShiftSetupSheetState extends State<_ShiftSetupSheet> {
  late List<int> _starts;
  bool _busy = false;
  String? _error;

  KomplekRepository get _repo => widget.repository;

  @override
  void initState() {
    super.initState();
    final current = List<ShiftConfig>.of(_repo.shiftConfigs)
      ..sort((a, b) => a.code.index.compareTo(b.code.index));
    _starts =
        (current.length == 2 || current.length == 3) &&
            ShiftConfig.validatePlan(current) == null
        ? current.map((s) => s.startHour).toList()
        : _defaultStarts(3);
  }

  static String _hour(int h) => WibDateTime.formatHour(h);

  /// The common hours as read on this phone, kept in WIB like [_starts].
  static List<int> _defaultStarts(int count) => ShiftConfig.defaultStartsFor(
    count,
  ).map(WibDateTime.hourFromDisplay).toList();

  Future<void> _save() async {
    if (_busy) return;
    final plan = ShiftConfig.planFromStarts(_starts);
    final invalid = ShiftConfig.validatePlan(plan);
    if (invalid != null) {
      setState(() => _error = invalid);
      return;
    }
    final session = AppSessionScope.maybeOf(context);
    final rpc = _repo.isDemoMode ? null : session?.effectiveRpcGateway;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (rpc == null && !_repo.isDemoMode) {
        // A real complex without a server connection: never keep the shift
        // plan on this phone only, it would be gone on the next start.
        setState(() => _error = BackendEnvironment.serverNotReadyMessage);
        return;
      }
      if (rpc == null) {
        final res = _repo.setShiftConfigsLocally(plan);
        if (res.isFailure) {
          setState(() => _error = res.errorOrNull!.message);
          return;
        }
      } else {
        final res = await rpc.setShiftConfigs(plan);
        if (!mounted) return;
        if (res.isFailure) {
          setState(() => _error = res.errorOrNull!.message);
          return;
        }
        await session!.hydrateActiveCloudComplex(
          preserveRoute: true,
          inPlaceIfSameComplex: true,
        );
        if (!mounted) return;
      }
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pengaturan shift tersimpan.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = ShiftConfig.planFromStarts(_starts);
    final invalid = ShiftConfig.validatePlan(plan);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const _SheetTitle(
          'Pengaturan shift',
          'Atur jumlah shift dan jam mulai tiap shift. Jam selesai mengikuti shift berikutnya.',
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          children: <Widget>[
            for (final n in const <int>[2, 3])
              ChoiceChip(
                key: ValueKey<String>('shift_setup_count_$n'),
                label: Text('$n shift (${24 ~/ n} jam)'),
                selected: _starts.length == n,
                onSelected: (_) => setState(() {
                  _error = null;
                  _starts = _defaultStarts(n);
                }),
              ),
          ],
        ),
        const SizedBox(height: 14),
        for (var i = 0; i < plan.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 64,
                  child: Text(
                    plan[i].label,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  'mulai',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(width: 8),
                DropdownButton<int>(
                  key: ValueKey<String>('shift_setup_start_$i'),
                  value: _starts[i],
                  items: <DropdownMenuItem<int>>[
                    for (var h = 0; h < 24; h++)
                      DropdownMenuItem<int>(
                        value: WibDateTime.hourFromDisplay(h),
                        child: Text(_hour(WibDateTime.hourFromDisplay(h))),
                      ),
                  ],
                  onChanged: (h) {
                    if (h == null) return;
                    setState(() {
                      _error = null;
                      _starts[i] = h;
                    });
                  },
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'sampai ${_hour(plan[i].endHour)} '
                    '${WibDateTime.zone} (${plan[i].durationHours} jam)',
                    key: ValueKey<String>('shift_setup_end_$i'),
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (invalid != null || _error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              _error ?? invalid!,
              style: TextStyle(fontSize: 14, color: AppColors.warningText),
            ),
          ),
        const SizedBox(height: 14),
        AppPrimaryButton(
          key: const ValueKey<String>('shift_setup_save_btn'),
          label: _busy ? 'Menyimpan shift...' : 'Simpan pengaturan shift',
          icon: Icons.check_rounded,
          onPressed: _busy || invalid != null ? null : () => unawaited(_save()),
        ),
      ],
    );
  }
}
