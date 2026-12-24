// lib/widgets/marketplace/store_order_pay.dart
// =============================================================================
// Paying a store order from the wallet.
//
// Checkout creates the order with a held payment (an escrow) for the
// server's own price plus the Azaman fee. This sheet shows exactly those
// numbers, then asks for the second factor and funds the escrow
// (POST /escrow/fund). The money is held, not paid to the store: the store
// is paid when the buyer taps "Got it", or 3 days after the store hands the
// order over if no problem is reported. An order not paid now can be paid
// from My orders until its payment hold lapses (24 hours).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:azaman/utils/order_expiry.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/labs/lab_flags.dart';
import 'package:azaman/labs/labs_provider.dart';
import 'package:azaman/marketplace/store_price.dart'
    show cediPesewas, pesewasToGhsString;
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/rewards/checkout_vouchers.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/services/storefront_conflict_exception.dart';
import 'package:azaman/storefront/services/storefront_service.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/widgets/home/money_lock_surface.dart';
import 'package:azaman/widgets/security/second_factor.dart';

/// What the buyer approves: the order's escrow as the server created it.
class StoreOrderPayment {
  const StoreOrderPayment({
    required this.escrowId,
    required this.amountUsdc,
    required this.feeUsdc,
    required this.storeName,
    this.orderRef,
    this.itemCount,
    this.inCedi = false,
    this.amountGhs,
    this.feeGhs,
    this.orderId,
    this.businessProfileId,
  });

  final String escrowId;
  final double amountUsdc;
  final double feeUsdc;
  final String storeName;
  final String? orderRef;
  final int? itemCount;

  /// A cedi order's escrow (currency GHS), paid from the cedi wallet.
  final bool inCedi;

  /// The cedi order's exact amount and fee ("111.00") as the server sent
  /// them, or null when missing or unreadable. Never filled in with 0.
  final String? amountGhs;
  final String? feeGhs;

  /// The order and the store it is from, for vouchers at checkout. Null when
  /// the server did not send them (then no voucher is offered).
  final String? orderId;
  final String? businessProfileId;

  /// The same payment with the cedi amount and fee the server now holds. A
  /// part the server did not send stays unknown (null), never 0.
  StoreOrderPayment withCedi({String? amountGhs, String? feeGhs}) =>
      StoreOrderPayment(
        escrowId: escrowId,
        amountUsdc: amountUsdc,
        feeUsdc: feeUsdc,
        storeName: storeName,
        orderRef: orderRef,
        itemCount: itemCount,
        inCedi: inCedi,
        amountGhs: amountGhs,
        feeGhs: feeGhs,
        orderId: orderId,
        businessProfileId: businessProfileId,
      );

  double get totalUsdc =>
      double.parse((amountUsdc + feeUsdc).toStringAsFixed(6));

  /// The exact cedi total of a cedi order ("111.56"), or null when the
  /// amount or the fee is unknown: no total is computed from a missing part.
  String? get totalGhs {
    final a = cediPesewas(amountGhs);
    final f = cediPesewas(feeGhs);
    if (a == null || f == null) return null;
    return pesewasToGhsString(a + f);
  }

  /// Shown wherever a cedi figure is unknown.
  static const unknown = '—';

  static String _ghs(String? v) => AzMoney.ghsExact(v) ?? unknown;

  /// Whether the buyer can be asked to pay: a cedi order only when its
  /// total is known.
  bool get canPay => !inCedi || totalGhs != null;

  /// What the buyer pays, as shown on the Pay button: "GH₵ 111.56" for a
  /// cedi order ("—" when unknown), "$12.56" for a USDC one.
  String get totalLabel => inCedi ? _ghs(totalGhs) : storeUsdcLabel(totalUsdc);
  String get amountLabel =>
      inCedi ? _ghs(amountGhs) : storeUsdcLabel(amountUsdc);
  String get feeLabel => inCedi ? _ghs(feeGhs) : storeUsdcLabel(feeUsdc);

