// lib/screens/worker/floor/waiter_table_screen.dart
// =============================================================================
// ONE TABLE on the waiter's phone.
//
// Top panel: the table, its guests, who looks after it and the running cedi
// total (or "Amount unknown" for a tab the server cannot total in cedis).
// Below, in the order a waiter works: what is ready on the pass (tick each
// dish served, or all), what waits for their confirmation (confirm or
// decline each ticket, or all at once), then everything ordered with where it
// is in the kitchen. The bar at the bottom adds dishes and takes, gives back
// or gives the table to someone else.
//
// Every change waits for the server's answer and shows the table it sent.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/floor_models.dart';
import 'package:azaman/models/kitchen_state.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/worker/floor/floor_controller.dart';
import 'package:azaman/screens/worker/floor/floor_widgets.dart';
import 'package:azaman/services/floor_service.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/marketplace/dining_tide.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_loading.dart';

class WaiterTableScreen extends ConsumerStatefulWidget {
  const WaiterTableScreen({super.key, required this.tabId, this.clock});

  final String tabId;
  final DateTime Function()? clock;

  @override
  ConsumerState<WaiterTableScreen> createState() => _WaiterTableScreenState();
}

class _WaiterTableScreenState extends ConsumerState<WaiterTableScreen> {
  FloorTable? _table;
  Object? _error;
  String? _busy;
  late final FloorController _floor;
  bool _expired = false;
  int _revision = 0;

  bool get _active =>
      mounted &&
      !_expired &&
      identical(_floor, ref.read(floorControllerProvider.notifier));

  void _expire() {
    if (!mounted || _expired) return;
    setState(() {
      _expired = true;
      _table = null;
    });
  }

  @override
  void initState() {
    super.initState();
    _floor = ref.read(floorControllerProvider.notifier);
    final initial = ref.read(floorControllerProvider);
    _expired = floorAccessDenied(initial.error);
    _table = initial.valueOrNull?.byTab(widget.tabId);
    unawaited(_load());
  }

  Future<void> _load() async {
    if (!_active) return;
    final revision = ++_revision;
    try {
      final t = await ref.read(floorServiceProvider).table(widget.tabId);
      if (_active && revision == _revision) {
        setState(() {
          _table = t;
          _error = null;
        });
      }
    } catch (e) {
      if (!mounted || !_active) return;
      if (floorAccessDenied(e)) {
        _expire();
      } else if (revision == _revision) {
        setState(() => _error = e);
      }
    }
  }

