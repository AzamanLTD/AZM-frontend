// lib/screens/storefront_order_history_screen.dart
// Customer's storefront order history — view past orders, track status, reorder.
//
// Each order says where its payment is and what the buyer can do:
//   saved, not paid  → Pay (within the 24-hour payment hold)
//   paid             → held until the store hands it over
//   handed over      → Got it (pays the store) or Report a problem; with no
//                      answer the store is paid 3 days after hand-over
//   problem reported → held for review
import 'package:flutter/material.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_repeat_order.dart';
import 'package:azaman/marketplace/shop/shop_order_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/launch/money_phase.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/marketplace/store_order_amount.dart';
import 'package:azaman/widgets/marketplace/store_order_pay.dart';
import 'package:azaman/widgets/security/second_factor.dart';

import '../storefront/providers/storefront_provider.dart';

import 'package:azaman/screens/activity/activity_widgets.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/az_state_illustration.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/expiry_countdown.dart';
import 'package:azaman/utils/order_expiry.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:go_router/go_router.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// The order's amount in its own currency (GH₵ for a cedi order, the USDC
/// line otherwise), or a dash when it cannot be read: never a made-up 0.
String _orderAmountLabel(Map<String, dynamic> order) =>
    StoreOrderAmount.labelFor(order, (usdc) => '${storeUsdcLabel(usdc)} USDC');

/// The two-tone palette for a surface: the enclosing page's when it has one
/// (the Orders hub), the theme's own otherwise (the standalone page).
AzTwoTone _toneOf(BuildContext context, WidgetRef ref) =>
    AzTwoToneScope.maybeOf(context) ?? AzTwoTone.of(ref.watch(themeProvider));

/// What the buyer can do with an order's held payment now.
enum StoreOrderStage { pay, heldUntilHandover, confirm, reported, none }

StoreOrderStage storeOrderStage(Map<String, dynamic> order) {
  if (StoreOrderPayment.fromOrder(order) != null) return StoreOrderStage.pay;
  final escrow = order['escrow'];
  if (escrow is! Map) return StoreOrderStage.none;
  final es = '${escrow['status'] ?? ''}'.toUpperCase();
  final os = '${order['status'] ?? ''}'.toUpperCase();
  if (es == 'DISPUTED' || es == 'ADMIN_REVIEW') return StoreOrderStage.reported;
  const held = {'FUNDED', 'IN_PROGRESS', 'PENDING_SETTLEMENT'};
  if (!held.contains(es)) return StoreOrderStage.none;
  if (os == 'DELIVERED' && escrow['payerSatisfied'] != true) {
    return StoreOrderStage.confirm;
  }
  if (os == 'PAID') return StoreOrderStage.heldUntilHandover;
  return StoreOrderStage.none;
}

class StorefrontOrderHistoryScreen extends StatefulWidget {
  const StorefrontOrderHistoryScreen({super.key, this.secondFactorPrompt});

  /// Replaces the second-factor sheet (tests).
  final Future<SecondFactor?> Function({
    required SecondFactorKind kind,
    String? errorText,
  })?
  secondFactorPrompt;

  @override
  State<StorefrontOrderHistoryScreen> createState() =>
      _StorefrontOrderHistoryScreenState();
}

class _StorefrontOrderHistoryScreenState
    extends State<StorefrontOrderHistoryScreen> {
  String? _statusFilter;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Orders'),
        actions: [
          PopupMenuButton<String?>(
            icon: const Icon(HugeIconsStroke.filterHorizontal),
            onSelected: (value) => setState(() => _statusFilter = value),
            itemBuilder: (ctx) => [
              const PopupMenuItem(value: null, child: Text('All Orders')),
              const PopupMenuItem(
                value: 'AWAITING_PAYMENT',
                child: Text('Not paid'),
              ),
              const PopupMenuItem(value: 'PAID', child: Text('Paid')),
              const PopupMenuItem(
                value: 'DELIVERED',
                child: Text('Handed over'),
              ),
              const PopupMenuItem(value: 'COMPLETED', child: Text('Completed')),
              const PopupMenuItem(value: 'CANCELLED', child: Text('Cancelled')),
            ],
          ),
        ],
      ),
      body: StoreOrdersView(
        key: ValueKey(_statusFilter),
        statusFilter: _statusFilter,
        secondFactorPrompt: widget.secondFactorPrompt,
      ),
    );
  }
}

