// =============================================================================
// A shop's shelves, as the server arranges them.
//
// GET /api/storefront/:id/shelves: one shelf per catalogue section in the
// merchant's order, the featured one first, then "More". Every product
// carries its confirmed cedi price, stock truth and cut-out.
// GET /api/storefront/:id/shelves/:sectionId: one shelf as a full wall with
// search, colour, size, cedi price and sort, and the filter values the
// section really has.
//
// A failed read is null (the store page keeps its single shelf), never an
// empty shop.
// =============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/business_models.dart';
import '../../services/api_client.dart';

/// The public API places the business on the response, not each product.
/// An explicit conflicting owner must never be re-labelled as this store.
BusinessProduct _shelfProduct(Map row, String? owner) {
  final fields = Map<String, dynamic>.from(row);
  if (owner != null && owner.isNotEmpty) {
    if (fields['businessProfileId'] != null &&
        fields['businessProfileId'] != owner) {
      throw const FormatException('Unexpected product owner.');
    }
    fields['businessProfileId'] = owner;
  }
  return BusinessProduct.fromJson(fields);
}

String? _owner(Map<String, dynamic> data, String? expected) {
  final business = data['business'];
  final id = business is Map ? business['id']?.toString() : null;
  if (expected != null && id != null && expected != id) {
    throw const FormatException('Unexpected store.');
  }
  return id ?? expected;
}

class ShopShelf {
  /// Null for "More" (products no section holds).
  final String? id;
  final String name;
  final bool featured;
  final int productCount;
  final List<BusinessProduct> products;

  const ShopShelf({
    required this.id,
    required this.name,
    required this.featured,
    required this.productCount,
    required this.products,
  });

  /// The wall's path segment: the section id, or "more".
  String get wallKey => id ?? 'more';

  factory ShopShelf.fromJson(Map<String, dynamic> json, {String? owner}) {
    final products = (json['products'] as List? ?? const [])
        .whereType<Map>()
        .map((p) => _shelfProduct(p, owner))
        .toList(growable: false);
    final count = json['productCount'];
    return ShopShelf(
      id: json['id'] as String?,
      name: '${json['name'] ?? 'Shelf'}',
      featured: json['featured'] == true,
      productCount: count is num ? count.toInt() : products.length,
      products: products,
    );
  }
}

class ShopWallFilters {
  final String query;
  final Set<String> colours;
  final Set<String> sizes;
  final bool inStockOnly;

  /// popular | price_asc | price_desc | newest
  final String sort;

  const ShopWallFilters({
    this.query = '',
    this.colours = const {},
    this.sizes = const {},
    this.inStockOnly = false,
    this.sort = 'popular',
  });

  ShopWallFilters copyWith({
    String? query,
    Set<String>? colours,
    Set<String>? sizes,
    bool? inStockOnly,
    String? sort,
  }) => ShopWallFilters(
    query: query ?? this.query,
    colours: colours ?? this.colours,
    sizes: sizes ?? this.sizes,
    inStockOnly: inStockOnly ?? this.inStockOnly,
    sort: sort ?? this.sort,
  );

  Map<String, String> toQuery() => {
    if (query.trim().isNotEmpty) 'q': query.trim(),
    if (colours.isNotEmpty) 'colour': colours.join(','),
    if (sizes.isNotEmpty) 'size': sizes.join(','),
    if (inStockOnly) 'inStock': 'true',
    'sort': sort,
    'limit': '100',
  };

  @override
  bool operator ==(Object other) =>
      other is ShopWallFilters &&
      other.query == query &&
      other.inStockOnly == inStockOnly &&
      other.sort == sort &&
      _sameSet(other.colours, colours) &&
      _sameSet(other.sizes, sizes);

  static bool _sameSet(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);

  @override
  int get hashCode => Object.hash(
    query,
    inStockOnly,
    sort,
    Object.hashAllUnordered(colours),
    Object.hashAllUnordered(sizes),
  );
}

class ShopWall {
  final String name;
  final List<String> colours;
  final List<String> sizes;
  final String? minGhs;
  final String? maxGhs;
  final int total;
  final List<BusinessProduct> products;

  const ShopWall({
    required this.name,
    required this.colours,
    required this.sizes,
    required this.minGhs,
    required this.maxGhs,
    required this.total,
    required this.products,
  });

  factory ShopWall.fromJson(
    Map<String, dynamic> data, {
    String? expectedOwner,
  }) {
    final owner = _owner(data, expectedOwner);
    final facets = data['facets'] is Map
        ? Map<String, dynamic>.from(data['facets'] as Map)
        : const <String, dynamic>{};
    final price = facets['priceGhs'] is Map
        ? Map<String, dynamic>.from(facets['priceGhs'] as Map)
        : null;
    List<String> strings(Object? v) =>
        (v as List? ?? const []).map((e) => '$e').toList(growable: false);
    final products = (data['products'] as List? ?? const [])
        .whereType<Map>()
        .map((p) => _shelfProduct(p, owner))
        .toList(growable: false);
    final section = data['section'] is Map
        ? Map<String, dynamic>.from(data['section'] as Map)
        : const <String, dynamic>{};
    final total = data['total'];
    return ShopWall(
      name: '${section['name'] ?? 'Shelf'}',
      colours: strings(facets['colours']),
      sizes: strings(facets['sizes']),
      minGhs: price?['min'] as String?,
      maxGhs: price?['max'] as String?,
      total: total is num ? total.toInt() : products.length,
      products: products,
    );
  }
}

Map<String, dynamic>? _data(String body) {
  final decoded = jsonDecode(body);
  if (decoded is! Map || decoded['success'] != true) return null;
  final data = decoded['data'];
  return data is Map ? Map<String, dynamic>.from(data) : null;
}

/// The store page's shelves, or null when they could not be read (the page
/// then keeps its single shelf rather than claim the shop is empty).
final shopShelvesProvider = FutureProvider.autoDispose
    .family<List<ShopShelf>?, String>((ref, businessProfileId) async {
      try {
        final response = await ref
            .read(apiClientProvider)
            .get('/storefront/$businessProfileId/shelves', requireAuth: false);
        if (response.statusCode != 200) return null;
        final data = _data(response.body);
        if (data == null) return null;
        final owner = _owner(data, businessProfileId);
        return (data['shelves'] as List? ?? const [])
            .whereType<Map>()
            .map(
              (s) => ShopShelf.fromJson(
                Map<String, dynamic>.from(s),
                owner: owner,
              ),
            )
            .toList(growable: false);
      } catch (_) {
        return null;
      }
    });

typedef ShopWallKey = ({
  String businessProfileId,
  String shelf,
  ShopWallFilters filters,
});

/// One shelf as a full wall. Throws when it could not be read, so the
/// screen can say so and offer a retry.
final shopWallProvider = FutureProvider.autoDispose
    .family<ShopWall, ShopWallKey>((ref, key) async {
      final query = Uri(queryParameters: key.filters.toQuery()).query;
      final response = await ref
          .read(apiClientProvider)
          .get(
            '/storefront/${key.businessProfileId}/shelves/'
            '${Uri.encodeComponent(key.shelf)}?$query',
            requireAuth: false,
          );
      final data = response.statusCode == 200 ? _data(response.body) : null;
      if (data == null) {
        throw StateError('The shelf did not load (${response.statusCode}).');
      }
      return ShopWall.fromJson(data, expectedOwner: key.businessProfileId);
    });
