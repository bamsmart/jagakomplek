import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/ui/core/formatters/app_input_formatters.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/content_safety_actions.dart';
import 'package:jaga_komplek/ui/core/widgets/note_dialog.dart';

/// What the committee has typed so far, for a new announcement or an edit.
class AnnouncementDraft {
  AnnouncementDraft();

  AnnouncementDraft.of(Announcement a)
    : eventAt = a.eventAtWib,
      important = a.isImportant {
    title.text = a.title;
    body.text = a.body;
    blocks.addAll(a.targetBlocks);
  }

  final TextEditingController title = TextEditingController();
  final TextEditingController body = TextEditingController();

  /// Empty = every resident.
  final Set<String> blocks = <String>{};
  DateTime? eventAt;
  bool important = false;

  List<String> get sortedBlocks => blocks.toList()..sort();

  void dispose() {
    title.dispose();
    body.dispose();
  }
}

/// Title, text, event time, recipients, and the important mark.
class AnnouncementFields extends StatefulWidget {
  const AnnouncementFields({
    super.key,
    required this.draft,
    required this.repository,
  });

  final AnnouncementDraft draft;
  final KomplekRepository repository;

  @override
  State<AnnouncementFields> createState() => _AnnouncementFieldsState();
}

class _AnnouncementFieldsState extends State<AnnouncementFields> {
  Future<void> _pickEventTime() async {
    final now = WibDateTime.toDisplay(widget.repository.nowWib);
    final today = DateTime(now.year, now.month, now.day);
    final eventAt = widget.draft.eventAt;
    final current = eventAt == null ? null : WibDateTime.toDisplay(eventAt);
    final date = await showDatePicker(
      context: context,
      initialDate: current == null || current.isBefore(now)
          ? today
          : DateTime(current.year, current.month, current.day),
      firstDate: today,
      lastDate: DateTime(now.year + 1, now.month, now.day),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: current == null
          ? const TimeOfDay(hour: 7, minute: 0)
          : TimeOfDay.fromDateTime(current),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (time == null || !mounted) return;
    setState(
      () => widget.draft.eventAt = WibDateTime.fromDisplay(
        WibDateTime.wib(
          date.year,
          date.month,
          date.day,
          time.hour,
          time.minute,
        ),
      ),
    );
  }

  Widget _audienceChip(String label, bool selected, VoidCallback onTap) =>
      FilterChip(
        key: ValueKey<String>('announcement_audience_$label'),
        label: Text(label),
        labelStyle: AppButtonStyles.buttonText(fontSize: 14).copyWith(
          color: selected ? AppColors.onAction : AppColors.textPrimary,
        ),
        selected: selected,
        onSelected: (_) => setState(onTap),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final draft = widget.draft;
    // A block picked earlier stays listed even when its houses are gone.
    final blocks = <String>{...widget.repository.houseBlocks, ...draft.blocks};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        TextField(
          controller: draft.title,
          inputFormatters: AppInputFormatters.shortText,
          decoration: InputDecoration(labelText: l10n.fieldAnnouncementTitle),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: draft.body,
          inputFormatters: AppInputFormatters.longText,
          maxLines: 3,
          decoration: InputDecoration(labelText: l10n.fieldAnnouncementBody),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          key: const ValueKey<String>('announcement_time_btn'),
          onPressed: _pickEventTime,
          icon: const Icon(Icons.event_outlined, size: 18),
          label: Text(
            draft.eventAt == null
                ? l10n.announcementAddTime
                : WibDateTime.formatEventTime(draft.eventAt!),
          ),
        ),
        if (draft.eventAt != null)
          TextButton.icon(
            key: const ValueKey<String>('announcement_time_clear'),
            onPressed: () => setState(() => draft.eventAt = null),
            icon: const Icon(Icons.close_rounded, size: 18),
            label: Text(l10n.announcementRemoveTime),
          ),
        const SizedBox(height: 8),
        Text(
          l10n.announcementTimeHint,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        Text(
          l10n.announcementRecipients,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            _audienceChip(
              l10n.announcementAudienceAll,
              draft.blocks.isEmpty,
              draft.blocks.clear,
            ),
            for (final block in blocks)
              _audienceChip(
                l10n.announcementAudienceBlocks(block),
                draft.blocks.contains(block),
                () => draft.blocks.contains(block)
                    ? draft.blocks.remove(block)
                    : draft.blocks.add(block),
              ),
          ],
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.markImportantAnnouncement),
          value: draft.important,
          onChanged: (v) => setState(() => draft.important = v),
        ),
      ],
    );
  }
}

