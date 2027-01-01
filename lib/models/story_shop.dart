// =============================================================================
// What a shop's story leads to, as GET /api/stories/:id/action answers it: the
// business, the products, rooms or trips it sells (up to five), and whether each
// can be ordered or booked now.
// =============================================================================

import 'dart:ui' show Color;

/// Whether the job can be finished now. [unknown] is a state this version does
/// not know: nothing is promised for it.
enum StoryShopState {
  ready,
  paused,
  closed,
  soldOut,

  /// Somebody else is paying for it at this moment.
  held,
  noPrice,
  itemGone,
  nothing,
  unknown;

  static StoryShopState parse(Object? raw) => switch (raw) {
    'READY' => ready,
    'PAUSED' => paused,
    'CLOSED' => closed,
    'SOLD_OUT' => soldOut,
    'HELD' => held,
    'NO_PRICE' => noPrice,
    'ITEM_GONE' || 'GONE' => itemGone,
    'NOTHING' => nothing,
    _ => unknown,
  };
}

enum StoryShopItemKind { product, room, trip }

/// A room type as people read it: "DELUXE" is stored, "Deluxe room" is shown.
String storyRoomName(String type) => type.isEmpty
    ? 'Room'
    : '${type[0].toUpperCase()}${type.substring(1).toLowerCase()} room';

/// When a trip leaves, as the shelf and the story say it.
String storyLeavesWords(DateTime departure) {
  final at = departure.toLocal();
  String two(int n) => '$n'.padLeft(2, '0');
  return 'Leaves ${at.day}/${at.month} at ${two(at.hour)}:${two(at.minute)}';
}

/// The first line of a description, cut at a word as the server cuts it.
String? storyAboutLine(String? text) {
  final line = (text ?? '')
      .split(RegExp(r'[\r\n]+'))
      .map((part) => part.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((part) => part.isNotEmpty)
      .firstOrNull;
  if (line == null || line.length <= 90) return line;
  final cut = line.substring(0, 89);
  final space = cut.lastIndexOf(' ');
  return '${(space > 45 ? cut.substring(0, space) : cut).trimRight()}…';
}

class StoryShopItem {
  const StoryShopItem({
    required this.kind,
    required this.id,
    required this.name,
    this.imageUrl,
    this.priceGhs,
    required this.state,
    List<String>? pictures,
    this.wasGhs,
    this.stockLeft,
    this.heldUntil,
    this.saved,
    this.about,
  }) : _pictures = pictures;

  final StoryShopItemKind kind;
  final String id;
  final String name;
  final String? imageUrl;

  /// The merchant's own cedi price; null when it is not known.
  final String? priceGhs;

  /// Whether this one can be bought or booked now.
  final StoryShopState state;

  final List<String>? _pictures;

  /// Its own pictures, in the shop's order.
  List<String> get pictures => _pictures ?? [?imageUrl];

  /// The price it really had before a recent reduction, by the server's rule.
  final String? wasGhs;

  /// How many are left, said only when they are few.
  final int? stockLeft;

  /// When somebody else's time to pay for it ends.
  final DateTime? heldUntil;

  /// Whether this member saved it; null when the server cannot say, and then
  /// saving is not offered.
  final bool? saved;

  /// One short line on what it is, or null when the shop wrote nothing.
  final String? about;

  StoryShopItem withState(StoryShopState state) => StoryShopItem(
    kind: kind,
    id: id,
    name: name,
    imageUrl: imageUrl,
    priceGhs: priceGhs,
    state: state,
    pictures: _pictures,
    saved: saved,
    about: about,
  );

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
    final leaves = DateTime.tryParse('${json['departureAt']}');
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
      pictures: json['pictures'] is List
          ? [
              for (final url in json['pictures'] as List)
                if (url is String && url.isNotEmpty) url,
            ]
          : null,
      wasGhs: json['wasGhs']?.toString(),
      stockLeft: json['stockLeft'] is num
          ? (json['stockLeft'] as num).toInt()
          : null,
      heldUntil: DateTime.tryParse('${json['heldUntil']}'),
      saved: json['saved'] is bool ? json['saved'] as bool : null,
      about: leaves != null
          ? storyLeavesWords(leaves)
          : storyAboutLine(json['about']?.toString()),
    );
  }
}

/// Whose shop a story sells from.
class StoryShopBrand {
  const StoryShopBrand({
    required this.id,
    required this.bizId,
    required this.name,
    this.logoUrl,
    this.vertical,
    this.accent,
  });

  final String id;
  final String bizId;
  final String name;
  final String? logoUrl;
  final String? vertical;

  /// The shop's own colour; null when it never chose one.
  final Color? accent;

  static StoryShopBrand? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id']?.toString() ?? '';
    final bizId = json['bizId']?.toString() ?? '';
    if (id.isEmpty || bizId.isEmpty) return null;
    return StoryShopBrand(
      id: id,
      bizId: bizId,
      name: json['name']?.toString() ?? '',
      logoUrl: json['logoUrl']?.toString(),
      vertical: json['vertical']?.toString(),
      accent: storyShopColor(json['accentColor']),
    );
  }
}

/// Only a refreshed scheduled poster can supply an RSVP target.
class ScheduledEventVenue extends StoryShopBrand {
  const ScheduledEventVenue({
    required super.id,
    required super.bizId,
    required super.name,
    required this.storyId,
    required this.title,
    required this.startsAt,
    required this.endsAt,
  });

  final String storyId;
  final String title;
  final DateTime startsAt;
  final DateTime endsAt;
}

/// "#14513F" as a colour, or null for anything else.
Color? storyShopColor(Object? hex) =>
    hex is String && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(hex)
    ? Color(0xFF000000 | int.parse(hex.substring(1), radix: 16))
    : null;

/// Why [item] cannot be had now, from its own state alone.
String? storyItemNotice(StoryShopItem item) => switch (item.state) {
  StoryShopState.ready || StoryShopState.unknown => null,
  StoryShopState.held => 'Somebody is paying for this',
  StoryShopState.soldOut =>
    item.kind == StoryShopItemKind.trip ? 'This trip is full' : 'Sold out',
  StoryShopState.noPrice => 'No price yet',
  StoryShopState.closed => 'Closed now',
  StoryShopState.paused => 'Not taking orders right now',
  StoryShopState.itemGone || StoryShopState.nothing => 'No longer on offer',
};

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
    this.accent,
  });

  final String id;
  final String bizId;
  final String name;
  final String? logoUrl;

  /// The shop's own colour; null when it never chose one.
  final Color? accent;

  StoryShopBrand get brand => StoryShopBrand(
    id: id,
    bizId: bizId,
    name: name,
    logoUrl: logoUrl,
    vertical: vertical,
    accent: accent,
  );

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
      accent: storyShopColor(business['accentColor']),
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
      StoryShopState.held => 'Somebody is paying for this',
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
