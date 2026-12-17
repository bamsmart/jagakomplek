import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// P25: "Nama perumahan" in Pengurus & pengaturan. Active committee members
/// can rename the complex (0125 `rename_complex`, written to the audit log);
/// the read-only cash auditor only sees the name.
class ComplexNameCard extends StatelessWidget {
  const ComplexNameCard({super.key, required this.repository});

  final KomplekRepository repository;

  @override
  Widget build(BuildContext context) {
    final canEdit = repository.currentUser.canManageCommitteeFeatures;
    return AppSurfaceCard(
      key: const ValueKey<String>('complex_name_card'),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Row(
        children: <Widget>[
          Icon(Icons.apartment_rounded, color: AppColors.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Nama perumahan',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  repository.config.complexName,
                  key: const ValueKey<String>('complex_name_text'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          if (canEdit)
            OutlinedButton.icon(
              key: const ValueKey<String>('complex_name_edit_btn'),
              onPressed: () =>
                  unawaited(showComplexNameSheet(context, repository)),
              icon: const Icon(Icons.edit_rounded, size: 18),
              label: const Text('Ubah'),
            ),
        ],
      ),
    );
  }
}

Future<void> showComplexNameSheet(
  BuildContext context,
  KomplekRepository repository,
) {
  return showAppModalBottomSheet<void>(
    context: context,
    maxWidth: 560,
    builder: (_) => _ComplexNameSheet(repository),
  );
}

class _ComplexNameSheet extends StatefulWidget {
  const _ComplexNameSheet(this.repository);

  final KomplekRepository repository;

  @override
  State<_ComplexNameSheet> createState() => _ComplexNameSheetState();
}

class _ComplexNameSheetState extends State<_ComplexNameSheet> {
  late final TextEditingController _name = TextEditingController(
    text: widget.repository.config.complexName,
  );
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    final repo = widget.repository;
    final name = _name.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (name.length < 3 || name.length > 80) {
      setState(() => _error = 'Nama perumahan 3 sampai 80 huruf.');
      return;
    }
    if (name == repo.config.complexName) {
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
    if (rpc != null) {
      final res = await rpc.renameComplex(name);
      error = res.errorOrNull?.message;
      if (error == null) {
        // Show the new name at once, then reload from the server.
        repo.renameComplex(res.valueOrNull!);
        await session!.hydrateActiveCloudComplex(
          preserveRoute: true,
          inPlaceIfSameComplex: true,
        );
      }
    } else if (!repo.isDemoMode) {
      error = BackendEnvironment.serverNotReadyMessage;
    } else {
      error = repo.renameComplex(name).errorOrNull?.message;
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
    messenger?.showSnackBar(
      SnackBar(content: Text('Nama perumahan diubah menjadi $name.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'Ubah nama perumahan',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          Text(
            'Nama baru tampil di aplikasi semua warga, satpam, dan laporan. '
            'Perubahan tercatat di riwayat pengurus.',
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey<String>('complex_name_field'),
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            inputFormatters: AppInputFormatters.shortText,
            decoration: InputDecoration(
              labelText: context.l10n.fieldComplexName,
              hintText: context.l10n.hintComplexName,
            ),
            onSubmitted: (_) => unawaited(_save()),
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              _error!,
              key: const ValueKey<String>('complex_name_error_text'),
              style: TextStyle(
                fontSize: 14,
                color: AppColors.dangerText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 14),
          AppPrimaryButton(
            key: const ValueKey<String>('complex_name_save_btn'),
            label: _busy ? 'Menyimpan...' : 'Simpan nama',
            icon: Icons.check_rounded,
            onPressed: _busy ? null : () => unawaited(_save()),
          ),
        ],
      ),
    );
  }
}
