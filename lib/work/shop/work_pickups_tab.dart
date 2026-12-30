// lib/work/shop/work_pickups_tab.dart
// =============================================================================
// PICKUPS (Work mode, Shop): orders to pack and to hand over. Approved mock:
// 02-shop.png, screen 4.
//
// Benchmarks: Shopify POS pickup orders and Uber Eats merchant hand-over.
//
// Reads the store's orders (GET /business-os/shop/orders, the same read the
// Store orders screen uses) and uses its hand-over sheet: the customer's six
// digit code or QR, and the server decides. An order is "Collected" only after
// the server accepts the code.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_orders/order_screen.dart';
import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/marketplace/shop/shop_staff_orders_screen.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/az_choice.dart';
import 'package:azaman/widgets/nav_transitions.dart';

class WorkPickupsTab extends ConsumerStatefulWidget {
  const WorkPickupsTab({
    super.key,
    required this.tone,
    required this.canWork,
    this.workplaceId,
    this.scanner,
  });
  final WorkTone tone;

  /// orders.manage: may move a step and hand over.
  final bool canWork;

  /// The store whose orders these are (BusinessProfile.id).
  final String? workplaceId;
  final Future<String?> Function(BuildContext)? scanner;

  @override
  ConsumerState<WorkPickupsTab> createState() => _WorkPickupsTabState();
}

class _WorkPickupsTabState extends ConsumerState<WorkPickupsTab> {
  String _seg = 'collect';
  final _busy = <String>{};
  final _problems = <String, String>{};

  bool _toCollect(ShopOrderView o) =>
      o.stage == 'READY' || o.stage == 'OUT_FOR_DELIVERY';

  Future<void> _move(ShopOrderView o) async {
    final next = o.nextStage;
    if (next == null) return;
    final store = widget.workplaceId;
    setState(() {
      _busy.add(o.id);
      _problems.remove(o.id);
    });
    try {
      await ref
          .read(staffShopApiProvider(store))
          .moveStage(
            o.id,
            next,
            reviewedFee: o.deliveryFee,
            expectedCourier: o.courier,
          );
    } catch (e) {
      if (mounted) _problems[o.id] = handoverRefusal(e);
    } finally {
      if (mounted) {
        setState(() => _busy.remove(o.id));
        ref.invalidate(staffShopOrdersProvider(store));
      }
    }
  }

