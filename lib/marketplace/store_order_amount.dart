// =============================================================================
// STORE ORDER AMOUNT — what a store order cost, in the order's own currency.
//
// A store order carries its money in exactly one place:
//   • currency 'GHS'  → amountGhs (exact cedis, 2dp; amountUsdc is null),
//   • currency 'USDC' → amountUsdc,
//   • no currency     → a legacy order from before cedi orders: amountUsdc.
// Reading amountUsdc for every order showed a cedi order as "$0.00 USDC".
// An amount that cannot be read is shown as a dash, never as 0, and nothing is
// converted between currencies.
// =============================================================================

import 'package:azaman/utils/az_money.dart';

class StoreOrderAmount {
  const StoreOrderAmount._ghs(this.ghs) : currency = 'GHS', usdc = null;
  const StoreOrderAmount._usdc(this.usdc) : currency = 'USDC', ghs = null;

  /// 'GHS' or 'USDC' (a legacy order without a currency is USDC).
  final String currency;

  /// The cedi amount as an exact 2dp string ("120.50"), for a GHS order.
  final String? ghs;

  /// The USDC amount, for a USDC or legacy order.
  final double? usdc;

  bool get isGhs => currency == 'GHS';

  /// What a screen shows when the amount cannot be read.
  static const String unknown = '—';

  /// The amount of an order as the server sent it, or null when it cannot be
  /// read (an unknown currency, or no amount in the order's currency).
  static StoreOrderAmount? fromOrder(Map<String, dynamic> order) => fromParts(
    currency: order['currency'],
    amountGhs: order['amountGhs'],
    amountUsdc: order['amountUsdc'],
  );

  static StoreOrderAmount? fromParts({
    Object? currency,
    Object? amountGhs,
    Object? amountUsdc,
  }) {
    final c = currency == null ? null : '$currency'.trim().toUpperCase();
    if (c == 'GHS') {
      final ghs = _parseGhs(amountGhs);
      return ghs == null ? null : StoreOrderAmount._ghs(ghs);
    }
    if (c == null || c.isEmpty || c == 'USDC') {
      final usdc = _parseUsdc(amountUsdc);
      return usdc == null ? null : StoreOrderAmount._usdc(usdc);
    }
    return null;
  }

  /// The line to show: `GH₵ 120.50` for a cedi order; a USDC order in the
  /// screen's own USDC format ([usdcFormat]).
  String label(String Function(double usdc) usdcFormat) =>
      isGhs ? AzMoney.ghsExact(ghs)! : usdcFormat(usdc!);

  /// [label] for an order that may not have a readable amount (a dash).
  static String labelFor(
    Map<String, dynamic> order,
    String Function(double usdc) usdcFormat,
  ) => fromOrder(order)?.label(usdcFormat) ?? unknown;

  // The server sends a Decimal as a plain string, and drops trailing zeros
  // ("120.5", "7"). Pad to 2dp; refuse anything that is not a plain
  // non-negative decimal with at most 2 places, rather than round it.
  static String? _parseGhs(Object? v) {
    String? text;
    if (v is String) {
      text = v.trim();
    } else if (v is num && v.isFinite) {
      text = v.toStringAsFixed(2);
    }
    if (text == null || !RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(text)) {
      return null;
    }
    final dot = text.indexOf('.');
    final intPart = (dot < 0 ? text : text.substring(0, dot)).replaceFirst(
      RegExp(r'^0+(?=\d)'),
      '',
    );
    final frac = dot < 0 ? '' : text.substring(dot + 1);
    return '$intPart.${frac.padRight(2, '0')}';
  }

  static double? _parseUsdc(Object? v) {
    if (v is num) return v.isFinite ? v.toDouble() : null;
    if (v is String) {
      final d = double.tryParse(v.trim());
      return d != null && d.isFinite ? d : null;
    }
    return null;
  }
}
