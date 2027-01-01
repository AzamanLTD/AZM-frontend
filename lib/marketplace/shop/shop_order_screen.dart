/// A customer's store order: where it is, and the code that collects it.
///
/// Two tones, like the rest of the app: the store, the step it has reached
/// and (while the order is open) the pickup QR with its six digits on the
/// mode's panel; the steps, what was bought and where it goes on the
/// card-colour tone. The page follows the order live (shop_order_updated,
/// sent to the customer's own room) and on pull to refresh.
///
/// After five wrong codes at the counter the handover is locked: the QR is
/// replaced by a note and "Get a new code", which retires the old code and
/// opens the handover again. The same button stays under an open code, for a
/// customer who thinks someone else has seen it.
library;

import 'package:azaman/widgets/az_message.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:azaman/marketplace/shop/my_order_body.dart';
import 'package:azaman/marketplace/shop/product_question_screen.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/receipt/az_receipt_data.dart';
import 'package:azaman/widgets/receipt/az_receipt_share.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';

class ShopOrderScreen extends ConsumerStatefulWidget {
  const ShopOrderScreen({
    super.key,
    required this.orderId,
    this.expectedPurchase,
  });
  final ({String store, String reference})? expectedPurchase;
  final String orderId;

  @override
  ConsumerState<ShopOrderScreen> createState() => _ShopOrderScreenState();
}

// A delivery and a counter pickup share the same handover protocol.
// An old code must never survive a cancellation or a completed handover.
String? _handoverCode(ShopOrderView order) {
  final code = order.pickupCode;
  if (order.isCancelled ||
      order.handedOver ||
      order.awaitingShop ||
      !const {'PAID', 'AWAITING_PAYMENT'}.contains(order.status) ||
      code == null ||
      !RegExp(r'^\d{6}$').hasMatch(code) ||
      order.pickupQr != 'azaman-pickup:v1:${order.id}:$code') {
    return null;
  }
  return code;
}

