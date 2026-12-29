// lib/work/eat/floor_sheets.dart
// =============================================================================
// WHAT A TAP ON A TABLE CAN DO.
//
// A free table: seat guests, or say it is clean. A taken one: send the guests'
// own order to the kitchen, serve what is ready, add dishes, keep one back for
// later or send it now, take a wrong one off, and the bill: sent to the
// guest's phone or paid with cash in the waiter's hand.
//
// Each act sends one call and draws the table the server answers with. A
// refusal is said in words and nothing on screen changes.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/step_kit.dart' show cedisTyped, twoPlaces;
import 'package:azaman/marketplace/store_price.dart';
import 'package:azaman/models/floor_models.dart';
import 'package:azaman/models/kitchen_state.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/worker/floor/floor_controller.dart';
import 'package:azaman/screens/worker/floor/floor_widgets.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/floor_service.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/work/eat/service_scene.dart';
import 'package:azaman/work/eat/work_floor_tab.dart';
import 'package:azaman/work/work_ui.dart';

String _ghs(String? v) => v == null ? 'GH₵ —' : 'GH₵ $v';

String _hm(DateTime? d) => d == null
    ? '—'
    : '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String _dishes(int n) => '$n dish${n == 1 ? '' : 'es'}';

Future<T?> showFloorSheet<T>(
  BuildContext context, {
  required Widget child,
  Duration? duration,
}) => showModalBottomSheet<T>(
  context: context,
  sheetAnimationStyle: duration == null
      ? null
      : AnimationStyle(duration: duration, reverseDuration: duration),
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (_) => child,
);

/// The rounded lower panel every sheet here stands in.
class FloorSheetFrame extends ConsumerWidget {
  const FloorSheetFrame({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.9,
      ),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        10,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: colors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

/// A sheet's heading: the small line over it says where one is.
class FloorSheetTitle extends ConsumerWidget {
  const FloorSheetTitle(this.text, {super.key, this.over, this.under});
  final String text;
  final String? over;
  final String? under;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (over != null)
          Text(
            over!,
            style: TextStyle(color: colors.textSecondary, fontSize: 13),
          ),
        Semantics(
          header: true,
          child: Text(
            text,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        if (under != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              under!,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 14,
                height: 1.35,
              ),
            ),
          ),
      ],
    );
  }
}

/// One answer among a few: picked shows a coloured edge.
class FloorPick extends ConsumerWidget {
  const FloorPick({
    super.key,
    required this.text,
    required this.chosen,
    required this.tone,
    required this.onTap,
    this.trailing,
  });
  final String text;
  final bool chosen;
  final WorkTone tone;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: true,
        selected: chosen,
        child: Material(
          color: chosen ? tone.seed.withValues(alpha: 0.14) : colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: chosen ? tone.seed : colors.border,
              width: chosen ? 2 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              AzamanHaptics.selection();
              onTap();
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        text,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    ?trailing,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class FloorChip extends StatelessWidget {
  const FloorChip({super.key, required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: color,
        fontWeight: FontWeight.w800,
        fontSize: 12.5,
      ),
    ),
  );
}

Widget _lineChip(FloorLine l, WorkTone tone) {
  if (l.isCourseHeld) {
    return const FloorChip(text: 'Held', color: Color(0xFF6B4FD8));
  }
  final (text, color) = switch (l.kitchenState) {
    KitchenState.ready => ('Ready', const Color(0xFF1E8E5A)),
    KitchenState.served => ('Served', const Color(0xFF7A8699)),
    KitchenState.preparing => ('Cooking', const Color(0xFFC98A0B)),
    KitchenState.sent => ('Sent', const Color(0xFFC98A0B)),
    KitchenState.awaitingConfirmation => ('New', const Color(0xFFC0532B)),
    KitchenState.held => ('Waiting', const Color(0xFFC98A0B)),
    null => ('—', const Color(0xFF7A8699)),
    final other => (other.customerLabel, tone.seed),
  };
  return FloorChip(text: text, color: color);
}

/// Sends one call at a time and keeps the server's answer.
mixin SheetActs<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool busy = false;
  String? problem;

