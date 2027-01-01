/// The store's orders after checkout, for the people who pack and hand
/// them over (orders.view to see them, orders.manage to work them).
///
/// What a customer says is wrong comes first: it waits for an answer. Then four
/// lanes, the same steps the customer sees: New, Accepted, Packed, and Ready or
/// on the way. A tap on an order opens all of it (business_orders); several can
/// be chosen and cancelled together. Each order moves one step at a time;
/// handing it over
/// needs the customer's six-digit code or their QR (typed, or read by the
/// camera), and an order paid at the store also needs the payment taken.
///
/// The screen joins the store's orders room (join_business_orders) while it
/// is open. A new order buzzes: a strong haptic, the system alert sound
/// (which can be turned off here), a note at the bottom and a highlight on
/// the order. While it is looked at it also asks the server every 30 seconds,
/// in case the socket is down.
library;

import 'package:azaman/assistant/assistant_routes.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'package:azaman/business_kit/picture_row.dart';
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart' show ApiException;
import 'package:azaman/business_orders/cancel_steps.dart';
import 'package:azaman/business_orders/order_screen.dart';
import 'package:azaman/business_orders/order_words.dart';
import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/marketplace/shop/shop_order_parts.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/az_fit_text.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/work/shop/till_sales.dart' show TillSalesPage;

/// Whether the buzz plays a sound, for this session of the app.
final shopOrdersSoundOnProvider = StateProvider<bool>((ref) => true);

class ShopStaffOrdersScreen extends ConsumerStatefulWidget {
  const ShopStaffOrdersScreen({
    super.key,
    required this.canWork,
    this.workplaceId,
    this.storeName,
    this.scanner,
    this.poll = const Duration(seconds: 30),
  });

  /// orders.manage: move steps and hand over. Without it the steps show,
  /// with no buttons.
  final bool canWork;

  /// The store to act for: its BusinessProfile.id, not the public BIZ- id.
  /// Every read, step and hand-over names it to the server, which refuses a
  /// store the person neither owns nor works at. Null names no store, and the
  /// server uses the person's default (the oldest they own, else their oldest
  /// job). The store picked in Work is never assumed here.
  final String? workplaceId;
  final String? storeName;

  /// Replaces the camera page (tests): returns the scanned text.
  final Future<String?> Function(BuildContext context)? scanner;
  final Duration poll;

  @override
  ConsumerState<ShopStaffOrdersScreen> createState() =>
      _ShopStaffOrdersScreenState();
}

class _ShopStaffOrdersScreenState extends ConsumerState<ShopStaffOrdersScreen> {
  late final void Function(Map<String, dynamic>, String) _onEvent;
  Timer? _timer;
  Timer? _fade;
  final Set<String> _fresh = <String>{};
  final Set<String> _busy = <String>{};

  /// The orders ticked to be cancelled together; null while not choosing.
  Set<String>? _chosen;

  /// Whether somebody is looking at this page now.
  bool get _seen {
    final app = WidgetsBinding.instance.lifecycleState;
    return (app == null || app == AppLifecycleState.resumed) &&
        (ModalRoute.of(context)?.isCurrent ?? true);
  }

  void _openOrder(String id) => pushWithHorizontalTransition<void>(
    context,
    OrderScreen(
      orderId: id,
      workplaceId: widget.workplaceId,
      canWork: widget.canWork,
      scanner: widget.scanner,
    ),
  );

  Future<void> _cancelChosen(List<ShopOrderView> orders) async {
    final done = await pushWithHorizontalTransition<bool>(
      context,
      CancelOrdersSteps(shop: widget.workplaceId, orders: orders),
    );
    if (mounted && done == true) setState(() => _chosen = null);
  }

  @override
  void initState() {
    super.initState();
    _onEvent = (payload, event) {
      if (!mounted) return;
      ref.invalidate(staffShopOrdersProvider(widget.workplaceId));
      if (event != 'shop_order_new') return;
      unawaited(
        _announce(
          payload['orderRef']?.toString(),
          payload['orderId']?.toString(),
        ),
      );
    };
    SocketService.instance
      ..onShopOrderEvent(_onEvent)
      ..joinBusinessOrdersRoom(workplaceId: widget.workplaceId);
    if (widget.poll > Duration.zero) {
      _timer = Timer.periodic(widget.poll, (_) {
        if (mounted && _seen) {
          ref.invalidate(staffShopOrdersProvider(widget.workplaceId));
        }
      });
    }
  }