  static double _num(Object? v) =>
      v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0);

  /// The payment for an order that is still waiting for it (escrow DRAFT),
  /// or null: paid already, a direct order, or the hold lapsed.
  static StoreOrderPayment? fromOrder(
    Map<String, dynamic> order, {
    String? storeName,
  }) {
    final escrow = order['escrow'];
    if (escrow is! Map) return null;
    if ('${order['status'] ?? ''}'.toUpperCase() != 'AWAITING_PAYMENT') {
      return null;
    }
    if ('${escrow['status'] ?? ''}'.toUpperCase() != 'DRAFT') return null;
    final expires = DateTime.tryParse('${escrow['expiresAt'] ?? ''}');
    if (expires != null && expires.isBefore(orderExpiryNow())) return null;
    final orderExpires = readExpiresAt(order);
    if (orderExpires != null && orderExpires.isBefore(orderExpiryNow())) {
      return null;
    }
    final id = escrow['id']?.toString();
    if (id == null || id.isEmpty) return null;
    final business = order['businessProfile'];
    final items = order['items'];
    final cedi =
        '${escrow['currency'] ?? order['currency'] ?? ''}'.toUpperCase() ==
        'GHS';
    String? exact(Object? v) {
      if (v == null) return null;
      final p = cediPesewas(v);
      return p == null ? null : pesewasToGhsString(p);
    }

    final amountGhs = cedi
        ? exact(escrow['amountGhs'] ?? order['amountGhs'])
        : null;
    // A cedi order without a readable cedi amount is not offered for payment
    // here (never shown as 0 or as a USDC figure).
    if (cedi && amountGhs == null) return null;
    return StoreOrderPayment(
      escrowId: id,
      amountUsdc: _num(escrow['amountUsdc'] ?? order['amountUsdc']),
      feeUsdc: _num(escrow['feeUsdc']),
      storeName:
          storeName ??
          (business is Map ? business['businessName']?.toString() : null) ??
          'the store',
      orderRef: order['orderRef']?.toString(),
      itemCount: items is List ? items.length : null,
      inCedi: cedi,
      amountGhs: amountGhs,
      feeGhs: cedi ? exact(escrow['feeGhs']) : null,
      orderId: order['id']?.toString(),
      businessProfileId:
          (business is Map ? business['id']?.toString() : null) ??
          order['businessProfileId']?.toString(),
    );
  }
}

enum StorePayResult { paid, notPaid, shortBalance }

/// A USDC amount exactly as charged: two to six decimals, never rounded.
String storeUsdcLabel(double v) {
  var s = v.toStringAsFixed(6);
  s = s.replaceFirst(RegExp(r'0+$'), '');
  if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  final dot = s.indexOf('.');
  if (dot < 0) {
    s = '$s.00';
  } else if (s.length - dot - 1 == 1) {
    s = '${s}0';
  }
  return '\$$s';
}

bool _isShortBalance(Object e) =>
    e is ApiException &&
    (e.code == 'INSUFFICIENT_BALANCE' ||
        RegExp('insufficient', caseSensitive: false).hasMatch(e.message));

/// The order's price moved while it was being paid (a voucher was applied or
/// let go, or the total was repriced): nothing was charged.
bool isOrderPriceChanged(Object e) {
  final code = e is ApiException
      ? e.code
      : (e is StorefrontApiException
            ? e.code
            : (e is StorefrontConflictException ? e.code : null));
  return code == 'ESCROW_PRICE_CHANGED' || code == 'ORDER_PRICE_CHANGED';
}

/// Reads the order again from the server and returns its payment as it stands
/// now, or null when it cannot be read or is no longer waiting for payment.
Future<StoreOrderPayment?> reloadStoreOrderPayment(
  WidgetRef ref,
  StoreOrderPayment payment,
) async {
  final id = payment.orderId;
  if (id == null) return null;
  try {
    final detail = await ref.read(storefrontServiceProvider).getOrderDetail(id);
    final order = detail['order'];
    if (order is! Map) return null;
    return StoreOrderPayment.fromOrder(
      Map<String, dynamic>.from(order),
      storeName: payment.storeName,
    );
  } catch (_) {
    return null;
  }
}