  Future<void> _act(String what, Future<FloorTable> Function() action) async {
    if (!_active || _busy != null) return;
    _revision++;
    setState(() => _busy = what);
    try {
      final t = await action();
      if (!_active) return;
      setState(() => _table = t);
      _floor.applyTable(t);
      AzamanHaptics.success();
    } catch (e) {
      if (!mounted || !_active) return;
      if (floorAccessDenied(e)) {
        _expire();
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(azMessage(floorErrorText(e)));
      unawaited(_load());
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _addDishes(FloorTable t) async {
    final updated = await showAddDishesSheet(context, ref, t);
    if (!_active) return;
    if (updated != null) {
      setState(() => _table = updated);
      _floor.applyTable(updated);
    } else {
      unawaited(_load());
    }
  }

  Future<void> _assign(FloorTable t, List<FloorWaiter> waiters) async {
    final chosen = await showAssignSheet(context, ref, waiters, table: t);
    if (chosen == null || !_active) return;
    final svc = ref.read(floorServiceProvider);
    await _act(
      'assign',
      () => svc.assign(
        t.tabId,
        chosen == -1 ? null : chosen,
        expectedWaiterUserId: t.waiter?.id,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Live: the floor controller re-reads on kitchen events; follow it.
    ref.listen(floorControllerProvider.notifier, (_, next) {
      if (!identical(next, _floor)) _expire();
    });
    ref.listen(floorControllerProvider, (_, next) {
      if (_expired) return;
      final fresh = next.valueOrNull?.byTab(widget.tabId);
      if (floorAccessDenied(next.error) ||
          (next.hasValue && fresh == null && _table != null)) {
        _expire();
        return;
      }
      if (fresh != null && _busy == null && mounted) {
        _revision++;
        setState(() => _table = fresh);
      }
    });
    final snap = ref.watch(floorControllerProvider).valueOrNull;
    final theme = ref.watch(themeProvider);
    final tone = AzTwoTone.of(theme);
    final panel = homePanelColors(theme);
    final lower = homeLowerColors(theme);
    final t = _expired ? null : _table;
    final now = (widget.clock ?? DateTime.now)();

    return Scaffold(
      key: const Key('waiter-table'),
      backgroundColor: tone.lowerFill,
      appBar: AppBar(
        backgroundColor: tone.upperFill,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          tooltip: 'Back',
          icon: Icon(HugeIconsStroke.arrowLeft01, color: panel.textPrimary),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(
          t?.title ?? 'Table',
          style: TextStyle(
            color: panel.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      body: t == null
          ? Center(
              child: !_expired && _error == null
                  ? AzTurning(size: 28, color: lower.textPrimary)
                  : Padding(
                      padding: const EdgeInsets.all(28),
                      child: Text(
                        _expired
                            ? 'Table access changed. Return to the floor.'
                            : floorErrorText(_error!),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: lower.textPrimary),
                      ),
                    ),
            )
          : Column(
              children: [
                diningHeader(tone, _header(t, panel, now)),
                Expanded(
                  child: diningBody(
                    tone,
                    RefreshIndicator(onRefresh: _load, child: _body(t, lower)),
                  ),
                ),
                _bar(t, snap, panel, tone.upperFill),
              ],
            ),
    );
  }

  Widget _header(FloorTable t, AzamanColors c, DateTime now) {
    final who = t.walkIn
        ? 'Walk-in${t.guestLabel == null ? '' : ' · ${t.guestLabel}'}'
        : t.guestCount <= 1
        ? (t.customerName ?? '1 guest')
        : '${t.customerName ?? 'Host'} + ${t.guestCount - 1}';
    final guest = Row(
      children: [
        FloorTableMark(label: t.badge, colors: c, size: 58),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                who,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                [
                  floorSince(t.openedAt, now),
                  t.mine
                      ? 'Your table'
                      : t.waiter == null
                      ? 'Nobody\'s table'
                      : t.waiter!.name,
                ].where((s) => s.isNotEmpty).join(' · '),
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
    final total = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          t.totalGhs == null ? 'Amount unknown' : 'GH₵ ${t.totalGhs}',
          key: const ValueKey('table-total'),
          style: TextStyle(
            color: c.textPrimary,
            fontSize: t.totalGhs == null ? 13 : 19,
            fontWeight: FontWeight.w900,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (t.billRequested)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: FloorChip(
              text: 'Asked for the bill',
              color: c.danger,
              colors: c,
            ),
          ),
      ],
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 18),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Keep a readable column for the guest when the total or bill
          // status takes most of the width at a larger system text size.
          final stacked =
              constraints.maxWidth < 320 ||
              MediaQuery.textScalerOf(context).scale(15) > 18 ||
              (t.totalGhs?.toString().length ?? 0) > 10;
          if (stacked) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [guest, const SizedBox(height: 8), total],
            );
          }
          return Row(
            children: [
              Expanded(child: guest),
              const SizedBox(width: 8),
              total,
            ],
          );
        },
      ),
    );
  }

  Widget _detailsWithActions(Widget details, List<Widget> actions) =>
      LayoutBuilder(
        builder: (context, constraints) {
          if (actions.isEmpty) return details;
          if (constraints.maxWidth < 290 ||
              MediaQuery.textScalerOf(context).scale(14) > 17) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                details,
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: actions),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: details),
              ...actions,
            ],
          );
        },
      );

  Widget _section(
    AzamanColors c,
    String title, {
    Widget? action,
    required List<Widget> children,
    Key? key,
  }) => Container(
    key: key,
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
    decoration: BoxDecoration(
      color: c.card,
      borderRadius: BorderRadius.circular(22),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _detailsWithActions(
          Text(
            title,
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
          [?action],
        ),
        const SizedBox(height: 6),
        ...children,
      ],
    ),
  );

  Widget _pill(
    AzamanColors c,
    String label,
    VoidCallback? onTap, {
    Key? key,
    bool strong = true,
    bool busy = false,
  }) => FilledButton(
    key: key,
    onPressed: busy ? null : onTap,
    style: FilledButton.styleFrom(
      backgroundColor: strong ? c.textPrimary : c.softSurface,
      foregroundColor: strong ? c.surface : c.textPrimary,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      minimumSize: const Size(0, 36),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    child: busy
        ? AzTurning(size: 14, color: strong ? c.surface : c.textPrimary)
        : Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
          ),
  );

  Widget _body(FloorTable t, AzamanColors c) {
    final svc = ref.read(floorServiceProvider);
    final waiting = t.tickets.where((k) => k.awaitingConfirmation).toList();
    final ordered = t.lines
        .where((l) => l.kitchenState != KitchenState.awaitingConfirmation)
        .toList();
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        if (t.readyItems.isNotEmpty)
          _section(
            c,
            'Ready on the pass',
            key: const ValueKey('table-ready'),
            action: t.mine || t.nobodys
                ? _pill(
                    c,
                    'Serve all',
                    () => _act('serve-all', () => svc.serve(t.tabId)),
                    key: const ValueKey('serve-all'),
                    busy: _busy == 'serve-all',
                  )
                : null,
            children: [
              for (final r in t.readyItems)
                _row(
                  c,
                  '${r.name} ×${r.quantity}',
                  dot: c.success,
                  trailing: IconButton(
                    key: ValueKey('serve-${r.itemId}'),
                    tooltip: 'Served',
                    onPressed: _busy != null
                        ? null
                        : () => _act(
                            'serve-${r.itemId}',
                            () => svc.serve(t.tabId, items: [r]),
                          ),
                    icon: Icon(
                      HugeIconsStroke.checkmarkCircle02,
                      color: c.success,
                    ),
                  ),
                ),
            ],
          ),
        if (waiting.isNotEmpty)
          _section(
            c,
            'Waiting for you',
            key: const ValueKey('table-waiting'),
            action: _pill(
              c,
              'Confirm all',
              () => _act('confirm-all', () => svc.confirm(t.tabId)),
              key: const ValueKey('confirm-all'),
              busy: _busy == 'confirm-all',
            ),
            children: [
              for (final k in waiting)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: _detailsWithActions(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final i in k.items)
                          Text(
                            '${i.name} ×${i.quantity}',
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        if (k.station != null)
                          Text(
                            k.station!.toLowerCase(),
                            style: TextStyle(
                              color: c.textTertiary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                    [
                      TextButton(
                        key: ValueKey('decline-${k.id}'),
                        onPressed: _busy != null
                            ? null
                            : () => _act(
                                'decline-${k.id}',
                                () => svc.decline(t.tabId, k.id),
                              ),
                        child: Text(
                          'Decline',
                          style: TextStyle(
                            color: c.danger,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      _pill(
                        c,
                        'Confirm',
                        () => _act(
                          'confirm-${k.id}',
                          () => svc.confirm(t.tabId, orderIds: [k.id]),
                        ),
                        key: ValueKey('confirm-${k.id}'),
                        strong: false,
                        busy: _busy == 'confirm-${k.id}',
                      ),
                    ],
                  ),
                ),
            ],
          ),
        _section(
          c,
          'Ordered',
          key: const ValueKey('table-ordered'),
          children: [
            if (ordered.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  t.lines.isEmpty
                      ? 'Nothing yet. Add the table\'s order below.'
                      : 'Nothing has gone to the kitchen yet.',
                  style: TextStyle(color: c.textSecondary, fontSize: 13),
                ),
              ),
            for (final l in ordered)
              _row(
                c,
                '${l.name} ×${l.quantity}',
                sub: switch (l.estimatedReadyAt) {
                  final time? => FloorEstimateText(
                    readyBy: time,
                    clock: widget.clock,
                    prefix: floorStateLabel(l.kitchenState),
                  ),
                  null => Text(floorStateLabel(l.kitchenState)),
                },
                dot: floorToneColor(c, l.kitchenState?.tone),
                amount: l.lineTotalGhs == null ? null : 'GH₵ ${l.lineTotalGhs}',
              ),
          ],
        ),
      ],
    );
  }

  Widget _row(
    AzamanColors c,
    String text, {
    Widget? sub,
    required Color dot,
    Widget? trailing,
    String? amount,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                text,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (sub != null)
                DefaultTextStyle.merge(
                  style: TextStyle(
                    color: c.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  child: sub,
                ),
            ],
          ),
        ),
        if (amount != null)
          Text(
            amount,
            style: TextStyle(
              color: c.textSecondary,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ?trailing,
      ],
    ),
  );

  Widget _bar(FloorTable t, FloorSnapshot? snap, AzamanColors c, Color fill) {
    final svc = ref.read(floorServiceProvider);
    final canAssign =
        snap?.canAssign == true && (snap?.waiters.isNotEmpty ?? false);
    final open = t.status == 'OPEN';
    Widget side(String label, IconData icon, VoidCallback? onTap, Key key) =>
        Expanded(
          child: OutlinedButton.icon(
            key: key,
            onPressed: _busy != null ? null : onTap,
            style: OutlinedButton.styleFrom(
              foregroundColor: c.textPrimary,
              backgroundColor: c.softSurface,
              side: BorderSide.none,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: Icon(icon, size: 17),
            label: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (open && (t.mine || t.nobodys || canAssign))
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const ValueKey('table-add-dishes'),
                  onPressed: _busy != null ? null : () => _addDishes(t),
                  style: FilledButton.styleFrom(
                    backgroundColor: c.textPrimary,
                    foregroundColor: c.surface,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  icon: const Icon(HugeIconsStroke.menuRestaurant, size: 19),
                  label: const Text(
                    'Add dishes',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                if (t.nobodys)
                  side(
                    'Take this table',
                    HugeIconsStroke.userAdd01,
                    () => _act('claim', () => svc.claim(t.tabId)),
                    const ValueKey('table-claim'),
                  )
                else if (t.mine)
                  side(
                    'Give back',
                    HugeIconsStroke.userRemove01,
                    () => _act('release', () => svc.release(t.tabId)),
                    const ValueKey('table-release'),
                  ),
                if (canAssign) ...[
                  if (t.nobodys || t.mine) const SizedBox(width: 8),
                  side(
                    'Give to…',
                    HugeIconsStroke.userSwitch,
                    () => _assign(t, snap!.waiters),
                    const ValueKey('table-assign'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
