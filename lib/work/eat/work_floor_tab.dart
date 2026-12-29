// lib/work/eat/work_floor_tab.dart
// =============================================================================
// FLOOR (Work mode, Eat): the waiter's table map and the table sheet. Approved
// mock: 01-eat.png, screens 2 to 4.
//
// Benchmarks: Toast Go (a table map with a colour per state, the big verbs in
// a bottom sheet) and Square for Restaurants (floor plan view).
//
// Every state on this screen is read from the floor the server sent
// (GET /dine-in/floor); the screen never draws a state it was not told. What a
// tap on a table can do is in floor_sheets.dart.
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
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/floor_service.dart';
import 'package:azaman/work/eat/floor_handovers.dart';
import 'package:azaman/work/eat/floor_sheets.dart';
import 'package:azaman/work/eat/service_place.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/az_squircle.dart';

enum FloorCell { serveNow, newOrder, cooking, held, bill, seated, free, other }

/// What a table tile says, worked out from the floor the server sent.
FloorCell floorCellOf(FloorTable t) {
  if (!t.mine && t.waiter != null) return FloorCell.other;
  if (t.readyCount > 0) return FloorCell.serveNow;
  if (t.awaitingTickets > 0) return FloorCell.newOrder;
  if (t.lines.any((l) => l.isCourseHeld)) return FloorCell.held;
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
    case FloorCell.newOrder:
      return 'New order';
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

/// The colour of a table's state, on its tile and on its sheet.
Color floorCellInk(FloorCell c, WorkTone tone) => switch (c) {
  FloorCell.serveNow => const Color(0xFF1E8E5A),
  FloorCell.newOrder => const Color(0xFFC0532B),
  FloorCell.cooking || FloorCell.bill => const Color(0xFFC98A0B),
  FloorCell.held => const Color(0xFF6B4FD8),
  _ => tone.seed,
};

class WorkFloorTab extends ConsumerStatefulWidget {
  const WorkFloorTab({
    super.key,
    required this.tone,
    this.access,
    this.refreshEvery,
  });
  final WorkTone tone;

  /// What they may do besides waiting: take money, call a table clean. Null
  /// shows none of it.
  final StaffAccess? access;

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
    // The kitchen marks dishes ready on its own clock.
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
        final branch = ref.watch(serviceBranchProvider);
        if (branch != null &&
            snap.branches.isNotEmpty &&
            !snap.branches.any((b) => b.id == branch)) {
          // The branch they kept is closed now.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) ref.read(serviceBranchProvider.notifier).choose(null);
          });
        }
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
            const FloorHandovers(),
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
            if (snap.branches.length > 1) ...[
              ServiceBranchPill(branches: snap.branches),
              const SizedBox(height: 12),
            ],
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
                    mayOpen: c.table == null || _mayOpen(snap, c.table!),
                    onTap: () => _open(c, tier),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Your tables are outlined.',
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

  /// Their own, nobody's, or any table for whoever hands them out.
  static bool _mayOpen(FloorSnapshot snap, FloorTable t) =>
      t.mine || t.waiter == null || snap.canAssign;

  void _open(_Cell c, AzTier tier) {
    final t = c.table;
    final snap = ref.read(floorControllerProvider).valueOrNull;
    if (t != null && (snap == null || !_mayOpen(snap, t))) return;
    showFloorSheet<void>(
      context,
      duration: serviceDuration(tier),
      child: t == null
          ? FloorSeatSheet(
              free: c.free!,
              tone: widget.tone,
              mayClean: widget.access?.can('restaurant.tables.manage') ?? false,
            )
          : FloorTableSheet(
              tabId: t.tabId,
              tone: widget.tone,
              access: widget.access,
            ),
    );
  }
}

class _TableTile extends ConsumerWidget {
  const _TableTile({
    super.key,
    required this.duration,
    required this.cell,
    required this.tone,
    required this.mayOpen,
    required this.onTap,
  });
  final Duration duration;
  final _Cell cell;
  final WorkTone tone;
  final bool mayOpen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final t = cell.table;
    final state = t == null ? FloorCell.free : floorCellOf(t);
    final Color fill;
    final Color ink;
    switch (state) {
      case FloorCell.free:
        fill = colors.surface;
        ink = colors.textSecondary;
      case FloorCell.other:
        fill = colors.surface.withValues(alpha: 0.5);
        ink = colors.textSecondary.withValues(alpha: 0.7);
      case FloorCell.seated:
        ink = floorCellInk(state, tone);
        fill = ink.withValues(alpha: 0.12);
      case FloorCell.held:
        ink = floorCellInk(state, tone);
        fill = ink.withValues(alpha: 0.16);
      default:
        ink = floorCellInk(state, tone);
        fill = ink.withValues(alpha: 0.18);
    }
    final mine = t?.mine ?? false;
    final num = cell.label.replaceFirst(
      RegExp(r'^table\s+', caseSensitive: false),
      '',
    );
    final caption = t != null
        ? floorCellText(t, state)
        : cell.free!.needsCleaning
        ? 'Needs cleaning'
        : 'Free';
    final other = state == FloorCell.other;
    return Semantics(
      label: '${cell.label}, $caption',
      button: mayOpen,
      enabled: mayOpen,
      excludeSemantics: true,
      onTap: mayOpen ? onTap : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: mayOpen ? onTap : null,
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
