// lib/work/eat/work_kitchen_tab.dart
// =============================================================================
// KITCHEN (Work mode, Eat): New, Cooking and Ready tickets, coloured by how
// long they have waited, with the one next button on each (Start, Ready,
// Served) and Hold. Approved mock: 01-eat.png, screen 1.
//
// Benchmarks: Toast KDS (ticket colour by age, bump) and Square KDS.
// The kitchen display stays the source of truth: every button waits for the
// server before the ticket moves, and the ticket says so while it waits.
// =============================================================================

import 'dart:async';
import 'service_scene.dart';
import 'package:azaman/visual/az_tier.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/work/eat/kitchen_data.dart';
import 'package:azaman/work/work_ui.dart';

class WorkKitchenTab extends ConsumerStatefulWidget {
  const WorkKitchenTab({
    super.key,
    required this.tone,
    required this.canManage,
    this.clock,
  });

  final WorkTone tone;

  /// restaurant.kitchen.manage: may move a ticket. Without it the queue is
  /// read-only.
  final bool canManage;
  final DateTime Function()? clock;

  @override
  ConsumerState<WorkKitchenTab> createState() => _WorkKitchenTabState();
}

class _WorkKitchenTabState extends ConsumerState<WorkKitchenTab> {
  String _seg = 'NEW';
  Timer? _tick;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    // Ages move on their own.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final board = ref.watch(kitchenBoardProvider);
    final duration = serviceDuration(azTierOf(context, ref));
    final notifier = ref.read(kitchenBoardProvider.notifier);
    final now = _now();

    final counts = {
      'NEW': board.inStatus('NEW').length,
      'PREPARING': board.inStatus('PREPARING').length,
      'READY': board.inStatus('READY').length,
    };
    final shown = board.inStatus(_seg);

    Widget segment(String key, String label) {
      final on = _seg == key;
      final n = board.tickets.hasValue ? '${counts[key]}' : '—';
      return Expanded(
        child: GestureDetector(
          key: ValueKey('kitchen-seg-${label.toLowerCase()}'),
          onTap: () => setState(() => _seg = key),
          behavior: HitTestBehavior.opaque,
          child: AnimatedContainer(
            duration: duration,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? widget.tone.seed : Colors.transparent,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Text(
              '$label $n',
              style: TextStyle(
                color: on ? Colors.white : colors.textSecondary,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: colors.border),
          ),
          child: Row(
            children: [
              segment('NEW', 'New'),
              segment('PREPARING', 'Cooking'),
              segment('READY', 'Ready'),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (board.tickets.isLoading && !board.tickets.hasValue)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (board.tickets.hasError && !board.tickets.hasValue)
          const WorkNote(
            kind: WorkNoteKind.warning,
            icon: HugeIconsStroke.wifiDisconnected01,
            text:
                'The kitchen board could not be read. Pull down to try again. Nothing is shown as done.',
          )
        else if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Center(
              child: Text(
                _seg == 'NEW'
                    ? 'No new tickets'
                    : _seg == 'PREPARING'
                    ? 'Nothing cooking'
                    : 'Nothing waiting to be served',
                style: TextStyle(color: colors.textSecondary, fontSize: 14),
              ),
            ),
          )
        else
          for (final t in shown)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _TicketCard(
                key: ValueKey('kitchen-ticket-${t.id}'),
                ticket: t,
                now: now,
                busy: board.busy.contains(t.id),
                problem: board.problems[t.id],
                canManage: widget.canManage,
                tone: widget.tone,
                onStart: () => notifier.start(t),
                onReady: () => notifier.ready(t),
                onHold: () => notifier.hold(t),
                onFire: () => notifier.fire(t),
                onServed: () => notifier.served(t),
              ),
            ),
      ],
    );
  }
}

class _TicketCard extends ConsumerWidget {
  const _TicketCard({
    super.key,
    required this.ticket,
    required this.now,
    required this.busy,
    required this.problem,
    required this.canManage,
    required this.tone,
    required this.onStart,
    required this.onReady,
    required this.onHold,
    required this.onFire,
    required this.onServed,
  });

  final KitchenTicket ticket;
  final DateTime now;
  final bool busy;
  final String? problem;
  final bool canManage;
  final WorkTone tone;
  final VoidCallback onStart, onReady, onHold, onFire, onServed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final t = ticket;
    final age = t.age(now);
    final ageColor = ticketAgeColor(age);
    final mins = t.minutes(now);
    final id = t.id;

    final heldNote = t.held.isNotEmpty;
    final asked = t.asked.toList();

