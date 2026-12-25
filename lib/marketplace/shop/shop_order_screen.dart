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

import 'package:azaman/external_payments/external_payments_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/receipt/az_receipt_data.dart';
import 'package:azaman/widgets/receipt/az_receipt_share.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';

class ShopOrderScreen extends ConsumerStatefulWidget {
  const ShopOrderScreen({super.key, required this.orderId});
  final String orderId;

  @override
  ConsumerState<ShopOrderScreen> createState() => _ShopOrderScreenState();
}

class _ShopOrderScreenState extends ConsumerState<ShopOrderScreen> {
  late final void Function(Map<String, dynamic>, String) _onEvent;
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
        const SnackBar(content: Text('The receipt could not be shared.')),
      );
    }
  }

  Future<void> _newCode() async {
    if (_renewing) return;
    setState(() => _renewing = true);
    try {
      await ref.read(shopFulfilmentApiProvider).newPickupCode(widget.orderId);
      if (!mounted) return;
      ref.invalidate(myShopOrderProvider(widget.orderId));
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(const SnackBar(content: Text('Your new code is ready.')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text('A new code could not be made. Try again.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _renewing = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _onEvent = (payload, event) {
      if (!mounted || payload['orderId']?.toString() != widget.orderId) return;
      ref.invalidate(myShopOrderProvider(widget.orderId));
    };
    SocketService.instance.onShopOrderEvent(_onEvent);
  }

  @override
  void dispose() {
    SocketService.instance.removeShopOrderEventListener(_onEvent);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final order = ref.watch(myShopOrderProvider(widget.orderId));
    return AzTwoToneFrame(
      title: 'Your order',
      titleKey: const ValueKey('shop-order-title'),
      onRefresh: () => ref.refresh(myShopOrderProvider(widget.orderId).future),
      upper: (context, tone) => order.when(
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
          onNewCode: _newCode,
          sharing: _sharing,
          onShareReceipt: () => _shareReceipt(o),
        ),
      ),
      lower: (context, tone) => order.maybeWhen(
        data: (o) => _Lower(order: o, tone: tone),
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
    final code = order.pickupCode;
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
            shopStageWord(order.stage),
            key: const ValueKey('shop-order-stage'),
            style: AzText.display.copyWith(color: ink, fontSize: 30),
          ),
          if (code != null && order.pickupLocked) ...[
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

class _Lower extends StatelessWidget {
  const _Lower({required this.order, required this.tone});
  final ShopOrderView order;
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) {
    final ink = tone.lowerInk;
    final soft = tone.lowerSecondaryInk;
    final card = ShapeDecoration(
      color: tone.lowerCard,
      shape: ContinuousRectangleBorder(borderRadius: BorderRadius.circular(32)),
    );
    final steps = order.steps.isEmpty
        ? const [ShopStep('PLACED', true)]
        : order.steps;
    final payment = switch (order.payment) {
      'PAID' => 'Paid · held until you have it',
      'AT_STORE' when order.currency == 'GHS' => 'External payment',
      'AT_STORE' =>
        order.isDelivery ? 'Pay the rider or the store' : 'Pay at the store',
      _ => 'Not paid yet',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            key: const ValueKey('shop-order-steps'),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            decoration: card,
            child: Column(
              children: [
                for (var i = 0; i < steps.length; i++)
                  _StepRow(
                    step: steps[i],
                    last: i == steps.length - 1,
                    current:
                        steps[i].done &&
                        (i == steps.length - 1 || !steps[i + 1].done),
                    ink: ink,
                    soft: soft,
                    track: tone.lowerTrack,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: card,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final line in order.lines)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '${line.quantity} × ${line.name}',
                      style: AzText.body.copyWith(color: ink),
                    ),
                  ),
                if (order.moneyLabel != null)
                  Text(
                    order.moneyLabel!,
                    style: AzText.titleL.copyWith(color: ink),
                  ),
                const SizedBox(height: 4),
                Text(payment, style: AzText.bodyS.copyWith(color: soft)),
                if (order.currency == 'GHS' && order.payment == 'AT_STORE')
                  ShopReceiptButton(orderId: order.id),
              ],
            ),
          ),
          if (order.deliveryAddress != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: card,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(HugeIconsStroke.location01, size: 20, color: ink),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          order.deliveryAddress!.oneLine,
                          style: AzText.body.copyWith(color: ink),
                        ),
                        if (order.deliveryAddress!.landmark != null)
                          Text(
                            order.deliveryAddress!.landmark!,
                            style: AzText.bodyS.copyWith(color: soft),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.step,
    required this.last,
    required this.current,
    required this.ink,
    required this.soft,
    required this.track,
  });
  final ShopStep step;
  final bool last;
  final bool current;
  final Color ink;
  final Color soft;
  final Color track;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '${shopStageWord(step.stage)}, ${step.done ? 'done' : 'not yet'}',
      excludeSemantics: true,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 22,
              child: Column(
                children: [
                  Container(
                    width: 14,
                    height: 14,
                    margin: const EdgeInsets.only(top: 3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: step.done ? ink : Colors.transparent,
                      border: Border.all(
                        color: step.done ? ink : track,
                        width: 2,
                      ),
                    ),
                  ),
                  if (!last)
                    Expanded(
                      child: Container(
                        width: 2,
                        margin: const EdgeInsets.symmetric(vertical: 2),
                        color: step.done ? ink : track,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text(
                  shopStageWord(step.stage),
                  style: AzText.body.copyWith(
                    color: step.done ? ink : soft,
                    fontWeight: current ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