  /// True when the server took it; else [words] says why not.
  Future<bool> run(
    Future<void> Function() call,
    String Function(Object) words,
  ) async {
    if (busy) return false;
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      await call();
      return true;
    } catch (e) {
      AzamanHaptics.warn();
      if (mounted) problem = words(e);
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  List<Widget> get problemNote => [
    if (problem != null) ...[
      const SizedBox(height: 10),
      Semantics(
        liveRegion: true,
        child: WorkNote(
          key: const ValueKey('table-problem'),
          kind: WorkNoteKind.warning,
          icon: HugeIconsStroke.alert02,
          text: problem!,
        ),
      ),
    ],
  ];
}

mixin _Acts<T extends ConsumerStatefulWidget> on SheetActs<T> {
  Future<bool> act(Future<void> Function(FloorService) call) =>
      run(() => call(ref.read(floorServiceProvider)), floorErrorText);

  /// [act] for a call that answers the table.
  Future<bool> change(Future<FloorTable> Function(FloorService) call) =>
      act((s) async {
        final floor = ref.read(floorControllerProvider.notifier);
        floor.applyTable(await call(s));
      });
}

/// Name only the items this waiter reviewed. A dish finished while the
/// request is travelling must remain waiting for its own handoff.
Future<FloorTable> serveReviewedDishes(
  FloorService service,
  String tabId,
  List<FloorReadyItem> items,
) async {
  if (items.isEmpty ||
      items.any(
        (item) => item.itemId.trim().isEmpty || item.orderId.trim().isEmpty,
      )) {
    throw const FormatException('Review the ready dishes again.');
  }
  return service.serve(tabId, items: List.unmodifiable(items));
}

// ── A taken table ────────────────────────────────────────────────────────────

class FloorTableSheet extends ConsumerStatefulWidget {
  const FloorTableSheet({
    super.key,
    required this.tabId,
    required this.tone,
    this.access,
  });
  final String tabId;
  final WorkTone tone;
  final StaffAccess? access;

