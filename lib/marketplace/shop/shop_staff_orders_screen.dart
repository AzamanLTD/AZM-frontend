/// The store's orders after checkout, for the people who pack and hand
/// them over (orders.view to see them, orders.manage to work them).
///
/// Four lanes, the same steps the customer sees: New, Accepted, Packed, and
/// Ready or on the way. Each order moves one step at a time; handing it over
/// needs the customer's six-digit code or their QR (typed, or read by the
/// camera), and an order paid at the store also needs the payment taken.
///
/// The screen joins the store's orders room (join_business_orders) while it
/// is open. A new order buzzes: a strong haptic, the system alert sound
/// (which can be turned off here), a note at the bottom and a highlight on
/// the order. It also asks the server every 30 seconds, in case the socket
/// is down.
library;

import 'package:azaman/assistant/assistant_routes.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/az_fit_text.dart';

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
        if (mounted) {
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
        SnackBar(
          key: const ValueKey('shop-orders-new-note'),
          content: Text(orderRef == null ? 'New order' : 'New order $orderRef'),
        ),
      );
  }

  Future<void> _move(ShopOrderView order, String stage) async {
    final store = widget.workplaceId;
    setState(() => _busy.add(order.id));
    try {
      await ref.read(staffShopApiProvider(store)).moveStage(order.id, stage);
      AzamanHaptics.confirm();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(handoverRefusal(e))));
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

  Future<void> _handOver(ShopOrderView? order, {String? prefill}) async {
    final store = widget.workplaceId;
    final done = await showShopHandoverSheet(
      context,
      ref,
      order,
      workplaceId: store,
      prefill: prefill,
      scanner: _scan,
    );
    if (!mounted) return;
    ref.invalidate(staffShopOrdersProvider(store));
    if (done != null) {
      AzamanHaptics.confirm();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('${done.orderRef} handed over')));
    }
  }

  /// The QR alone names the order: scan first, then confirm.
  Future<void> _scanAny() async {
    final text = await _scan(context);
    if (text == null || !mounted) return;
    final read = readPickupInput(text);
    if (read?.orderId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('That is not an Azaman pickup QR.')),
      );
      return;
    }
    final orders =
        ref.read(staffShopOrdersProvider(widget.workplaceId)).asData?.value ??
        const [];
    final order = orders.where((o) => o.id == read!.orderId).firstOrNull;
    await _handOver(order, prefill: read!.text);
  }

  @override
  Widget build(BuildContext context) {
    final orders = ref.watch(staffShopOrdersProvider(widget.workplaceId));
    final soundOn = ref.watch(shopOrdersSoundOnProvider);
    return Scaffold(
      body: AzTwoToneFrame(
        title: 'Store orders',
        titleKey: const ValueKey('shop-orders-title'),
        onRefresh: () =>
            ref.refresh(staffShopOrdersProvider(widget.workplaceId).future),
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
        ),
        lower: (context, tone) => orders.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'The orders did not load. Pull to try again.',
              style: AzText.body.copyWith(color: tone.lowerInk),
            ),
          ),
          data: (list) => _Lanes(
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
  });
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
            AzFrameAction(
              key: const ValueKey('shop-orders-scan'),
              icon: HugeIconsStroke.qrCode,
              label: 'Scan a customer’s QR',
              primary: true,
              onTap: onScan,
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
  });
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
    if (orders.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 40),
        child: Text(
          'Nothing to pack. New orders appear here, with a buzz.',
          key: const ValueKey('shop-orders-empty'),
          style: AzText.body.copyWith(color: soft),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
                    onMove: (stage) => onMove(o, stage),
                    onHandOver: () => onHandOver(o),
                  ),
                ),
            ],
          ],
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
  });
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
    final payment = switch (order.payment) {
      'PAID' => 'Paid',
      'AT_STORE' when order.currency == 'GHS' => 'External payment',
      'AT_STORE' => 'Pay at the store',
      _ => 'Awaiting payment',
    };
    final next = order.nextStage;
    final tags = [
      order.isDelivery ? 'Delivery' : 'Pickup',
      payment,
      if (order.customerName != null) order.customerName!,
    ];
    return AnimatedContainer(
      key: ValueKey('shop-order-${order.id}'),
      duration: const Duration(milliseconds: 300),
      padding: const EdgeInsets.all(14),
      decoration: ShapeDecoration(
        color: tone.lowerCard,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(32),
          side: fresh ? BorderSide(color: ink, width: 2) : BorderSide.none,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: AzFitText(
                  order.orderRef,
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
              if (order.moneyLabel != null) ...[
                const SizedBox(width: 8),
                Text(
                  order.moneyLabel!,
                  style: AzText.title.copyWith(color: ink),
                ),
              ],
            ],
          ),
          const SizedBox(height: 4),
          Text(
            order.itemsLine,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: AzText.body.copyWith(color: ink),
          ),
          const SizedBox(height: 4),
          Text(tags.join(' · '), style: AzText.bodyS.copyWith(color: soft)),
          if (order.deliveryAddress != null) ...[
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
          if (canWork && (next != null || order.canHandOver)) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                if (next != null)
                  Expanded(
                    child: FilledButton(
                      key: ValueKey('shop-order-next-${order.id}'),
                      onPressed: busy ? null : () => onMove(next),
                      style: FilledButton.styleFrom(
                        backgroundColor: ink,
                        foregroundColor: tone.lowerCard,
                        shape: const StadiumBorder(),
                      ),
                      child: Text(shopActionWord(next)),
                    ),
                  ),
                if (next != null && order.canHandOver) const SizedBox(width: 8),
                if (order.canHandOver)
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

/// The hand-over sheet: the customer's six-digit code or QR, then the server
/// decides. Shared by the store orders screen and the Work mode pickups tab.
/// [workplaceId] is the store handing over; the sheet keeps it while open.
/// Returns the order once the server has handed it over, else null.
Future<ShopOrderView?> showShopHandoverSheet(
  BuildContext context,
  WidgetRef ref,
  ShopOrderView? order, {
  String? workplaceId,
  String? prefill,
  Future<String?> Function(BuildContext)? scanner,
}) {
  return showModalBottomSheet<ShopOrderView>(
    context: context,
    isScrollControlled: true,
    backgroundColor: ref.read(themeProvider).colors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _HandoverSheet(
      order: order,
      prefill: prefill,
      scan:
          scanner ??
          (c) => Navigator.of(c).push<String>(
            MaterialPageRoute(builder: (_) => const _PickupScanPage()),
          ),
      api: ref.read(staffShopApiProvider(workplaceId)),
    ),
  );
}

class _HandoverSheet extends ConsumerStatefulWidget {
  const _HandoverSheet({
    required this.order,
    required this.prefill,
    required this.scan,
    required this.api,
  });
  final ShopOrderView? order;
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
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final read = readPickupInput(_code.text);
    if (read == null) {
      setState(
        () => _error = 'Enter the six-digit code or scan the customer’s QR.',
      );
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final done = await widget.api.handOver(
        orderId: widget.order?.id,
        code: read.text,
        collected: _collected,
      );
      if (mounted) Navigator.of(context).pop(done);
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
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
    final atStore = order?.payment == 'AT_STORE';
    return Padding(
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
            order == null ? 'Hand over' : 'Hand over ${order.orderRef}',
            style: AzText.titleL.copyWith(color: ink),
          ),
          if (order != null) ...[
            const SizedBox(height: 4),
            Text(
              order.itemsLine,
              style: AzText.bodyS.copyWith(color: colors.textSecondary),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('handover-code'),
                  controller: _code,
                  autofocus: widget.prefill == null,
                  keyboardType: TextInputType.number,
                  onSubmitted: (_) => _send(),
                  cursorColor: ink,
                  style: AzText.titleL.copyWith(color: ink, letterSpacing: 2),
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
                onPressed: () async {
                  final text = await widget.scan(context);
                  if (text != null && mounted) {
                    setState(() => _code.text = text);
                  }
                },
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
              onChanged: (v) => setState(() => _collected = v ?? false),
              title: Text(
                order!.currency == 'GHS'
                    ? 'I checked that a reviewer confirmed receipt'
                    : order.moneyLabel == null
                    ? 'I took the payment'
                    : 'I took the payment of ${order.moneyLabel}',
                style: AzText.body.copyWith(color: ink),
              ),
            ),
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
              key: const ValueKey('handover-confirm'),
              onPressed: _sending ? null : _send,
              style: FilledButton.styleFrom(
                backgroundColor: ink,
                foregroundColor: colors.surface,
                disabledBackgroundColor: ink.withValues(alpha: 0.3),
                shape: const StadiumBorder(),
              ),
              child: Text(_sending ? 'Checking…' : 'Hand over'),
            ),
          ),
        ],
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

class _PickupScanPageState extends State<_PickupScanPage> with HideAssistant<_PickupScanPage> {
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
    final text = capture.barcodes.firstOrNull?.rawValue;
    if (_done || text == null || readPickupInput(text) == null) return;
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
