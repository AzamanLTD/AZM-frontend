import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/launch/money_phase.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/currency_model.dart';
import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/providers/currency_provider.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/widgets/money/native_amount_display.dart'
    show EquivalenceKind, resolveNativeAmount;

/// Bills in the currency this edition speaks.
///
/// A cedi bill shows its own exact cedis. A bill the server still holds in
/// USDC reads as an estimate in cedis, or "—" when today's rate is not known:
/// cedi is the only currency in a released app ([cediOnlyProvider]). A test
/// build with the launch edition off still reads it as USDC. A missing figure is "—", never 0.
class EditionMoney {
  const EditionMoney({required this.cediOnly, this.snapshot});

  static const unknown = '—';

  final bool cediOnly;
  final FxRateSnapshot? snapshot;

  String amount({required double usdc, String? ghs, required bool isGhs}) {
    if (isGhs) return AzMoney.ghsExact(ghs) ?? unknown;
    if (!cediOnly) return '${AzMoney.amount(usdc)} USDC';
    return _estimate(usdc);
  }

  String tab(DineInTab tab, double value) =>
      tab.isGhs || !cediOnly ? tab.money(value) : _estimate(value);

  String billTotal(BusinessInvoice i) =>
      amount(usdc: i.billTotalUsdc, ghs: i.billTotalGhs, isGhs: i.isGhs);

  /// Whether a bill in this currency is shown as an estimate.
  bool estimates({required bool isGhs}) => cediOnly && !isGhs;

  String _estimate(double usdc) {
    final r = resolveNativeAmount(
      amountUsdc: usdc,
      preference: DisplayCurrency.ghs,
      snapshot: snapshot,
    );
    return r.kind == EquivalenceKind.unavailable
        ? unknown
        : 'about ${r.primary}';
  }
}

final editionMoneyProvider = Provider<EditionMoney>((ref) {
  final cediOnly = ref.watch(cediOnlyProvider);
  return EditionMoney(
    cediOnly: cediOnly,
    snapshot: cediOnly ? ref.watch(fxRateProvider).valueOrNull : null,
  );
});
