// =============================================================================
// What a shop's story leads to, as GET /api/stories/:id/action answers it: the
// business, the product, room or trip the story is tied to, and whether it can
// be ordered or booked now.
// =============================================================================

/// Whether the job can be finished now. [unknown] is a state this version does
/// not know: nothing is promised for it.
enum StoryShopState {
  ready,
  paused,
  closed,
  soldOut,
  itemGone,
  nothing,
  unknown;

  static StoryShopState parse(Object? raw) => switch (raw) {
    'READY' => ready,
    'PAUSED' => paused,
    'CLOSED' => closed,
    'SOLD_OUT' => soldOut,
    'ITEM_GONE' => itemGone,
    'NOTHING' => nothing,
    _ => unknown,
  };
}

enum StoryShopItemKind { product, room, trip }

class StoryShopItem {
  const StoryShopItem({
    required this.kind,
    required this.id,
    required this.name,
    this.imageUrl,
    this.priceGhs,
  });

  final StoryShopItemKind kind;
  final String id;
  final String name;
  final String? imageUrl;

  /// The merchant's own cedi price; null when it is not known.
  final String? priceGhs;

  static StoryShopItem? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = switch (json['kind']) {
      'PRODUCT' => StoryShopItemKind.product,
      'ROOM' => StoryShopItemKind.room,
      'TRIP' => StoryShopItemKind.trip,
      _ => null,
    };
    final id = json['id']?.toString() ?? '';
    if (kind == null || id.isEmpty) return null;
    final name = json['name']?.toString() ?? '';
    return StoryShopItem(
      kind: kind,
      id: id,
      // Room types are stored in capitals.
      name: kind == StoryShopItemKind.room && name.isNotEmpty
          ? '${name[0].toUpperCase()}${name.substring(1).toLowerCase()} room'
          : name,
      imageUrl: json['imageUrl']?.toString(),
      priceGhs: json['priceGhs']?.toString(),
    );
  }
}

/// How this member may write to the business.
enum StoryShopMessage { product, trip, thread }

class StoryShop {
  const StoryShop({
    required this.id,
    required this.bizId,
    required this.name,
    this.logoUrl,
    this.vertical,
    required this.state,
    this.reopensAt,
    this.item,
    this.isOwner = false,
    this.following = false,
    this.message,
  });

  final String id;
  final String bizId;
  final String name;
  final String? logoUrl;

  /// A business category, as the server names it.
  final String? vertical;
  final StoryShopState state;

  /// "HH:mm" today, when it is known.
  final String? reopensAt;
  final StoryShopItem? item;
  final bool isOwner;
  final bool following;
  final StoryShopMessage? message;

  static StoryShop? fromJson(Object? json) {
    final business = json is Map ? json['business'] : null;
    if (json is! Map || business is! Map) return null;
    final id = business['id']?.toString() ?? '';
    final bizId = business['bizId']?.toString() ?? '';
    if (id.isEmpty || bizId.isEmpty) return null;
    return StoryShop(
      id: id,
      bizId: bizId,
      name: business['name']?.toString() ?? '',
      logoUrl: business['logoUrl']?.toString(),
      vertical: business['vertical']?.toString(),
      state: StoryShopState.parse(json['state']),
      reopensAt: json['reopensAt']?.toString(),
      item: StoryShopItem.fromJson(json['item']),
      isOwner: json['isOwner'] == true,
      following: json['following'] == true,
      message: switch (json['message']) {
        'PRODUCT' => StoryShopMessage.product,
        'TRIP' => StoryShopMessage.trip,
        'THREAD' => StoryShopMessage.thread,
        _ => null,
      },
    );
  }

  bool get isReady => state == StoryShopState.ready;

  /// What the main button says. Anything that cannot be finished now, and a
  /// business that takes no orders in the app, only offers its page.
  String get actionLabel => !isReady
      ? 'View page'
      : switch (vertical) {
          'FOOD_BEVERAGE' => 'Order',
          'RETAIL' => item == null ? 'Shop' : 'Buy',
          'HOSPITALITY' => 'Book a room',
          'LOGISTICS' => 'Find a seat',
          'FUEL' => 'Get fuel',
          _ => 'View page',
        };

  /// Why it cannot be ordered or booked now; null when it can.
  String? get notice {
    final trip = item?.kind == StoryShopItemKind.trip;
    return switch (state) {
      StoryShopState.ready || StoryShopState.unknown => null,
      StoryShopState.paused => switch (vertical) {
        'HOSPITALITY' || 'LOGISTICS' => 'Not taking bookings right now',
        _ => 'Not taking orders right now',
      },
      StoryShopState.closed =>
        reopensAt == null ? 'Closed now' : 'Closed now, opens at $reopensAt',
      StoryShopState.soldOut => trip ? 'This trip is full' : 'Sold out',
      StoryShopState.itemGone =>
        vertical == 'LOGISTICS'
            ? 'This trip is no longer on sale'
            : 'No longer on offer',
      StoryShopState.nothing => switch (vertical) {
        'HOSPITALITY' => 'No rooms on offer right now',
        'LOGISTICS' => 'No trips on sale right now',
        'FUEL' => 'No station details yet',
        'FOOD_BEVERAGE' => 'Nothing to order right now',
        _ => 'Nothing on sale right now',
      },
    };
  }
}