/// The store orders list itself, with each order's payment actions (My
/// orders, and the hub's Orders tab).
class StoreOrdersView extends ConsumerStatefulWidget {
  const StoreOrdersView({
    super.key,
    this.statusFilter,
    this.secondFactorPrompt,
  });

  final String? statusFilter;

  /// Replaces the second-factor sheet (tests).
  final Future<SecondFactor?> Function({
    required SecondFactorKind kind,
    String? errorText,
  })?
  secondFactorPrompt;

  @override
  ConsumerState<StoreOrdersView> createState() => _StoreOrdersViewState();
}

class _StoreOrdersViewState extends ConsumerState<StoreOrdersView> {
  bool _loadingMore = false;
  bool _failed = false;
  int _generation = 0;
  String? _nextCursor;
  List<Map<String, dynamic>> _orders = [];
  bool _loading = true;
  String? get _statusFilter => widget.statusFilter;

  @override
  void initState() {
    super.initState();
    _loadOrders();
  }

  Future<void> _loadOrders({bool reset = true}) async {
    if (reset) _generation++;
    final generation = _generation;
    if (reset) {
      setState(() {
        _failed = false;
        _loadingMore = false;
        _orders = [];
        _nextCursor = null;
        _loading = true;
      });
    }

    try {
      final service = ref.read(storefrontServiceProvider);
      final result = await service.getMyOrders(
        status: _statusFilter,
        limit: 20,
        cursor: _nextCursor,
      );
      if (!mounted || generation != _generation) return;
      final newOrders = (result['orders'] as List)
          .cast<Map<String, dynamic>>()
          .toList();
      final next = result['nextCursor'] as String?;
      if (reset) ref.invalidate(myStoreOrdersProvider);
      setState(() {
        _orders.addAll(newOrders);
        _nextCursor = next;
        _loading = false;
        _loadingMore = false;
        _failed = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _failed = true;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _nextCursor == null) return;
    setState(() => _loadingMore = true);
    await _loadOrders(reset: false);
  }

  @override
  Widget build(BuildContext context) {
    final tone = _toneOf(context, ref);
    return _loading
        ? ActivitySkeleton(tone: tone)
        : _orders.isEmpty && _failed
        ? SingleChildScrollView(
            child: ActivityMessage(
              scene: AzStateScene.error,
              title: 'Could not load orders',
              body: 'Check your connection and try again to see your orders.',
              tone: tone,
              actionLabel: 'Try again',
              onAction: () => _loadOrders(),
            ),
          )
        : _orders.isEmpty
        ? _buildEmptyState()
        : NotificationListener<ScrollNotification>(
            onNotification: (notif) {
              if (!_failed &&
                  notif is ScrollEndNotification &&
                  notif.metrics.pixels >= notif.metrics.maxScrollExtent - 200) {
                _loadMore();
              }
              return false;
            },
            child: ListView.builder(
              padding: navBandScrollPadding(
                context,
                base: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              ),
              itemCount: _orders.length + (_nextCursor != null ? 1 : 0),
              itemBuilder: (ctx, i) {
                if (i >= _orders.length) {
                  if (!_loadingMore) {
                    return TextButton(
                      onPressed: _loadMore,
                      child: Text(
                        _failed
                            ? 'Retry loading more orders'
                            : 'Load more orders',
                      ),
                    );
                  }
                  return const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final o = _orders[i];
                return _OrderCard(
                  order: o,
                  onReorder: () => _reorder(o),
                  busy: _busyOrderId == o['id'],
                  onPay: () => _pay(o),
                  onCheckTotal: () => _loadOrders(),
                  onGotIt: () => _gotIt(o),
                  onReport: () => _report(o),
                );
              },
            ),
          );
  }

  Widget _buildEmptyState() {
    final tone = _toneOf(context, ref);
    return SingleChildScrollView(
      child: ActivityMessage(
        scene: AzStateScene.emptyBox,
        title: _statusFilter != null
            ? 'No ${_statusFilter!.toLowerCase().replaceAll('_', ' ')} orders'
            : 'No orders yet',
        body: 'Orders you place from storefronts will appear here.',
        tone: tone,
      ),
    );
  }

  String? _busyOrderId;

  String _messageOf(Object e, String fallback) =>
      e is ApiException ? e.message : fallback;

  Future<void> _run(
    Map<String, dynamic> order,
    Future<void> Function() action,
  ) async {
    setState(() => _busyOrderId = order['id']?.toString());
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busyOrderId = null);
    }
  }

  Future<void> _pay(Map<String, dynamic> order) => _run(order, () async {
    if (ref.read(payDirectOnlyProvider)) return;
    final payment = StoreOrderPayment.fromOrder(order);
    if (payment == null) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final r = await payStoreOrder(
        context,
        ref,
        payment,
        ask: widget.secondFactorPrompt,
      );
      if (!mounted) return;
      if (r == StorePayResult.paid) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Paid. The money is held until you get your order.'),
          ),
        );
        await _loadOrders();
      } else if (r == StorePayResult.shortBalance) {
        messenger.showSnackBar(
          SnackBar(
            content: const Text('Not enough in your wallet for this order.'),
            action: launchFeatureLockedOn(context, LaunchFeature.walletTools)
                ? null
                : SnackBarAction(
                    label: 'Add money',
                    onPressed: () {
                      if (mounted) context.push('/deposit');
                    },
                  ),
          ),
        );
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(_messageOf(e, 'Payment failed. Try again.'))),
      );
    }
  });

  Future<void> _gotIt(Map<String, dynamic> order) => _run(order, () async {
    final escrow = order['escrow'];
    if (escrow is! Map) return;
    final store =
        order['businessProfile']?['businessName']?.toString() ?? 'the store';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Got your order?'),
        content: Text(
          '$store is paid when you confirm. Only confirm once you have everything you ordered.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Not yet'),
          ),
          FilledButton(
            key: const ValueKey('order-got-it-confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Yes, pay the store'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final settled = await withSecondFactor<bool>(
        context,
        initial: secondFactorKindFor(ref.read(authProvider).user),
        title: 'Confirm you got it',
        actionLabel: 'Confirm',
        ask: widget.secondFactorPrompt,
        attempt: (factor) {
          final wire = factor.toWire();
          return ref
              .read(storefrontServiceProvider)
              .confirmOrderReceived(
                escrowId: escrow['id'].toString(),
                totpToken: wire['totpToken'],
                password: wire['password'],
              );
        },
      );
      if (settled == null) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            settled
                ? 'Thanks. $store has been paid.'
                : 'Thanks. $store is paid once they confirm the hand-over.',
          ),
        ),
      );
      await _loadOrders();
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(_messageOf(e, 'Could not confirm. Try again.'))),
      );
    }
  });

  Future<void> _report(Map<String, dynamic> order) => _run(order, () async {
    final escrow = order['escrow'];
    if (escrow is! Map) return;
    final reason = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _ReportProblemSheet(),
    );
    if (reason == null || reason.trim().isEmpty || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(storefrontServiceProvider)
          .reportOrderProblem(
            escrowId: escrow['id'].toString(),
            reason: reason.trim(),
          );
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Reported. The payment stays held while Azaman reviews it.',
          ),
        ),
      );
      await _loadOrders();
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(_messageOf(e, 'Could not report. Try again.'))),
      );
    }
  });

  void _reorder(Map<String, dynamic> order) {
    final bizId = order['businessProfile']?['id'];
    if (bizId != null) {
      // NEW-A: canonical storefront route (fixes the latent pushNamed bug
      // — '/storefront' matched no route name).
      context.push(AzRoutes.storefront(bizId));
    }
  }
}

