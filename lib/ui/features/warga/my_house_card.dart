import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/input_validators.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

/// "Rumah saya" on the profile page for committee members: shows their own
/// house (or the request still waiting for approval) and lets them record or
/// fix it (0028 `set_my_house`).
class MyHouseCard extends StatelessWidget {
  const MyHouseCard({super.key, required this.repository});

  final KomplekRepository repository;

  @override
  Widget build(BuildContext context) {
    final own = repository.ownHouse;
    final pending = own == null ? repository.ownPendingHouseRequest : null;
    final (title, body, button) = switch ((own, pending)) {
      (final House h, _) => (
        'Rumah saya: ${h.displayLabel}',
        '${h.status == HouseStatus.rented ? 'Disewa' : 'Dihuni'}. Salah ketik? '
            'Ubah di sini, tagihan dan riwayat bayar tetap ikut rumah ini.',
        'Ubah rumah saya',
      ),
      (null, final ResidentRegistrationRequest r) => (
        'Rumah ${r.houseLabel} menunggu persetujuan',
        'Pengurus lain perlu menyetujui rumah Anda di menu Pendaftaran warga. '
            'Masih bisa diubah sebelum disetujui.',
        'Ubah pengajuan rumah',
      ),
      _ => (
        'Rumah Anda belum tercatat',
        'Pengurus juga warga dan ikut bayar iuran. Isi blok dan nomor rumah '
            'Anda supaya tagihan dan profil rumah muncul.',
        'Isi rumah saya',
      ),
    };
    return AppSurfaceCard(
      key: const ValueKey<String>('my_house_card'),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.home_rounded, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  key: const ValueKey<String>('my_house_title'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: TextStyle(
              fontSize: 14,
              height: 1.4,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const ValueKey<String>('my_house_edit_btn'),
            onPressed: () => unawaited(showMyHouseSheet(context, repository)),
            icon: const Icon(Icons.edit_rounded, size: 18),
            label: Text(button),
          ),
        ],
      ),
    );
  }
}

Future<void> showMyHouseSheet(
  BuildContext context,
  KomplekRepository repository,
) {
  return showAppModalBottomSheet<void>(
    context: context,
    maxWidth: 560,
    builder: (_) => _MyHouseSheet(repository),
  );
}

class _MyHouseSheet extends StatefulWidget {
  const _MyHouseSheet(this.repository);

  final KomplekRepository repository;

  @override
  State<_MyHouseSheet> createState() => _MyHouseSheetState();
}

class _MyHouseSheetState extends State<_MyHouseSheet> {
  late final House? _own = widget.repository.ownHouse;
  late final ResidentRegistrationRequest? _pending =
      widget.repository.ownPendingHouseRequest;
  late final TextEditingController _block = TextEditingController(
    text: _own?.block ?? _labelPart(0),
  );
  late final TextEditingController _number = TextEditingController(
    text: _own?.number ?? _labelPart(1),
  );
  late bool _rented =
      _own?.status == HouseStatus.rented || (_pending?.houseRented ?? false);
  bool _busy = false;
  String? _error;

  String _labelPart(int i) {
    final label = _pending?.houseLabel;
    if (label == null) return '';
    final cut = label.lastIndexOf('-');
    if (cut <= 0) return i == 0 ? label : '';
    return i == 0 ? label.substring(0, cut) : label.substring(cut + 1);
  }

  @override
  void dispose() {
    _block.dispose();
    _number.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    final repo = widget.repository;
    final session = AppSessionScope.maybeOf(context);
    final rpc = repo.isDemoMode ? null : session?.effectiveRpcGateway;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    var message = 'Rumah Anda tersimpan.';
    if (rpc != null) {
      final res = await rpc.setMyHouse(
        block: _block.text.trim(),
        number: _number.text.trim(),
        rented: _rented,
      );
      error = res.errorOrNull?.message;
      if (error == null) {
        final v = res.valueOrNull!;
        final label = '${v['block']}-${v['number']}';
        message = v['result'] == 'pending'
            ? 'Rumah $label diajukan. Menunggu persetujuan pengurus lain.'
            : 'Rumah $label tersimpan.';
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
      final res = repo.setMyHouse(
        block: _block.text,
        number: _number.text,
        rented: _rented,
      );
      error = res.errorOrNull?.message;
      if (error == null) {
        message = 'Rumah ${res.valueOrNull!.displayLabel} tersimpan.';
      }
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text('Rumah saya', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(
            _own != null
                ? 'Tagihan dan riwayat bayar tetap ikut rumah ini.'
                : 'Rumah ini dipakai untuk tagihan iuran Anda.',
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  key: const ValueKey<String>('my_house_block_field'),
                  controller: _block,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: AppInputFormatters.houseAddress(
                    AppTextLimits.shortText,
                  ),
                  decoration: InputDecoration(
                    labelText: context.l10n.fieldBlock,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  key: const ValueKey<String>('my_house_number_field'),
                  controller: _number,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: AppInputFormatters.houseAddress(
                    AppTextLimits.shortText,
                  ),
                  decoration: InputDecoration(
                    labelText: context.l10n.fieldHouseNumber,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: <Widget>[
              ChoiceChip(
                key: const ValueKey<String>('my_house_occupied_chip'),
                label: const Text('Dihuni'),
                selected: !_rented,
                onSelected: (_) => setState(() => _rented = false),
              ),
              ChoiceChip(
                key: const ValueKey<String>('my_house_rented_chip'),
                label: const Text('Disewa'),
                selected: _rented,
                onSelected: (_) => setState(() => _rented = true),
              ),
            ],
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              _error!,
              key: const ValueKey<String>('my_house_error_text'),
              style: TextStyle(
                fontSize: 14,
                color: AppColors.dangerText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 14),
          AppPrimaryButton(
            key: const ValueKey<String>('my_house_save_btn'),
            label: _busy ? 'Menyimpan...' : 'Simpan rumah',
            icon: Icons.home_rounded,
            onPressed: _busy ? null : () => unawaited(_save()),
          ),
        ],
      ),
    );
  }
}