  @override
  void didUpdateWidget(ShopStaffOrdersScreen old) {
    super.didUpdateWidget(old);
    if (old.workplaceId == widget.workplaceId) return;
    // Another store: nothing marked for the last one carries over.
    _fade?.cancel();
    _fresh.clear();
    _busy.clear();
    _chosen = null;
    SocketService.instance
      ..leaveBusinessOrdersRoom()
      ..joinBusinessOrdersRoom(workplaceId: widget.workplaceId);
  }

  /// The event does not say which store it is for. With a store named, the
  /// order must be in that store's own list before the phone buzzes.
  Future<void> _announce(String? orderRef, String? id) async {
    final store = widget.workplaceId;
    if (store != null) {
      final List<ShopOrderView> orders;
      try {
        orders = await ref.read(staffShopOrdersProvider(store).future);
      } catch (_) {
        return;
      }
      if (!mounted || widget.workplaceId != store) return;
      if (!orders.any((o) => o.id == id)) return;
    }
    _buzz(orderRef, id);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _fade?.cancel();
    SocketService.instance
      ..removeShopOrderEventListener(_onEvent)
      ..leaveBusinessOrdersRoom();
    super.dispose();
  }

  void _buzz(String? orderRef, String? id) {
    HapticFeedback.heavyImpact();
    if (ref.read(shopOrdersSoundOnProvider)) {
      SystemSound.play(SystemSoundType.alert);
    }
    if (id != null) setState(() => _fresh.add(id));
    _fade?.cancel();
    _fade = Timer(const Duration(seconds: 20), () {
      if (mounted) setState(_fresh.clear);
    });
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        azMessage(
          orderRef == null ? 'New order' : 'New order $orderRef',
          key: const ValueKey('shop-orders-new-note'),
        ),
      );
  }

  Future<void> _move(ShopOrderView order, String stage) async {
    final store = widget.workplaceId;
    setState(() => _busy.add(order.id));
    try {
      await ref
          .read(staffShopApiProvider(store))
          .moveStage(
            order.id,
            stage,
            reviewedFee: order.deliveryFee,
            expectedCourier: order.courier,
          );
      AzamanHaptics.confirm();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(azMessage(handoverRefusal(e)));
      }
    } finally {
      if (mounted) {
        setState(() => _busy.remove(order.id));
        ref.invalidate(staffShopOrdersProvider(store));
      }
    }
  }

  Future<String?> _scan(BuildContext context) =>
      widget.scanner?.call(context) ??
      Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const _PickupScanPage()),
      );

  Future<void> _handOver(ShopOrderView order, {String? prefill}) async {
    final store = widget.workplaceId;
    final worker = pickupWorker(ref.read(authProvider));
    final done = await showShopHandoverSheet(
      context,
      ref,
      order,
      workplaceId: store,
      canWork: () =>
          mounted &&
          widget.canWork &&
          widget.workplaceId == store &&
          !_busy.contains(order.id),
      prefill: prefill,
      scanner: _scan,
    );
    if (!mounted ||
        store != widget.workplaceId ||
        !widget.canWork ||
        worker != pickupWorker(ref.read(authProvider))) {
      return;
    }
    ref.invalidate(staffShopOrdersProvider(store));
    ref.invalidate(staffDoneShopOrdersProvider(store));
    if (done != null) {
      AzamanHaptics.confirm();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(azMessage('${done.orderRef} handed over'));
    }
  }

  /// The QR alone names the order: scan first, then confirm.
  Future<void> _scanAny() async {
    final store = widget.workplaceId;
    final worker = pickupWorker(ref.read(authProvider));
    if (!widget.canWork || worker == null) return;
    final text = await _scan(context);
    if (text == null ||
        !mounted ||
        !_seen ||
        !widget.canWork ||
        widget.workplaceId != store ||
        worker != pickupWorker(ref.read(authProvider))) {
      return;
    }
    final read = readPickupInput(text);
    if (read == null || read.orderId == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(azMessage('That is not an Azaman pickup QR.'));
      return;
    }
    final order = _boardOrder(ref, store, read.orderId!);
    if (order == null || !order.canRelease) {
      ScaffoldMessenger.of(context).showSnackBar(
        azMessage(
          order?.pickupLocked == true ? pickupLockedHint : _reviewPickup,
        ),
      );
      ref.invalidate(staffShopOrdersProvider(store));
      return;
    }
    await _handOver(order, prefill: read.text);
  }

  @override
  Widget build(BuildContext context) {
    final orders = ref.watch(staffShopOrdersProvider(widget.workplaceId));
    final soundOn = ref.watch(shopOrdersSoundOnProvider);
    return Scaffold(
      body: AzTwoToneFrame(
        title: 'Store orders',
        titleKey: const ValueKey('shop-orders-title'),
        onRefresh: () {
          ref.invalidate(staffShopProblemsProvider(widget.workplaceId));
          return ref.refresh(
            staffShopOrdersProvider(widget.workplaceId).future,
          );
        },
        actions: [
          AzFrameIconButton(
            key: const ValueKey('shop-orders-sound'),
            icon: soundOn
                ? HugeIconsStroke.volumeHigh
                : HugeIconsStroke.volumeMute01,
            label: soundOn ? 'Turn the new-order sound off' : 'Turn it on',
            onTap: () =>
                ref.read(shopOrdersSoundOnProvider.notifier).state = !soundOn,
          ),
        ],
        upper: (context, tone) => _Upper(
          tone: tone,
          storeName: widget.storeName,
          orders: orders.asData?.value,
          canWork: widget.canWork,
          onScan: _scanAny,
          choosing: _chosen != null,
          onChoose: () =>
              setState(() => _chosen = _chosen == null ? <String>{} : null),
        ),
        lower: (context, tone) => orders.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(40),
            child: AzLoadingRows(rows: 3),
          ),
          error: (e, _) => Padding(
            padding: const EdgeInsets.all(16),
            child: SettingsProblem(
              tone: tone,
              text: 'The orders did not load.',
              onRetry: () =>
                  ref.invalidate(staffShopOrdersProvider(widget.workplaceId)),
            ),
          ),
          data: (list) => _Lanes(
            problems:
                ref
                    .watch(staffShopProblemsProvider(widget.workplaceId))
                    .valueOrNull ??
                const [],
            chosen: _chosen,
            onTap: (id) {
              final chosen = _chosen;
              if (chosen == null) {
                _openOrder(id);
              } else {
                setState(() => chosen.remove(id) || chosen.add(id));
              }
            },
            onCancel: _cancelChosen,
            onOpen: _openOrder,
            onTillSales: switch (widget.workplaceId) {
              null => null,
              final shop => () => pushWithHorizontalTransition<void>(
                context,
                TillSalesPage(workplaceId: shop),
              ),
            },
            onFinished: () => pushWithHorizontalTransition<void>(
              context,
              FinishedOrdersPage(
                workplaceId: widget.workplaceId,
                onOpen: _openOrder,
              ),
            ),
            tone: tone,
            orders: list,
            canWork: widget.canWork,
            fresh: _fresh,
            busy: _busy,
            onMove: _move,
            onHandOver: (o) => _handOver(o),
          ),
        ),
      ),
    );
  }
}

