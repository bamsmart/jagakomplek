import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/features/warga/my_house_card.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// "Ubah profil" from the profile page: the resident's own name and
/// WhatsApp number (`update_my_profile`, 0021/0102).
///
/// The name is saved right away. A new WhatsApp number replacing a valid one
/// waits for the ketua or sekretaris (`review_phone_change`), so the old
/// number keeps working until then. Committee members also get a link to
/// fix their house address here, so the profile card needs one edit button.
Future<void> showMyProfileSheet(
  BuildContext context,
  KomplekRepository repository,
) {
  return showAppModalBottomSheet<void>(
    context: context,
    maxWidth: 560,
    builder: (_) => _MyProfileSheet(repository, hostContext: context),
  );
}

/// Same rule as the server (0102): an Indonesian mobile number.
String? validateWhatsAppNumber(String? raw) {
  final base = AppInputValidators.validateIndonesianPhone(
    raw,
    fieldName: 'Nomor WhatsApp',
  );
  if (base != null) return base;
  if (AppInputValidators.toWhatsAppNumber(raw!) == null) {
    return 'Nomor WhatsApp harus nomor HP (diawali 08).';
  }
  return null;
}

class _MyProfileSheet extends StatefulWidget {
  const _MyProfileSheet(this.repository, {required this.hostContext});

  final KomplekRepository repository;

  /// The profile page, used to open the house sheet after this one closes.
  final BuildContext hostContext;

  @override
  State<_MyProfileSheet> createState() => _MyProfileSheetState();
}

class _MyProfileSheetState extends State<_MyProfileSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name = TextEditingController(
    text: widget.repository.currentUser.fullName,
  );
  late final TextEditingController _phone = TextEditingController(
    text: AppInputValidators.formatIndonesianPhone(
      widget.repository.currentUser.phone,
    ),
  );
  String? _pendingPhone;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_loadPendingPhone());
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  /// Shows a number change that is still waiting for the committee.
  Future<void> _loadPendingPhone() async {
    if (widget.repository.isDemoMode) return;
    final rpc = AppSessionScope.maybeOf(context)?.effectiveRpcGateway;
    if (rpc == null) return;
    final res = await rpc.getMyOnboardingState();
    final pending = res.valueOrNull?.pendingPhone?.trim();
    if (!mounted || pending == null || pending.isEmpty) return;
    setState(() => _pendingPhone = pending);
  }

  Future<void> _save() async {
    if (_busy) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final repo = widget.repository;
    final user = repo.currentUser;
    final name = _name.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    final phone = AppInputValidators.normalizeIndonesianPhone(_phone.text);
    final nameChanged = name != user.fullName.trim();
    final phoneChanged =
        phone != AppInputValidators.normalizeIndonesianPhone(user.phone);
    if (!nameChanged && !phoneChanged) {
      await Navigator.of(context).maybePop();
      return;
    }

    final session = AppSessionScope.maybeOf(context);
    final rpc = repo.isDemoMode ? null : session?.effectiveRpcGateway;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    var message = 'Profil tersimpan.';
    if (rpc != null) {
      final res = await rpc.updateMyProfile(
        fullName: nameChanged ? name : null,
        newPhone: phoneChanged ? phone : null,
      );
      error = res.errorOrNull?.message;
      if (error == null) {
        if (res.valueOrNull == true) {
          message = nameChanged
              ? 'Nama tersimpan. Nomor WA baru dikirim ke pengurus, nomor lama tetap dipakai sampai disetujui.'
              : 'Nomor WA baru dikirim ke pengurus. Nomor lama tetap dipakai sampai disetujui.';
        }
        await session!.hydrateActiveCloudComplex(
          preserveRoute: true,
          inPlaceIfSameComplex: true,
        );
      }
    } else if (!repo.isDemoMode) {
      // A real complex without a server connection: never keep this on the
      // phone only, it would be gone on the next start.
      error = BackendEnvironment.serverNotReadyMessage;
    } else {
      final res = repo.updateOwnProfile(
        fullName: nameChanged ? name : null,
        phone: phoneChanged ? phone : null,
      );
      error = res.errorOrNull?.message;
    }
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _busy = false;
        _error = error;
      });
      return;
    }
    unawaited(HapticFeedback.lightImpact());
    final messenger = ScaffoldMessenger.maybeOf(context);
    await Navigator.of(context).maybePop();
    messenger?.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final canFixHouse =
        repo.currentUser.canManageCommitteeFeatures && repo.ownHouse != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text('Ubah profil', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              'Nama dipakai di daftar rumah dan kuitansi. Ganti nomor WhatsApp '
              'perlu disetujui pengurus.',
              style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 14),
            TextFormField(
              key: const ValueKey<String>('my_profile_name_field'),
              controller: _name,
              textCapitalization: TextCapitalization.words,
              inputFormatters: AppInputFormatters.personName,
              decoration: InputDecoration(
                labelText: context.l10n.fieldYourName,
              ),
              validator: (v) => (v ?? '').trim().length < 3
                  ? 'Isi nama lengkap (minimal 3 huruf).'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const ValueKey<String>('my_profile_phone_field'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              inputFormatters: AppInputFormatters.phone,
              decoration: InputDecoration(
                labelText: context.l10n.fieldActiveWhatsapp,
              ),
              validator: validateWhatsAppNumber,
            ),
            if (_pendingPhone != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                'Menunggu persetujuan pengurus: '
                '${AppInputValidators.formatIndonesianPhone(_pendingPhone!)}',
                key: const ValueKey<String>('my_profile_pending_phone'),
                style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
              ),
            ],
            if (_error != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                _error!,
                key: const ValueKey<String>('my_profile_error_text'),
                style: TextStyle(
                  fontSize: 14,
                  color: AppColors.dangerText,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 14),
            AppPrimaryButton(
              key: const ValueKey<String>('my_profile_save_btn'),
              label: _busy ? 'Menyimpan...' : 'Simpan profil',
              icon: Icons.check_rounded,
              onPressed: _busy ? null : () => unawaited(_save()),
            ),
            if (canFixHouse) ...<Widget>[
              const SizedBox(height: 8),
              TextButton.icon(
                key: const ValueKey<String>('my_profile_edit_house_btn'),
                onPressed: _busy
                    ? null
                    : () {
                        final parent = widget.hostContext;
                        unawaited(
                          Navigator.of(context).maybePop().then((_) {
                            if (parent.mounted) {
                              unawaited(showMyHouseSheet(parent, repo));
                            }
                          }),
                        );
                      },
                icon: const Icon(Icons.home_rounded, size: 18),
                label: const Text('Ubah blok / nomor rumah'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
