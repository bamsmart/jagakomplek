import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/rupiah_formatter.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/finance_models.dart';
import 'package:jaga_komplek/ui/core/widgets/note_dialog.dart';

/// Tombol untuk pengeluaran yang menunggu persetujuan kedua: pencatatnya bisa
/// membatalkan, pengurus lain bisa menolak atau menyetujui.
class SecondApprovalActions extends StatelessWidget {
  const SecondApprovalActions({
    super.key,
    required this.repository,
    required this.tx,
  });

  final KomplekRepository repository;
  final TransactionEntry tx;

  void _notify(ScaffoldMessengerState messenger, String text) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _reject(BuildContext context, {required bool isOwn}) async {
    final messenger = ScaffoldMessenger.of(context);
    final reason = await askNote(
      context,
      title: isOwn ? 'Batalkan pengeluaran?' : 'Tolak pengeluaran?',
      message:
          '${tx.description} · ${RupiahFormatter.format(tx.amountIdr)}\n'
          'Kas tidak berkurang. Kalau tetap perlu, catat lagi dengan data yang benar.',
      label: 'Alasan',
      helperText: 'Contoh: nominal salah ketik.',
      confirmLabel: isOwn ? 'Batalkan pengeluaran' : 'Tolak',
      minLength: 3,
    );
    if (reason == null) return;
    final res = repository.rejectSecondExpense(tx.id, reason: reason);
    _notify(
      messenger,
      res.errorOrNull?.message ??
          (isOwn ? 'Pengeluaran dibatalkan.' : 'Pengeluaran ditolak.'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isOwn = tx.inputByUserId == repository.currentUser.id;
    return Wrap(
      spacing: 4,
      alignment: WrapAlignment.end,
      children: <Widget>[
        TextButton(
          key: ValueKey<String>('reject_expense_${tx.id}'),
          style: TextButton.styleFrom(foregroundColor: AppColors.dangerText),
          onPressed: () => _reject(context, isOwn: isOwn),
          child: Text(isOwn ? 'Batalkan' : 'Tolak'),
        ),
        if (!isOwn)
          FilledButton(
            key: ValueKey<String>('approve_expense_${tx.id}'),
            onPressed: () {
              final res = repository.approveSecondExpense(tx.id);
              _notify(
                ScaffoldMessenger.of(context),
                res.errorOrNull?.message ??
                    'Pengeluaran disetujui pengurus kedua.',
              );
            },
            child: const Text('Setujui'),
          ),
      ],
    );
  }
}
