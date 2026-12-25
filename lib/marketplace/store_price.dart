// =============================================================================
// STORE PRICE — what a store's product costs, as the server sent it.
//
// One rule for every store surface (popular picks, the menu, the shelf):
//   • a server-confirmed cedi price (the merchant's BusinessPrice row, an
//     exact 2dp string) is shown first — Ghana first;
//   • otherwise the product's USDC price, labelled "USDC";
//   • neither (or a zero/garbage figure) → "Price unavailable".
// Nothing is converted, rounded into existence or defaulted to 0.
//
// Why this exists: the store page's "Popular picks" read only the cedi price
// while the menu below it read only the USDC price, so a store with USDC
// prices and no cedi rows showed "Price unavailable" on its cards and real
// prices in its list, side by side.
// =============================================================================

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:azaman/models/business_models.dart';
import 'package:azaman/utils/az_money.dart';

class StorePrice {
  /// The cedi price, formatted (`GH₵ 45.00`), or null when the server sent
  /// none.
  final String? ghs;

  /// The USDC price, formatted (`3.10 USDC`), or null when the server sent
  /// none (or zero).
  final String? usdc;

  const StorePrice._(this.ghs, this.usdc);

  static const String unavailable = 'Price unavailable';

  /// What it costs now, with an offer that changes the price.
  factory StorePrice.of(BusinessProduct product) => StorePrice.fromParts(
    priceGhs: product.priceNow,
    priceUsdc: kReleaseMode ? null : product.priceUsdc,
  );

  factory StorePrice.fromParts({String? priceGhs, double? priceUsdc}) {
    final ghs = AzMoney.ghsExact(priceGhs);
    final usd = priceUsdc;
    final usdc = usd != null && usd.isFinite && usd > 0
        ? '${AzMoney.amount(usd)} USDC'
        : null;
    // A cedi price of zero is not a price.
    final ghsIsZero =
        ghs != null && RegExp(r'^0+\.00$').hasMatch(priceGhs!.trim());
    return StorePrice._(ghsIsZero ? null : ghs, usdc);
  }

  bool get isKnown => ghs != null || usdc != null;

  /// The figure to lead with: cedi when there is one, else USDC.
  String? get primary => ghs ?? usdc;

  /// The second figure, only when both exist (the USDC price behind a cedi
  /// one).
  String? get secondary => ghs != null ? usdc : null;

  /// The line a card or a row shows. [from] prefixes "From" for products
  /// whose final price depends on choices.
  String label({bool from = false}) {
    final p = primary;
    if (p == null) return unavailable;
    return from ? 'From $p' : p;
  }
}

/// Lowest selectable unit price, before quantity, delivery or checkout fees.
/// Selection names must identify a single group and option. Ambiguous or
/// unpriced choices leave the minimum unknown, even if the base is known.
int? startingPesewas(BusinessProduct product) {
  if (StorePrice.of(product).ghs == null) return null;
  var total = cediPesewas(product.priceGhs)!;
  final groups = <String>{};
  for (final group in product.optionGroups) {
    if (!groups.add(group.name) || group.options.isEmpty) return null;
    final names = <String>{};
    final deltas = <int>[];
    for (final option in group.options) {
      if (option.invalidCediDelta || !names.add(option.name)) return null;
      final delta = option.priceDeltaGhsPesewas;
      if (delta == null && option.priceDelta != 0) return null;
      deltas.add(delta ?? 0);
    }
    deltas.sort();
    final limit = group.single ? 1 : group.maxSelection;
    for (var i = 0; i < limit && i < deltas.length; i++) {
      if (deltas[i] >= 0 && !(i == 0 && group.required)) break;
      total += deltas[i];
    }
  }
  return total > 0 ? total : null;
}

String cataloguePriceLabel(BusinessProduct product) {
  final base = StorePrice.of(product);
  if (!product.hasOptions || !base.isKnown) return base.label();
  final minimum = startingPesewas(product);
  if (minimum == null) return 'Base ${base.label()}';
  final least = pesewasToGhsString(minimum);
  return StorePrice.fromParts(
    priceGhs: product.offerNow?.priceFor(least) ?? least,
  ).label(from: true);
}

/// A product's USDC price from a raw server map (`priceUsdc`, a number or a
/// Decimal string): a finite figure above zero, else null. A cedi-only
/// product (backend #450) has no USDC price; that is unknown, never 0.
double? storeUsdcPriceOf(Object? value) {
  final d = value is num
      ? value.toDouble()
      : value is String
      ? double.tryParse(value.trim())
      : null;
  return d != null && d.isFinite && d > 0 ? d : null;
}

/// The menu read (`GET /business/:bizId/menu`) does not carry cedi prices;
/// the storefront product read does. Copies each product's server cedi price
/// onto the menu's copy of it, by id. A product with no cedi price, or one
/// the map does not know, is left exactly as it was.
List<BusinessProduct> withServerGhsPrices(
  List<BusinessProduct> products,
  Map<String, String> ghsById,
) {
  if (ghsById.isEmpty) return products;
  var changed = false;
  final out = <BusinessProduct>[];
  for (final p in products) {
    final ghs = ghsById[p.id];
    if (p.priceGhs == null && ghs != null) {
      out.add(p.withPriceGhs(ghs));
      changed = true;
    } else {
      out.add(p);
    }
  }
  return changed ? out : products;
}

