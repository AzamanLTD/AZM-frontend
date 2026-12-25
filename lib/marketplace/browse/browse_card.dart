// One thing for sale, as the picture feed, the carousel, the saved list and
// "more like this" all describe it (GET /api/discovery/*). A field the server
// does not know stays null and is shown as nothing, never as a guess.

import 'package:flutter/painting.dart';

import 'package:azaman/utils/az_money.dart';

/// What can be done with it at this moment.
enum BrowseStateCode {
  canBuy('CAN_BUY'),
  lastOnes('LAST_ONES'),
  soldOut('SOLD_OUT'),
  kept('KEPT'),
  notNow('NOT_NOW'),
  notForSale('NOT_FOR_SALE'),
  unknown('');

  const BrowseStateCode(this.wire);
  final String wire;

  static BrowseStateCode of(Object? wire) => values.firstWhere(
    (c) => c.wire == wire && c != unknown,
    orElse: () => unknown,
  );
}

class BrowsePicture {
  const BrowsePicture(this.url, {this.width, this.height, this.color});
  final String url;
  final int? width;
  final int? height;

  /// The picture's own main colour, shown while it loads.
  final Color? color;

  /// Width over height. A picture whose size is not known is a square.
  double get ratio =>
      (width ?? 0) > 0 && (height ?? 0) > 0 ? width! / height! : 1;
}

class BrowseCard {
  const BrowseCard({
    required this.id,
    required this.bizId,
    required this.businessName,
    required this.name,
    this.businessLogoUrl,
    this.businessCategory,
    this.amount,
    this.pictures = const [],
    this.code = BrowseStateCode.unknown,
    this.canBuy = false,
    this.left,
    this.servedFrom,
    this.saved = false,
    this.reason,
    this.isTesting = false,
  });

  final String id;
  final String bizId;
  final String businessName;
  final String name;
  final String? businessLogoUrl;
  final String? businessCategory;

  /// Cedis as the server wrote them ("120.00"), never turned into a double.
  final String? amount;
  final List<BrowsePicture> pictures;
  final BrowseStateCode code;
  final bool canBuy;
  final int? left;

  /// "17:00", when it is only served at some hours.
  final String? servedFrom;
  final bool saved;
  final String? reason;

  /// Of one of Azaman's own shops for trying the app, never a real one.
  final bool isTesting;

  BrowsePicture? get picture => pictures.isEmpty ? null : pictures.first;

  /// The words over the picture, or null when it can simply be bought.
  String? get stateWords => switch (code) {
    BrowseStateCode.lastOnes =>
      left == 1 ? 'Last one' : 'Last ${left ?? 'few'}',
    BrowseStateCode.soldOut => 'Sold out',
    BrowseStateCode.kept => 'Kept for somebody',
    BrowseStateCode.notNow =>
      servedFrom == null ? 'Not now' : 'From $servedFrom',
    BrowseStateCode.notForSale => 'Not for sale',
    _ => null,
  };

  /// The words on the picture: that it is only for trying, then its state.
  String? get markWords =>
      !isTesting ? stateWords : ['Testing', ?stateWords].join(' · ');

  /// Why it is in the feed, or null for a reason this app does not know.
  String? get reasonWords => switch (reason) {
    'SHOP_YOU_FOLLOW' => 'You follow $businessName',
    'SHOP_YOU_LIKE' => 'You often visit $businessName',
    'LIKE_WHAT_YOU_VIEWED' => 'Like things you looked at',
    'BOUGHT_TOGETHER' => 'People buy it with things you bought',
    'NEAR_YOU' => 'From a shop near you',
    'POPULAR' => 'Many people like it now',
    'BOUGHT_MOST' => 'Many people bought it this month',
    'NEW' => 'It is new',
    _ => null,
  };

  BrowseCard withSaved(bool saved) => BrowseCard(
    id: id,
    bizId: bizId,
    businessName: businessName,
    name: name,
    businessLogoUrl: businessLogoUrl,
    businessCategory: businessCategory,
    amount: amount,
    pictures: pictures,
    code: code,
    canBuy: canBuy,
    left: left,
    servedFrom: servedFrom,
    saved: saved,
    reason: reason,
    isTesting: isTesting,
  );