    Widget btn(
      String label,
      VoidCallback? onTap, {
      required Key key,
      bool primary = false,
      Color? color,
      IconData? icon,
    }) {
      final bg = primary ? (color ?? tone.seed) : Colors.transparent;
      final fg = primary ? Colors.white : colors.textPrimary;
      return Expanded(
        child: SizedBox(
          height: 48,
          child: Material(
            color: onTap == null ? bg.withValues(alpha: 0.45) : bg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: primary
                  ? BorderSide.none
                  : BorderSide(color: colors.border),
            ),
            child: InkWell(
              key: key,
              borderRadius: BorderRadius.circular(24),
              onTap: onTap,
              child: Center(
                child: busy && primary
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: fg,
                        ),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (icon != null) ...[
                            Icon(icon, size: 18, color: fg),
                            const SizedBox(width: 6),
                          ],
                          Text(
                            label,
                            style: TextStyle(
                              color: fg,
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      );
    }

    final actions = <Widget>[];
    if (canManage) {
      switch (t.status) {
        case 'NEW':
          actions.addAll([
            btn(
              asked.isNotEmpty ? 'Confirm hold' : 'Hold',
              busy ? null : onHold,
              key: ValueKey('kitchen-hold-$id'),
              icon: HugeIconsStroke.pause,
            ),
            const SizedBox(width: 10),
            btn(
              'Start',
              busy ? null : onStart,
              key: ValueKey('kitchen-start-$id'),
              primary: true,
              icon: HugeIconsStroke.fire,
            ),
          ]);
        case 'PREPARING':
          actions.addAll([
            if (heldNote && !t.anyOpen)
              btn(
                'Fire now',
                busy ? null : onFire,
                key: ValueKey('kitchen-fire-$id'),
                primary: true,
                icon: HugeIconsStroke.fire,
              )
            else ...[
              btn(
                asked.isNotEmpty ? 'Confirm hold' : 'Hold',
                busy ? null : onHold,
                key: ValueKey('kitchen-hold-$id'),
                icon: HugeIconsStroke.pause,
              ),
              const SizedBox(width: 10),
              btn(
                'Ready',
                busy ? null : onReady,
                key: ValueKey('kitchen-ready-$id'),
                primary: true,
                color: const Color(0xFF1E8E5A),
                icon: HugeIconsStroke.tick02,
              ),
            ],
          ]);
        case 'READY':
          actions.add(
            btn(
              'Served',
              busy ? null : onServed,
              key: ValueKey('kitchen-served-$id'),
              primary: true,
              color: const Color(0xFF1E8E5A),
              icon: HugeIconsStroke.tick02,
            ),
          );
      }
    }

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: age == TicketAge.late
              ? ageColor.withValues(alpha: 0.5)
              : colors.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: ageColor),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            t.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (t.isRush)
                          const Padding(
                            padding: EdgeInsets.only(right: 6),
                            child: _Pill(
                              text: 'Rush',
                              color: Color(0xFFC0392B),
                            ),
                          ),
                        _Pill(
                          key: ValueKey('kitchen-age-$id'),
                          text: mins == null ? '—' : '$mins min',
                          color: ageColor,
                          icon: HugeIconsStroke.clock01,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    for (final i in t.items)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (MediaQuery.textScalerOf(context).scale(14) < 19)
                              DishMark(i.name),
                            SizedBox(
                              width: 28,
                              child: Text(
                                '${i.quantity}×',
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                [
                                  i.name,
                                  if (i.isHeld) 'held',
                                  if (i.status == 'READY' &&
                                      t.status != 'READY')
                                    'ready',
                                  for (final m in i.modifiers) m.toLowerCase(),
                                ].join(' · '),
                                style: TextStyle(
                                  color: i.isHeld || i.isDone
                                      ? colors.textSecondary
                                      : colors.textPrimary,
                                  fontSize: 14,
                                  height: 1.25,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (t.allergies.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'Allergy: ${t.allergies.map((a) => a.toLowerCase()).join(', ')}',
                          style: const TextStyle(
                            color: Color(0xFFC0392B),
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    if (asked.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      WorkNote(
                        key: ValueKey('kitchen-asked-$id'),
                        kind: WorkNoteKind.pending,
                        icon: HugeIconsStroke.pause,
                        text:
                            'The waiter asked to hold ${asked.map((i) => i.name).join(', ')}'
                            '${asked.first.holdReason == null ? '' : ': ${asked.first.holdReason}'}.',
                      ),
                    ],
                    if (heldNote && asked.isEmpty) ...[
                      const SizedBox(height: 8),
                      WorkNote(
                        key: ValueKey('kitchen-held-$id'),
                        kind: WorkNoteKind.info,
                        icon: HugeIconsStroke.pause,
                        text:
                            'Held: ${t.held.map((i) => i.name).join(', ')}. Fire it when the table is ready.',
                      ),
                    ],
                    if (problem != null) ...[
                      const SizedBox(height: 8),
                      WorkNote(
                        key: ValueKey('kitchen-problem-$id'),
                        kind: WorkNoteKind.warning,
                        icon: HugeIconsStroke.alert02,
                        text: problem!,
                      ),
                    ],
                    if (actions.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Row(children: actions),
                    ],
                    if (busy)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'Waiting for the kitchen to confirm.',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({super.key, required this.text, required this.color, this.icon});
  final String text;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
        ],
        Text(
          text,
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.w800,
            fontSize: 12.5,
          ),
        ),
      ],
    ),
  );
}
