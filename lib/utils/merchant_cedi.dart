// =============================================================================
// MERCHANT CEDI FIGURES
//
// A business owner sees cedis, and only cedis. USDC is a way a customer may
// pay, converted in the app; it is never a figure, a label or a ticker on a
// merchant screen. Each figure follows one rule:
//
//   1. Real cedis (an order with currency 'GHS' and its amountGhs, the
//      backend's per-currency GHS totals) are shown as they are:
//      "GH₵ 1,234.00".
//   2. A figure the server still keeps only in USDC is shown as its cedi
//      value at the server's current rate, marked approximate:
//      "≈ GH₵ 1,234.00". The USDC number is never shown.
//   3. A total with a real cedi part and a converted part adds the two and is
//      marked "≈" when any part was converted.
//   4. With no usable rate (none, not positive, or the last sync older than a
//      day) a figure that needs converting is a dash with "Rate unavailable":
//      never 0, never USDC.
//
// The rate is the one the app already reads: fxRateProvider
// (GET /oracle/rates, liveRetailRate = cedis per USDC). Pure functions only.
// =============================================================================

import 'package:azaman/providers/currency_provider.dart';
import 'package:azaman/utils/az_money.dart';

/// One cedi figure: [amount] is null when there is nothing to show.
class CediFigure {
  final double? amount;

  /// Some part was converted from USDC at the rate.
  final bool approx;

  /// A part needed converting and there was no usable rate.
  final bool unavailable;

  const CediFigure(
    this.amount, {
    this.approx = false,
    this.unavailable = false,
  });

  static const none = CediFigure(null);

  /// "GH₵ 1,234.00", "≈ GH₵ 1,234.00", or a dash.
  String get text {
    final a = amount;
    if (a == null) return MerchantCedi.dash;
    final grouped = '${AzMoney.ghsSymbol} ${AzMoney.amount(a)}';
    return approx ? '${MerchantCedi.approxSign} $grouped' : grouped;
  }
}

abstract final class MerchantCedi {
  static const String dash = '—';
  static const String approxSign = '≈';
  static const String rateUnavailable = 'Rate unavailable';

  /// How old the server's last rate sync may be before it is no longer used
  /// to convert a figure for display.
  static const Duration maxRateAge = Duration(hours: 24);

  /// The cedis per USDC to convert with, or null when there is none to trust.
  static double? usableRate(FxRateSnapshot? snapshot, {DateTime? now}) {
    if (snapshot == null) return null;
    final rate = snapshot.ghsPerUsdc;
    if (!rate.isFinite || rate <= 0) return null;
    if (snapshot.pair != 'USDC/GHS' ||
        snapshot.settlementCurrency != 'USDC' ||
        snapshot.displayCurrency != 'GHS') {
      return null;
    }
    final synced = _latest(snapshot.lastExternalSync, snapshot.lastSync);
    if (synced == null) return null;
    final at = (now ?? DateTime.now()).toUtc();
    if (at.difference(synced.toUtc()) > maxRateAge) return null;
    return rate;
  }

  static DateTime? _latest(DateTime? a, DateTime? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a.isAfter(b) ? a : b;
  }

  /// A figure from a real cedi part [ghs] and a USDC-only part [usdc] to
  /// convert at [rate]. Either part may be null.
  static CediFigure of({double? ghs, double? usdc, double? rate}) {
    if (ghs == null && usdc == null) return CediFigure.none;
    // A zero USDC part adds nothing and needs no rate.
    if (usdc == null || usdc == 0) return CediFigure(ghs ?? 0);
    if (rate == null || !rate.isFinite || rate <= 0) {
      return const CediFigure(null, approx: true, unavailable: true);
    }
    return CediFigure((ghs ?? 0) + usdc * rate, approx: true);
  }

  /// An amount in the currency the server named: 'GHS' is real cedis, anything
  /// else (USDC, or a legacy order with no currency) is converted.
  static CediFigure inCurrency({
    required String? currency,
    double? amountGhs,
    double? amountUsdc,
    double? rate,
  }) {
    if (currency == 'GHS') return of(ghs: amountGhs, rate: rate);
    return of(usdc: amountUsdc, rate: rate);
  }

  /// The mean of a total over [count] items, keeping the total's marks.
  static CediFigure average(CediFigure total, int count) {
    if (total.unavailable) return total;
    final a = total.amount;
    if (a == null || count <= 0) return CediFigure.none;
    return CediFigure(a / count, approx: total.approx);
  }
}
