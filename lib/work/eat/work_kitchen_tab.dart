// lib/work/eat/work_kitchen_tab.dart
// =============================================================================
// KITCHEN (Work mode, Eat): New, Cooking and Ready tickets, coloured by how
// long they have waited, with the one next button on each (Start, Ready,
// Served). A tap on a dish: that one is ready, or there is no more of it.
// Approved mock: 01-eat.png, screen 1.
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
import 'package:azaman/work/eat/floor_sheets.dart';
import 'package:azaman/work/eat/kitchen_data.dart';
import 'package:azaman/work/eat/kitchen_sheets.dart';
import 'package:azaman/work/eat/service_place.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/az_choice.dart';

class WorkKitchenTab extends ConsumerStatefulWidget {
  const WorkKitchenTab({
    super.key,
    required this.tone,
    required this.canManage,
    this.canSet = false,
    this.clock,
  });

  final WorkTone tone;

  /// restaurant.kitchen.manage: may move a ticket. Without it the queue is
  /// read-only.
  final bool canManage;

  /// settings.manage: may choose whether a waiter checks orders first.
  final bool canSet;
  final DateTime Function()? clock;

  @override
  ConsumerState<WorkKitchenTab> createState() => _WorkKitchenTabState();
}

class _WorkKitchenTabState extends ConsumerState<WorkKitchenTab> {
  String _seg = 'NEW';
  bool _showDue = false;

  /// One part of the kitchen, or all of it.
  String? _place;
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

    final rules = ref.watch(kitchenRulesProvider).asData?.value;
    final canManageAtOpen = widget.canManage;
    final canSetAtOpen = widget.canSet;
    bool stillAllowed() =>
        mounted &&
        widget.canManage &&
        !ref.read(kitchenBoardProvider).stale &&
        identical(notifier, ref.read(kitchenBoardProvider.notifier));
    final places = {
      for (final t in board.tickets.valueOrNull ?? const <KitchenTicket>[])
        for (final i in t.items) t.stationOf(i),
    }.toList()..sort();
    // A part with nothing left to make must not hide the rest.
    final place = places.length > 1 && places.contains(_place) ? _place : null;
    List<KitchenTicket> of(String status) => [
      for (final t in board.inStatus(status))
        if (place == null ||
            t.at(place).any((i) => status != 'PREPARING' || !i.isDone))
          t,
    ];
    final counts = {
      for (final s in const ['NEW', 'PREPARING', 'READY']) s: of(s).length,
    };
    final waiting = [...board.inStatus('PENDING'), ...board.inStatus('HELD')];
    final due = board.dueForPrep(now, place: place);
    final shown = _showDue ? due : of(_seg);

