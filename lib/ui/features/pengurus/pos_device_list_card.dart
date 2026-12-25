import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/status_pill.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// Server calls behind [PosDeviceListCard] (D-07). Injected in tests.
abstract class PosDeviceBackend {
  Future<AppResult<List<RemotePosDevice>>> list();
  Future<AppResult<void>> rename(String id, String label);
  Future<AppResult<void>> revoke(String id);
}

class LivePosDeviceBackend implements PosDeviceBackend {
  LivePosDeviceBackend(this.gateway);

  final SupabaseRpcGateway gateway;

  @override
  Future<AppResult<List<RemotePosDevice>>> list() => gateway.listPosDevices();

  @override
  Future<AppResult<void>> rename(String id, String label) =>
      gateway.renamePosDevice(posDeviceId: id, label: label);

  @override
  Future<AppResult<void>> revoke(String id) => gateway.revokePosDevice(id);
}

/// D-07: daftar HP Pos dengan "Ganti nama" dan "Cabut", supaya HP Pos yang
/// hilang bisa langsung dimatikan dari aplikasi pengurus.
class PosDeviceListCard extends StatefulWidget {
  const PosDeviceListCard({super.key, required this.repository, this.backend});

  final KomplekRepository repository;
  final PosDeviceBackend? backend;

  @override
  State<PosDeviceListCard> createState() => _PosDeviceListCardState();
}

class _PosDeviceListCardState extends State<PosDeviceListCard> {
  PosDeviceBackend? _backend;
  bool _resolved = false;
  List<RemotePosDevice> _devices = const <RemotePosDevice>[];
  bool _loading = false;
  bool _loadFailed = false;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_resolved) return;
    _resolved = true;
    _backend = widget.backend ?? _pickBackend();
    if (_backend != null) _load();
  }

  PosDeviceBackend? _pickBackend() {
    if (widget.repository.isDemoMode) return null;
    final gateway = AppSessionScope.maybeOf(context)?.effectiveRpcGateway;
    return gateway == null ? null : LivePosDeviceBackend(gateway);
  }

  Future<void> _load() async {
    final backend = _backend;
    if (backend == null) return;
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    final res = await backend.list();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _loadFailed = res.isFailure;
      _devices = res.valueOrNull ?? const <RemotePosDevice>[];
    });
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _rename(RemotePosDevice d) async {
    final label = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(initial: d.label),
    );
    if (label == null || !mounted) return;
    setState(() => _busy = true);
    final res = await _backend!.rename(d.id, label);
    if (!mounted) return;
    setState(() => _busy = false);
    _toast(res.isFailure ? res.errorOrNull!.message : context.l10n.pdRenamed);
    if (res.isSuccess) await _load();
  }

  Future<void> _revoke(RemotePosDevice d) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: AppDialogTitle(title: ctx.l10n.pdRevokeTitle(d.label)),
        content: Text(
          ctx.l10n.pdRevokeBody,
          style: const TextStyle(fontSize: 14),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey<String>('pos_revoke_confirm'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.dangerText,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ctx.l10n.pdRevoke),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final res = await _backend!.revoke(d.id);
    if (!mounted) return;
    setState(() => _busy = false);
    _toast(
      res.isFailure ? res.errorOrNull!.message : context.l10n.pdRevokedDone,
    );
    if (res.isSuccess) await _load();
  }

  String _when(DateTime utc) {
    final wib = WibDateTime.toWib(utc);
    return '${WibDateTime.formatMomentDate(wib)} ${WibDateTime.formatClockZone(wib)}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppSurfaceCard(
      key: const ValueKey<String>('pos_device_list_card'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            l10n.pdTitle,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            l10n.pdLimitNote,
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 10),
          if (_backend == null)
            Text(l10n.pdDemoOnly, style: const TextStyle(fontSize: 14))
          else if (_loading)
            const Center(child: CircularProgressIndicator())
          else if (_loadFailed)
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    l10n.pdLoadFailed,
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
                TextButton(onPressed: _load, child: Text(l10n.caRetry)),
              ],
            )
          else if (_devices.isEmpty)
            Text(l10n.pdEmpty, style: const TextStyle(fontSize: 14))
          else
            for (final d in _devices)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  key: ValueKey<String>('pos_device_${d.id}'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            d.label,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        StatusPill(
                          label: d.isActive ? l10n.pdActive : l10n.pdRevoked,
                          tone: d.isActive
                              ? SemanticTone.success
                              : SemanticTone.neutral,
                        ),
                      ],
                    ),
                    if (d.pairedByName != null)
                      Text(
                        l10n.pdPairedBy(d.pairedByName!),
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    if (d.lastSeenAtUtc != null)
                      Text(
                        l10n.pdLastSeen(_when(d.lastSeenAtUtc!)),
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    if (d.isActive)
                      Wrap(
                        spacing: 8,
                        children: <Widget>[
                          TextButton.icon(
                            key: ValueKey<String>('pos_rename_${d.id}'),
                            onPressed: _busy ? null : () => _rename(d),
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            label: Text(l10n.pdRename),
                          ),
                          TextButton.icon(
                            key: ValueKey<String>('pos_revoke_${d.id}'),
                            onPressed: _busy ? null : () => _revoke(d),
                            icon: const Icon(Icons.link_off, size: 18),
                            label: Text(l10n.pdRevoke),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.initial});

  final String initial;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initial,
  );
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _save() {
    final v = _ctrl.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (v.length < 2 || v.length > 40) {
      setState(() => _error = context.l10n.pdLabelInvalid);
      return;
    }
    Navigator.of(context).pop(v);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: AppDialogTitle(title: l10n.pdRename),
      content: TextField(
        key: const ValueKey<String>('pos_rename_field'),
        controller: _ctrl,
        maxLength: 40,
        decoration: InputDecoration(
          labelText: l10n.pdRenameLabel,
          hintMaxLines: 2,
          hintText: l10n.pdRenameHint,
          errorText: _error,
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey<String>('pos_rename_save'),
          onPressed: _save,
          child: Text(l10n.pdSave),
        ),
      ],
    );
  }
}