// ── Order Card ─────────────────────────────────────────────────────────────────

class _OrderCard extends ConsumerWidget {
  final Map<String, dynamic> order;
  final VoidCallback onReorder;
  final VoidCallback onPay;
  final VoidCallback onCheckTotal;
  final VoidCallback onGotIt;
  final VoidCallback onReport;
  final bool busy;

  const _OrderCard({
    required this.order,
    required this.onReorder,
    required this.onPay,
    required this.onCheckTotal,
    required this.onGotIt,
    required this.onReport,
    this.busy = false,
  });

  Widget _paymentRow(BuildContext context, AzTwoTone tone) {
    final id = order['id']?.toString() ?? '';
    final outline = tone.lowerSecondaryInk;
    Text note(String t) => Text(
      t,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: outline),
    );
    switch (storeOrderStage(order)) {
      case StoreOrderStage.pay:
        final payment = StoreOrderPayment.fromOrder(order)!;
        if (payment.inCedi) {
          final expires = readExpiresAt(order);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (expires != null)
                ExpiryCountdown(
                  expiresAt: expires,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: outline),
                ),
              if (payment.feeGhs == null) ...[
                note('Fee unavailable. Refresh to check the total.'),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: busy ? null : onCheckTotal,
                  child: const Text('Check total'),
                ),
              ] else if (payment.feeGhs != '0.00')
                note('Azaman fee: ${payment.feeLabel}'),
              if (payment.canPay) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: ValueKey('order-pay-$id'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: busy ? null : onPay,
                    child: Text(
                      'Pay ${payment.totalLabel}',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ],
          );
        }
        return Row(
          children: [
            Expanded(
              child: readExpiresAt(order) == null
                  ? note('Not paid yet.')
                  : Row(
                      children: [
                        Flexible(child: note('Not paid yet · ')),
                        ExpiryCountdown(
                          expiresAt: readExpiresAt(order),
                          style: Theme.of(
                            context,
                          ).textTheme.bodySmall?.copyWith(color: outline),
                        ),
                      ],
                    ),
            ),
            FilledButton(
              key: ValueKey('order-pay-$id'),
              onPressed: busy ? null : onPay,
              child: Text(payment.canPay ? 'Pay ${payment.totalLabel}' : 'Pay'),
            ),
          ],
        );
      case StoreOrderStage.heldUntilHandover:
        return note('Paid · held until the store hands your order over.');
      case StoreOrderStage.confirm:
        final delivered = DateTime.tryParse('${order['deliveredAt'] ?? ''}');
        final until = delivered?.add(const Duration(hours: 72)).toLocal();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            note(
              until == null
                  ? 'Handed over. Got everything?'
                  : 'Handed over. Got everything? If you report nothing, the store is paid on ${until.day}/${until.month}.',
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.tonal(
                  key: ValueKey('order-got-it-$id'),
                  onPressed: busy ? null : onGotIt,
                  child: const Text('Got it'),
                ),
                TextButton(
                  key: ValueKey('order-report-$id'),
                  onPressed: busy ? null : onReport,
                  child: const Text('Report a problem'),
                ),
              ],
            ),
          ],
        );
      case StoreOrderStage.reported:
        return note('Problem reported · payment held while Azaman reviews it.');
      case StoreOrderStage.none:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tone = _toneOf(context, ref);
    final ink = tone.lower.textPrimary;
    final soft = tone.lowerSecondaryInk;
    final business = order['businessProfile'] as Map<String, dynamic>?;
    final product = order['product'] as Map<String, dynamic>?;
    final status = order['status'] as String? ?? 'PENDING';
    final amountLabel = _orderAmountLabel(order);
    final orderRef = order['orderRef'] as String? ?? '';
    final createdAt = order['createdAt'] as String?;
    final orderId = order['id']?.toString().trim() ?? '';
    final trackable =
        orderId.isNotEmpty &&
        const {'PICKUP', 'DELIVERY'}.contains(order['fulfilment']) &&
        const {'AWAITING_PAYMENT', 'PAID'}.contains(status) &&
        order['shopStage'] != 'HANDED_OVER';
    final name = '${business?['businessName'] ?? ''}'.trim();

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ScaleTap(
        onTap: () => _showOrderDetail(context, order),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: ShapeDecoration(
            color: tone.lowerCard,
            shape: activitySquircle(22),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (business?['logoUrl'] != null)
                    ClipPath(
                      clipper: ShapeBorderClipper(shape: activitySquircle(44)),
                      child: AzamanNetworkImage(
                        imageUrl: business!['logoUrl'],
                        width: 44,
                        height: 44,
                        fit: BoxFit.cover,
                        errorWidget: (_, _, _) =>
                            NameFace(name: name.isEmpty ? '?' : name, size: 44),
                      ),
                    )
                  else
                    NameFace(name: name.isEmpty ? '?' : name, size: 44),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name.isEmpty ? 'Unknown Business' : name,
                          style: AzText.body.copyWith(
                            color: ink,
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (business?['isTesting'] == true) ...[
                          const SizedBox(height: 4),
                          TestingTag(ink: ink),
                        ],
                        if (createdAt != null)
                          Text(
                            _formatDate(DateTime.tryParse(createdAt)),
                            style: AzText.caption.copyWith(color: soft),
                          ),
                      ],
                    ),
                  ),
                  _StatusChip(
                    status:
                        order['awaitingShop'] == true &&
                            status == 'AWAITING_PAYMENT'
                        ? 'Waiting for shop'
                        : status,
                    tone: tone,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  // A photo when there is one; no empty grey box when not.
                  if (product?['imageUrl'] != null) ...[
                    ClipPath(
                      clipper: ShapeBorderClipper(shape: activitySquircle(48)),
                      child: AzamanNetworkImage(
                        imageUrl: product!['imageUrl'],
                        width: 48,
                        height: 48,
                        fit: BoxFit.cover,
                        errorWidget: (_, _, _) =>
                            const SizedBox(width: 48, height: 48),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          product?['name'] ?? order['title'] ?? 'Order',
                          style: AzText.body.copyWith(
                            color: ink,
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          amountLabel,
                          style: AzText.money(ink, size: 16, tracking: -0.2),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    orderRef,
                    // Tabular figures in the app font: a monospace family
                    // is not bundled, and fell back to boxes.
                    style: AzText.caption.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: soft,
                    ),
                  ),
                ],
              ),
              if (status == 'CANCELLED' &&
                  cancelReasonText(readCancelReason(order)) != null) ...[
                const SizedBox(height: 10),
                Text(
                  cancelReasonText(readCancelReason(order))!,
                  key: ValueKey('order-cancel-reason-${order['id']}'),
                  style: AzText.caption.copyWith(color: soft),
                ),
              ],
              if (trackable)
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    key: ValueKey('track-order-$orderId'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ShopOrderScreen(orderId: orderId),
                      ),
                    ),
                    child: Text(
                      order['fulfilment'] == 'DELIVERY'
                          ? 'Track delivery'
                          : 'Track order and view pickup code',
                    ),
                  ),
                ),
              if (order['awaitingShop'] != true &&
                  order['currency'] == 'GHS' &&
                  order['escrowId'] == null &&
                  order['escrow'] == null &&
                  order['id'] != null &&
                  status == 'AWAITING_PAYMENT')
                TextButton(
                  onPressed: () => context.push(
                    AzRoutes.payOutside('ORDER', order['id'].toString()),
                  ),
                  child: const Text('Pay the shop'),
                )
              else if (storeOrderStage(order) == StoreOrderStage.pay &&
                  ref.watch(payDirectOnlyProvider))
                const Text('Contact the store about this earlier order.')
              else if (storeOrderStage(order) != StoreOrderStage.none) ...[
                const SizedBox(height: 12),
                _paymentRow(context, tone),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _showOrderDetail(BuildContext context, Map<String, dynamic> order) {
    // NEW-B: Panel weight. The detail body is a scrolling list and it already
    // carried its own DraggableScrollableSheet(0.7/0.4/0.9) — deleted here,
    // because two detent systems on one gesture means the inner one wins the
    // drag and the panel never reaches its extended detent.
    AzamanSheet.showPanel<void>(
      context,
      builder: (_, scrollController) => _OrderDetailSheet(
        order: order,
        onReorder: onReorder,
        scrollController: scrollController,
      ),
    );
  }

  String _formatDate(DateTime? dt) {
    if (dt == null) return '';
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inDays == 0) return 'Today';
    if (diff.inDays == 1) return 'Yesterday';
    if (diff.inDays < 7) return '${diff.inDays} days ago';
    return '${dt.day}/${dt.month}/${dt.year}';
  }
}

