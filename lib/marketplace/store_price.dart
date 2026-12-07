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

  factory StorePrice.of(BusinessProduct product) => StorePrice.fromParts(
    priceGhs: product.priceGhs,
    priceUsdc: product.priceUsdc,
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
