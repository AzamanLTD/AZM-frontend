// lib/screens/worker/floor/waiter_floor_screen.dart
// =============================================================================
// THE FLOOR — the waiter's phone (Work space, restaurant.floor.serve).
//
// Two tones like Home. The top panel (white / black by mode) says what needs
// the waiter right now: dishes ready on the pass for their tables, dishes
// waiting for their confirmation, and seats guests. The floor below (the card
// colour) lists their tables first, then the tables nobody has taken (one tap
// takes it), then the other waiters' tables. A table card's one button is
// the next thing to do there: Serve when dishes are ready, Confirm when
// dishes wait, Take when it is nobody's.
//
// The kitchen buzzes the waiter (waiter_pass_ready) with "T4: Jollof x2
// ready": the floor shows it at the top and taps open that table.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/floor_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/worker/floor/floor_controller.dart';
import 'package:azaman/screens/worker/floor/floor_widgets.dart';
import 'package:azaman/screens/worker/floor/waiter_table_screen.dart';
import 'package:azaman/services/floor_service.dart';
import 'package:azaman/work/eat/floor_handovers.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/marketplace/dining_tide.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_loading.dart';

class WaiterFloorScreen extends ConsumerStatefulWidget {
  const WaiterFloorScreen({super.key, this.businessName, this.clock});

  final String? businessName;

  /// For tests: the time the floor counts minutes from.
  final DateTime Function()? clock;

  @override
  ConsumerState<WaiterFloorScreen> createState() => _WaiterFloorScreenState();
}

class _WaiterFloorScreenState extends ConsumerState<WaiterFloorScreen> {
  StreamSubscription<FloorBuzz>? _buzzSub;
  FloorBuzz? _buzz;
  Timer? _buzzTimer;
  final Set<String> _busy = {};

  FloorController? _bound;

  void _bindFloor(FloorController controller) {
    if (identical(controller, _bound)) return;
    _buzzSub?.cancel();
    _buzzTimer?.cancel();
    _buzz = null;
    _busy.clear();
    _bound = controller;
    _buzzSub = controller.buzzes.listen((buzz) {
      if (mounted &&
          identical(controller, _bound) &&
          identical(controller, ref.read(floorControllerProvider.notifier))) {
        _onBuzz(buzz);
      }
    });
  }

  @override
  void dispose() {
    _buzzSub?.cancel();
    _buzzTimer?.cancel();
    super.dispose();
  }

  void _onBuzz(FloorBuzz buzz) {
    if (!mounted) return;
    AzamanHaptics.warn();
    setState(() => _buzz = buzz);
    _buzzTimer?.cancel();
    _buzzTimer = Timer(const Duration(seconds: 8), () {
      if (mounted) setState(() => _buzz = null);
    });
  }

  Future<void> _act(String tabId, Future<FloorTable> Function() action) async {
    final controller = ref.read(floorControllerProvider.notifier);
    if (!identical(controller, _bound)) return;
    bool current() =>
        mounted &&
        identical(controller, ref.read(floorControllerProvider.notifier));
    setState(() => _busy.add(tabId));
    try {
      final table = await action();
      if (!current()) return;
      controller.applyTable(table);
      AzamanHaptics.success();
    } catch (e) {
      if (!mounted || !current()) return;
      ScaffoldMessenger.of(context).showSnackBar(azMessage(floorErrorText(e)));
      unawaited(ref.read(floorControllerProvider.notifier).refresh());
    } finally {
      if (current()) setState(() => _busy.remove(tabId));
    }
  }

