// lib/work/eat/work_floor_tab.dart
// =============================================================================
// FLOOR (Work mode, Eat): the waiter's table map and the table sheet. Approved
// mock: 01-eat.png, screens 2 to 4.
//
// Benchmarks: Toast Go (a table map with a colour per state, the big verbs in
// a bottom sheet) and Square for Restaurants (floor plan view).
//
// Every state on this screen is read from the floor the server sent
// (GET /dine-in/floor); the screen never draws a state it was not told. A
// waiter's action sends one call, shows it pending, and then draws the table
// the server answers with. The kitchen decides what a dish is: a hold the
// waiter asks for stays "Hold sent, kitchen has not confirmed yet" until the
// kitchen confirms it.
//
// Verbs: Serve ready, Seat party (on a free table), Hold course, Bill. Seat
// party and Hold course use PROPOSED fields and endpoints (see FloorService).
// =============================================================================

import 'dart:async';
import 'service_scene.dart';
import 'package:azaman/visual/az_tier.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/floor_models.dart';
import 'package:azaman/models/kitchen_state.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/worker/floor/floor_controller.dart';
import 'package:azaman/screens/worker/floor/waiter_table_screen.dart';
import 'package:azaman/services/floor_service.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/az_squircle.dart';

enum FloorCell { serveNow, cooking, held, bill, seated, free, other }

/// What a table tile says, worked out from the floor the server sent.
FloorCell floorCellOf(FloorTable t) {
  if (!t.mine && t.waiter != null) return FloorCell.other;
  if (t.readyCount > 0) return FloorCell.serveNow;
  if (t.lines.any((l) => l.isCourseHeld || l.isHoldAsked)) {
    return FloorCell.held;
  }
  if (t.billRequested) return FloorCell.bill;
  if (t.lines.any(
    (l) =>
        l.kitchenState == KitchenState.sent ||
        l.kitchenState == KitchenState.preparing,
  )) {
    return FloorCell.cooking;
  }
  return FloorCell.seated;
}

String floorCellText(FloorTable t, FloorCell c) {
  switch (c) {
    case FloorCell.serveNow:
      return 'Serve now';
    case FloorCell.cooking:
      return 'Cooking';
    case FloorCell.held:
      return 'Course held';
    case FloorCell.bill:
      return 'Bill asked';
    case FloorCell.seated:
      return t.guestCount > 0
          ? 'Seated · ${t.guestCount} guest${t.guestCount == 1 ? '' : 's'}'
          : 'Seated';
    case FloorCell.free:
      return 'Free';
    case FloorCell.other:
      final n = t.waiter?.name ?? 'Another waiter';
      return '$n\'s table';
  }
}

class _Cell {
  _Cell.table(FloorTable t) : table = t, free = null, label = t.title;
  _Cell.free(FloorFreeTable f) : free = f, table = null, label = f.label;
  final FloorTable? table;
  final FloorFreeTable? free;
  final String label;

  int get sortKey =>
      int.tryParse(RegExp(r'\d+').firstMatch(label)?.group(0) ?? '') ?? 9999;
}

String _ghs(String? v) => v == null ? 'GH₵ —' : 'GH₵ $v';

String _hm(DateTime? d) => d == null
    ? '—'
    : '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

class WorkFloorTab extends ConsumerStatefulWidget {
  const WorkFloorTab({super.key, required this.tone, this.refreshEvery});
  final WorkTone tone;

  /// For tests.
  final Duration? refreshEvery;

  @override
  ConsumerState<WorkFloorTab> createState() => _WorkFloorTabState();
}

