import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/core/theme/app_theme.dart';
import 'package:jaga_komplek/core/utils/wib_date_time.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/ui/core/widgets/app_cards.dart';
import 'package:jaga_komplek/ui/core/widgets/app_motion.dart';

/// "4 menit", "2 jam", "3 hari": the largest unit only.
String complaintDuration(AppLocalizations l10n, Duration d) {
  if (d.inMinutes < 1) return l10n.cjUnderMinute;
  if (d.inHours < 1) return l10n.cjMinutes(d.inMinutes);
  if (d.inDays < 1) return l10n.cjHours(d.inHours);
  return l10n.cjDays(d.inDays);
}

/// How long the complaint took, or has been open so far.
String complaintElapsed(AppLocalizations l10n, Complaint c, DateTime nowWib) {
  final closed =
      c.status == ComplaintStatus.resolved ||
      c.status == ComplaintStatus.rejected;
  final end = closed
      ? c.history.where((h) => h.status == c.status).lastOrNull?.atWib
      : nowWib;
  if (end == null) return c.status.label;
  final took = complaintDuration(l10n, end.difference(c.createdAtWib));
  return switch (c.status) {
    ComplaintStatus.resolved => l10n.cjDoneIn(took),
    ComplaintStatus.rejected => l10n.cjClosedAfter(took),
    _ => l10n.cjRunningFor(took),
  };
}

enum _Kind { reported, handled, update, reopened, done, rejected }

class _Step {
  _Step(this.kind, this.event);

  final _Kind kind;

  /// Null for a step that is still to come.
  final ComplaintHistoryItem? event;

  bool get isAhead => event == null;
}

/// The complaint as a road with milestones: who did what and when, the photos
/// at the moment they belong to, and the steps still to come.
class ComplaintJourney extends StatelessWidget {
  const ComplaintJourney({
    super.key,
    required this.complaint,
    this.before,
    this.after,
    this.notes = const <Widget>[],
  });

  final Complaint complaint;

  /// Photo of the problem, shown where it was reported.
  final Widget? before;

  /// Photo of the result, shown where it was solved.
  final Widget? after;

  /// Remarks about the report itself, below its photo.
  final List<Widget> notes;

  static List<_Step> _steps(Complaint c) {
    final events = c.history.isEmpty
        ? <ComplaintHistoryItem>[
            ComplaintHistoryItem(
              status: ComplaintStatus.received,
              actorName: '',
              atWib: c.createdAtWib,
              note: '',
            ),
          ]
        : c.history;
    final steps = <_Step>[];
    ComplaintStatus? previous;
    for (final h in events) {
      final wasClosed =
          previous == ComplaintStatus.resolved ||
          previous == ComplaintStatus.rejected;
      final kind = switch (h.status) {
        ComplaintStatus.resolved => _Kind.done,
        ComplaintStatus.rejected => _Kind.rejected,
        _ when previous == null => _Kind.reported,
        _ when wasClosed => _Kind.reopened,
        _ when h.status == previous => _Kind.update,
        ComplaintStatus.received => _Kind.update,
        ComplaintStatus.inProgress => _Kind.handled,
      };
      steps.add(_Step(kind, h));
      previous = h.status;
    }
    if (c.status == ComplaintStatus.received) {
      steps.add(_Step(_Kind.handled, null));
    }
    if (c.status == ComplaintStatus.received ||
        c.status == ComplaintStatus.inProgress) {
      steps.add(_Step(_Kind.done, null));
    }
    return steps;
  }