  @override
  ConsumerState<FloorTableSheet> createState() => _FloorTableSheetState();
}

class _FloorTableSheetState extends ConsumerState<FloorTableSheet>
    with SheetActs<FloorTableSheet>, _Acts<FloorTableSheet> {
  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final snap = ref.watch(floorControllerProvider).valueOrNull;
    final t = snap?.byTab(widget.tabId);
    if (snap == null || t == null) {
      return FloorSheetFrame(
        children: [
          Text(
            'This table is no longer open.',
            style: TextStyle(color: colors.textPrimary, fontSize: 16),
          ),
        ],
      );
    }
    final cell = floorCellOf(t);
    final open = !t.isFinalized;
    return FloorSheetFrame(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (t.readyItems.isNotEmpty)
              DishMark(t.readyItems.first.name, size: 58),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t.title,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${t.guestCount > 0 ? '${t.guestCount} guest${t.guestCount == 1 ? '' : 's'} · ' : ''}'
                    'Seated ${_hm(t.openedAt?.toLocal())} · Tab ${_ghs(t.totalGhs)}',
                    key: const ValueKey('table-sheet-sub'),
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 13.5,
                    ),
                  ),
                ],
              ),
            ),
            FloorChip(
              text: cell == FloorCell.serveNow
                  ? 'Ready'
                  : floorCellText(t, cell),
              color: floorCellInk(cell, widget.tone),
            ),
          ],
        ),
        _whose(snap, t),
        for (final k in t.newOrders) _newOrder(t, k),
        const SizedBox(height: 14),
        Material(
          color: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: colors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (i, l) in t.lines.indexed) ...[
                if (i > 0) Divider(height: 1, color: colors.border),
                _line(t, l),
              ],
              if (t.lines.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    'Nothing ordered yet.',
                    style: TextStyle(color: colors.textSecondary),
                  ),
                ),
            ],
          ),
        ),
        for (final l in t.lines.where((l) => l.isCourseHeld)) ...[
          const SizedBox(height: 10),
          WorkNote(
            key: const ValueKey('hold-confirmed'),
            kind: WorkNoteKind.confirmed,
            icon: HugeIconsStroke.pause,
            text: '${l.name} is held since ${_hm(l.heldAt?.toLocal())}.',
          ),
          const SizedBox(height: 8),
          WorkButton(
            key: ValueKey('hold-fire-${l.tabItemId}'),
            label: 'Fire ${l.name} now',
            tone: widget.tone,
            icon: HugeIconsStroke.fire,
            onTap: busy
                ? null
                : () => change((s) => s.fireCourse(t.tabId, l.tabItemId)),
          ),
        ],
        ...problemNote,
        const SizedBox(height: 14),
        _two(
          WorkButton(
            key: const ValueKey('table-serve'),
            label: 'Serve ready',
            tone: widget.tone,
            onTap: (t.readyCount > 0 && !busy)
                ? () => change(
                    (s) => serveReviewedDishes(s, t.tabId, t.readyItems),
                  )
                : null,
          ),
          WorkButton(
            key: const ValueKey('table-hold'),
            label: 'Hold course',
            kind: WorkButtonKind.quiet,
            onTap: (open && !busy && t.lines.any((l) => l.canHold))
                ? () => showFloorSheet<void>(
                    context,
                    child: _HoldSheet(tabId: t.tabId, tone: widget.tone),
                  )
                : null,
          ),
        ),
        const SizedBox(height: 10),
        _two(
          WorkButton(
            key: const ValueKey('table-bill'),
            label: 'Bill',
            kind: WorkButtonKind.quiet,
            onTap: busy ? null : _bill,
          ),
          WorkButton(
            key: const ValueKey('table-open'),
            label: 'Add dishes',
            kind: WorkButtonKind.quiet,
            onTap: open && !busy ? () => _addDishes(t) : null,
          ),
        ),
      ],
    );
  }

  Widget _two(Widget a, Widget b) => Row(
    children: [
      Expanded(child: a),
      const SizedBox(width: 10),
      Expanded(child: b),
    ],
  );

  Widget _line(FloorTable t, FloorLine l) {
    final colors = ref.watch(themeProvider).colors;
    return InkWell(
      key: ValueKey('table-line-${l.tabItemId}'),
      onTap: t.isFinalized
          ? null
          : () => showFloorSheet<void>(
              context,
              child: _LineSheet(
                tabId: t.tabId,
                lineId: l.tabItemId,
                tone: widget.tone,
              ),
            ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${l.name}${l.quantity > 1 ? ' ×${l.quantity}' : ''}',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  if (l.note != null)
                    Text(
                      l.note!,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  if (l.estimatedReadyAt case final time?)
                    Text(
                      'Estimated ready · ${TimeOfDay.fromDateTime(time.toLocal()).format(context)}',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _lineChip(l, widget.tone),
          ],
        ),
      ),
    );
  }

  /// Dishes the guests asked for on their own phones. The kitchen starts when
  /// the waiter says so.
  Widget _newOrder(FloorTable t, FloorTicket k) {
    final colors = ref.watch(themeProvider).colors;
    final n = k.items.fold(0, (sum, i) => sum + i.quantity);
    return Padding(
      key: ValueKey('new-order-${k.id}'),
      padding: const EdgeInsets.only(top: 14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: floorCellInk(FloorCell.newOrder, widget.tone),
            width: 1.5,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'New order · ${_dishes(n)}',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            for (final i in k.items)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '${i.quantity} × ${i.name}',
                  style: TextStyle(color: colors.textPrimary, fontSize: 15),
                ),
              ),
            const SizedBox(height: 12),
            WorkButton(
              key: ValueKey('new-order-send-${k.id}'),
              label: 'Send to the kitchen',
              icon: HugeIconsStroke.chefHat,
              tone: widget.tone,
              onTap: busy
                  ? null
                  : () => change((s) => s.confirm(t.tabId, orderIds: [k.id])),
            ),
            const SizedBox(height: 8),
            WorkButton(
              key: ValueKey('new-order-refuse-${k.id}'),
              label: 'We cannot make this',
              kind: WorkButtonKind.quiet,
              onTap: busy ? null : () => _refuse(t, k),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _refuse(FloorTable t, FloorTicket k) async {
    final sure = await showFloorSheet<bool>(
      context,
      child: const FloorSure(
        title: 'Take this order away?',
        words: 'The guests see that it is not coming. It leaves their bill.',
        yes: 'Take it away',
      ),
    );
    if (sure == true && mounted) {
      await change((s) => s.decline(t.tabId, k.id));
    }
  }

  /// Who looks after the table, and the one change this person can make.
  Widget _whose(FloorSnapshot snap, FloorTable t) {
    final colors = ref.watch(themeProvider).colors;
    final String who = t.mine
        ? 'Your table'
        : t.waiter == null
        ? 'Nobody looks after this table'
        : '${t.waiter!.name} looks after it';
    final (String, VoidCallback)? next = snap.canAssign
        ? ('Give to', () => _give(snap, t))
        : t.waiter == null
        ? ('Take it', () => change((s) => s.claim(t.tabId)))
        : t.mine
        ? ('Give back', () => change((s) => s.release(t.tabId)))
        : null;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              who,
              key: const ValueKey('table-whose'),
              style: TextStyle(color: colors.textSecondary, fontSize: 14),
            ),
          ),
          if (next != null)
            TextButton(
              key: const ValueKey('table-whose-change'),
              onPressed: busy ? null : next.$2,
              child: Text(
                next.$1,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _give(FloorSnapshot snap, FloorTable t) async {
    final to = await showAssignSheet(context, ref, snap.waiters, table: t);
    if (to == null || !mounted) return;
    final saved = await change(
      (s) => s.assign(
        t.tabId,
        to == -1 ? null : to,
        expectedWaiterUserId: t.waiter?.id,
      ),
    );
    if (!saved && mounted) {
      await ref.read(floorControllerProvider.notifier).refresh();
    }
  }

  Future<void> _addDishes(FloorTable t) async {
    final floor = ref.read(floorControllerProvider.notifier);
    final after = await showAddDishesSheet(context, ref, t);
    if (after != null && mounted) floor.applyTable(after);
  }

  Future<void> _bill() async {
    await showFloorSheet<void>(
      context,
      child: FloorBillSheet(
        tabId: widget.tabId,
        tone: widget.tone,
        access: widget.access,
      ),
    );
    if (!mounted) return;
    final still = ref
        .read(floorControllerProvider)
        .valueOrNull
        ?.byTab(widget.tabId);
    // Paid: there is no table to stand in any more.
    if (still == null) Navigator.of(context).pop();
  }
}

// ── One dish ─────────────────────────────────────────────────────────────────

class _LineSheet extends ConsumerStatefulWidget {
  const _LineSheet({
    required this.tabId,
    required this.lineId,
    required this.tone,
  });
  final String tabId;
  final String lineId;
  final WorkTone tone;

  @override
  ConsumerState<_LineSheet> createState() => _LineSheetState();
}

class _LineSheetState extends ConsumerState<_LineSheet>
    with SheetActs<_LineSheet>, _Acts<_LineSheet> {
  static const _reasons = [
    'Entered by mistake',
    'The guest changed their mind',
    'We ran out',
    'Something was wrong with it',
  ];

  bool _off = false;
  String? _reason;

  Future<void> _do(Future<FloorTable> Function(FloorService) call) async {
    if (await change(call) && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(floorControllerProvider).valueOrNull;
    final l = snap
        ?.byTab(widget.tabId)
        ?.lines
        .where((l) => l.tabItemId == widget.lineId)
        .firstOrNull;
    if (snap == null || l == null) {
      return const FloorSheetFrame(
        children: [FloorSheetTitle('This dish is not on the table any more')],
      );
    }
    final name = '${l.name}${l.quantity > 1 ? ' ×${l.quantity}' : ''}';
    if (_off) {
      return FloorSheetFrame(
        children: [
          FloorSheetTitle('Why does it come off?', over: name),
          const SizedBox(height: 14),
          for (final r in _reasons)
            FloorPick(
              key: ValueKey('off-reason-$r'),
              text: r,
              chosen: _reason == r,
              tone: widget.tone,
              onTap: () => setState(() => _reason = r),
            ),
          ...problemNote,
          const SizedBox(height: 8),
          WorkButton(
            key: const ValueKey('off-confirm'),
            label: 'Take it off the bill',
            kind: WorkButtonKind.danger,
            onTap: _reason == null || busy
                ? null
                : () => _do(
                    (s) => s.takeOff(widget.tabId, widget.lineId, _reason!),
                  ),
          ),
        ],
      );
    }
    final ready = snap
        .byTab(widget.tabId)!
        .readyItems
        .where((r) => r.tabItemId == widget.lineId)
        .toList();
    final started = const {
      KitchenState.preparing,
      KitchenState.ready,
      KitchenState.served,
    }.contains(l.kitchenState);
    return FloorSheetFrame(
      children: [
        FloorSheetTitle(name, under: l.note),
        const SizedBox(height: 14),
        if (ready.isNotEmpty) ...[
          WorkButton(
            key: const ValueKey('line-serve'),
            label: 'It is on the table',
            tone: widget.tone,
            icon: HugeIconsStroke.tick02,
            onTap: busy
                ? null
                : () => _do((s) => serveReviewedDishes(s, widget.tabId, ready)),
          ),
          const SizedBox(height: 10),
        ],
        if (l.isCourseHeld) ...[
          WorkButton(
            key: const ValueKey('line-fire'),
            label: 'Send it to the kitchen now',
            tone: widget.tone,
            icon: HugeIconsStroke.fire,
            onTap: busy
                ? null
                : () => _do((s) => s.fireCourse(widget.tabId, widget.lineId)),
          ),
          const SizedBox(height: 10),
        ],
        if (l.canHold) ...[
          WorkButton(
            key: const ValueKey('line-hold'),
            label: 'Hold it for later',
            kind: WorkButtonKind.quiet,
            icon: HugeIconsStroke.pause,
            onTap: busy
                ? null
                : () => _do((s) => s.holdCourse(widget.tabId, widget.lineId)),
          ),
          const SizedBox(height: 10),
        ],
        if (started && !snap.canAssign)
          const WorkNote(
            key: ValueKey('line-manager'),
            kind: WorkNoteKind.info,
            icon: HugeIconsStroke.userShield01,
            text: 'The kitchen has started. Only a manager can take it off.',
          )
        else
          WorkButton(
            key: const ValueKey('line-off'),
            label: 'Take it off the bill',
            kind: WorkButtonKind.dangerOutline,
            onTap: busy
                ? null
                : () => setState(() {
                    problem = null;
                    _off = true;
                  }),
          ),
        ...problemNote,
      ],
    );
  }
}

// ── Keep a dish back ─────────────────────────────────────────────────────────

class _HoldSheet extends ConsumerStatefulWidget {
  const _HoldSheet({required this.tabId, required this.tone});
  final String tabId;
  final WorkTone tone;

  @override
  ConsumerState<_HoldSheet> createState() => _HoldSheetState();
}

class _HoldSheetState extends ConsumerState<_HoldSheet>
    with SheetActs<_HoldSheet>, _Acts<_HoldSheet> {
  String? _lineId;

  @override
  Widget build(BuildContext context) {
    final t = ref
        .watch(floorControllerProvider)
        .valueOrNull
        ?.byTab(widget.tabId);
    final lines = (t?.lines ?? const <FloorLine>[]).where((l) => l.canHold);
    return FloorSheetFrame(
      children: [
        FloorSheetTitle(
          'Which dish waits?',
          over: t?.title ?? 'Table',
          under: 'The kitchen starts on it when you fire it.',
        ),
        const SizedBox(height: 14),
        for (final l in lines)
          FloorPick(
            key: ValueKey('hold-pick-${l.tabItemId}'),
            text: l.name,
            chosen: _lineId == l.tabItemId,
            tone: widget.tone,
            trailing: _lineChip(l, widget.tone),
            onTap: () => setState(() => _lineId = l.tabItemId),
          ),
        ...problemNote,
        const SizedBox(height: 8),
        WorkButton(
          key: const ValueKey('hold-send'),
          label: 'Hold it',
          tone: widget.tone,
          onTap: (_lineId == null || busy)
              ? null
              : () async {
                  final held = await change(
                    (s) => s.holdCourse(widget.tabId, _lineId!),
                  );
                  if (held && context.mounted) Navigator.of(context).pop();
                },
        ),
      ],
    );
  }
}

// ── The bill ─────────────────────────────────────────────────────────────────

enum _BillStep { bill, cash, paid }

class FloorBillSheet extends ConsumerStatefulWidget {
  const FloorBillSheet({
    super.key,
    required this.tabId,
    required this.tone,
    this.access,
  });
  final String tabId;
  final WorkTone tone;
  final StaffAccess? access;

  @override
  ConsumerState<FloorBillSheet> createState() => _FloorBillSheetState();
}

class _FloorBillSheetState extends ConsumerState<FloorBillSheet>
    with SheetActs<FloorBillSheet>, _Acts<FloorBillSheet> {
  var _step = _BillStep.bill;
  FloorTable? _table;
  bool _loading = true;
  final _given = TextEditingController();
  ({String total, String change})? _paid;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void dispose() {
    _given.dispose();
    super.dispose();
  }

  /// The floor's list has no tax; the one table has.
  Future<void> _read() async {
    try {
      final t = await ref.read(floorServiceProvider).table(widget.tabId);
      if (mounted) setState(() => _table = t);
    } catch (e) {
      if (mounted) setState(() => problem = floorErrorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _send() async {
    final sent = await act((s) => s.sendBill(widget.tabId));
    if (!mounted) return;
    if (sent) AzamanHaptics.confirm();
    await _read();
    if (mounted) await ref.read(floorControllerProvider.notifier).refresh();
  }

  Future<void> _takeCash(int pesewas) async {
    final floor = ref.read(floorControllerProvider.notifier);
    // The same table and the same notes are the same payment, however often
    // the button is pressed or the phone loses its signal.
    final ok = await act((s) async {
      _paid = await s.takeCash(
        widget.tabId,
        received: pesewasToGhsString(pesewas)!,
        once: 'table-${widget.tabId}-$pesewas',
      );
      floor.takeOffFloor(widget.tabId);
    });
    if (!ok || !mounted) return;
    AzamanHaptics.confirm();
    setState(() => _step = _BillStep.paid);
  }

  @override
  Widget build(BuildContext context) => FloorSheetFrame(
    children: switch (_step) {
      _BillStep.bill => _bill(),
      _BillStep.cash => _cash(),
      _BillStep.paid => _done(),
    },
  );

  Widget _row(String name, String? amount, {bool strong = false, Key? key}) {
    final colors = ref.watch(themeProvider).colors;
    final style = TextStyle(
      color: colors.textPrimary,
      fontWeight: strong ? FontWeight.w800 : FontWeight.w500,
      fontSize: strong ? 17 : 15,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(name, style: style)),
          const SizedBox(width: 10),
          Text(
            _ghs(amount),
            key: key,
            style: style.copyWith(
              fontWeight: strong ? FontWeight.w800 : FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _bill() {
    final colors = ref.watch(themeProvider).colors;
    final t =
        _table ??
        ref.watch(floorControllerProvider).valueOrNull?.byTab(widget.tabId);
    final tax = cediPesewas(_table?.taxGhs) ?? 0;
    final access = widget.access;
    final due = cediPesewas(_table?.dueGhs) ?? 0;
    final maySend =
        _table != null &&
        !_table!.walkIn &&
        !_table!.isFinalized &&
        _table!.lines.isNotEmpty &&
        (access?.can('restaurant.dinein.manage') ?? false);
    final mayTake = due > 0 && (access?.canUseTill ?? false);
    return [
      FloorSheetTitle('Bill · ${t?.title ?? 'Table'}'),
      const SizedBox(height: 12),
      for (final l in t?.lines ?? const <FloorLine>[])
        _row(
          '${l.name}${l.quantity > 1 ? ' ×${l.quantity}' : ''}',
          l.lineTotalGhs,
        ),
      Divider(color: colors.border),
      if (tax > 0) _row('Tax', _table!.taxGhs),
      if (_loading && _table == null)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Center(child: AzTurning(size: 24)),
        )
      else
        _row(
          'To pay',
          _table?.dueGhs,
          strong: true,
          key: const ValueKey('bill-total'),
        ),
      const SizedBox(height: 12),
      if (t?.isFinalized == true)
        const WorkNote(
          key: ValueKey('bill-sent'),
          kind: WorkNoteKind.info,
          icon: HugeIconsStroke.invoice01,
          text: 'The guest has the bill on their phone.',
        )
      else if (t?.billRequested == true)
        const WorkNote(
          kind: WorkNoteKind.info,
          icon: HugeIconsStroke.invoice01,
          text: 'The guest asked for the bill.',
        ),
      ...problemNote,
      const SizedBox(height: 12),
      if (mayTake)
        WorkButton(
          key: const ValueKey('bill-cash'),
          label: 'Take cash',
          tone: widget.tone,
          icon: HugeIconsStroke.cash01,
          onTap: busy
              ? null
              : () => setState(() {
                  problem = null;
                  _step = _BillStep.cash;
                }),
        ),
      if (mayTake && maySend) const SizedBox(height: 10),
      if (maySend)
        WorkButton(
          key: const ValueKey('bill-send'),
          label: 'Send the bill to their phone',
          kind: WorkButtonKind.quiet,
          icon: HugeIconsStroke.smartPhone01,
          onTap: busy ? null : _send,
        ),
      if (!mayTake && !maySend && !_loading && t?.isFinalized != true)
        Text(
          'The guest pays at the till or on their phone.',
          style: TextStyle(color: colors.textSecondary, fontSize: 14),
        ),
    ];
  }

  /// The bill itself, then the notes a guest is likely to hand over.
  static List<int> _likely(int due) {
    final out = <int>[due];
    for (final note in const [500, 1000, 2000, 5000, 10000, 20000]) {
      final up = (due + note - 1) ~/ note * note;
      if (!out.contains(up)) out.add(up);
    }
    return out.take(4).toList();
  }

  List<Widget> _cash() {
    final colors = ref.watch(themeProvider).colors;
    final due = cediPesewas(_table!.dueGhs)!;
    final given = cediPesewas(twoPlaces(_given.text));
    final change = given == null ? null : given - due;
    return [
      FloorSheetTitle(
        'How much did they give you?',
        over: 'To pay ${_ghs(_table!.dueGhs)}',
      ),
      const SizedBox(height: 14),
      TextField(
        key: const ValueKey('cash-given'),
        controller: _given,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [cedisTyped],
        onChanged: (_) => setState(() => problem = null),
        style: TextStyle(
          color: colors.textPrimary,
          fontSize: 26,
          fontWeight: FontWeight.w800,
        ),
        decoration: InputDecoration(
          prefixText: 'GH₵ ',
          labelText: 'Cash',
          filled: true,
          fillColor: colors.surface,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final (i, p) in _likely(due).indexed)
            ActionChip(
              key: ValueKey('cash-chip-$i'),
              label: Text(i == 0 ? 'Exact' : _ghs(pesewasToGhsString(p))),
              onPressed: () => setState(() {
                _given.text = pesewasToGhsString(p)!;
                problem = null;
              }),
            ),
        ],
      ),
      const SizedBox(height: 14),
      Semantics(
        liveRegion: true,
        child: Text(
          change == null
              ? 'Change —'
              : change < 0
              ? '${_ghs(pesewasToGhsString(-change))} still missing'
              : 'Change ${_ghs(pesewasToGhsString(change))}',
          key: const ValueKey('cash-change'),
          style: TextStyle(
            color: colors.textPrimary,
            fontWeight: FontWeight.w800,
            fontSize: 20,
          ),
        ),
      ),
      ...problemNote,
      const SizedBox(height: 14),
      WorkButton(
        key: const ValueKey('cash-confirm'),
        label: busy ? 'Recording…' : 'I have the cash',
        tone: widget.tone,
        onTap: busy || change == null || change < 0
            ? null
            : () => _takeCash(given!),
      ),
      const SizedBox(height: 8),
      WorkButton(
        key: const ValueKey('cash-back'),
        label: 'Back to the bill',
        kind: WorkButtonKind.quiet,
        onTap: busy
            ? null
            : () => setState(() {
                problem = null;
                _step = _BillStep.bill;
              }),
      ),
    ];
  }

  List<Widget> _done() {
    final some = (cediPesewas(_paid!.change) ?? 0) > 0;
    return [
      FloorSheetTitle(
        some ? 'Give back ${_ghs(_paid!.change)}' : 'No change to give',
        over: 'Paid ${_ghs(_paid!.total)}',
      ),
      const SizedBox(height: 12),
      const WorkNote(
        key: ValueKey('cash-done'),
        kind: WorkNoteKind.confirmed,
        icon: HugeIconsStroke.tick02,
        text: 'The bill is closed and the table is free.',
      ),
      const SizedBox(height: 14),
      WorkButton(
        key: const ValueKey('cash-finish'),
        label: 'Done',
        tone: widget.tone,
        onTap: () => Navigator.of(context).pop(),
      ),
    ];
  }
}

// ── A free table ─────────────────────────────────────────────────────────────

class FloorSeatSheet extends ConsumerStatefulWidget {
  const FloorSeatSheet({
    super.key,
    required this.free,
    required this.tone,
    this.mayClean = false,
  });
  final FloorFreeTable free;
  final WorkTone tone;
  final bool mayClean;

  @override
  ConsumerState<FloorSeatSheet> createState() => _FloorSeatSheetState();
}

class _FloorSeatSheetState extends ConsumerState<FloorSeatSheet>
    with SheetActs<FloorSeatSheet>, _Acts<FloorSeatSheet> {
  int _guests = 2;
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final seats = widget.free.seats;
    return FloorSheetFrame(
      children: [
        FloorSheetTitle(
          widget.free.label,
          over: 'Seat a party',
          under: seats == null ? null : 'Seats $seats',
        ),
        if (widget.free.needsCleaning) ...[
          const SizedBox(height: 12),
          const WorkNote(
            kind: WorkNoteKind.warning,
            icon: HugeIconsStroke.clean,
            text: 'This table needs cleaning.',
          ),
          if (widget.mayClean) ...[
            const SizedBox(height: 8),
            WorkButton(
              key: const ValueKey('table-cleaned'),
              label: 'It is clean',
              kind: WorkButtonKind.quiet,
              icon: HugeIconsStroke.tick02,
              onTap: busy ? null : _clean,
            ),
          ],
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Text(
                'Guests',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('seat-minus'),
              tooltip: 'Remove one guest',
              onPressed: _guests > 1 ? () => setState(() => _guests--) : null,
              icon: const Icon(HugeIconsStroke.minusSignCircle),
              iconSize: 32,
            ),
            SizedBox(
              width: 36,
              child: Text(
                '$_guests',
                key: const ValueKey('seat-count'),
                semanticsLabel: _guests == 1 ? '1 guest' : '$_guests guests',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('seat-plus'),
              tooltip: 'Add one guest',
              onPressed: _guests < 99 ? () => setState(() => _guests++) : null,
              icon: const Icon(HugeIconsStroke.addCircle),
              iconSize: 32,
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          maxLength: 60,
          decoration: const InputDecoration(
            labelText: 'Name for the table (optional)',
            border: OutlineInputBorder(),
            counterText: '',
          ),
        ),
        ...problemNote,
        const SizedBox(height: 14),
        WorkButton(
          key: const ValueKey('seat-confirm'),
          label: 'Seat party',
          tone: widget.tone,
          icon: HugeIconsStroke.userMultiple,
          onTap: busy ? null : _seat,
        ),
      ],
    );
  }

  Future<void> _seat() async {
    final seated = await change(
      (s) => s.seat(
        tableId: widget.free.id,
        guestLabel: _name.text,
        guestCount: _guests,
      ),
    );
    if (seated && mounted) Navigator.of(context).pop();
  }

  Future<void> _clean() async {
    final floor = ref.read(floorControllerProvider.notifier);
    final done = await act((s) => s.cleaned(widget.free.id));
    if (!done) return;
    await floor.refresh();
    if (mounted) Navigator.of(context).pop();
  }
}

/// One question with a red answer.
class FloorSure extends StatelessWidget {
  const FloorSure({
    super.key,
    required this.title,
    required this.words,
    required this.yes,
  });
  final String title;
  final String words;
  final String yes;

  @override
  Widget build(BuildContext context) => FloorSheetFrame(
    children: [
      FloorSheetTitle(title, under: words),
      const SizedBox(height: 16),
      WorkButton(
        key: const ValueKey('sure-yes'),
        label: yes,
        kind: WorkButtonKind.danger,
        onTap: () => Navigator.of(context).pop(true),
      ),
      const SizedBox(height: 8),
      WorkButton(
        key: const ValueKey('sure-no'),
        label: 'Keep it',
        kind: WorkButtonKind.quiet,
        onTap: () => Navigator.of(context).pop(false),
      ),
    ],
  );
}