  void _open(FloorTable table) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            WaiterTableScreen(tabId: table.tabId, clock: widget.clock),
      ),
    );
  }

  Future<void> _seat(FloorSnapshot snap) async {
    final table = await showSeatGuestsSheet(context, ref, snap.freeTables);
    if (table == null || !mounted) return;
    ref.read(floorControllerProvider.notifier).applyTable(table);
    _open(table);
  }

  ({String label, VoidCallback onTap})? _quick(FloorTable t) {
    final svc = ref.read(floorServiceProvider);
    if (t.nobodys) {
      return (
        label: 'Take',
        onTap: () => _act(t.tabId, () => svc.claim(t.tabId)),
      );
    }
    if (!t.mine) return null;
    if (t.readyItems.isNotEmpty) {
      return (
        label: 'Serve',
        onTap: () => _act(t.tabId, () => svc.serve(t.tabId)),
      );
    }
    if (t.awaitingTickets > 0) {
      return (
        label: 'Confirm',
        onTap: () => _act(t.tabId, () => svc.confirm(t.tabId)),
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final tone = AzTwoTone.of(theme);
    final panel = homePanelColors(theme);
    final lower = homeLowerColors(theme);
    final floor = ref.watch(floorControllerProvider);
    _bindFloor(ref.watch(floorControllerProvider.notifier));
    if (_buzz != null &&
        floor.valueOrNull?.byTab(_buzz!.tabId!)?.mine != true) {
      _buzzTimer?.cancel();
      _buzz = null;
    }
    final now = (widget.clock ?? DateTime.now)();

    return Scaffold(
      key: const Key('waiter-floor'),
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
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Floor',
              style: TextStyle(
                color: panel.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (widget.businessName != null)
              Text(
                widget.businessName!,
                style: TextStyle(
                  color: panel.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
      ),
      body: floor.when(
        loading: () => AzLoadingRows(ink: lower.textPrimary),
        error: (e, _) => _Problem(
          colors: lower,
          text: floorErrorText(e),
          onRetry: () => ref.read(floorControllerProvider.notifier).refresh(),
        ),
        data: (snap) => Column(
          children: [
            diningHeader(
              tone,
              _Summary(
                snap: snap,
                colors: panel,
                buzz: _buzz,
                onBuzz: _buzz?.tabId == null
                    ? null
                    : () {
                        final t = snap.byTab(_buzz!.tabId!);
                        setState(() => _buzz = null);
                        if (t != null) _open(t);
                      },
                onSeat: () => _seat(snap),
              ),
            ),
            Expanded(
              child: diningBody(
                tone,
                RefreshIndicator(
                  onRefresh: () =>
                      ref.read(floorControllerProvider.notifier).refresh(),
                  child: _tables(snap, lower, now),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tables(FloorSnapshot snap, AzamanColors c, DateTime now) {
    Widget card(FloorTable t) {
      final quick = _quick(t);
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: FloorTableCard(
          table: t,
          colors: c,
          now: now,
          onOpen: () => _open(t),
          quickLabel: quick?.label,
          onQuick: quick?.onTap,
          busy: _busy.contains(t.tabId),
        ),
      );
    }

    Widget heading(String text, {String? trailing}) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (trailing != null)
            Text(
              trailing,
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
    );

    final mine = snap.mine;
    final nobodys = snap.unassigned;
    final others = snap.others;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 32),
      children: [
        const FloorHandovers(),
        heading('My tables', trailing: mine.isEmpty ? null : '${mine.length}'),
        if (mine.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text(
              nobodys.isEmpty
                  ? 'No tables yet. Seat guests to start one.'
                  : 'No tables yet. Take one below, or seat guests.',
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ...mine.map(card),
        if (nobodys.isNotEmpty) ...[
          heading('Nobody\'s tables', trailing: '${nobodys.length}'),
          ...nobodys.map(card),
        ],
        if (others.isNotEmpty) ...[
          heading('Other waiters', trailing: '${others.length}'),
          ...others.map(card),
        ],
      ],
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.snap,
    required this.colors,
    required this.onSeat,
    this.buzz,
    this.onBuzz,
  });

  final FloorSnapshot snap;
  final AzamanColors colors;
  final VoidCallback onSeat;
  final FloorBuzz? buzz;
  final VoidCallback? onBuzz;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    Widget stat(
      String key,
      String value,
      String label,
      Color tone,
      IconData icon,
    ) => Expanded(
      child: Container(
        key: ValueKey(key),
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        decoration: BoxDecoration(
          color: c.softSurface,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: value == '0' ? c.textTertiary : tone),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      height: 1.0,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      height: 1.15,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
      child: Column(
        children: [
          if (buzz != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: buzz!.event == 'waiter_pass_ready'
                    ? c.success
                    : c.warning,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  key: const ValueKey('floor-buzz'),
                  borderRadius: BorderRadius.circular(16),
                  onTap: onBuzz,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          switch (buzz!.event) {
                            'waiter_pass_ready' => HugeIconsStroke.dish01,
                            'waiter_bill_asked' => HugeIconsStroke.invoice03,
                            _ => HugeIconsStroke.timer02,
                          },
                          color: Colors.white,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            buzz!.text,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (onBuzz != null)
                          const Icon(
                            HugeIconsStroke.arrowRight01,
                            color: Colors.white,
                            size: 18,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Row(
            children: [
              stat(
                'floor-ready',
                '${snap.readyForMe}',
                'Ready to serve',
                c.success,
                HugeIconsStroke.dish01,
              ),
              const SizedBox(width: 8),
              stat(
                'floor-to-confirm',
                '${snap.toConfirmForMe}',
                'To confirm',
                c.warning,
                HugeIconsStroke.timer02,
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const ValueKey('floor-seat'),
              onPressed: onSeat,
              style: FilledButton.styleFrom(
                backgroundColor: c.textPrimary,
                foregroundColor: c.surface,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              icon: const Icon(HugeIconsStroke.diningTable, size: 19),
              label: Text(
                snap.freeTables.isEmpty
                    ? 'Seat guests'
                    : 'Seat guests · ${snap.freeTables.length} free',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Problem extends StatelessWidget {
  const _Problem({
    required this.colors,
    required this.text,
    required this.onRetry,
  });
  final AzamanColors colors;
  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              HugeIconsStroke.alert02,
              color: colors.textSecondary,
              size: 34,
            ),
            const SizedBox(height: 10),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 14),
            OutlinedButton(
              key: const ValueKey('floor-retry'),
              onPressed: onRetry,
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}