/// Shows the summary, then the second factor, then funds the escrow.
/// [ask] replaces the second-factor sheet (tests).
///
/// The price paid is always the one the server holds: a voucher applied in
/// the summary changes the payment the sheet hands back, and if the server
/// says the price moved while paying (ESCROW_PRICE_CHANGED), the order is
/// read again and the summary is shown once more with the new total. Nothing
/// is charged at a price the buyer has not seen.
///
/// [review] shows the summary on the caller's own page instead of in a sheet
/// (the basket keeps an order on one surface). It completes with the payment
/// the buyer approved, or null for "Not now".
Future<StorePayResult> payStoreOrder(
  BuildContext context,
  WidgetRef ref,
  StoreOrderPayment payment, {
  Future<SecondFactor?> Function({
    required SecondFactorKind kind,
    String? errorText,
  })?
  ask,
  StoreOrderPayReview? review,
}) async {
  var current = payment;
  String? notice;
  while (true) {
    if (!context.mounted) return StorePayResult.notPaid;
    final toPay = review != null
        ? await review(current, notice)
        : await _reviewInSheet(context, ref, current, notice);
    if (toPay == null || !context.mounted || !toPay.canPay) {
      return StorePayResult.notPaid;
    }
    final total = toPay.totalLabel;

    var short = false;
    var priceChanged = false;
    final paid = await withSecondFactor<bool>(
      context,
      initial: secondFactorKindFor(ref.read(authProvider).user),
      title: 'Pay $total',
      actionLabel: 'Pay $total',
      detail: 'Held until you get your order.',
      ask: ask,
      attempt: (factor) async {
        final wire = factor.toWire();
        try {
          await ref
              .read(storefrontServiceProvider)
              .fundEscrow(
                escrowId: toPay.escrowId,
                totpToken: wire['totpToken'],
                password: wire['password'],
              );
          return true;
        } catch (e) {
          if (_isShortBalance(e)) {
            short = true;
            return false;
          }
          if (isOrderPriceChanged(e)) {
            priceChanged = true;
            return false;
          }
          rethrow;
        }
      },
    );
    if (short) return StorePayResult.shortBalance;
    if (priceChanged) {
      final fresh = await reloadStoreOrderPayment(ref, toPay);
      if (fresh == null || !context.mounted) return StorePayResult.notPaid;
      current = fresh;
      notice =
          'The price of this order changed, so nothing was charged. '
          'Check the new total.';
      continue;
    }
    return paid == true ? StorePayResult.paid : StorePayResult.notPaid;
  }
}

/// Asks the buyer to approve [StoreOrderPayment]; null when they do not.
typedef StoreOrderPayReview =
    Future<StoreOrderPayment?> Function(
      StoreOrderPayment payment,
      String? notice,
    );

Future<StoreOrderPayment?> _reviewInSheet(
  BuildContext context,
  WidgetRef ref,
  StoreOrderPayment payment,
  String? notice,
) async {
  var live = payment;
  final approved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: ref.read(themeProvider).colors.surface,
    builder: (_) => StoreOrderPaySummary(
      payment: payment,
      notice: notice,
      onPaymentChanged: (p) => live = p,
    ),
  );
  return approved == true ? live : null;
}

/// The order's numbers as the server set them, and the Pay button.
class StoreOrderPaySummary extends ConsumerStatefulWidget {
  const StoreOrderPaySummary({
    super.key,
    required this.payment,
    this.onPaymentChanged,
    this.notice,
    this.onDecision,
  });
  final StoreOrderPayment payment;

  /// Set when the summary is part of a page: called with the answer instead
  /// of closing a sheet, and the page does the scrolling.
  final ValueChanged<bool>? onDecision;

