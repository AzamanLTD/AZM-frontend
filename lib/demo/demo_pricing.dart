// =============================================================================
// AZAMAN — DEMO: CEDI PRICES
//
// The seeded catalog was written in dollars. The app is cedi first, so a seeded
// price with no cedi price gets one here, on the way out of the demo server:
// believable Ghana prices (a plate of waakye near GH₵ 46, a room near
// GH₵ 600), always to the pesewa, never zero.
//
// Real-mode data never passes through here.
// =============================================================================

/// Cedi price (two decimals) for a seeded dollar price.
String demoCediFor(num usd) {
  final factor = usd < 30 ? 3.2 : 7.0;
  final cedi = (usd * factor * 2).round() / 2; // to the nearest 50 pesewas
  return (cedi <= 0 ? 0.5 : cedi).toStringAsFixed(2);
}

/// Adds `priceGhs` beside every `priceUsdc` that has no cedi price yet,
/// anywhere in a decoded JSON tree. Returns the same tree.
Object? addDemoCediPrices(Object? node) {
  if (node is Map) {
    final usd = node['priceUsdc'];
    if (usd is num && usd > 0 && node['priceGhs'] == null) {
      node['priceGhs'] = demoCediFor(usd);
    }
    for (final v in node.values) {
      addDemoCediPrices(v);
    }
  } else if (node is List) {
    for (final v in node) {
      addDemoCediPrices(v);
    }
  }
  return node;
}
