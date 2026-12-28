// =============================================================================
// WORK SHEETS — where are you working today, and end your shift
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/work/work_session.dart';
import 'package:azaman/work/work_session_route.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/az_choice.dart';

enum WorkChoiceAction { clockIn, myBusiness }

class WorkChoice {
  const WorkChoice(this.workplace, this.action);
  final Workplace workplace;
  final WorkChoiceAction action;
}

/// "Where are you working today?": every job with its role and today's shift.
/// The highest role (General manager) offers both On Shift and My Business.
/// While on shift the other jobs are locked: a switch clocks you out first.
Future<WorkChoice?> showWorkplaceChooser(
  BuildContext context, {
  required List<Workplace> workplaces,
  String? preselectId,
  String? onShiftAtId,
}) {
  return showModalBottomSheet<WorkChoice>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: workSessionRoute(
      context,
      _ChooserSheet(
        workplaces: workplaces,
        preselectId: preselectId,
        onShiftAtId: onShiftAtId,
      ),
    ),
  );
}

class _ChooserSheet extends ConsumerStatefulWidget {
  const _ChooserSheet({
    required this.workplaces,
    this.preselectId,
    this.onShiftAtId,
  });

  final List<Workplace> workplaces;
  final String? preselectId;
  final String? onShiftAtId;

  @override
  ConsumerState<_ChooserSheet> createState() => _ChooserSheetState();
}

class _ChooserSheetState extends ConsumerState<_ChooserSheet> {
  late String _selected =
      widget.onShiftAtId ?? widget.preselectId ?? widget.workplaces.first.id;