const _lanes = <(String, String, bool Function(ShopOrderView))>[
  ('NEW', 'New', _isNew),
  ('ACCEPTED', 'Accepted', _isAccepted),
  ('PACKED', 'Packed', _isPacked),
  ('WAITING', 'Ready or on the way', _isWaiting),
];
bool _isNew(ShopOrderView o) => o.stage == null;
bool _isAccepted(ShopOrderView o) => o.stage == 'ACCEPTED';
bool _isPacked(ShopOrderView o) => o.stage == 'PACKED';
bool _isWaiting(ShopOrderView o) =>
    o.stage == 'READY' || o.stage == 'OUT_FOR_DELIVERY';

class _Upper extends StatelessWidget {
  const _Upper({
    required this.tone,
    required this.storeName,
    required this.orders,
    required this.canWork,
    required this.onScan,
    required this.choosing,
    required this.onChoose,
  });
  final bool choosing;
  final VoidCallback onChoose;
  final AzTwoTone tone;
  final String? storeName;
  final List<ShopOrderView>? orders;
  final bool canWork;
  final VoidCallback onScan;

  @override
  Widget build(BuildContext context) {
    final ink = tone.upper.textPrimary;
    final soft = tone.upper.textSecondary;
    final list = orders ?? const <ShopOrderView>[];
    final waiting = list.where(_isNew).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (storeName != null)
            Text(storeName!, style: AzText.bodyS.copyWith(color: soft)),
          const SizedBox(height: 4),
          Text(
            orders == null
                ? '…'
                : waiting == 0
                ? 'No new orders'
                : waiting == 1
                ? '1 new order'
                : '$waiting new orders',
            key: const ValueKey('shop-orders-headline'),
            style: AzText.display.copyWith(color: ink, fontSize: 28),
          ),
          const SizedBox(height: 4),
          Text(
            '${list.length} open · pickup and delivery',
            style: AzText.bodyS.copyWith(color: soft),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final lane in _lanes)
                _Pill(
                  tone: tone,
                  label: lane.$2,
                  count: list.where(lane.$3).length,
                ),
            ],
          ),
          if (canWork) ...[
            const SizedBox(height: 14),
            AzFrameActionRow(
              children: [
                AzFrameAction(
                  key: const ValueKey('shop-orders-scan'),
                  icon: HugeIconsStroke.qrCode,
                  label: 'Scan a customer’s QR',
                  primary: true,
                  onTap: onScan,
                ),
                if (list.length > 1)
                  AzFrameAction(
                    key: const ValueKey('shop-orders-choose'),
                    icon: choosing
                        ? HugeIconsStroke.cancel01
                        : HugeIconsStroke.checkList,
                    label: choosing ? 'Stop choosing' : 'Cancel several',
                    onTap: onChoose,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.tone, required this.label, required this.count});
  final AzTwoTone tone;
  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    final ink = tone.upper.textPrimary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: ShapeDecoration(
        color: tone.chipFill,
        shape: const StadiumBorder(),
      ),
      child: Text(
        '$label · $count',
        style: AzText.bodyS.copyWith(color: ink, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _Lanes extends StatelessWidget {
  const _Lanes({
    required this.tone,
    required this.orders,
    required this.canWork,
    required this.fresh,
    required this.busy,
    required this.onMove,
    required this.onHandOver,
    required this.problems,
    required this.chosen,
    required this.onTap,
    required this.onCancel,
    required this.onOpen,
    required this.onFinished,
    required this.onTillSales,
  });
  final VoidCallback? onTillSales;
  final List<ShopProblem> problems;
  final Set<String>? chosen;
  final ValueChanged<String> onTap;
  final ValueChanged<List<ShopOrderView>> onCancel;
  final ValueChanged<String> onOpen;
  final VoidCallback onFinished;
  final AzTwoTone tone;
  final List<ShopOrderView> orders;
  final bool canWork;
  final Set<String> fresh;
  final Set<String> busy;
  final void Function(ShopOrderView, String) onMove;
  final void Function(ShopOrderView) onHandOver;

  @override
  Widget build(BuildContext context) {
    final ink = tone.lowerInk;
    final soft = tone.lowerSecondaryInk;
    final look = SettingsLook.of(tone);
    final ticked = chosen == null
        ? const <ShopOrderView>[]
        : [
            for (final o in orders)
              if (chosen!.contains(o.id)) o,
          ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (chosen != null) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 4, 10),
              child: Text(
                'Tap the orders to cancel.',
                style: AzText.body.copyWith(color: ink),
              ),
            ),
            SettingsButton(
              key: const ValueKey('shop-orders-cancel-chosen'),
              look: look,
              solid: true,
              label: ticked.length < 2
                  ? 'Cancel ${ticked.length} order${ticked.length == 1 ? '' : 's'}'
                  : 'Cancel ${ticked.length} orders',
              onTap: ticked.isEmpty ? null : () => onCancel(ticked),
            ),
          ] else if (problems.isNotEmpty) ...[
            const SizedBox(height: 12),
            SettingsCard(
              tone: tone,
              children: [
                for (final p in problems)
                  SettingsRow(
                    key: ValueKey('shop-problem-${p.id}'),
                    look: look,
                    icon: HugeIconsStroke.alert02,
                    title: p.what.words,
                    subtitle: [
                      ?p.customerName,
                      p.wish,
                      ?whenWords(p.createdAt),
                    ].join(' · '),
                    onTap: p.orderId == null ? null : () => onOpen(p.orderId!),
                  ),
              ],
            ),
          ],
          if (orders.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 24, 8, 24),
              child: Text(
                'Nothing to pack. New orders appear here, with a buzz.',
                key: const ValueKey('shop-orders-empty'),
                style: AzText.body.copyWith(color: soft),
              ),
            ),
          for (final lane in _lanes) ...[
            if (orders.any(lane.$3)) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
                child: Text(
                  lane.$2,
                  key: ValueKey('shop-lane-${lane.$1}'),
                  style: AzText.title.copyWith(color: ink),
                ),
              ),
              for (final o in orders.where(lane.$3))
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _OrderTile(
                    tone: tone,
                    order: o,
                    canWork: canWork,
                    fresh: fresh.contains(o.id),
                    busy: busy.contains(o.id),
                    chosen: chosen?.contains(o.id),
                    onTap: () => onTap(o.id),
                    onMove: (stage) => onMove(o, stage),
                    onHandOver: () => onHandOver(o),
                  ),
                ),
            ],
          ],
          const SizedBox(height: 8),
          SettingsCard(
            tone: tone,
            children: [
              SettingsRow(
                key: const ValueKey('shop-orders-finished'),
                look: look,
                icon: HugeIconsStroke.clock01,
                title: 'Finished orders',
                onTap: onFinished,
              ),
              if (onTillSales != null)
                SettingsRow(
                  key: const ValueKey('shop-orders-till-sales'),
                  look: look,
                  icon: HugeIconsStroke.invoice01,
                  title: 'Till sales',
                  onTap: onTillSales,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OrderTile extends StatelessWidget {
  const _OrderTile({
    required this.tone,
    required this.order,
    required this.canWork,
    required this.fresh,
    required this.busy,
    required this.onMove,
    required this.onHandOver,
    required this.onTap,
    this.chosen,
  });

  /// Whether it is ticked; null while nobody is choosing.
  final bool? chosen;
  final VoidCallback onTap;
  final AzTwoTone tone;
  final ShopOrderView order;
  final bool canWork;
  final bool fresh;
  final bool busy;
  final ValueChanged<String> onMove;
  final VoidCallback onHandOver;

  @override
  Widget build(BuildContext context) {
    final ink = tone.lowerInk;
    final soft = tone.lowerSecondaryInk;
    final next = order.nextStage;
    final tags = [
      order.isDelivery ? 'Delivery' : 'Pickup',
      ?order.courierLabel,
      if (order.branchNeeded) 'No branch yet' else ?order.branch?.label,
      if (order.customerName != null) order.orderRef,
    ];
    final pictures = [for (final l in order.lines) ?l.imageUrl].take(4);
    final look = SettingsLook.of(tone);
    final shape = ContinuousRectangleBorder(
      borderRadius: BorderRadius.circular(32),
      side: fresh || (chosen ?? false)
          ? BorderSide(color: ink, width: 2)
          : BorderSide.none,
    );
    return AnimatedContainer(
      key: ValueKey('shop-order-${order.id}'),
      duration: const Duration(milliseconds: 300),
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(color: tone.lowerCard, shape: shape),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ValueKey('shop-order-open-${order.id}'),
          customBorder: shape,
          onTap: () {
            AzamanHaptics.nav();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: _inside(ink, soft, next, tags, pictures, look),
          ),
        ),
      ),
    );
  }

  Widget _inside(
    Color ink,
    Color soft,
    String? next,
    List<String> tags,
    Iterable<String> pictures,
    SettingsLook look,
  ) {
    return Semantics(
      selected: chosen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: AzFitText(
                  order.customerName ?? order.orderRef,
                  maxLines: 2,
                  largeLines: 1,
                  style: AzText.title.copyWith(color: ink),
                ),
              ),
              if (fresh)
                Container(
                  key: const ValueKey('shop-order-fresh'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: ShapeDecoration(
                    color: ink,
                    shape: const StadiumBorder(),
                  ),
                  child: Text(
                    'New',
                    style: AzText.label.copyWith(color: tone.lowerCard),
                  ),
                ),
              if (chosen != null) ...[
                const SizedBox(width: 10),
                Icon(
                  chosen!
                      ? HugeIconsSolid.checkmarkCircle02
                      : HugeIconsStroke.circle,
                  size: 22,
                  color: ink,
                ),
              ],
            ],
          ),
          if (pictures.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Wrap(
                spacing: 6,
                children: [
                  for (final url in pictures)
                    OnePicture(url: url, look: look, side: 46),
                ],
              ),
            ),
          const SizedBox(height: 4),
          Text(
            order.itemsLine,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: AzText.body.copyWith(color: ink),
          ),
          const SizedBox(height: 4),
          Text(
            '${order.moneyLabel ?? '—'} · ${order.paymentWord}',
            style: AzText.body.copyWith(
              color: ink,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(tags.join(' · '), style: AzText.bodyS.copyWith(color: soft)),
          if (order.staffCanSeeDestination &&
              order.deliveryAddress != null) ...[
            const SizedBox(height: 4),
            Text(
              [
                order.deliveryAddress!.oneLine,
                if (order.deliveryAddress!.landmark != null)
                  order.deliveryAddress!.landmark!,
                if (order.deliveryAddress!.phone != null)
                  order.deliveryAddress!.phone!,
              ].join(' · '),
              style: AzText.bodyS.copyWith(color: soft),
            ),
          ],
          if (order.staffCustomerNotes case final note?) ...[
            const SizedBox(height: 4),
            Text(
              '“$note”',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AzText.body.copyWith(color: ink),
            ),
          ],
          if (canWork && order.pickupLocked && !order.handedOver) ...[
            const SizedBox(height: 8),
            Text(pickupLockedHint, style: AzText.bodyS.copyWith(color: ink)),
          ],
          if (canWork &&
              chosen == null &&
              (next != null || order.canRelease)) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                if (next != null)
                  Expanded(
                    child: FilledButton(
                      key: ValueKey('shop-order-next-${order.id}'),
                      onPressed: busy
                          ? null
                          : order.reviewDelivery
                          ? onTap
                          : () => onMove(next),
                      style: FilledButton.styleFrom(
                        backgroundColor: ink,
                        foregroundColor: tone.lowerCard,
                        shape: const StadiumBorder(),
                      ),
                      child: Text(
                        order.reviewDelivery
                            ? 'Review delivery'
                            : shopActionWord(next),
                      ),
                    ),
                  ),
                if (next != null && order.canRelease) const SizedBox(width: 8),
                if (order.canRelease)
                  Expanded(
                    child: OutlinedButton(
                      key: ValueKey('shop-order-handover-${order.id}'),
                      onPressed: busy ? null : onHandOver,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ink,
                        side: BorderSide(color: ink),
                        shape: const StadiumBorder(),
                      ),
                      child: const Text('Hand over'),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// What was handed over or cancelled, newest first.
class FinishedOrdersPage extends ConsumerWidget {
  const FinishedOrdersPage({
    super.key,
    required this.workplaceId,
    required this.onOpen,
  });
  final String? workplaceId;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = ref.watch(staffDoneShopOrdersProvider(workplaceId));
    return SettingsPage(
      title: 'Finished',
      onRefresh: () =>
          ref.refresh(staffDoneShopOrdersProvider(workplaceId).future),
      lower: (context, tone, look) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: switch (read) {
          AsyncValue(:final value?) when value.isEmpty => SettingsNote(
            'Orders you handed over or cancelled stand here.',
            look: look,
          ),
          AsyncValue(:final value?) => SettingsCard(
            tone: tone,
            children: [
              for (final o in value)
                SettingsRow(
                  key: ValueKey('finished-${o.id}'),
                  look: look,
                  icon: o.isCancelled
                      ? HugeIconsStroke.cancelCircle
                      : HugeIconsStroke.checkmarkCircle02,
                  title: o.customerName ?? o.orderRef,
                  subtitle: [
                    o.isCancelled ? 'Cancelled' : 'Handed over',
                    ?whenWords(o.createdAt),
                  ].join(' · '),
                  value: o.moneyLabel ?? '—',
                  onTap: () => onOpen(o.id),
                ),
            ],
          ),
          AsyncError() => SettingsProblem(
            tone: tone,
            text: 'The orders did not load.',
            onRetry: () =>
                ref.invalidate(staffDoneShopOrdersProvider(workplaceId)),
          ),
          _ => const AzLoadingRows(rows: 4),
        },
      ),
    );
  }
}

const _reviewPickup =
    'Refresh the orders and check the order details before handing over.';
const _uncertainPickup =
    'Handover not confirmed. Check open and finished orders before trying again. Do not charge or release twice.';

String? pickupWorker(AuthProvider auth) {
  final user = auth.user;
  return auth.isAuthenticated &&
          !auth.sessionUnconfirmed &&
          user != null &&
          user.id.trim().isNotEmpty &&
          user.token.isNotEmpty
      ? user.id
      : null;
}

ShopOrderView? _boardOrder(WidgetRef ref, String? store, String id) {
  final list = ref.read(staffShopOrdersProvider(store));
  if (list.hasError || list.isLoading) return null;
  return list.asData?.value.where((o) => o.id == id).singleOrNull;
}

/// The hand-over sheet: the customer's six-digit code or QR, then the server
/// decides. Shared by the store orders screen and the Work mode pickups tab.
/// [workplaceId] is the store handing over; the sheet keeps it while open.
/// Returns the order once the server has handed it over, else null.
Future<ShopOrderView?> showShopHandoverSheet(
  BuildContext context,
  WidgetRef ref,
  ShopOrderView order, {
  required bool Function() canWork,
  bool detail = false,
  String? workplaceId,
  String? prefill,
  Future<String?> Function(BuildContext)? scanner,
}) {
  final worker = pickupWorker(ref.read(authProvider));
  bool allowed() {
    if (!context.mounted ||
        !canWork() ||
        worker == null ||
        pickupWorker(ref.read(authProvider)) != worker) {
      return false;
    }
    if (workplaceId != null && ref.exists(handsProvider(workplaceId))) {
      final access = ref.read(handsProvider(workplaceId));
      if (access.isLoading ||
          access.hasError ||
          access.asData?.value.can('orders.manage') != true) {
        return false;
      }
    }
    return true;
  }

  String? check() {
    if (!allowed()) return _reviewPickup;
    ShopOrderView? latest;
    if (detail) {
      final read = ref.read(staffShopOrderProvider((workplaceId, order.id)));
      if (!read.isLoading && !read.hasError) latest = read.asData?.value;
    } else {
      latest = _boardOrder(ref, workplaceId, order.id);
    }
    if (latest?.pickupLocked == true || order.pickupLocked) {
      return pickupLockedHint;
    }
    if (latest == null ||
        !latest.canRelease ||
        !order.canRelease ||
        (workplaceId != null &&
            latest.storeId != null &&
            latest.storeId != workplaceId) ||
        !latest.matchesPickup(order) ||
        latest.stage != order.stage ||
        latest.payment != order.payment ||
        latest.paymentState != order.paymentState ||
        latest.courier != order.courier ||
        latest.deliveryFee?.version != order.deliveryFee?.version ||
        latest.branch?.id != order.branch?.id) {
      return _reviewPickup;
    }
    return null;
  }

  final issue = check();
  if (issue != null) {
    ScaffoldMessenger.of(context).showSnackBar(azMessage(issue));
    return Future.value();
  }
  final api = ref.read(staffShopApiProvider(workplaceId));
  return showModalBottomSheet<ShopOrderView>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _HandoverSheet(
      order: order,
      check: check,
      allowed: allowed,
      worker: worker!,
      prefill: prefill,
      scan:
          scanner ??
          (c) => Navigator.of(c).push<String>(
            MaterialPageRoute(builder: (_) => const _PickupScanPage()),
          ),
      api: api,
    ),
  );
}

class _HandoverSheet extends ConsumerStatefulWidget {
  const _HandoverSheet({
    required this.order,
    required this.prefill,
    required this.scan,
    required this.api,
    required this.worker,
    required this.allowed,
    required this.check,
  });
  final ShopOrderView order;
  final String worker;
  final bool Function() allowed;
  final String? Function() check;
  final String? prefill;
  final Future<String?> Function(BuildContext) scan;
  final ShopFulfilmentApi api;

  @override
  ConsumerState<_HandoverSheet> createState() => _HandoverSheetState();
}

class _HandoverSheetState extends ConsumerState<_HandoverSheet> {
  late final TextEditingController _code = TextEditingController(
    text: widget.prefill ?? '',
  );
  bool _collected = false;
  bool _sending = false;
  bool _scanning = false;
  bool _stopped = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    ref.listenManual(authProvider.select(pickupWorker), (_, current) {
      if (current != widget.worker) _stop(_reviewPickup);
    }, fireImmediately: true);
  }

  void _stop(String issue) {
    if (!mounted || _stopped) return;
    _code.clear();
    setState(() {
      _error = issue;
      _sending = false;
      _collected = false;
      _stopped = true;
    });
  }

  bool _ready() {
    if (!mounted ||
        _stopped ||
        _scanning ||
        _sending ||
        ModalRoute.isCurrentOf(context) != true) {
      return false;
    }
    final issue = widget.check();
    if (issue == null) return true;
    _stop(issue);
    return false;
  }

  Future<void> _scan() async {
    if (!_ready()) return;
    setState(() => _scanning = true);
    try {
      final text = await widget.scan(context);
      if (!mounted ||
          _stopped ||
          text == null ||
          ModalRoute.isCurrentOf(context) != true) {
        return;
      }
      final issue = widget.check();
      if (issue != null) return _stop(issue);
      final read = readPickupInput(text);
      if (read == null || read.orderId != widget.order.id) {
        _code.clear();
        setState(() => _error = 'Scan the QR for this order.');
        return;
      }
      setState(() {
        _error = null;
        _code.text = read.text;
      });
    } catch (_) {
      if (mounted && !_stopped) {
        setState(() => _error = 'Scan again or enter the code.');
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!_ready()) return;
    final read = readPickupInput(_code.text);
    if (read == null) {
      setState(
        () => _error = 'Enter the six-digit code or scan the customer’s QR.',
      );
      return;
    }
    if (read.orderId != null && read.orderId != widget.order.id) {
      _code.clear();
      setState(() => _error = 'That QR is for a different order.');
      return;
    }
    if (widget.order.payment == 'AT_STORE' && !_collected) {
      setState(() => _error = 'Check payment before handing over.');
      return;
    }
    _code.clear();
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final done = await widget.api.handOver(
        orderId: widget.order.id,
        code: read.text,
        collected: _collected,
      );
      if (!mounted || _stopped) return;
      if (!widget.allowed() ||
          !done.confirmsPickup(widget.order) ||
          ModalRoute.isCurrentOf(context) != true) {
        return _stop(_uncertainPickup);
      }
      Navigator.of(context).pop(done);
    } catch (e) {
      if (!mounted || _stopped) return;
      AzamanHaptics.warn();
      if (!widget.allowed()) return _stop(_reviewPickup);
      final code = e is ApiException ? e.code : null;
      if (code == 'PICKUP_LOCKED') return _stop(pickupLockedHint);
      if (code != 'PICKUP_CODE_MISMATCH' &&
          code != 'PICKUP_CODE_WRONG_ORDER' &&
          code != 'PICKUP_CODE_REQUIRED') {
        return _stop(_uncertainPickup);
      }
      setState(() {
        _sending = false;
        _error = handoverRefusal(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // The app's own colours, never the Material accent.
    final colors = ref.watch(themeProvider).colors;
    final ink = colors.textPrimary;
    final order = widget.order;
    final atStore = order.payment == 'AT_STORE';
    final busy = _sending || _scanning;
    return PopScope(
      canPop: !_sending,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          18,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _stopped ? 'Check the order' : 'Hand over ${order.orderRef}',
              style: AzText.titleL.copyWith(color: ink),
            ),
            if (!_stopped) ...[
              const SizedBox(height: 4),
              Text(
                order.itemsLine,
                style: AzText.bodyS.copyWith(color: colors.textSecondary),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('handover-code'),
                      controller: _code,
                      enabled: !busy,
                      enableSuggestions: false,
                      autocorrect: false,
                      enableIMEPersonalizedLearning: false,
                      autofocus: widget.prefill == null,
                      keyboardType: TextInputType.number,
                      onSubmitted: (_) => _send(),
                      cursorColor: ink,
                      style: AzText.titleL.copyWith(
                        color: ink,
                        letterSpacing: 2,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Customer’s code',
                        labelStyle: TextStyle(color: colors.textSecondary),
                        floatingLabelStyle: TextStyle(color: ink),
                        hintText: '6 digits',
                        hintStyle: TextStyle(color: colors.textTertiary),
                        filled: false,
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: colors.divider),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: ink, width: 2),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  IconButton.filled(
                    key: const ValueKey('handover-scan'),
                    style: IconButton.styleFrom(
                      backgroundColor: colors.softSurface,
                      foregroundColor: ink,
                    ),
                    tooltip: 'Scan the QR',
                    onPressed: busy ? null : _scan,
                    icon: const Icon(HugeIconsStroke.qrCode),
                  ),
                ],
              ),
              if (atStore) ...[
                const SizedBox(height: 10),
                CheckboxListTile(
                  key: const ValueKey('handover-collected'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _collected,
                  activeColor: ink,
                  checkColor: colors.surface,
                  side: BorderSide(color: ink, width: 1.6),
                  onChanged: busy
                      ? null
                      : (v) => setState(() => _collected = v ?? false),
                  title: Text(
                    order.currency == 'GHS'
                        ? 'I checked that a reviewer confirmed receipt'
                        : order.moneyLabel == null
                        ? 'I took the payment'
                        : 'I took the payment of ${order.moneyLabel}',
                    style: AzText.body.copyWith(color: ink),
                  ),
                ),
              ],
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                key: const ValueKey('handover-error'),
                style: AzText.bodyS.copyWith(color: colors.danger),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              height: 52,
              child: FilledButton(
                key: ValueKey(
                  _stopped ? 'handover-recheck' : 'handover-confirm',
                ),
                onPressed: busy
                    ? null
                    : _stopped
                    ? () => Navigator.of(context).pop()
                    : _send,
                style: FilledButton.styleFrom(
                  backgroundColor: ink,
                  foregroundColor: colors.surface,
                  disabledBackgroundColor: ink.withValues(alpha: 0.3),
                  shape: const StadiumBorder(),
                ),
                child: Text(
                  _sending
                      ? 'Checking…'
                      : _stopped
                      ? 'Close and refresh'
                      : 'Hand over',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The camera, reading one pickup QR and returning its text.
class _PickupScanPage extends StatefulWidget {
  const _PickupScanPage();

  @override
  State<_PickupScanPage> createState() => _PickupScanPageState();
}

class _PickupScanPageState extends State<_PickupScanPage>
    with HideAssistant<_PickupScanPage> {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );
  bool _done = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done || !mounted || ModalRoute.isCurrentOf(context) != true) return;
    final text = capture.barcodes.singleOrNull?.rawValue;
    if (text == null || readPickupInput(text)?.orderId == null) return;
    _done = true;
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Scan the customer’s QR'),
      ),
      body: MobileScanner(controller: _controller, onDetect: _onDetect),
    );
  }
}