// ── Status Chip ───────────────────────────────────────────────────────────────

class _StatusChip extends StatelessWidget {
  final String status;
  final AzTwoTone? tone;
  const _StatusChip({required this.status, this.tone});

  @override
  Widget build(BuildContext context) {
    final (problem, label) = storeOrderStatusWord(status);
    // One ink for every state; only a cancelled or reported order is tinted,
    // because those are the ones the buyer must notice.
    final scheme = Theme.of(context).colorScheme;
    final color = problem
        ? (tone?.lower.danger ?? scheme.error)
        : (tone?.lower.textPrimary ?? scheme.onSurface);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: ShapeDecoration(
        color: color.withValues(alpha: 0.10),
        shape: activitySquircle(24),
      ),
      child: Text(
        label,
        style: AzText.caption.copyWith(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Where a store order is, in words, and whether the buyer must notice it.
(bool, String) storeOrderStatusWord(String status) => switch (status) {
  'AWAITING_PAYMENT' => (false, 'Not paid'),
  'PAID' => (false, 'Paid'),
  'FULFILLED' => (false, 'Fulfilled'),
  'DELIVERED' => (false, 'Handed over'),
  'COMPLETED' => (false, 'Completed'),
  'DISPUTED' => (true, 'Problem reported'),
  'CANCELLED' => (true, 'Cancelled'),
  'REFUNDED' => (false, 'Refunded'),
  _ => (false, status),
};

// ── Order Detail Sheet ───────────────────────────────────────────────────────

class _OrderDetailSheet extends StatelessWidget {
  final Map<String, dynamic> order;
  final VoidCallback onReorder;

  /// The Panel's own scroll controller.
  final ScrollController scrollController;

  const _OrderDetailSheet({
    required this.order,
    required this.onReorder,
    required this.scrollController,
  });

  @override
  Widget build(BuildContext context) {
    final business = order['businessProfile'] as Map<String, dynamic>?;
    final product = order['product'] as Map<String, dynamic>?;
    final status = order['status'] as String? ?? 'PENDING';
    final amountLabel = _orderAmountLabel(order);
    final orderRef = order['orderRef'] as String? ?? '';
    final customerNotes = order['customerNotes'] as String?;
    final deliveryNotes = order['deliveryNotes'] as String?;
    // NEW-B: the weight owns surface, radius, safe-area and the handle, so
    // the old Container and the inline handle bar are deleted.
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: ListView(
        controller: scrollController,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Order Details',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              _StatusChip(
                status:
                    order['awaitingShop'] == true &&
                        status == 'AWAITING_PAYMENT'
                    ? 'Waiting for shop'
                    : status,
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (status == 'CANCELLED' &&
              cancelReasonText(readCancelReason(order)) != null)
            _section(
              context,
              'Why it was cancelled',
              cancelReasonText(readCancelReason(order))!,
            ),
          _section(context, 'Order Reference', orderRef),
          _section(context, 'Business', business?['businessName'] ?? '—'),
          _section(
            context,
            'Product',
            product?['name'] ?? order['title'] ?? '—',
          ),
          _section(context, 'Amount', amountLabel),
          if (customerNotes != null && customerNotes.isNotEmpty)
            _section(context, 'Customer Notes', customerNotes),
          if (deliveryNotes != null && deliveryNotes.isNotEmpty)
            _section(context, 'Delivery Notes', deliveryNotes),
          if (business?['contactPhone'] != null)
            _section(context, 'Contact', business!['contactPhone']),
          const SizedBox(height: 24),
          if (business?['category'] == 'FOOD_BEVERAGE' &&
              business?['id'] is String &&
              order['id'] is String &&
              (status == 'COMPLETED' ||
                  status == 'FULFILLED' ||
                  (status == 'DELIVERED' &&
                      order['shopStage'] == 'HANDED_OVER')))
            RepeatMealButton(
              orderId: order['id'] as String,
              storeId: business!['id'] as String,
              onMenu: () {
                Navigator.pop(context);
                onReorder();
              },
            )
          else if (status == 'COMPLETED' || status == 'FULFILLED')
            FilledButton.icon(
              onPressed: onReorder,
              icon: const Icon(HugeIconsStroke.refresh),
              label: const Text('Reorder'),
            ),
        ],
      ),
    );
  }

  Widget _section(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          Text(value, style: Theme.of(context).textTheme.bodyLarge),
        ],
      ),
    );
  }
}

/// "Report a problem": what went wrong (required, so review has something
/// to go on). Returns the text, or null when closed.
class _ReportProblemSheet extends StatefulWidget {
  const _ReportProblemSheet();

  @override
  State<_ReportProblemSheet> createState() => _ReportProblemSheetState();
}

class _ReportProblemSheetState extends State<_ReportProblemSheet> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Report a problem',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          Text(
            'The payment stays held and the store is not paid while Azaman reviews it.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('order-report-reason'),
            controller: _reason,
            maxLength: 1000,
            minLines: 2,
            maxLines: 4,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'What went wrong?',
              border: OutlineInputBorder(),
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('order-report-send'),
              onPressed: _reason.text.trim().isEmpty
                  ? null
                  : () => Navigator.of(context).pop(_reason.text),
              child: const Text('Report'),
            ),
          ),
        ],
      ),
    );
  }
}
