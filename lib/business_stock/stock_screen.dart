// lib/business_stock/stock_screen.dart
// =============================================================================
// STOCK: what is running low, what is on its way, and counting the shelves.
//
// Something running low is one tap from being ordered. What came is put on the
// shelf from its order. Whoever may only look sees the same page without the
// buttons.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_goods/goods_data.dart' show goodsProvider;
import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/business_stock/count_screen.dart';
import 'package:azaman/business_stock/order_screen.dart';
import 'package:azaman/business_stock/order_steps.dart';
import 'package:azaman/business_stock/stock_data.dart';
import 'package:azaman/business_stock/suppliers_screen.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/services/api_client.dart' show ApiClient, ApiException;
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// "1 good", "3 goods".
String manyOf(int n, String one) => n == 1 ? '1 $one' : '$n ${one}s';

/// The day an order is expected, in words: late ones say so.
String? expectedWords(GoodsOrder o, DateTime now) {
  final day = o.expected;
  if (day == null) return null;
  final today = DateTime.utc(
    now.toUtc().year,
    now.toUtc().month,
    now.toUtc().day,
  );
  final left = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(today).inDays;
  final said = DateFormat('EEE d MMM').format(day);
  return switch (left) {
    < 0 => 'Late: expected $said',
    0 => 'Expected today',
    1 => 'Expected tomorrow',
    _ => 'Expected $said',
  };
}

class StockScreen extends ConsumerStatefulWidget {
  const StockScreen({super.key, required this.businessId});

  final String businessId;

