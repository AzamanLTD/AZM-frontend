// =============================================================================
// What a shop's story leads to, as GET /api/stories/:id/action answers it: the
// business, the products, rooms or trips it sells (up to five), and whether each
// can be ordered or booked now.
// =============================================================================

/// Whether the job can be finished now. [unknown] is a state this version does
/// not know: nothing is promised for it.
enum StoryShopState {
  ready,
  paused,
  closed,
  soldOut,
  noPrice,
  itemGone,
  nothing,
  unknown;

  static StoryShopState parse(Object? raw) => switch (raw) {
    'READY' => ready,
    'PAUSED' => paused,
    'CLOSED' => closed,
    'SOLD_OUT' => soldOut,
    'NO_PRICE' => noPrice,
    'ITEM_GONE' => itemGone,
    'NOTHING' => nothing,
    _ => unknown,
  };
}

enum StoryShopItemKind { product, room, trip }

/// A room type as people read it: "DELUXE" is stored, "Deluxe room" is shown.
String storyRoomName(String type) => type.isEmpty
    ? 'Room'
    : '${type[0].toUpperCase()}${type.substring(1).toLowerCase()} room';

class StoryShopItem {
  const StoryShopItem({
    required this.kind,
    required this.id,
    required this.name,
    this.imageUrl,
    this.priceGhs,
    required this.state,
  });

  final StoryShopItemKind kind;
  final String id;
  final String name;
  final String? imageUrl;

  /// The merchant's own cedi price; null when it is not known.
  final String? priceGhs;

  /// Whether this one can be bought or booked now.
  final StoryShopState state;

  /// [fallback] is the state of an item from a server that gives one state for
  /// the whole story.
  static StoryShopItem? fromJson(Object? json, StoryShopState fallback) {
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
          ? storyRoomName(name)
          : name,
      imageUrl: json['imageUrl']?.toString(),
      priceGhs: json['priceGhs']?.toString(),
      state: json['state'] == null
          ? fallback
          : StoryShopState.parse(json['state']),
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
    this.items = const [],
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

  /// What it sells, in the shop's order.
  final List<StoryShopItem> items;

  /// The first of them.
  StoryShopItem? get item => items.firstOrNull;
  final bool isOwner;
  final bool following;
  final StoryShopMessage? message;

  static StoryShop? fromJson(Object? json) {
    final business = json is Map ? json['business'] : null;
    if (json is! Map || business is! Map) return null;
    final id = business['id']?.toString() ?? '';
    final bizId = business['bizId']?.toString() ?? '';
    if (id.isEmpty || bizId.isEmpty) return null;
    final state = StoryShopState.parse(json['state']);
    final listed = json['items'];
    return StoryShop(
      id: id,
      bizId: bizId,
      name: business['name']?.toString() ?? '',
      logoUrl: business['logoUrl']?.toString(),
      vertical: business['vertical']?.toString(),
      state: state,
      reopensAt: json['reopensAt']?.toString(),
      items: [
        for (final item in listed is List ? listed : [json['item']])
          ?StoryShopItem.fromJson(item, state),
      ],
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

  /// What the main button says for [item], or for the business when there is
  /// none. Anything that cannot be finished now, and a business that takes no
  /// orders in the app, only offers its page.
  String actionLabelFor(StoryShopItem? item) =>
      (item?.state ?? state) != StoryShopState.ready ||
          (isOwner && item?.kind == StoryShopItemKind.product)
      ? 'View page'
      : switch (vertical) {
          'FOOD_BEVERAGE' => 'Order',
          'RETAIL' => item == null ? 'Shop' : 'Buy',
          'HOSPITALITY' => 'Book a room',
          'LOGISTICS' => 'Find a seat',
          'FUEL' => 'Get fuel',
          _ => item?.kind == StoryShopItemKind.product ? 'Buy' : 'View page',
        };

  String get actionLabel => actionLabelFor(item);

  /// Why [item], or the business when there is none, cannot be ordered or
  /// booked now; null when it can.
  String? noticeFor(StoryShopItem? item) {
    final trip = item?.kind == StoryShopItemKind.trip;
    return switch (item?.state ?? state) {
      StoryShopState.ready || StoryShopState.unknown => null,
      StoryShopState.paused => switch (vertical) {
        'HOSPITALITY' || 'LOGISTICS' => 'Not taking bookings right now',
        _ => 'Not taking orders right now',
      },
      StoryShopState.closed =>
        reopensAt == null ? 'Closed now' : 'Closed now, opens at $reopensAt',
      StoryShopState.soldOut => trip ? 'This trip is full' : 'Sold out',
      StoryShopState.noPrice => 'No price yet',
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

  String? get notice => noticeFor(item);
}