  /// Null for a row without the four things a card cannot do without.
  static BrowseCard? tryParse(Object? raw) {
    if (raw is! Map) return null;
    String? text(Object? v) {
      final s = v?.toString().trim() ?? '';
      return s.isEmpty ? null : s;
    }

    final item = raw['item'];
    final pricing = raw['pricing'];
    final state = raw['state'];
    final id = text(raw['id']);
    final bizId = text(raw['bizId']);
    final shop = text(raw['businessName']);
    final name = item is Map ? text(item['name']) : null;
    if (id == null || bizId == null || shop == null || name == null)
      return null;
    return BrowseCard(
      id: id,
      bizId: bizId,
      businessName: shop,
      name: name,
      businessLogoUrl: text(raw['businessLogoUrl']),
      businessCategory: text(raw['businessCategory']),
      amount: pricing is Map && pricing['currency'] == 'GHS'
          ? text(pricing['amount'])
          : null,
      pictures: [
        if (raw['pictures'] case final List<Object?> pictures)
          for (final p in pictures)
            if (p is Map && text(p['url']) != null)
              BrowsePicture(
                text(p['url'])!,
                width: (p['width'] as num?)?.toInt(),
                height: (p['height'] as num?)?.toInt(),
                color: _color(p['color']),
              ),
      ],
      code: BrowseStateCode.of(state is Map ? state['code'] : null),
      canBuy: state is Map && state['canBuy'] == true,
      left: state is Map ? (state['left'] as num?)?.toInt() : null,
      servedFrom: state is Map ? text(state['servedFrom']) : null,
      saved: raw['saved'] == true,
      reason: text(raw['reason']),
      isTesting: raw['isTesting'] == true,
    );
  }

  static Color? _color(Object? hex) {
    final m = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch('$hex');
    return m == null ? null : Color(0xff000000 | int.parse(m[1]!, radix: 16));
  }
}

/// What stands right across the feed: a few things of several shops that belong
/// together for one plain reason, or some of the things of one shop.
class BrowseBanner {
  const BrowseBanner({required this.kind, required this.cards, this.upTo});
  final String kind;
  final List<BrowseCard> cards;

  /// The price nothing in it goes over, as the server wrote it.
  final String? upTo;

  static const least = 3;
  static const most = 5;

  int get shops => {for (final c in cards) c.bizId}.length;

  bool get ofOneShop => kind == 'SHOP';

  bool get isTesting => cards.any((c) => c.isTesting);

  /// Tells it from the others in one feed.
  String get id => ofOneShop ? 'SHOP-${cards.first.bizId}' : kind;

  /// What it says at its top, or null for a kind this app does not know.
  String? get title => switch (kind) {
    'BOUGHT_MOST' => 'Bought most this month',
    'NEW' => 'New this week',
    'SHOP' => cards.firstOrNull?.businessName,
    'LOW_PRICE' => switch (AzMoney.ghsExact(upTo)) {
      final price? => '${price.replaceFirst(RegExp(r'\.00$'), '')} or less',
      null => null,
    },
    _ => null,
  };

  /// Without the things already shown elsewhere; null when too few are left.
  BrowseBanner? without(Set<String> ids) {
    final left = [
      for (final c in cards)
        if (!ids.contains(c.id)) c,
    ].take(most).toList();
    final banner = BrowseBanner(kind: kind, cards: left, upTo: upTo);
    final shopsFit = ofOneShop ? banner.shops == 1 : banner.shops > 1;
    return left.length < least || !shopsFit ? null : banner;
  }

  static BrowseBanner? tryParse(Object? raw) {
    if (raw is! Map || raw['items'] is! List) return null;
    final upTo = raw['upTo'];
    final banner = BrowseBanner(
      kind: '${raw['kind']}',
      upTo: upTo is Map && upTo['currency'] == 'GHS'
          ? upTo['amount']?.toString()
          : null,
      cards: [
        for (final row in raw['items'] as List)
          if (BrowseCard.tryParse(row) case final card?
              when card.picture != null && card.canBuy)
            card,
      ],
    );
    return banner.title == null ? null : banner;
  }
}

/// A kind of thing to narrow the feed to. The server sends only those with
/// something to show now, so the app keeps no list of its own.
class BrowseSubcategory {
  const BrowseSubcategory(this.id, this.label);
  final String id;
  final String label;
}