    Widget segment(String key, String label) {
      final on = !_showDue && _seg == key;
      final n = board.tickets.hasValue ? '${counts[key]}' : '—';
      return Expanded(
        child: AzChoice(
          selected: on,
          child: GestureDetector(
            key: ValueKey('kitchen-seg-${label.toLowerCase()}'),
            onTap: () => setState(() {
              _showDue = false;
              _seg = key;
            }),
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
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (rules != null &&
            (rules.branches.length > 1 || widget.canManage || widget.canSet))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                if (rules.branches.length > 1) ...[
                  Flexible(child: ServiceBranchPill(branches: rules.branches)),
                  const SizedBox(width: 8),
                ],
                if (widget.canManage || widget.canSet)
                  Flexible(
                    child: ServicePill(
                      key: const ValueKey('kitchen-rules'),
                      icon: rules.paused
                          ? HugeIconsStroke.pause
                          : HugeIconsStroke.chefHat,
                      text: rules.paused ? 'Kitchen paused' : 'Kitchen open',
                      onTap: () => showFloorSheet<void>(
                        context,
                        child: KitchenRulesSheet(
                          tone: widget.tone,
                          service: ref.read(kitchenServiceProvider),
                          stillAllowed: () =>
                              mounted &&
                              identical(
                                notifier,
                                ref.read(kitchenBoardProvider.notifier),
                              ) &&
                              (!canManageAtOpen || widget.canManage) &&
                              (!canSetAtOpen || widget.canSet),
                          canManage: widget.canManage,
                          canSet: widget.canSet,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (rules?.paused == true) ...[
          WorkNote(
            key: const ValueKey('kitchen-paused'),
            kind: WorkNoteKind.warning,
            icon: HugeIconsStroke.pause,
            text: rules!.waiting == 0
                ? 'The kitchen is paused. New orders wait.'
                : 'The kitchen is paused. ${rules.waiting} waiting.',
          ),
          const SizedBox(height: 12),
        ],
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
        if (due.isNotEmpty || (_showDue && board.tickets.hasValue)) ...[
          SizedBox(
            height: 48,
            child: ServicePill(
              key: const ValueKey('kitchen-due'),
              icon: HugeIconsStroke.clock01,
              text: 'Due or overdue (${due.length})',
              on: _showDue,
              onTap: () => setState(() => _showDue = !_showDue),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (places.length > 1) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final p in [null, ...places])
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ServicePill(
                      key: ValueKey('kitchen-place-${p ?? 'all'}'),
                      text: p == null ? 'Everything' : kitchenPlace(p),
                      on: place == p,
                      onTap: () => setState(() => _place = p),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (waiting.isNotEmpty) ...[
          Material(
            color: colors.surface,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: ExpansionTile(
              leading: Icon(
                HugeIconsStroke.clock01,
                color: colors.textSecondary,
              ),
              title: Text('Waiting to start (${waiting.length})'),
              children: [
                for (final t in waiting)
                  _WaitingTicket(
                    ticket: t,
                    busy: board.busy.contains(t.id),
                    problem: board.problems[t.id],
                    release: widget.canManage && notifier.canRelease(t)
                        ? () async {
                            if (!stillAllowed() || !notifier.canRelease(t)) {
                              return;
                            }
                            await notifier.releaseQueued(t);
                            if (stillAllowed()) {
                              ref.invalidate(kitchenRulesProvider);
                            }
                          }
                        : null,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (board.stale || board.tickets.hasError)
          TextButton.icon(
            key: const ValueKey('kitchen-reload'),
            icon: const Icon(HugeIconsStroke.clock01, size: 18),
            label: Text(
              board.stale
                  ? 'Showing the last kitchen update. Retry'
                  : 'Reload kitchen',
            ),
            onPressed: notifier.refresh,
          ),
        if (board.tickets.isLoading && !board.tickets.hasValue)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: AzLoadingRows(rows: 3),
          )
        else if (board.tickets.hasError && !board.tickets.hasValue)
          const WorkNote(
            kind: WorkNoteKind.warning,
            icon: HugeIconsStroke.wifiDisconnected01,
            text:
                'The kitchen board could not be read. Reload before changing tickets.',
          )
        else if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Center(
              child: Text(
                _showDue
                    ? 'No tickets due right now'
                    : _seg == 'NEW'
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
                showStage: _showDue,
                now: now,
                busy: board.busy.contains(t.id),
                problem: board.problems[t.id],
                canManage: widget.canManage && !board.stale,
                tone: widget.tone,
                onStart: () => notifier.start(t),
                place: place,
                onReady: () =>
                    notifier.ready(t, place: place, stillAllowed: stillAllowed),
                onServed: () => notifier.served(t),
                onInstructions: () async {
                  final result = await showFloorSheet<String>(
                    context,
                    duration: duration,
                    child: _InstructionReview(ticket: t),
                  );
                  if (result == null || !stillAllowed()) return;
                  await notifier.instructions(
                    t,
                    addition: t.needsInstructionReview ? null : result,
                  );
                },
                onEstimate: () async {
                  final minutes = await showFloorSheet<int>(
                    context,
                    duration: duration,
                    child: FloorSheetFrame(
                      children: [
                        FloorSheetTitle(
                          'How much longer?',
                          over: t.title,
                          under:
                              'Choose the time from now for the whole ticket. '
                              'The assigned waiter will see the new estimate.',
                        ),
                        for (final n in [5, 10, 15, 20, 30, 45, 60]) ...[
                          const SizedBox(height: 8),
                          WorkButton(
                            label: '$n minutes',
                            kind: WorkButtonKind.quiet,
                            onTap: () => Navigator.of(context).pop(n),
                          ),
                        ],
                      ],
                    ),
                  );
                  if (minutes != null && stillAllowed()) {
                    await notifier.reviseEstimate(t, minutes);
                  }
                },
                onDish: (i) => showFloorSheet<void>(
                  context,
                  child: KitchenDishSheet(
                    ticket: t,
                    item: i,
                    tone: widget.tone,
                    onReady: () {
                      if (stillAllowed()) {
                        notifier.itemReady(t, i, stillAllowed: stillAllowed);
                      }
                    },
                    onOut: () {
                      if (stillAllowed()) notifier.ranOut(t, i);
                    },
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

class _WaitingTicket extends StatelessWidget {
  const _WaitingTicket({
    required this.ticket,
    required this.busy,
    required this.problem,
    required this.release,
  });

  final KitchenTicket ticket;
  final bool busy;
  final String? problem;
  final VoidCallback? release;

  @override
  Widget build(BuildContext context) {
    final reason = ticket.courseHeld
        ? 'Held for a later course'
        : ticket.status == 'HELD'
        ? 'Waiting in the kitchen queue'
        : 'A waiter checks it first';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(ticket.title, style: Theme.of(context).textTheme.titleMedium),
          Text(ticket.items.map((i) => '${i.quantity}× ${i.name}').join(', ')),
          if (ticket.allergies.isNotEmpty)
            Text(
              'Allergens: ${ticket.allergies.join(', ')}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          if (ticket.note != null) Text(ticket.note!),
          Text(reason, style: Theme.of(context).textTheme.bodySmall),
          if (problem != null) Text(problem!),
          if (release != null) ...[
            const SizedBox(height: 8),
            WorkButton(
              key: ValueKey('kitchen-release-${ticket.id}'),
              kind: WorkButtonKind.quiet,
              label: busy ? 'Confirming…' : 'Let this ticket in',
              onTap: busy ? null : release,
            ),
          ],
        ],
      ),
    );
  }
}

class _TicketCard extends ConsumerWidget {
  const _TicketCard({
    super.key,
    required this.ticket,
    required this.showStage,
    required this.now,
    required this.busy,
    required this.problem,
    required this.canManage,
    required this.tone,
    required this.onStart,
    required this.onReady,
    required this.onServed,
    required this.onEstimate,
    required this.onInstructions,
    required this.onDish,
    this.place,
  });

  final KitchenTicket ticket;
  final bool showStage;
  final DateTime now;
  final bool busy;
  final String? problem;
  final bool canManage;
  final WorkTone tone;
  final VoidCallback onStart, onReady, onServed, onEstimate, onInstructions;
  final ValueChanged<KitchenItem> onDish;
  final String? place;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final t = ticket;
    final age = t.age(now);
    final ageColor = ticketAgeColor(age);
    final mins = t.minutes(now);
    final overdue = t.minutesOverdue(now);
    final id = t.id;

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
                    ? AzTurning(size: 18, color: fg)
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
    if (canManage && !t.needsInstructionReview) {
      switch (t.status) {
        case 'NEW':
          actions.add(
            btn(
              'Start',
              busy ? null : onStart,
              key: ValueKey('kitchen-start-$id'),
              primary: true,
              icon: HugeIconsStroke.fire,
            ),
          );
        case 'PREPARING':
          actions.add(
            btn(
              place == null ? 'Ready' : '${kitchenPlace(place!)} ready',
              busy ? null : onReady,
              key: ValueKey('kitchen-ready-$id'),
              primary: true,
              color: const Color(0xFF1E8E5A),
              icon: HugeIconsStroke.tick02,
            ),
          );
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
        border: Border.all(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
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
                    child: _Pill(text: 'Rush', color: Color(0xFFC0392B)),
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
            if (t.cookingTarget case final target?)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  [
                    if (overdue != null)
                      overdue == 0 ? 'Due now' : '$overdue min overdue'
                    else if (t.estimatedReadyAt case final readyAt?)
                      'Estimated ready · ${TimeOfDay.fromDateTime(readyAt.toLocal()).format(context)}'
                    else
                      'Prep target · $target min',
                    if (showStage) t.status == 'NEW' ? 'New' : 'Cooking',
                  ].join(' · '),
                  style: TextStyle(
                    fontSize: 14,
                    color: age == TicketAge.late
                        ? ageColor
                        : colors.textSecondary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            for (final i in t.at(place)) _dish(context, colors, i),
            // A table's ticket repeats the note of its dish.
            if (t.note != null && !t.items.any((i) => i.note == t.note))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  t.note!,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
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
            if (t.needsInstructionReview) ...[
              const SizedBox(height: 8),
              const WorkNote(
                kind: WorkNoteKind.warning,
                icon: HugeIconsStroke.alert02,
                text:
                    'Instructions changed. Pause preparation until the kitchen has checked the change.',
              ),
            ],
            if (canManage && t.canReviewInstructions) ...[
              const SizedBox(height: 8),
              WorkButton(
                key: ValueKey('kitchen-instructions-$id'),
                label: t.needsInstructionReview
                    ? 'Review change'
                    : 'Add instruction',
                kind: WorkButtonKind.quiet,
                onTap: busy ? null : onInstructions,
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
              if (t.canEstimate) ...[
                const SizedBox(height: 8),
                WorkButton(
                  key: ValueKey('kitchen-estimate-$id'),
                  label: 'Update estimate',
                  kind: WorkButtonKind.quiet,
                  icon: HugeIconsStroke.clock01,
                  onTap: busy ? null : onEstimate,
                ),
              ],
            ],
            if (busy)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Waiting for the kitchen to confirm.',
                  style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _dish(BuildContext context, AzamanColors colors, KitchenItem i) {
    final open =
        canManage &&
        !ticket.needsInstructionReview &&
        !busy &&
        !i.isDone &&
        !i.isOut &&
        const {'NEW', 'PREPARING'}.contains(ticket.status);
    return InkWell(
      key: ValueKey('kitchen-dish-${i.id}'),
      borderRadius: BorderRadius.circular(14),
      onTap: open ? () => onDish(i) : null,
      child: Padding(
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [
                      i.name,
                      if (i.isOut) 'none left',
                      if (i.status == 'READY' && ticket.status != 'READY')
                        'ready',
                      for (final m in i.modifiers) m.toLowerCase(),
                    ].join(' · '),
                    style: TextStyle(
                      color: i.isOut || i.isDone
                          ? colors.textSecondary
                          : colors.textPrimary,
                      decoration: i.isOut ? TextDecoration.lineThrough : null,
                      fontSize: 14,
                      height: 1.25,
                    ),
                  ),
                  if (i.note != null)
                    Text(
                      i.note!,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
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

class _InstructionReview extends StatefulWidget {
  const _InstructionReview({required this.ticket});
  final KitchenTicket ticket;

  @override
  State<_InstructionReview> createState() => _InstructionReviewState();
}

class _InstructionReviewState extends State<_InstructionReview> {
  String input = '';

  @override
  Widget build(BuildContext context) {
    final ticket = widget.ticket;
    final review = ticket.needsInstructionReview;
    final prior = ticket.note?.trim() ?? '';
    final room = 500 - (prior.isEmpty ? 0 : prior.length + 1);
    final valid = input.trim().isNotEmpty && input.length <= room;
    return FloorSheetFrame(
      children: [
        FloorSheetTitle(
          review ? 'Review the change' : 'Add an instruction',
          over: ticket.title,
          under: review
              ? 'Check every dish with the kitchen before continuing. Acknowledging only records that you read the change.'
              : 'This applies to the whole ticket. For urgent changes, speak to the kitchen directly too.',
        ),
        if (prior.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(prior, style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
        if (!review) ...[
          const SizedBox(height: 12),
          if (room <= 0)
            const Text(
              'This ticket has no room for another note. Speak to the kitchen directly.',
            )
          else
            TextField(
              key: const ValueKey('kitchen-note-input'),
              autofocus: true,
              onChanged: (value) => setState(() => input = value),
              decoration: InputDecoration(
                labelText: 'New instruction',
                counterText: '${input.length} / $room',
                errorText: input.length > room
                    ? 'Shorten this instruction.'
                    : null,
                filled: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
        ],
        const SizedBox(height: 12),
        WorkButton(
          key: const ValueKey('kitchen-note-confirm'),
          label: review ? 'I’ve read the change' : 'Send to kitchen',
          onTap: review || valid
              ? () => Navigator.pop(context, input.trim())
              : null,
        ),
      ],
    );
  }
}