/// Section-level form of [withServerGhsPrices].
List<CatalogSection> sectionsWithServerGhsPrices(
  List<CatalogSection> sections,
  Map<String, String> ghsById,
) {
  if (ghsById.isEmpty) return sections;
  return [
    for (final s in sections)
      s.withProducts(withServerGhsPrices(s.products, ghsById)),
  ];
}

/// Reads `{products: [{id, priceGhs}]}` (the storefront product read) into
/// an id → cedi price map. Anything that is not a valid exact 2dp string is
/// skipped.
Map<String, String> ghsPricesFromStorefrontProducts(
  Map<String, dynamic>? data,
) {
  final raw = data?['products'];
  if (raw is! List) return const {};
  final out = <String, String>{};
  for (final item in raw) {
    if (item is! Map) continue;
    final id = item['id']?.toString();
    final ghs = item['priceGhs'];
    if (id == null || id.isEmpty || ghs is! String) continue;
    if (AzMoney.ghsExact(ghs) == null) continue;
    out[id] = ghs.trim();
  }
  return out;
}

// ── Exact cedi arithmetic ────────────────────────────────────────────────────
//
// Cedi figures are added, never converted: a configured dish's cedi price is
// its server cedi price plus the cedi deltas its options were stored with
// (`priceDeltaGhs`), in whole pesewas. A chosen option that moves the USDC
// price but has no cedi delta makes the cedi total unknown (null), and the
// caller shows the USDC figure as before.

/// Whole pesewas of a stored cedi amount: a string like "55.50", "5", "5.5"
/// or "-2.00", or a number with at most two decimals. Null for anything
/// else (absent, blank, more than two decimals, not a number).
int? cediPesewas(Object? value) {
  if (value is num) {
    if (!value.isFinite) return null;
    final p = (value * 100).round();
    if ((value * 100 - p).abs() > 1e-6) return null;
    return p;
  }
  if (value is! String) return null;
  final t = value.trim();
  final m = RegExp(r'^(-?)(\d+)(?:\.(\d{1,2}))?$').firstMatch(t);
  if (m == null) return null;
  final whole = int.tryParse(m.group(2)!);
  if (whole == null || whole > 90071992547408) return null;
  final frac = int.parse((m.group(3) ?? '').padRight(2, '0'));
  final p = whole * 100 + frac;
  return m.group(1) == '-' ? -p : p;
}

/// "55.50" for 5550 pesewas (the server's exact 2dp shape). Null for a
/// negative amount: a price is never below zero.
String? pesewasToGhsString(int pesewas) {
  if (pesewas < 0) return null;
  final whole = pesewas ~/ 100;
  final frac = (pesewas % 100).toString().padLeft(2, '0');
  return '$whole.$frac';
}

/// "+GH₵ 5.00" / "−GH₵ 2.00" for an option's cedi delta.
String cediDeltaLabel(int pesewas) {
  final sign = pesewas < 0 ? '−' : '+';
  return '$sign${AzMoney.ghsExact(pesewasToGhsString(pesewas.abs()))}';
}

/// One chosen option, for [cediUnitPrice]: its USDC delta and its stored
/// cedi delta in pesewas (null when the business stored none).
typedef ChosenOptionPrice = ({double usdcDelta, int? ghsDeltaPesewas});

/// The cedi unit price of a configured product: [baseGhs] (the server's
/// exact 2dp cedi price) plus each chosen option's stored cedi delta. An
/// option with no USDC delta and no cedi delta adds nothing. Null when the
/// base is unknown, a chosen option that changes the price has no cedi
/// delta, or the total is not above zero.
String? cediUnitPrice(String? baseGhs, Iterable<ChosenOptionPrice> chosen) {
  if (AzMoney.ghsExact(baseGhs) == null) return null;
  var total = cediPesewas(baseGhs);
  if (total == null) return null;
  for (final o in chosen) {
    final d = o.ghsDeltaPesewas;
    if (d != null) {
      total = total! + d;
    } else if (o.usdcDelta != 0) {
      return null;
    }
  }
  if (total! <= 0) return null;
  return pesewasToGhsString(total);
}

/// [unitGhs] × [quantity], exact. Null when [unitGhs] is not a valid price.
String? cediTimes(String? unitGhs, int quantity) {
  final p = AzMoney.ghsExact(unitGhs) == null ? null : cediPesewas(unitGhs);
  if (p == null || quantity < 0) return null;
  return pesewasToGhsString(p * quantity);
}

/// Whether a `GET /business/:bizId/menu` body comes from a server that puts
/// `priceGhs` on its menu items (backend #447): any item carrying the key,
/// even as null. Such a menu's null means "no confirmed cedi price", so no
/// second read is made to fill it in. An older server's menu has no key.
bool menuCarriesGhsPrices(Object? body) {
  if (body is! Map) return false;
  bool hasKey(Object? item) => item is Map && item.containsKey('priceGhs');
  final sections = body['sections'];
  if (sections is List) {
    for (final s in sections) {
      final products = s is Map ? s['products'] : null;
      if (products is List && products.any(hasKey)) return true;
    }
  }
  final loose = body['uncategorised'] ?? body['uncategorisedProducts'];
  return loose is List && loose.any(hasKey);
}