/// Edit form for an existing announcement. The result message is shown on the
/// page behind it.
Future<void> openAnnouncementEditor(
  BuildContext context, {
  required KomplekRepository repository,
  required Announcement item,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final message = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: AppColors.surface,
    constraints: const BoxConstraints(maxWidth: AppSpacing.formMaxWidth),
    builder: (_) => _AnnouncementEditSheet(repository: repository, item: item),
  );
  if (message == null) return;
  messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(message)));
}

class _AnnouncementEditSheet extends StatefulWidget {
  const _AnnouncementEditSheet({required this.repository, required this.item});

  final KomplekRepository repository;
  final Announcement item;

  @override
  State<_AnnouncementEditSheet> createState() => _AnnouncementEditSheetState();
}

class _AnnouncementEditSheetState extends State<_AnnouncementEditSheet> {
  late final AnnouncementDraft _draft = AnnouncementDraft.of(widget.item);
  bool _notifyAgain = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    final agreed = await ensureTermsAccepted(context, widget.repository);
    if (!agreed || !mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final res = await widget.repository.updateAnnouncement(
      announcementId: widget.item.id,
      title: _draft.title.text,
      body: _draft.body.text,
      isImportant: _draft.important,
      eventAtWib: _draft.eventAt,
      targetBlocks: _draft.sortedBlocks,
      notifyAgain: _notifyAgain,
    );
    if (!mounted) return;
    final saved = res.valueOrNull;
    if (saved == null) {
      // A snackbar would sit behind this sheet.
      setState(() {
        _saving = false;
        _error = res.errorOrNull!.message;
      });
      return;
    }
    Navigator.of(context).pop(
      saved.needsApproval
          ? l10n.announcementEditNeedsApproval
          : !_notifyAgain
          ? l10n.announcementEdited
          : saved.pushSent
          ? l10n.announcementEditedNotified
          : l10n.announcementEditedNoPush,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return PopScope(
      canPop: !_saving,
      child: SingleChildScrollView(
        key: const ValueKey<String>('announcement_edit_sheet'),
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(l10n.announcementEditTitle, style: AppTypography.title(20)),
            const SizedBox(height: 12),
            AnnouncementFields(draft: _draft, repository: widget.repository),
            // One still waiting for approval notifies residents by itself once
            // it is published.
            if (!widget.item.isHeld)
              SwitchListTile(
                key: const ValueKey<String>('announcement_notify_again'),
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.announcementNotifyAgain),
                subtitle: Text(l10n.announcementNotifyAgainHint),
                value: _notifyAgain,
                onChanged: (v) => setState(() => _notifyAgain = v),
              ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                _error!,
                key: const ValueKey<String>('announcement_edit_error'),
                style: TextStyle(fontSize: 14, color: AppColors.dangerText),
              ),
            ],
            const SizedBox(height: 16),
            AppPrimaryButton(
              key: const ValueKey<String>('announcement_edit_save'),
              label: l10n.apSaveEdit,
              onPressed: _saving ? null : _save,
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _saving ? null : () => Navigator.of(context).pop(),
              child: Text(l10n.cancel),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks first, then deletes the announcement for every resident.
Future<void> confirmDeleteAnnouncement(
  BuildContext context, {
  required KomplekRepository repository,
  required Announcement item,
}) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final ok = await askConfirm(
    context,
    title: l10n.reportDeleteAnnouncement,
    message: l10n.announcementDeleteBody(item.title),
    confirmLabel: l10n.deleteShortLabel,
  );
  if (!ok) return;
  final res = await repository.deleteAnnouncement(item.id);
  showActionResult(messenger, res, l10n.announcementDeleted);
}
