// =============================================================================
// What a shop puts on a story it posts: one to five of its own products, rooms
// or trips. Only their ids are sent; the server reads the name, picture, price
// and stock each time the story is seen.
// =============================================================================

import 'package:flutter/foundation.dart';

import 'package:azaman/models/story_shop.dart';

const int kStorySaleMax = 5;

@immutable
class StorySaleItem {
  const StorySaleItem({
    required this.kind,
    required this.id,
    required this.name,
    this.pictures = const [],
    this.priceGhs,
    this.detail,
    this.stockLeft,
  });

  final StoryShopItemKind kind;
  final String id;
  final String name;

  /// Its public pictures. Any of them can be the story.
  final List<String> pictures;
  final String? priceGhs;

  /// A word on its state, such as "Sold out" or when a trip leaves.
  final String? detail;
  final int? stockLeft;

  /// As people will see it. An earlier price is the server's to say, so the
  /// frame made here shows none.
  StoryShopItem get preview => StoryShopItem(
    kind: kind,
    id: id,
    name: name,
    imageUrl: pictures.firstOrNull,
    pictures: pictures,
    priceGhs: priceGhs,
    stockLeft: stockLeft,
    state: StoryShopState.ready,
  );

  Map<String, String> toJson() => {
    'kind': switch (kind) {
      StoryShopItemKind.product => 'PRODUCT',
      StoryShopItemKind.room => 'ROOM',
      StoryShopItemKind.trip => 'TRIP',
    },
    'id': id,
  };
}

/// The business a story is posted for, and what it sells.
@immutable
class StorySale {
  const StorySale({required this.businessId, required this.offers});

  StorySale.of(this.businessId, List<StorySaleItem> items)
    : offers = [for (final item in items) item.toJson()];

  /// BusinessProfile.id.
  final String businessId;

  /// As the server takes them: [{kind, id}].
  final List<Map<String, String>> offers;

  Map<String, dynamic> toJson() => {'businessId': businessId, 'offers': offers};

  /// Null when there is none, or it cannot be read.
  static StorySale? fromJson(Object? json) {
    if (json is! Map || json['businessId'] is! String) return null;
    final offers = [
      for (final row in json['offers'] is List ? json['offers'] as List : [])
        if (row is Map && row['kind'] is String && row['id'] is String)
          {'kind': row['kind'] as String, 'id': row['id'] as String},
    ];
    return offers.isEmpty
        ? null
        : StorySale(businessId: json['businessId'] as String, offers: offers);
  }
}