class _WorkFloorTabState extends ConsumerState<WorkFloorTab> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // The kitchen confirms holds and marks dishes ready on its own clock.
    _timer = Timer.periodic(
      widget.refreshEvery ?? const Duration(seconds: 12),
      (_) {
        if (mounted) ref.read(floorControllerProvider.notifier).refresh();
      },
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final floor = ref.watch(floorControllerProvider);

    return floor.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: AzLoadingRows(rows: 3),
      ),
      error: (e, _) => WorkNote(
        kind: WorkNoteKind.warning,
        icon: HugeIconsStroke.wifiDisconnected01,
        text: floorErrorText(e),
      ),
      data: (snap) {
        final cells = <_Cell>[
          for (final t in snap.tables) _Cell.table(t),
          for (final f in snap.freeTables) _Cell.free(f),
        ]..sort((a, b) => a.sortKey.compareTo(b.sortKey));
        final ready = snap.readyForMe;
        final next = cells
            .where((c) => c.table?.mine == true && c.table!.readyCount > 0)
            .firstOrNull;
        final tier = azTierOf(context, ref);
        final large = MediaQuery.textScalerOf(context).scale(14) > 18;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (next != null)
              Material(
                color: colors.surface,
                borderRadius: BorderRadius.circular(24),
                child: InkWell(
                  key: const ValueKey('floor-ready-review'),
                  borderRadius: BorderRadius.circular(24),
                  onTap: () => _open(next, tier),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        if (!large)
                          DishMark(next.table!.readyItems.first.name, size: 66),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Ready to serve',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: colors.textSecondary,
                                ),
                              ),
                              Text(
                                next.label,
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: 21,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                '${next.table!.readyCount} dish${next.table!.readyCount == 1 ? '' : 'es'}',
                                style: TextStyle(color: colors.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        AzSquircle(
                          side: 48,
                          color: widget.tone.seed,
                          child: const Icon(
                            HugeIconsStroke.arrowRight01,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 14),
            Text(
              'On the floor',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 21,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              ready > 0
                  ? '$ready dish${ready == 1 ? '' : 'es'} ready to serve'
                  : 'Nothing waiting on the pass',
              key: const ValueKey('floor-summary'),
              style: TextStyle(color: colors.textSecondary, fontSize: 14),
            ),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: large ? 2 : 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              mainAxisExtent: large ? 178 : 133,
              children: [
                for (final c in cells)
                  _TableTile(
                    key: ValueKey(
                      'floor-table-${c.table?.tabId ?? c.free!.id}',
                    ),
                    duration: serviceDuration(tier),
                    cell: c,
                    tone: widget.tone,
                    onTap: () => _open(c, tier),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Your tables are outlined. Colours come from the kitchen; this screen only reads them.',
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 12.5,
                height: 1.3,
              ),
            ),
          ],
        );
      },
    );
  }

  void _open(_Cell c, AzTier tier) {
    final t = c.table;
    if (t != null && !t.mine && t.waiter != null) return; // not theirs
    showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: AnimationStyle(
        duration: serviceDuration(tier),
        reverseDuration: serviceDuration(tier),
      ),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => c.free != null
          ? _SeatSheet(free: c.free!, tone: widget.tone)
          : _TableSheet(tabId: t!.tabId, tone: widget.tone),
    );
  }
}