  @override
  ConsumerState<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends ConsumerState<StockScreen> {
  static const _few = 6;
  bool _allLow = false;
  bool _starting = false;
  GoodsOrders? _firstPage;
  final _requested = <String>[];

  String get _id => widget.businessId;

  Future<void> _refresh() async {
    _requested.clear();
    readStockAgain(ref, _id);
    ref.invalidate(suppliersProvider(_id));
    ref.invalidate(handsProvider(_id));
    try {
      await Future.wait([
        ref.read(lowGoodsProvider(_id).future),
        ref.read(goodsOrdersProvider(_id).future),
        ref.read(stockCountsProvider(_id).future),
      ]);
    } catch (_) {
      // The page says it.
    }
  }

  Future<void> _go(Widget page) async {
    await pushWithHorizontalTransition<Object?>(context, page);
    if (!mounted) return;
    readStockAgain(ref, _id);
    ref.invalidate(goodsProvider);
  }

  Future<void> _count(StockCount? open) async {
    if (_starting) return;
    var count = open;
    if (count == null) {
      setState(() => _starting = true);
      try {
        final api = ref.read(stockApiProvider(_id));
        count = await api.startCount();
        // Nothing to count is closed again, so it does not stay open for ever.
        if (count.lines.isEmpty) await api.putInPlace(count);
      } catch (e) {
        if (mounted) say(context, plainError(e), problem: true);
        return;
      } finally {
        if (mounted) setState(() => _starting = false);
      }
      if (!mounted) return;
      if (count.lines.isEmpty) {
        say(
          context,
          'You do not count any of your products yet. Open one under Products '
          'and say how many are left.',
          problem: true,
        );
        return;
      }
      ref.invalidate(stockCountsProvider(_id));
    }
    await _go(CountScreen(businessId: _id, countId: count.id));
  }

  @override
  Widget build(BuildContext context) {
    final low = ref.watch(lowGoodsProvider(_id));
    final orders = ref.watch(goodsOrdersProvider(_id));
    final counts = ref.watch(stockCountsProvider(_id));
    final first = orders.isLoading ? null : orders.asData?.value;
    if (!identical(first, _firstPage)) {
      _firstPage = first;
      _requested.clear();
    }

    // A cursor belongs to one exact first page. Never follow a continuation
    // without a tap or mix in rows from a prior refresh.
    final earlier = <GoodsOrder, String>{};
    final seen = {for (final order in first ?? const <GoodsOrder>[]) order.id};
    final visited = <String>{};
    var next = first?.olderOpenCursor;
    var loading = false;
    Object? problem;
    var denied = false;
    for (final cursor in _requested) {
      if (next != cursor || !visited.add(cursor)) {
        problem = const FormatException(
          'The order list changed. Refresh stock.',
        );
        break;
      }
      final read = ref.watch(olderOpenOrdersProvider((_id, cursor)));
      if (read.isLoading) {
        loading = true;
        break;
      }
      final page = read.asData?.value;
      if (page == null) {
        problem = read.error;
        denied =
            problem is ApiException &&
            ApiClient.sessionRefusedBy(problem.statusCode);
        break;
      }
      if (page.any((order) => !seen.add(order.id)) ||
          visited.contains(page.olderOpenCursor)) {
        problem = const FormatException(
          'The order list changed. Refresh stock.',
        );
        break;
      }
      for (final order in page) {
        earlier[order] = cursor;
      }
      next = page.olderOpenCursor;
    }

    final show = denied ? null : first;
    return SettingsPage(
      title: 'Stock',
      scrollKey: const PageStorageKey('business-stock'),
      onRefresh: _refresh,
      upper: (context, tone, look) => _upper(
        tone,
        look,
        denied ? null : low.asData?.value,
        show,
        earlier.length,
      ),
      lower: (context, tone, look) {
        final l = low.asData?.value, o = show, c = counts.asData?.value;
        if (l != null && o != null && c != null) {
          return _lists(
            tone,
            look,
            l,
            o,
            c,
            earlier,
            older: next == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (problem != null)
                          SettingsNote(plainError(problem), look: look),
                        SettingsButton(
                          key: const ValueKey('stock-older-open'),
                          look: look,
                          busy: loading,
                          label: problem == null
                              ? 'Show older open orders'
                              : 'Refresh orders',
                          onTap: loading
                              ? null
                              : problem != null
                              ? _refresh
                              : () {
                                  final cursor = next;
                                  if (cursor == null ||
                                      _requested.contains(cursor)) {
                                    return;
                                  }
                                  setState(() => _requested.add(cursor));
                                },
                        ),
                      ],
                    ),
                  ),
          );
        }
        final error = problem ?? low.error ?? orders.error ?? counts.error;
        final reading = low.isLoading || orders.isLoading || counts.isLoading;
        return error != null && !reading
            ? Padding(
                padding: const EdgeInsets.only(top: 16),
                child: SettingsProblem(
                  tone: tone,
                  text: plainError(error),
                  onRetry: _refresh,
                ),
              )
            : const Padding(
                padding: EdgeInsets.symmetric(vertical: 60),
                child: Center(child: AzTurning(size: 26)),
              );
      },
    );
  }

  Widget _upper(
    AzTwoTone tone,
    SettingsLook look,
    List<LowGood>? low,
    List<GoodsOrder>? orders,
    int added,
  ) {
    final coming = orders?.where((o) => o.state == OrderState.onTheWay).length;
    return Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            low == null
                ? '—'
                : low.isEmpty
                ? 'Enough of everything'
                : '${low.length} running low',
            key: const ValueKey('stock-low'),
            semanticsLabel: low == null ? 'Not known' : null,
            style: TextStyle(
              color: tone.upper.textPrimary,
              fontSize: 30,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          coming == null
              ? ' '
              : added > 0
              ? 'Also showing ${manyOf(added, 'older open order')}'
              : orders!.length >= 100
              ? 'Showing the latest 100 orders'
              : coming == 0
              ? 'Nothing is on its way'
              : '${manyOf(coming, 'order')} on the way',
          key: const ValueKey('stock-coming'),
          textAlign: TextAlign.center,
          style: TextStyle(color: look.upperQuietInk, fontSize: 14),
        ),
      ],
    );
  }

  Widget _lists(
    AzTwoTone tone,
    SettingsLook look,
    List<LowGood> low,
    GoodsOrders orders,
    List<StockCount> counts,
    Map<GoodsOrder, String> earlier, {
    required Widget? older,
  }) {
    final may =
        ref.watch(handsProvider(_id)).asData?.value.can('retail.manage') ??
        false;
    final now = ref.watch(azClockProvider)();
    final coming = [
      for (final o in orders)
        if (o.open) o,
      ...earlier.keys,
    ]..sort(_soonest);
    final active = counts.where((c) => c.open).toList();
    final open = active.firstOrNull;
    final shown = _allLow ? low : low.take(_few).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (may) ...[
          const SizedBox(height: 16),
          SettingsButton(
            key: const ValueKey('stock-order'),
            look: look,
            solid: true,
            icon: HugeIconsStroke.shoppingBasketAdd01,
            label: 'Order goods',
            onTap: () => _go(OrderSteps(businessId: _id)),
          ),
          const SizedBox(height: 10),
          if (active.length > 1) ...[
            SettingsGroupTitle('Open stock counts', look: look),
            SettingsCard(
              tone: tone,
              children: [
                for (final count in active)
                  SettingsRow(
                    key: ValueKey('stock-count-${count.id}'),
                    look: look,
                    icon: HugeIconsStroke.taskDaily01,
                    title: 'Count ${count.number}',
                    subtitle:
                        '${count.counted} of ${count.lines.length} counted',
                    onTap: () => _count(count),
                  ),
              ],
            ),
          ] else
            SettingsButton(
              key: const ValueKey('stock-count'),
              look: look,
              icon: HugeIconsStroke.taskDaily01,
              label: open == null
                  ? 'Count the shelves'
                  : 'Go on counting: ${open.counted} of ${open.lines.length}',
              busy: _starting,
              onTap: () => _count(open),
            ),
        ],
        if (coming.isNotEmpty) ...[
          SettingsGroupTitle(
            coming.any((o) => o.state == OrderState.draft)
                ? 'Open orders'
                : 'On the way',
            look: look,
          ),
          SettingsCard(
            tone: tone,
            children: [
              for (final o in coming)
                SettingsRow(
                  key: ValueKey('order-${o.id}'),
                  look: look,
                  icon: o.state == OrderState.draft
                      ? HugeIconsStroke.taskDaily01
                      : HugeIconsStroke.deliveryTruck01,
                  title: o.from,
                  subtitle: [
                    manyOf(o.lines.length, 'product'),
                    if (o.state == OrderState.draft)
                      'Draft'
                    else
                      ?expectedWords(o, now),
                  ].join(' · '),
                  value: cedis(o.total),
                  onTap: () {
                    final before = earlier[o];
                    if (before != null) {
                      ref.invalidate(handsProvider(_id));
                      ref.invalidate(olderOpenOrdersProvider((_id, before)));
                    }
                    _go(
                      GoodsOrderScreen(
                        businessId: _id,
                        orderId: o.id,
                        openBefore: before,
                      ),
                    );
                  },
                ),
            ],
          ),
        ],
        if (older != null) older,
        if (low.isNotEmpty) ...[
          SettingsGroupTitle('Running low', look: look),
          SettingsCard(
            tone: tone,
            children: [
              for (final g in shown)
                SettingsRow(
                  key: ValueKey('low-${g.id}'),
                  look: look,
                  icon: HugeIconsStroke.package,
                  title: g.name,
                  subtitle: _onItsWay(g, orders),
                  value: switch (g.left) {
                    null => '—',
                    0 => 'None left',
                    final left => '$left left',
                  },
                  onTap: may
                      ? () => _go(
                          OrderSteps(
                            businessId: _id,
                            first: (id: g.id, name: g.name, picture: g.picture),
                          ),
                        )
                      : null,
                ),
            ],
          ),
          if (shown.length < low.length)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: SettingsButton(
                key: const ValueKey('stock-all-low'),
                look: look,
                label: 'Show all ${low.length}',
                onTap: () => setState(() => _allLow = true),
              ),
            )
          else if (may)
            SettingsNote('Tap one to order more of it.', look: look),
        ],
        const SizedBox(height: 14),
        SettingsCard(
          tone: tone,
          children: [
            SettingsRow(
              key: const ValueKey('stock-suppliers'),
              look: look,
              icon: HugeIconsStroke.userMultiple,
              title: 'Who we buy from',
              onTap: () => _go(SuppliersScreen(businessId: _id)),
            ),
            if (orders.any((o) => !o.open))
              SettingsRow(
                key: const ValueKey('stock-before'),
                look: look,
                icon: HugeIconsStroke.clock01,
                title: 'Orders before',
                onTap: () => _go(PastOrdersScreen(businessId: _id)),
              ),
          ],
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  /// So nobody orders the same twice.
  static String? _onItsWay(LowGood g, GoodsOrders orders) {
    final (:incoming, :needed) = replenishment(g, orders);
    final details = [
      if ((g.reserved ?? 0) > 0) '${g.reserved} set aside',
      if (incoming == null)
        'Check older orders before reordering'
      else if (incoming > 0)
        '$incoming on the way',
      if (needed != null && needed > 0)
        '${manyOf(needed, 'unit')} to clear low stock',
    ];
    return details.isEmpty ? null : details.join(' · ');
  }

  /// An order without a day stands after those with one.
  static int _soonest(GoodsOrder a, GoodsOrder b) {
    final x = a.expected, y = b.expected;
    if (x == null || y == null) {
      return (x == null ? 1 : 0) - (y == null ? 1 : 0);
    }
    return x.compareTo(y);
  }
}
