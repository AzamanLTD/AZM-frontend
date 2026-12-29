// lib/work/shop/work_shop_tab.dart
// =============================================================================
// The Shop Work tab: Till, Stock and Pickups, shown by the member's rights. A
// role with more than one gets a switch; a role with one sees just that. The
// rest of the role's tools sit below, as before.
//
// Every view acts for the store the rights were read for, and is rebuilt from
// nothing when that store changes: no basket, list or message carries over.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:azaman/config.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/work/shop/shop_data.dart';
import 'package:azaman/work/shop/stock_overview.dart';
import 'package:azaman/work/shop/stock_transfers.dart';
import 'package:azaman/work/shop/work_pickups_tab.dart';
import 'package:azaman/work/shop/work_stock_history.dart';
import 'package:azaman/work/shop/work_stock_tab.dart';
import 'package:azaman/work/shop/work_till_tab.dart';
import 'package:azaman/work/work_ui.dart';

import 'package:azaman/marketplace/shop/shop_fulfilment.dart';

/// Only refresh data already opened for this shop. Keep any basket intact.
Future<void> refreshShopWork(BuildContext context, StaffAccess access) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final store = access.business.id;
  final shelf = workShelfProvider((
    bizId: access.business.bizId,
    workplaceId: store,
  ));
  final low = lowStockProvider(store);
  final open = staffShopOrdersProvider(store);
  final done = staffDoneShopOrdersProvider(store);
  try {
    await Future.wait<Object?>([
      if (access.canUseTill && container.exists(shelf))
        container.refresh(shelf.future),
      if (access.canViewStock && container.exists(low))
        container.refresh(low.future),
      if (access.canViewStock && container.exists(stockOverviewProvider(store)))
        container.refresh(stockOverviewProvider(store).future),
      if (access.canViewStock &&
          access.canCountStock &&
          container.exists(stockTransfersProvider(store)))
        container.refresh(stockTransfersProvider(store).future),
      if (access.canViewStock)
        for (final kind in StockHistoryKind.values)
          if (container.exists(
            stockHistoryProvider((workplaceId: store, kind: kind)),
          ))
            container.refresh(
              stockHistoryProvider((workplaceId: store, kind: kind)).future,
            ),
      if (access.canSeeOrders && container.exists(open))
        container.refresh(open.future),
      if (access.canSeeOrders && container.exists(done))
        container.refresh(done.future),
    ]);
  } catch (_) {
    // The active station shows the failure and its retry action.
  }
}

final shopStationProvider = StateProvider.autoDispose.family<ShopView?, String>(
  (ref, id) => null,
);

enum ShopView { till, stock, pickups }

List<ShopView> shopViewsFor(StaffAccess a) => [
  if (a.canUseTill) ShopView.till,
  if (a.canViewStock) ShopView.stock,
  if (a.canSeeOrders) ShopView.pickups,
];

class WorkShopSection extends ConsumerStatefulWidget {
  const WorkShopSection({super.key, required this.access, required this.tone});
  final StaffAccess access;
  final WorkTone tone;

  @override
  ConsumerState<WorkShopSection> createState() => _WorkShopSectionState();
}

class _WorkShopSectionState extends ConsumerState<WorkShopSection> {
  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final a = widget.access;
    final views = shopViewsFor(a);
    if (views.isEmpty) return const SizedBox.shrink();
    final store = a.business.id;
    final selected = ref.watch(shopStationProvider(store));
    final view = views.contains(selected) ? selected! : views.first;

    Widget seg(ShopView v, String label) => Expanded(
      child: GestureDetector(
        key: ValueKey('shop-view-${v.name}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => ref.read(shopStationProvider(store).notifier).state = v,
        child: Container(
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: view == v ? widget.tone.seed : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: view == v ? Colors.white : colors.textSecondary,
              fontWeight: FontWeight.w800,
              fontSize: 14,
            ),
          ),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (views.length > 1)
          Container(
            padding: const EdgeInsets.all(4),
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              children: [
                if (views.contains(ShopView.till)) seg(ShopView.till, 'Till'),
                if (views.contains(ShopView.stock))
                  seg(ShopView.stock, 'Stock'),
                if (views.contains(ShopView.pickups))
                  seg(ShopView.pickups, 'Pickups'),
              ],
            ),
          ),
        switch (view) {
          ShopView.till => WorkTillTab(
            key: ValueKey('till-$store'),
            workplaceId: store,
            tone: widget.tone,
            bizId: a.business.bizId,
            demo: AppConfig.demoMode,
          ),
          ShopView.stock => WorkStockTab(
            key: ValueKey('stock-$store'),
            workplaceId: store,
            tone: widget.tone,
            canCount: a.canCountStock,
            demo: AppConfig.demoMode,
            // The product endpoint accepts any one of these rights. Saving
            // a count still requires retail.manage.
            canLookup: a.canAny(const [
              'orders.view',
              'retail.view',
              'retail.manage',
            ]),
          ),
          ShopView.pickups => WorkPickupsTab(
            key: ValueKey('pickups-$store'),
            workplaceId: store,
            tone: widget.tone,
            canWork: a.canWorkOrders,
          ),
        },
      ],
    );
  }
}