class _ShopOrderScreenState extends ConsumerState<ShopOrderScreen>
    with WidgetsBindingObserver {
  late final void Function(Map<String, dynamic>, String) _onEvent;
  late final StreamSubscription<void> _connections;
  final _details = GlobalKey();
  ({String customer, String store, String order, String text})? _feeDraft;

  Future<void> _message(ShopOrderView order) async {
    final customer = ref.read(authProvider).user?.id;
    final store = order.storeId;
    if (store == null || order.id != widget.orderId) return;
    final draft = _feeDraft;
    _feeDraft = null;
    final same =
        draft != null &&
        draft.customer == customer &&
        draft.store == store &&
        draft.order == order.id;
    final result = await pushWithHorizontalTransition<String>(
      context,
      ProductQuestionScreen.support(
        businessId: store,
        name: order.storeName!,
        canReply: true,
        orderId: order.id,
        feeReviewDraft: customer == null ? null : (same ? draft.text : ''),
      ),
    );
    if (customer == null ||
        result == null ||
        !mounted ||
        widget.orderId != order.id ||
        ref.read(authProvider).user?.id != customer) {
      return;
    }
    // A chat shortcut is never a fee decision. Keep the unsent words on
    // this one order and reload before revealing the current controls.
    _feeDraft = (
      customer: customer,
      store: store,
      order: order.id,
      text: result,
    );
    try {
      final fresh = await ref.refresh(myShopOrderProvider(order.id).future);
      if (!mounted ||
          fresh.id != order.id ||
          fresh.storeId != store ||
          ref.read(authProvider).user?.id != customer) {
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || widget.orderId != order.id) return;
        final target = _details.currentContext;
        if (target != null) Scrollable.ensureVisible(target);
      });
    } catch (_) {
      // The order page renders its normal retry state.
    }
  }

  bool _renewing = false;
  bool _sharing = false;

  Future<void> _shareReceipt(ShopOrderView o) async {
    if (_sharing) return;
    setState(() => _sharing = true);
    final ok = await AzReceiptShare.share(
      context,
      AzReceiptData.fromShopOrder(o),
    );
    if (!mounted) return;
    setState(() => _sharing = false);
    if (!ok) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        azMessage(
          'The receipt could not be shared.',
          kind: AzMessageKind.problem,
        ),
      );
    }
  }

  Future<void> _newCode(ShopOrderView original) async {
    if (_renewing || widget.orderId != original.id) return;
    final user = ref.read(authProvider).user?.id;
    bool current() =>
        mounted &&
        widget.orderId == original.id &&
        ref.read(authProvider).user?.id == user;
    final provider = myShopOrderProvider(original.id);
    setState(() => _renewing = true);
    var received = false;
    try {
      final reply = await ref
          .read(shopFulfilmentApiProvider)
          .newPickupCode(original.id);
      if (!current()) return;
      received = true;
      // The delivery could have been completed or another device could have
      // replaced this code while we waited for the reply.
      final latest = await ref.refresh(provider.future);
      if (!mounted || !current()) return;
      final code = _handoverCode(reply);
      final ready =
          reply.id == original.id &&
          reply.fulfilment == original.fulfilment &&
          latest.fulfilment == original.fulfilment &&
          !reply.pickupLocked &&
          !latest.pickupLocked &&
          code != null &&
          code != original.pickupCode &&
          code == _handoverCode(latest);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        azMessage(
          ready
              ? 'Your new code is ready.'
              : 'The order changed. Check the latest details.',
          kind: ready ? AzMessageKind.done : AzMessageKind.care,
        ),
      );
    } catch (_) {
      if (!mounted || !current()) return;
      if (!received) ref.invalidate(provider);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        azMessage(
          received
              ? 'Could not verify the new code. Refresh the order.'
              : 'A new code could not be made. Try again.',
          kind: AzMessageKind.problem,
        ),
      );
    } finally {
      if (mounted) setState(() => _renewing = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      ref.invalidate(myShopOrderProvider(widget.orderId));
    }
  }

  @override
  void initState() {
    super.initState();
    ref.listenManual(authProvider.select((a) => a.user?.id), (_, _) {
      _feeDraft = null;
    });
    WidgetsBinding.instance.addObserver(this);
    _onEvent = (payload, event) {
      if (!mounted || payload['orderId']?.toString() != widget.orderId) return;
      ref.invalidate(myShopOrderProvider(widget.orderId));
    };
    SocketService.instance.onShopOrderEvent(_onEvent);
    // The socket cannot replay delivery or handover changes missed offline.
    _connections = SocketService.instance.connections.listen((_) {
      if (mounted) ref.invalidate(myShopOrderProvider(widget.orderId));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_connections.cancel());
    SocketService.instance.removeShopOrderEventListener(_onEvent);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final order = ref.watch(myShopOrderProvider(widget.orderId)).whenData((
      value,
    ) {
      final expected = widget.expectedPurchase;
      if (expected != null &&
          (value.storeId != expected.store ||
              value.supportReference != expected.reference)) {
        throw const FormatException(
          'The order does not match this conversation.',
        );
      }
      return value;
    });
    return AzTwoToneFrame(
      title: 'Your order',
      titleKey: const ValueKey('shop-order-title'),
      onRefresh: () => ref.refresh(myShopOrderProvider(widget.orderId).future),
      upper: (context, tone) => order.when(
        skipLoadingOnRefresh: false,
        loading: () => const SizedBox(
          height: 240,
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (_, __) => _Problem(
          tone: tone,
          onRetry: () => ref.invalidate(myShopOrderProvider(widget.orderId)),
        ),
        data: (o) => _Upper(
          order: o,
          tone: tone,
          renewing: _renewing,
          onNewCode: () => _newCode(o),
          sharing: _sharing,
          onShareReceipt: () => _shareReceipt(o),
        ),
      ),
      lower: (context, tone) => order.maybeWhen(
        skipLoadingOnRefresh: false,
        data: (o) => MyOrderBody(
          key: _details,
          order: o,
          tone: tone,
          onMessage: () => _message(o),
        ),
        orElse: () => const SizedBox(height: 120),
      ),
    );
  }
}

class _Problem extends StatelessWidget {
  const _Problem({required this.tone, required this.onRetry});
  final AzTwoTone tone;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'This order did not load.',
          style: AzText.body.copyWith(color: tone.upper.textPrimary),
        ),
        const SizedBox(height: 12),
        AzFrameAction(
          icon: HugeIconsStroke.refresh,
          label: 'Try again',
          onTap: onRetry,
        ),
      ],
    ),
  );
}

class _Upper extends StatelessWidget {
  const _Upper({
    required this.order,
    required this.tone,
    required this.renewing,
    required this.onNewCode,
    required this.sharing,
    required this.onShareReceipt,
  });
  final bool sharing;
  final VoidCallback onShareReceipt;
  final ShopOrderView order;
  final AzTwoTone tone;
  final bool renewing;
  final VoidCallback onNewCode;

