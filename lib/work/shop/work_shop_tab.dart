// lib/work/shop/work_shop_tab.dart
// =============================================================================
// The Shop Work tab: Till, Stock and Pickups, shown by the member's rights. A
// role with more than one gets a switch; a role with one sees just that. The
// rest of the role's tools sit below, as before.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/work/shop/work_pickups_tab.dart';
import 'package:azaman/work/shop/work_stock_tab.dart';
import 'package:azaman/work/shop/work_till_tab.dart';
import 'package:azaman/work/work_ui.dart';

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
  late ShopView _view = shopViewsFor(widget.access).first;

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final a = widget.access;
    final views = shopViewsFor(a);

    Widget seg(ShopView v, String label) => Expanded(
      child: GestureDetector(
        key: ValueKey('shop-view-${v.name}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _view = v),
        child: Container(
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _view == v ? widget.tone.seed : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: _view == v ? Colors.white : colors.textSecondary,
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
        switch (_view) {
          ShopView.till => WorkTillTab(
            tone: widget.tone,
            bizId: a.business.bizId,
          ),
          ShopView.stock => WorkStockTab(
            tone: widget.tone,
            canCount: a.canCountStock,
          ),
          ShopView.pickups => WorkPickupsTab(
            tone: widget.tone,
            canWork: a.canWorkOrders,
          ),
        },
      ],
    );
  }
}