  @override
  Widget build(BuildContext context) {
    final c = complaint;
    final steps = _steps(c);
    final lastEvent = steps.lastIndexWhere((s) => !s.isAhead);
    final solved = steps.lastIndexWhere(
      (s) => !s.isAhead && s.kind == _Kind.done,
    );
    // After a reopening the photo stays with the solution it proved.
    final afterAt = solved == -1 ? lastEvent : solved;
    final handled = steps.lastIndexWhere(
      (s) => !s.isAhead && s.kind == _Kind.handled,
    );
    final guardAt = handled == -1 ? lastEvent : handled;
    final reduced = AppMotion.reduced(context);

    return AppSurfaceCard(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
      // The road is walked once when the page opens; the words are there from
      // the start.
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(
          begin: reduced ? steps.length.toDouble() : 0,
          end: steps.length.toDouble(),
        ),
        duration: reduced
            ? Duration.zero
            : Duration(milliseconds: 350 * steps.length),
        builder: (context, walked, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (var i = 0; i < steps.length; i++)
              _Milestone(
                step: steps[i],
                previousAt: i == 0 ? null : steps[i - 1].event?.atWib,
                nextAt: i + 1 < steps.length ? steps[i + 1].event?.atWib : null,
                hideActor: c.isAnonymous,
                isCurrent: i == lastEvent,
                isLast: i == steps.length - 1,
                walked: (walked - i).clamp(0.0, 1.0),
                guardName: i == guardAt ? c.assignedGuardName : null,
                children: <Widget>[
                  if (i == 0) ...<Widget>[?before, ...notes],
                  if (i == afterAt) ?after,
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _Milestone extends StatelessWidget {
  const _Milestone({
    required this.step,
    required this.previousAt,
    required this.nextAt,
    required this.hideActor,
    required this.isCurrent,
    required this.isLast,
    required this.walked,
    required this.guardName,
    required this.children,
  });

  final _Step step;
  final DateTime? previousAt;
  final DateTime? nextAt;

  /// The reporter asked to stay unnamed.
  final bool hideActor;
  final bool isCurrent;
  final bool isLast;

  /// 0 before the road reaches this milestone, 1 once it has left it.
  final double walked;
  final String? guardName;
  final List<Widget> children;

  static const double _node = 40;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final event = step.event;
    final (IconData icon, String title) = switch (step.kind) {
      _Kind.reported => (Icons.campaign_rounded, l10n.cjReported),
      _Kind.handled => (Icons.handyman_rounded, l10n.cjHandled),
      _Kind.update => (Icons.chat_bubble_rounded, l10n.cjUpdate),
      _Kind.reopened => (Icons.refresh_rounded, l10n.cjReopened),
      _Kind.done => (Icons.check_rounded, l10n.cjDone),
      _Kind.rejected => (Icons.close_rounded, l10n.cjRejected),
    };
    final (Color fill, Color ink) = switch (step.kind) {
      _ when step.isAhead => (AppColors.surface, AppColors.textSecondary),
      _Kind.done => (AppColors.successText, AppColors.surface),
      _Kind.rejected => (AppColors.dangerText, AppColors.surface),
      _Kind.reopened => (AppColors.warningBg, AppColors.warningText),
      _ => (AppColors.primaryTint, AppColors.primary),
    };

    // "Laporan diterima" would only repeat the title of the first milestone.
    final note = event == null
        ? step.kind == _Kind.handled
              ? l10n.cjNextHandled
              : l10n.cjNextDone
        : step.kind == _Kind.reported
        ? ''
        : event.note.trim();
    final byReporter =
        step.kind == _Kind.reported || step.kind == _Kind.reopened;
    final actor = event == null || (byReporter && hideActor)
        ? ''
        : event.actorName.trim();
    final named =
        actor.isNotEmpty && !(byReporter && _placeholderActors.contains(actor));
    final next = nextAt;
    final gap = event == null || next == null
        ? null
        : next.difference(event.atWib);

    return Stack(
      children: <Widget>[
        if (!isLast)
          Positioned(
            left: 0,
            top: _node,
            bottom: 0,
            width: _node,
            child: CustomPaint(
              painter: _RoadPainter(
                walked: next == null ? 0 : walked,
                color: AppColors.primary,
                track: AppColors.controlBorder,
              ),
            ),
          ),
        Positioned(
          left: 0,
          top: 0,
          child: Transform.scale(
            scale: 0.7 + 0.3 * Curves.easeOutBack.transform(walked),
            child: Container(
              width: _node,
              height: _node,
              decoration: BoxDecoration(
                color: fill,
                shape: BoxShape.circle,
                border: step.isAhead
                    ? Border.all(color: AppColors.controlBorder, width: 1.5)
                    : AppSpacing.inkOutline,
                boxShadow: isCurrent
                    ? <BoxShadow>[
                        BoxShadow(
                          color: (step.kind == _Kind.done ? fill : ink)
                              .withAlpha(40),
                          spreadRadius: 5,
                        ),
                      ]
                    : null,
              ),
              child: Icon(icon, size: 20, color: ink),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.only(left: _node + 14, bottom: isLast ? 0 : 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: _node),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: AppTypography.title(
                        16,
                        weight: FontWeight.w700,
                        color: step.isAhead ? AppColors.textSecondary : null,
                      ),
                    ),
                    if (event != null)
                      Text(
                        <String>[
                          _when(event.atWib),
                          if (named) l10n.cjBy(actor),
                        ].join(' · '),
                        style: _quiet,
                      )
                    else
                      Text(note, style: _quiet),
                  ],
                ),
              ),
              if (event != null && note.isNotEmpty) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  note,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.4,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
              if (guardName case final guard?) ...<Widget>[
                const SizedBox(height: 6),
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.shield_outlined,
                      size: 18,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        l10n.cjGuard(guard),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              for (final child in children) ...<Widget>[
                const SizedBox(height: 10),
                child,
              ],
              if (gap != null && gap.inMinutes >= 1) ...<Widget>[
                const SizedBox(height: 12),
                Text(
                  l10n.cjLater(complaintDuration(l10n, gap)),
                  style: _quiet.copyWith(fontStyle: FontStyle.italic),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// Names the app fills in when it does not know who acted.
  static const Set<String> _placeholderActors = <String>{
    'Sistem',
    'Pengurus/Petugas',
  };

  static TextStyle get _quiet =>
      TextStyle(fontSize: 14, height: 1.4, color: AppColors.textSecondary);

  /// The date only where it changes, so a quick fix reads as a row of times.
  String _when(DateTime at) {
    final shown = WibDateTime.toDisplay(at);
    final before = previousAt == null
        ? null
        : WibDateTime.toDisplay(previousAt!);
    final sameDay =
        before != null &&
        before.year == shown.year &&
        before.month == shown.month &&
        before.day == shown.day;
    return sameDay
        ? WibDateTime.formatClockZone(at)
        : '${WibDateTime.formatMomentDate(at)} · '
              '${WibDateTime.formatClockZone(at)}';
  }
}

/// The road below a milestone: solid as far as it is walked, dashed ahead.
class _RoadPainter extends CustomPainter {
  const _RoadPainter({
    required this.walked,
    required this.color,
    required this.track,
  });

  final double walked;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    const from = 6.0;
    final to = size.height - 6;
    if (to <= from) return;
    final split = from + (to - from) * walked;
    final dashes = Paint()
      ..color = track
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var y = split; y < to; y += 8) {
      canvas.drawLine(Offset(x, y), Offset(x, math.min(y + 3, to)), dashes);
    }
    if (walked > 0) {
      canvas.drawLine(
        Offset(x, from),
        Offset(x, split),
        Paint()
          ..color = color
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RoadPainter old) =>
      old.walked != walked || old.color != color || old.track != track;
}