class _TableTile extends ConsumerWidget {
  const _TableTile({
    super.key,
    required this.duration,
    required this.cell,
    required this.tone,
    required this.onTap,
  });
  final Duration duration;
  final _Cell cell;
  final WorkTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final t = cell.table;
    final state = t == null ? FloorCell.free : floorCellOf(t);
    late final Color fill;
    late final Color ink;
    switch (state) {
      case FloorCell.serveNow:
        fill = const Color(0xFF1E8E5A).withValues(alpha: 0.18);
        ink = const Color(0xFF1E8E5A);
      case FloorCell.cooking:
        fill = const Color(0xFFC98A0B).withValues(alpha: 0.18);
        ink = const Color(0xFFC98A0B);
      case FloorCell.held:
        fill = const Color(0xFF6B4FD8).withValues(alpha: 0.16);
        ink = const Color(0xFF6B4FD8);
      case FloorCell.bill:
        fill = const Color(0xFFC98A0B).withValues(alpha: 0.18);
        ink = const Color(0xFFC98A0B);
      case FloorCell.seated:
        fill = tone.seed.withValues(alpha: 0.12);
        ink = tone.seed;
      case FloorCell.free:
        fill = colors.surface;
        ink = colors.textSecondary;
      case FloorCell.other:
        fill = colors.surface.withValues(alpha: 0.5);
        ink = colors.textSecondary.withValues(alpha: 0.7);
    }
    final mine = t?.mine ?? false;
    final num = cell.label.replaceFirst(
      RegExp(r'^table\s+', caseSensitive: false),
      '',
    );
    final caption = t == null ? 'Free' : floorCellText(t, state);
    final other = state == FloorCell.other;
    return Semantics(
      label: '${cell.label}, $caption',
      button: !other,
      enabled: !other,
      excludeSemantics: true,
      onTap: other ? null : onTap,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: other ? null : onTap,
        child: Column(
          children: [
            SizedBox(
              height: 88,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  for (int i = 0; i < 2; i++)
                    RotatedBox(
                      quarterTurns: i,
                      child: Container(
                        width: 31,
                        height: 84,
                        decoration: BoxDecoration(
                          color: Color.alphaBlend(
                            colors.textPrimary.withValues(alpha: .12),
                            fill,
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  AnimatedContainer(
                    duration: duration,
                    curve: Curves.easeOutCubic,
                    width: 66,
                    height: 66,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: Color.alphaBlend(fill, colors.surface),
                      border: Border.all(
                        color: mine ? ink : colors.border,
                        width: mine ? 2 : 1,
                      ),
                      borderRadius: BorderRadius.circular(22),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: .07),
                          blurRadius: 6,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        num,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: other
                              ? colors.textSecondary
                              : colors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Expanded(
              child: Text(
                caption,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.16,
                  fontWeight: FontWeight.w700,
                  color: other ? colors.textSecondary : colors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Sheets ───────────────────────────────────────────────────────────────────

Widget _sheetFrame(
  BuildContext context,
  WidgetRef ref, {
  required List<Widget> children,
}) {
  final colors = ref.watch(themeProvider).colors;
  return Container(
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

class _TableSheet extends ConsumerStatefulWidget {
  const _TableSheet({required this.tabId, required this.tone});
  final String tabId;
  final WorkTone tone;

  @override
  ConsumerState<_TableSheet> createState() => _TableSheetState();
}

class _TableSheetState extends ConsumerState<_TableSheet> {
  bool _busy = false;
  String? _problem;

  FloorTable? _table() =>
      ref.watch(floorControllerProvider).valueOrNull?.byTab(widget.tabId);

  Future<void> _run(Future<FloorTable> Function(FloorService) call) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final t = await call(ref.read(floorServiceProvider));
      ref.read(floorControllerProvider.notifier).applyTable(t);
    } catch (e) {
      if (mounted) setState(() => _problem = floorErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final t = _table();
    if (t == null) {
      return _sheetFrame(
        context,
        ref,
        children: [
          Text(
            'This table is no longer open.',
            style: TextStyle(color: colors.textPrimary, fontSize: 16),
          ),
        ],
      );
    }
    final cell = floorCellOf(t);
    final asked = t.lines.where((l) => l.isHoldAsked).toList();
    final held = t.lines.where((l) => l.isCourseHeld).toList();
    final canHold = t.lines.any(
      (l) =>
          !l.isCourseHeld &&
          !l.isHoldAsked &&
          l.kitchenState != KitchenState.ready &&
          l.kitchenState != KitchenState.served,
    );

    return _sheetFrame(
      context,
      ref,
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
                    '${t.guestCount > 0 ? '${t.guestCount} guests · ' : ''}'
                    'Seated ${_hm(t.openedAt)} · Tab ${_ghs(t.totalGhs)}',
                    key: const ValueKey('table-sheet-sub'),
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 13.5,
                    ),
                  ),
                ],
              ),
            ),
            _Chip(
              text: floorCellText(t, cell).replaceAll('Serve now', 'Ready'),
              color: _cellInk(cell, widget.tone),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Container(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            children: [
              for (var i = 0; i < t.lines.length; i++) ...[
                if (i > 0) Divider(height: 1, color: colors.border),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${t.lines[i].name}${t.lines[i].quantity > 1 ? ' ×${t.lines[i].quantity}' : ''}',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      _lineChip(t.lines[i], widget.tone),
                    ],
                  ),
                ),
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
        for (final l in asked) ...[
          const SizedBox(height: 10),
          WorkNote(
            key: const ValueKey('hold-pending'),
            kind: WorkNoteKind.pending,
            icon: HugeIconsStroke.clock01,
            text:
                'Hold sent ${_hm(l.holdAskedAt)}. Kitchen has not confirmed yet. '
                '${l.name} is still being made until it does.',
          ),
          const SizedBox(height: 8),
          WorkButton(
            key: ValueKey('hold-cancel-${l.tabItemId}'),
            label: 'Cancel hold',
            kind: WorkButtonKind.quiet,
            onTap: _busy
                ? null
                : () => _run(
                    (s) => s.holdCourse(t.tabId, l.tabItemId, cancel: true),
                  ),
          ),
        ],
        for (final l in held) ...[
          const SizedBox(height: 10),
          WorkNote(
            key: const ValueKey('hold-confirmed'),
            kind: WorkNoteKind.confirmed,
            icon: HugeIconsStroke.tick02,
            text:
                '${l.name} held ${_hm(l.heldAt)} by Kitchen${l.heldBy == null ? '' : ' · ${l.heldBy}'}.',
          ),
          const SizedBox(height: 8),
          WorkButton(
            key: ValueKey('hold-fire-${l.tabItemId}'),
            label: 'Fire ${l.name} now',
            tone: widget.tone,
            icon: HugeIconsStroke.fire,
            onTap: _busy
                ? null
                : () => _run((s) => s.fireCourse(t.tabId, l.tabItemId)),
          ),
        ],
        if (_problem != null) ...[
          const SizedBox(height: 10),
          WorkNote(
            key: const ValueKey('table-problem'),
            kind: WorkNoteKind.warning,
            icon: HugeIconsStroke.alert02,
            text: _problem!,
          ),
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: WorkButton(
                key: const ValueKey('table-serve'),
                label: 'Serve ready',
                tone: widget.tone,
                onTap: (t.readyCount > 0 && !_busy)
                    ? () => _run((s) => s.serve(t.tabId))
                    : null,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: WorkButton(
                key: const ValueKey('table-hold'),
                label: 'Hold course',
                kind: WorkButtonKind.quiet,
                onTap: (canHold && !_busy) ? () => _hold(t) : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: WorkButton(
                key: const ValueKey('table-bill'),
                label: 'Bill',
                kind: WorkButtonKind.quiet,
                onTap: () => _bill(t),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: WorkButton(
                key: const ValueKey('table-open'),
                label: 'Add dishes',
                kind: WorkButtonKind.quiet,
                onTap: () {
                  Navigator.of(context).pop();
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => WaiterTableScreen(tabId: t.tabId),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _hold(FloorTable t) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _HoldSheet(tabId: t.tabId, tone: widget.tone),
  );

  Future<void> _bill(FloorTable t) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _BillSheet(tabId: t.tabId, tone: widget.tone),
  );
}

Color _cellInk(FloorCell c, WorkTone tone) {
  switch (c) {
    case FloorCell.serveNow:
      return const Color(0xFF1E8E5A);
    case FloorCell.cooking:
    case FloorCell.bill:
      return const Color(0xFFC98A0B);
    case FloorCell.held:
      return const Color(0xFF6B4FD8);
    default:
      return tone.seed;
  }
}

Widget _lineChip(FloorLine l, WorkTone tone) {
  if (l.isCourseHeld) {
    return const _Chip(text: 'Held', color: Color(0xFF6B4FD8));
  }
  if (l.isHoldAsked) {
    return const _Chip(text: 'Hold asked', color: Color(0xFFC98A0B));
  }
  switch (l.kitchenState) {
    case KitchenState.ready:
      return const _Chip(text: 'Ready', color: Color(0xFF1E8E5A));
    case KitchenState.served:
      return const _Chip(text: 'Served', color: Color(0xFF7A8699));
    case KitchenState.preparing:
      return const _Chip(text: 'Cooking', color: Color(0xFFC98A0B));
    case KitchenState.sent:
      return const _Chip(text: 'Sent', color: Color(0xFFC98A0B));
    case null:
      return const _Chip(text: '—', color: Color(0xFF7A8699));
    default:
      return _Chip(text: l.kitchenState!.customerLabel, color: tone.seed);
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.text, required this.color});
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

// ── Hold a course ────────────────────────────────────────────────────────────

class _HoldSheet extends ConsumerStatefulWidget {
  const _HoldSheet({required this.tabId, required this.tone});
  final String tabId;
  final WorkTone tone;

  @override
  ConsumerState<_HoldSheet> createState() => _HoldSheetState();
}

class _HoldSheetState extends ConsumerState<_HoldSheet> {
  String? _lineId;
  String _reason = 'Guest wants it with mains';
  bool _busy = false;
  String? _problem;

  static const _reasons = [
    'Guest wants it with mains',
    'Guest is not ready',
    'Waiting for the rest of the party',
  ];

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final t = ref
        .watch(floorControllerProvider)
        .valueOrNull
        ?.byTab(widget.tabId);
    final lines = (t?.lines ?? const <FloorLine>[])
        .where(
          (l) =>
              !l.isCourseHeld &&
              !l.isHoldAsked &&
              l.kitchenState != KitchenState.ready &&
              l.kitchenState != KitchenState.served,
        )
        .toList();
    return _sheetFrame(
      context,
      ref,
      children: [
        Text(
          'Ticket · ${t?.title ?? 'Table'}',
          style: TextStyle(color: widget.tone.seed, fontSize: 13),
        ),
        Text(
          'Hold a course',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 24,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 12),
        for (final l in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: _lineId == l.tabItemId
                  ? widget.tone.seed.withValues(alpha: 0.14)
                  : colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: _lineId == l.tabItemId
                      ? widget.tone.seed
                      : colors.border,
                  width: _lineId == l.tabItemId ? 2 : 1,
                ),
              ),
              child: InkWell(
                key: ValueKey('hold-pick-${l.tabItemId}'),
                borderRadius: BorderRadius.circular(16),
                onTap: () => setState(() => _lineId = l.tabItemId),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          l.name,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      _lineChip(l, widget.tone),
                    ],
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 4),
        Text(
          'Reason',
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final r in _reasons)
              ChoiceChip(
                key: ValueKey('hold-reason-$r'),
                label: Text(r),
                selected: _reason == r,
                onSelected: (_) => setState(() => _reason = r),
              ),
          ],
        ),
        if (_problem != null) ...[
          const SizedBox(height: 10),
          WorkNote(
            kind: WorkNoteKind.warning,
            icon: HugeIconsStroke.alert02,
            text: _problem!,
          ),
        ],
        const SizedBox(height: 14),
        WorkButton(
          key: const ValueKey('hold-send'),
          label: 'Send hold to the kitchen',
          tone: widget.tone,
          onTap: (_lineId == null || _busy) ? null : _send,
        ),
        const SizedBox(height: 6),
        Text(
          'The dish only shows as held after the kitchen confirms it.',
          style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
        ),
      ],
    );
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final t = await ref
          .read(floorServiceProvider)
          .holdCourse(widget.tabId, _lineId!, reason: _reason);
      ref.read(floorControllerProvider.notifier).applyTable(t);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _problem = floorErrorText(e);
          _busy = false;
        });
      }
    }
  }
}

// ── Bill ─────────────────────────────────────────────────────────────────────

class _BillSheet extends ConsumerWidget {
  const _BillSheet({required this.tabId, required this.tone});
  final String tabId;
  final WorkTone tone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final t = ref.watch(floorControllerProvider).valueOrNull?.byTab(tabId);
    return _sheetFrame(
      context,
      ref,
      children: [
        Text(
          'Bill · ${t?.title ?? 'Table'}',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 24,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 12),
        for (final l in t?.lines ?? const <FloorLine>[])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${l.name}${l.quantity > 1 ? ' ×${l.quantity}' : ''}',
                    style: TextStyle(color: colors.textPrimary, fontSize: 15),
                  ),
                ),
                Text(
                  _ghs(l.lineTotalGhs),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        Divider(color: colors.border),
        Row(
          children: [
            Expanded(
              child: Text(
                'Total',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                ),
              ),
            ),
            Text(
              _ghs(t?.totalGhs),
              key: const ValueKey('bill-total'),
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: 17,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        WorkNote(
          kind: WorkNoteKind.info,
          icon: HugeIconsStroke.invoice01,
          text: t?.billRequested == true
              ? 'The guest asked for the bill. The table closes when the server confirms payment.'
              : 'The guest pays the restaurant directly. The table closes when the server confirms payment.',
        ),
      ],
    );
  }
}

// ── Seat a party ─────────────────────────────────────────────────────────────

class _SeatSheet extends ConsumerStatefulWidget {
  const _SeatSheet({required this.free, required this.tone});
  final FloorFreeTable free;
  final WorkTone tone;

  @override
  ConsumerState<_SeatSheet> createState() => _SeatSheetState();
}

class _SeatSheetState extends ConsumerState<_SeatSheet> {
  int _guests = 2;
  final _name = TextEditingController();
  bool _busy = false;
  String? _problem;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final seats = widget.free.seats;
    return _sheetFrame(
      context,
      ref,
      children: [
        Text(
          'Seat a party',
          style: TextStyle(color: widget.tone.seed, fontSize: 13),
        ),
        Text(
          widget.free.label,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 24,
            fontWeight: FontWeight.w800,
          ),
        ),
        if (seats != null)
          Text(
            'Seats $seats',
            style: TextStyle(color: colors.textSecondary, fontSize: 13.5),
          ),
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
              onPressed: _guests < 20 ? () => setState(() => _guests++) : null,
              icon: const Icon(HugeIconsStroke.addCircle),
              iconSize: 32,
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Name for the table (optional)',
            border: OutlineInputBorder(),
          ),
        ),
        if (_problem != null) ...[
          const SizedBox(height: 10),
          WorkNote(
            kind: WorkNoteKind.warning,
            icon: HugeIconsStroke.alert02,
            text: _problem!,
          ),
        ],
        const SizedBox(height: 14),
        WorkButton(
          key: const ValueKey('seat-confirm'),
          label: _busy ? 'Seating...' : 'Seat party',
          tone: widget.tone,
          icon: HugeIconsStroke.userMultiple,
          onTap: _busy ? null : _seat,
        ),
      ],
    );
  }

  Future<void> _seat() async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final t = await ref
          .read(floorServiceProvider)
          .seat(
            tableId: widget.free.id,
            guestLabel: _name.text,
            guestCount: _guests,
          );
      ref.read(floorControllerProvider.notifier).applyTable(t);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _problem = floorErrorText(e);
          _busy = false;
        });
      }
    }
  }
}