  Future<void> _handOver(ShopOrderView o) async {
    final store = widget.workplaceId;
    await showShopHandoverSheet(
      context,
      ref,
      o,
      workplaceId: store,
      canWork: () {
        if (!mounted || !widget.canWork || widget.workplaceId != store) {
          return false;
        }
        if (store == null || !ref.exists(staffAccessProvider)) return true;
        final access = ref.read(staffAccessProvider);
        return !access.isLoading &&
            !access.hasError &&
            ref.read(workBusinessIdProvider) == store &&
            access.asData?.value?.canWorkOrders == true;
      },
      scanner: widget.scanner,
    );
    if (!mounted) return;
    ref.invalidate(staffShopOrdersProvider(store));
    ref.invalidate(staffDoneShopOrdersProvider(store));
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final open = ref.watch(staffShopOrdersProvider(widget.workplaceId));
    final done = ref.watch(staffDoneShopOrdersProvider(widget.workplaceId));
    final all = open.valueOrNull;
    final collect = all?.where(_toCollect).toList();
    final packing = all?.where((o) => !_toCollect(o)).toList();

    Widget seg(String key, String label, int? n) {
      final on = _seg == key;
      return Expanded(
        child: AzChoice(
          selected: on,
          child: GestureDetector(
            key: ValueKey('pickups-seg-$key'),
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _seg = key),
            child: Container(
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? widget.tone.seed : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                n == null && key != 'done'
                    ? '$label —'
                    : key == 'done'
                    ? label
                    : '$label $n',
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

    final list = switch (_seg) {
      'collect' => collect,
      'packing' => packing,
      _ => done.valueOrNull,
    };
    final loading = _seg == 'done'
        ? done.isLoading && !done.hasValue
        : open.isLoading && !open.hasValue;
    final failed = _seg == 'done'
        ? done.hasError && !done.hasValue
        : open.hasError && !open.hasValue;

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
              seg('collect', 'To collect', collect?.length),
              seg('packing', 'Packing', packing?.length),
              seg('done', 'Done', null),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: AzLoadingRows(rows: 3),
          )
        else if (failed)
          const WorkNote(
            kind: WorkNoteKind.warning,
            icon: HugeIconsStroke.wifiDisconnected01,
            text: 'Orders could not be read. Nothing is shown as collected.',
          )
        else if ((list ?? const []).isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Center(
              child: Text(
                _seg == 'collect'
                    ? 'No orders waiting to be collected'
                    : _seg == 'packing'
                    ? 'Nothing to pack'
                    : 'Nothing handed over yet',
                style: TextStyle(color: colors.textSecondary),
              ),
            ),
          )
        else
          for (final o in list!)
            _OrderCard(
              key: ValueKey('pickup-${o.id}'),
              order: o,
              tone: widget.tone,
              canWork: widget.canWork && _seg != 'done',
              collect: _seg == 'collect',
              busy: _busy.contains(o.id),
              problem: _problems[o.id],
              onMove: () => _move(o),
              onHandOver: () => _handOver(o),
              onOpen: () => pushWithHorizontalTransition<void>(
                context,
                OrderScreen(
                  orderId: o.id,
                  workplaceId: widget.workplaceId,
                  canWork: widget.canWork,
                  scanner: widget.scanner,
                ),
              ),
            ),
      ],
    );
  }
}

String _stepLabel(String? stage) => switch (stage) {
  'ACCEPTED' => 'Accept',
  'PACKED' => 'Mark packed',
  'READY' => 'Mark ready',
  'OUT_FOR_DELIVERY' => 'Send out',
  _ => 'Next step',
};

class _OrderCard extends ConsumerWidget {
  const _OrderCard({
    super.key,
    required this.order,
    required this.tone,
    required this.canWork,
    required this.collect,
    required this.busy,
    required this.problem,
    required this.onMove,
    required this.onHandOver,
    required this.onOpen,
  });
  final VoidCallback onOpen;
  final ShopOrderView order;
  final WorkTone tone;
  final bool canWork, collect, busy;
  final String? problem;
  final VoidCallback onMove, onHandOver;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final o = order;
    final items = o.lines.fold<int>(0, (n, l) => n + l.quantity);
    final who = o.customerName ?? 'Customer';
    final money = o.moneyLabel;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: colors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: colors.border),
        ),
        child: InkWell(
          key: ValueKey('pickup-open-${o.id}'),
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: _inside(colors, who, items, money),
          ),
        ),
      ),
    );
  }

  Widget _inside(AzamanColors colors, String who, int items, String? money) {
    final o = order;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$who · ${o.orderRef}',
          style: TextStyle(
            color: colors.textPrimary,
            fontWeight: FontWeight.w800,
            fontSize: 15,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          '$items item${items == 1 ? '' : 's'} · ${money ?? '—'} · '
          '${o.paymentWord}',
          style: TextStyle(color: colors.textSecondary, fontSize: 13.5),
        ),
        if (o.courierLabel case final service?)
          Text(
            'Delivery · $service',
            style: TextStyle(color: colors.textSecondary, fontSize: 13.5),
          ),
        if (problem != null) ...[
          const SizedBox(height: 8),
          Text(
            problem!,
            style: const TextStyle(
              color: Color(0xFFC0392B),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        if (canWork) ...[
          const SizedBox(height: 10),
          if (o.pickupLocked && !o.handedOver)
            Text(pickupLockedHint, style: TextStyle(color: colors.danger)),
          if (collect && !o.pickupLocked)
            WorkButton(
              key: ValueKey('pickup-handover-${o.id}'),
              label: 'Hand over',
              tone: tone,
              onTap: o.canRelease && !busy ? onHandOver : null,
            )
          else if (o.nextStage != null)
            WorkButton(
              key: ValueKey('pickup-move-${o.id}'),
              label: busy
                  ? 'Waiting for the server…'
                  : o.reviewDelivery
                  ? 'Review delivery'
                  : _stepLabel(o.nextStage),
              tone: tone,
              onTap: busy
                  ? null
                  : o.reviewDelivery
                  ? onOpen
                  : onMove,
            ),
        ],
      ],
    );
  }
}