  /// Called with the payment as the server holds it after a voucher is
  /// applied or removed.
  final ValueChanged<StoreOrderPayment>? onPaymentChanged;

  /// A calm line above the numbers (the price moved and was read again).
  final String? notice;

  @override
  ConsumerState<StoreOrderPaySummary> createState() =>
      _StoreOrderPaySummaryState();
}

class _StoreOrderPaySummaryState extends ConsumerState<StoreOrderPaySummary> {
  late StoreOrderPayment _payment = widget.payment;

  void _changed(StoreOrderPayment next) {
    setState(() => _payment = next);
    widget.onPaymentChanged?.call(next);
  }

  void _decide(bool pay) {
    final decide = widget.onDecision;
    decide == null ? Navigator.of(context).pop(pay) : decide(pay);
  }

  @override
  Widget build(BuildContext context) {
    final payment = _payment;
    final colors = ref.watch(themeProvider).colors;
    final total = payment.totalLabel;
    final vouchersOn =
        ref.watch(labEnabledProvider(LabIds.storeRewards)) &&
        payment.inCedi &&
        payment.orderId != null &&
        payment.businessProfileId != null;
    TextStyle row({bool strong = false}) => TextStyle(
      color: strong ? colors.textPrimary : colors.textSecondary,
      fontSize: strong ? 16 : 14,
      fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
    );
    Widget line(String label, String value, {bool strong = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: row(strong: strong)),
          ),
          Text(value, style: row(strong: strong)),
        ],
      ),
    );
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Pay ${payment.storeName}',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 19,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (payment.orderRef != null) ...[
          const SizedBox(height: 2),
          Text(
            payment.orderRef!,
            style: TextStyle(color: colors.textTertiary, fontSize: 12.5),
          ),
        ],
        if (widget.notice != null) ...[
          const SizedBox(height: 10),
          Text(
            widget.notice!,
            key: const ValueKey('store-pay-notice'),
            style: TextStyle(color: colors.warning, fontSize: 13),
          ),
        ],
        const SizedBox(height: 14),
        if (vouchersOn) ...[
          CheckoutVouchersSection(
            key: ValueKey('checkout-vouchers-${payment.orderId}'),
            payment: payment,
            onPaymentChanged: _changed,
          ),
          const SizedBox(height: 12),
        ],
        line(
          payment.itemCount == null
              ? 'Order'
              : 'Order · ${payment.itemCount} ${payment.itemCount == 1 ? 'item' : 'items'}',
          payment.amountLabel,
        ),
        line('Azaman fee', payment.feeLabel),
        Divider(color: colors.divider, height: 18),
        line('Total', payment.inCedi ? total : '$total USDC', strong: true),
        const SizedBox(height: 10),
        Text(
          'Paid from your ${payment.inCedi ? 'cedi' : 'Azaman'} wallet and held for you. ${payment.storeName} is paid when you tap Got it, '
          'or 3 days after handing the order over if you report no problem.',
          key: const ValueKey('store-pay-held-note'),
          style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
        ),
        const SizedBox(height: 16),
        MoneyLockGate(
          compact: true,
          unlockHere: true,
          message: 'Tap to unlock and pay',
          hint: 'Tap to unlock with your PIN.',
          child: SizedBox(
            width: double.infinity,
            height: 50,
            child: FilledButton(
              key: const ValueKey('store-pay-confirm'),
              style: FilledButton.styleFrom(shape: const StadiumBorder()),
              // A cedi total that is not known is never paid: the
              // buyer is not asked to approve an amount nobody can see.
              onPressed: payment.canPay ? () => _decide(true) : null,
              child: Text(
                payment.canPay ? 'Pay $total' : 'Total not available yet',
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Center(
          child: TextButton(
            onPressed: () => _decide(false),
            child: const Text('Not now'),
          ),
        ),
      ],
    );
    if (widget.onDecision != null) return content;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: content,
      ),
    );
  }
}