  @override
  Widget build(BuildContext context) {
    final ink = tone.upper.textPrimary;
    final soft = tone.upper.textSecondary;
    final code = _handoverCode(order);
    final grouped = code == null || code.length != 6
        ? code
        : '${code.substring(0, 3)} ${code.substring(3)}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              if (order.storeName != null) order.storeName!,
              order.isDelivery ? 'Delivery' : 'Pickup',
              order.orderRef,
            ].join(' · '),
            style: AzText.bodyS.copyWith(color: soft),
          ),
          if (order.isTesting) ...[
            const SizedBox(height: 6),
            TestingTag(ink: ink),
          ],
          const SizedBox(height: 4),
          Text(
            order.isCancelled ? 'Cancelled' : shopStageWord(order.stage),
            key: const ValueKey('shop-order-stage'),
            style: AzText.display.copyWith(color: ink, fontSize: 30),
          ),
          if (order.cancelled case final c?)
            Text(
              [
                switch (c.by) {
                  'CUSTOMER' => 'You cancelled it',
                  'SHOP' => 'The shop cancelled it',
                  _ => 'It was not paid or accepted in time',
                },
                ?c.reason,
              ].join(': '),
              key: const ValueKey('shop-order-cancelled'),
              style: AzText.body.copyWith(color: ink),
            ),
          if (renewing) ...[
            const SizedBox(height: 18),
            Text(
              'Getting a new code…',
              style: AzText.body.copyWith(color: ink),
            ),
          ] else if (code != null && order.pickupLocked) ...[
            const SizedBox(height: 18),
            Text(
              'Too many wrong codes were tried for this order, so it cannot be handed over with this code.',
              key: const ValueKey('shop-order-locked'),
              style: AzText.body.copyWith(color: ink),
            ),
            const SizedBox(height: 6),
            Text(
              'Get a new code, then show it to collect your order. The old code will stop working.',
              style: AzText.bodyS.copyWith(color: soft),
            ),
            const SizedBox(height: 14),
            _NewCodeButton(busy: renewing, onTap: onNewCode, primary: true),
          ] else if (order.pickupQr != null && code != null) ...[
            const SizedBox(height: 18),
            Center(
              child: Container(
                key: const ValueKey('shop-order-qr'),
                padding: const EdgeInsets.all(16),
                decoration: ShapeDecoration(
                  // A QR reads best dark on white, in both modes.
                  color: Colors.white,
                  shape: ContinuousRectangleBorder(
                    borderRadius: BorderRadius.circular(44),
                  ),
                ),
                child: QrImageView(
                  data: order.pickupQr!,
                  version: QrVersions.auto,
                  errorCorrectionLevel: QrErrorCorrectLevel.M,
                  size: 188,
                  padding: EdgeInsets.zero,
                  eyeStyle: const QrEyeStyle(
                    eyeShape: QrEyeShape.square,
                    color: Color(0xFF111111),
                  ),
                  dataModuleStyle: const QrDataModuleStyle(
                    dataModuleShape: QrDataModuleShape.square,
                    color: Color(0xFF111111),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Center(
              child: Semantics(
                label: 'Pickup code ${code.split('').join(' ')}',
                excludeSemantics: true,
                child: Text(
                  grouped!,
                  key: const ValueKey('shop-order-code'),
                  style: AzText.display.copyWith(
                    color: ink,
                    fontSize: 34,
                    letterSpacing: 4,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Center(
              child: Text(
                order.isDelivery
                    ? 'Show this to the rider when your order arrives.'
                    : 'Show this at the counter to collect your order.',
                textAlign: TextAlign.center,
                style: AzText.bodyS.copyWith(color: soft),
              ),
            ),
            const SizedBox(height: 12),
            Center(
              child: _NewCodeButton(busy: renewing, onTap: onNewCode),
            ),
          ],
          const SizedBox(height: 12),
          Center(
            child: AzFrameAction(
              key: const ValueKey('shop-order-share-receipt'),
              icon: HugeIconsStroke.share08,
              label: sharing ? 'Preparing receipt…' : 'Share receipt',
              onTap: sharing ? null : onShareReceipt,
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _NewCodeButton extends StatelessWidget {
  const _NewCodeButton({
    required this.busy,
    required this.onTap,
    this.primary = false,
  });
  final bool busy;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) => AzFrameAction(
    key: const ValueKey('shop-order-new-code'),
    icon: HugeIconsStroke.refresh,
    label: busy ? 'Getting a new code…' : 'Get a new code',
    onTap: busy ? null : onTap,
    primary: primary,
  );
}