  Workplace get _w => widget.workplaces.firstWhere((w) => w.id == _selected);

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final tone = WorkTone.of(_w);
    final locked = widget.onShiftAtId != null;
    return Container(
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 10, bottom: 14),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Where are you working today?',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    locked
                        ? 'You are on shift. End that shift to switch workplace.'
                        : 'Pick one. You can switch later; each switch clocks you out first.',
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 13,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final w in widget.workplaces)
                    _row(w, colors, locked && w.id != widget.onShiftAtId),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
              child: _presenceNote(_w),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: locked
                  ? WorkButton(
                      key: const ValueKey('work-chooser-open'),
                      label: 'Open ${_w.businessName}',
                      tone: tone,
                      onTap: () => Navigator.of(
                        context,
                      ).pop(WorkChoice(_w, WorkChoiceAction.clockIn)),
                    )
                  : WorkButton(
                      key: const ValueKey('work-chooser-clock-in'),
                      label: 'Clock in at ${_w.businessName}',
                      tone: tone,
                      onTap: () => Navigator.of(
                        context,
                      ).pop(WorkChoice(_w, WorkChoiceAction.clockIn)),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(Workplace w, AzamanColors colors, bool disabled) {
    final selected = w.id == _selected;
    final tone = WorkTone.of(w);
    final schedule = ref.watch(workScheduleProvider).valueOrNull;
    final start =
        w.todayShift?.start ??
        schedule?.startableAt(w.id, DateTime.now())?.startTime;
    final pillText = w.highestRole
        ? 'Highest role'
        : (start != null
              ? 'Scheduled ${workClock(start)}'
              : (schedule?.known == true ? 'No shift today' : 'Shift: —'));
    final pillGood = !w.highestRole && start != null;
    return Opacity(
      opacity: disabled ? 0.45 : 1,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? tone.seed : colors.border,
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          children: [
            AzChoice(
              selected: selected,
              child: InkWell(
                key: ValueKey('work-chooser-${w.id}'),
                borderRadius: BorderRadius.circular(20),
                onTap: disabled ? null : () => setState(() => _selected = w.id),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 72),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        WorkBadge(
                          vertical: w.vertical,
                          fill: tone.upper,
                          size: 46,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                w.businessName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '${w.vertical} · ${w.roleLabel}'
                                '${w.highestRole ? ' · ${start != null ? 'Shift ${workClock(start)}' : (schedule?.known == true ? 'No shift today' : 'Shift: —')}' : ''}',
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: pillGood
                                ? const Color(0xFFE5F5EC)
                                : (w.highestRole
                                      ? const Color(0xFFE4ECFA)
                                      : colors.softSurface),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            pillText,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: pillGood
                                  ? const Color(0xFF1A7A48)
                                  : (w.highestRole
                                        ? const Color(0xFF0A499E)
                                        : colors.textSecondary),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (w.highestRole && selected && !disabled)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: _MiniButton(
                        key: const ValueKey('work-chooser-on-shift'),
                        label: 'On Shift',
                        onTap: () => Navigator.of(
                          context,
                        ).pop(WorkChoice(w, WorkChoiceAction.clockIn)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _MiniButton(
                        key: const ValueKey('work-chooser-my-business'),
                        label: 'My Business',
                        filled: true,
                        tone: tone,
                        icon: HugeIconsStroke.shield01,
                        onTap: () => Navigator.of(
                          context,
                        ).pop(WorkChoice(w, WorkChoiceAction.myBusiness)),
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

  Widget _presenceNote(Workplace w) {
    // Presence-checked clock-in is an optional upgrade: clock-in works with or
    // without a device at the workplace.
    final has = w.hasPresenceDevice;
    if (has == null) return const SizedBox.shrink();
    return WorkNote(
      kind: has ? WorkNoteKind.confirmed : WorkNoteKind.info,
      icon: has ? HugeIconsStroke.wifi01 : HugeIconsStroke.location01,
      text: has
          ? '${w.businessName} has a presence device. Presence-checked clock-in is an optional upgrade.'
          : 'No presence device at ${w.businessName}. You can still clock in. Presence check is an optional upgrade.',
    );
  }
}

class _MiniButton extends StatelessWidget {
  const _MiniButton({
    super.key,
    required this.label,
    required this.onTap,
    this.filled = false,
    this.tone,
    this.icon,
  });

  final String label;
  final VoidCallback onTap;
  final bool filled;
  final WorkTone? tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final seed = tone?.seed ?? kWorkSealBlue;
    return SizedBox(
      height: 48,
      child: Material(
        color: filled ? seed : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: filled
              ? BorderSide.none
              : BorderSide(color: Theme.of(context).dividerColor),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 18, color: Colors.white),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: filled
                        ? Colors.white
                        : Theme.of(context).colorScheme.onSurface,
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

// ── End shift ────────────────────────────────────────────────────────────────

class EndShiftResult {
  const EndShiftResult({this.handOverTo});
  final String? handOverTo;
}

/// "End your shift?": what is still open, an optional hand-over, and the cash
/// line (a dash until the till is closed). Returns null for Back to work.
Future<EndShiftResult?> showEndShiftSheet(BuildContext context) {
  return showModalBottomSheet<EndShiftResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: workSessionRoute(context, const _EndShiftSheet()),
  );
}

class _EndShiftSheet extends ConsumerStatefulWidget {
  const _EndShiftSheet();

  @override
  ConsumerState<_EndShiftSheet> createState() => _EndShiftSheetState();
}

class _EndShiftSheetState extends ConsumerState<_EndShiftSheet> {
  String? _handOver;

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final open = ref.watch(workOpenItemsProvider);
    final w = ref.watch(workSessionProvider).workplace;
    final tone = WorkTone.of(w);
    return Container(
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.divider,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Text(
                'End your shift?',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              ...open.when(
                loading: () => [
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: AzLoadingRows(rows: 3),
                  ),
                ],
                error: (_, __) => [_unknown(colors)],
                data: (o) => o.known ? _known(o, colors) : [_unknown(colors)],
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Cash in hand',
                    style: TextStyle(color: colors.textPrimary, fontSize: 14),
                  ),
                  // Shown once the till is closed; never zero while unknown.
                  Text(
                    'GH₵ —',
                    style: TextStyle(
                      color: colors.textTertiary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                'Shown once the till is closed.',
                style: TextStyle(color: colors.textTertiary, fontSize: 12),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: WorkButton(
                      key: const ValueKey('work-end-back'),
                      label: 'Back to work',
                      kind: WorkButtonKind.quiet,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: WorkButton(
                      key: const ValueKey('work-end-confirm'),
                      label: 'End shift',
                      kind: WorkButtonKind.danger,
                      tone: tone,
                      onTap: () => Navigator.of(
                        context,
                      ).pop(EndShiftResult(handOverTo: _handOver)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _unknown(AzamanColors colors) => const Padding(
    padding: EdgeInsets.only(top: 8),
    child: WorkNote(
      kind: WorkNoteKind.info,
      icon: HugeIconsStroke.alert02,
      text:
          'We could not check for open items. Ask your manager if anything is still open before you leave.',
    ),
  );

  List<Widget> _known(WorkOpenItems o, AzamanColors colors) {
    return [
      Text(
        o.items.isEmpty
            ? 'Nothing is open. You are clear to end your shift.'
            : '${o.items.length} ${o.items.length == 1 ? 'thing is' : 'things are'} still open. Hand them to someone, or they stay with you.',
        style: TextStyle(
          color: colors.textSecondary,
          fontSize: 13,
          height: 1.3,
        ),
      ),
      const SizedBox(height: 12),
      for (final i in o.items) ...[
        WorkNote(
          kind: WorkNoteKind.warning,
          icon: HugeIconsStroke.alert02,
          text: i,
        ),
        const SizedBox(height: 8),
      ],
      if (o.items.isNotEmpty && o.handOver.isNotEmpty) ...[
        const SizedBox(height: 4),
        for (final h in o.handOver)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _handOver == h.id ? kWorkSealBlue : colors.border,
                width: _handOver == h.id ? 2 : 1,
              ),
            ),
            child: InkWell(
              key: ValueKey('work-handover-${h.id}'),
              borderRadius: BorderRadius.circular(16),
              onTap: () =>
                  setState(() => _handOver = _handOver == h.id ? null : h.id),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 60),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: ShapeDecoration(
                          color: const Color(0xFF7B5EA7),
                          shape: ContinuousRectangleBorder(
                            borderRadius: BorderRadius.circular(24),
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          _initials(h.name),
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              'Hand over to ${h.name}',
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                            if (h.until != null)
                              Text(
                                'On shift until ${h.until}',
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                          ],
                        ),
                      ),
                      Icon(
                        _handOver == h.id
                            ? HugeIconsStroke.checkmarkCircle02
                            : HugeIconsStroke.arrowRight01,
                        color: _handOver == h.id
                            ? kWorkSealBlue
                            : colors.textTertiary,
                        size: 20,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    ];
  }
}

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+'));
  if (parts.isEmpty || parts.first.isEmpty) return '?';
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return (parts.first[0] + parts.last[0]).toUpperCase();
}
