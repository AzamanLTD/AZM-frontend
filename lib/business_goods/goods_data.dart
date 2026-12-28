// lib/business_goods/goods_data.dart
// =============================================================================
// WHAT A BUSINESS SELLS: a shop's products, a restaurant's dishes. One row on
// the server, one page here; only the words differ.
//
//   GET    /business/products/manage?q&sectionId&marks&cursor   the list
//   GET    /business/products/manage/:id                        one, whole
//   POST   /business/products/save                              add
//   PUT    /business/products/:id/save                          correct
//   DELETE /business/products/:id                               take away
//   POST   /business-os/restaurant/toggle-86                    sold out, or back
//   GET    /business/catalog/sections                           the sections
//   POST   /business/catalog/sections                           a new one
//
// A save says which figures the person saw (`revision`, `expectedStockQty`):
// over somebody else's newer change it is refused, and what was sold meanwhile
// stays sold. Prices are cedis, kept as the digits the server sent.
// =============================================================================

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';

/// The words for one thing sold, by the kind of business.
@immutable
class GoodsWords {
  const GoodsWords._(
    this.page,
    this.one,
    this.many,
    this.none,
    this.example,
    this.waits,
  );

  final String page;
  final String one;
  final String many;
  final String none;
  final String example;

  /// How such a business says how long a customer waits.
  final String waits;

  static const _dishes = GoodsWords._(
    'Menu',
    'dish',
    'dishes',
    'Nothing on the menu yet. Add the first dish: its name, its price and a '
        'picture.',
    'For example Jollof and chicken',
    'For example 30 minutes',
  );
  static const _products = GoodsWords._(
    'Products',
    'product',
    'products',
    'Nothing to sell yet. Add the first product: its name, its price and a '
        'picture.',
    'For example Ankara shirt',
    'For example 2 to 3 days',
  );

  static GoodsWords of(String kind) =>
      kind == 'FOOD_BEVERAGE' || kind == 'RESTAURANT' ? _dishes : _products;
}

/// The owner's cedi price as the server takes it: an exact 2dp string
/// ("25" → "25.00", "25.5" → "25.50"), or null when [input] is not an
/// amount above zero with at most two decimals. Never a binary fraction.
String? ownerCediPriceText(String input) {
  final m = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(input.trim());
  if (m == null) return null;
  final whole = int.tryParse(m.group(1)!);
  if (whole == null) return null;
  final frac = (m.group(2) ?? '').padRight(2, '0');
  if (whole == 0 && frac == '00') return null;
  return '$whole.$frac';
}

/// The `priceGhs` entry of a save: there when the typed price is new or
/// differs from [current] (each one sent is a new confirmed price on the
/// server), empty otherwise. Never a USDC figure.
Json ownerCediPriceField(String input, String? current) {
  final text = ownerCediPriceText(input);
  if (text == null || text == current) return const {};
  return {'priceGhs': text};
}

/// One size, or one extra, with what it adds to the price.
@immutable
class Choice {
  const Choice(this.name, [this.adds, this.bodySize]);
  final Json? bodySize;

  final String name;

  /// "10.00", or null when it costs nothing more.
  final String? adds;

  static Choice? read(Object? v) {
    if (v is! Map) {
      final name = readText(v);
      return name == null ? null : Choice(name);
    }
    final j = v.cast<String, dynamic>();
    final name = readText(j['name']);
    final adds = readText(j['priceDeltaGhs']);
    return name == null
        ? null
        : Choice(
            name,
            adds == null || double.tryParse(adds) == 0 ? null : adds,
            j['bodySize'] is Map
                ? (j['bodySize'] as Map).cast<String, dynamic>()
                : null,
          );
  }

  Json get sent => {
    'name': name,
    'priceDeltaGhs': ?adds,
    'bodySize': ?bodySize,
  };

  @override
  bool operator ==(Object other) =>
      other is Choice &&
      other.name == name &&
      other.adds == adds &&
      jsonEncode(other.bodySize) == jsonEncode(bodySize);

  @override
  int get hashCode => Object.hash(name, adds, jsonEncode(bodySize));
}

/// Choices that belong together: "Size", "Extras".
@immutable
class ChoiceGroup {
  const ChoiceGroup({
    required this.name,
    required this.choices,
    this.must = false,
    this.most = 1,
  });

  final String name;
  final List<Choice> choices;

  /// Whether a customer has to pick one.
  final bool must;

  /// How many a customer may pick.
  final int most;

  ChoiceGroup withChoices(List<Choice> all) =>
      ChoiceGroup(name: name, choices: all, must: must, most: most);

  static List<Choice> _choices(Object? v) => [
    for (final one in v is List ? v : const []) ?Choice.read(one),
  ];

  /// Sizes come as one plain list or as groups; both read the same.
  static List<ChoiceGroup> sizes(Object? v) {
    final rows = v is List ? v : const [];
    if (rows.isEmpty) return const [];
    final grouped = rows.any((r) => r is Map && r['options'] is List);
    if (!grouped) {
      return [ChoiceGroup(name: 'Size', must: true, choices: _choices(rows))];
    }
    return [
      for (final r in rows)
        if (r is Map)
          ChoiceGroup(
            name: readText(r['name']) ?? 'Size',
            must: r['required'] != false,
            choices: _choices(r['options']),
          ),
    ];
  }

  static List<ChoiceGroup> extras(Object? v) => [
    for (final r in v is List ? v : const [])
      if (r is Map)
        ChoiceGroup(
          name: readText(r['name']) ?? 'Extras',
          must: r['required'] == true,
          most: readInt(r['maxSelection']) ?? 1,
          choices: _choices(r['options']),
        ),
  ];

  Json get sentAsSize => {
    'name': name,
    'required': must,
    'options': [for (final c in choices) c.sent],
  };

  Json get sentAsExtra => {
    'name': name,
    if (must) 'required': true,
    'maxSelection': most,
    'options': [for (final c in choices) c.sent],
  };
}

typedef SizeLeft = ({String name, int left});

@immutable
class Good {
  const Good({
    required this.id,
    required this.name,
    this.price,
    this.picture,
    this.sectionId,
    this.section,
    this.counted = false,
    this.left,
    this.low = false,
    this.hidden = false,
    this.hiddenByAzaman = false,
    this.soldOut = false,
    this.countedGroup,
    this.leftBySize = const [],
    this.revision,
  });

  final String id;
  final String name;
  final String? price;
  final String? picture;
  final String? sectionId;
  final String? section;

  /// Whether the business counts how many are left.
  final bool counted;
  final int? left;
  final bool low;
  final bool hidden;

  /// Azaman hid it after a report. Only Azaman can put it back.
  final bool hiddenByAzaman;
  final bool soldOut;
  final String? countedGroup;
  final List<SizeLeft> leftBySize;
  final String? revision;

  factory Good.fromJson(Json j) {
    final section = readMap(j['section']);
    return Good(
      id: readText(j['id']) ?? '',
      name: readText(j['name']) ?? '—',
      price: readCedis(j['priceGhs']),
      picture: readText(j['imageUrl']),
      sectionId: readText(section['id']) ?? readText(j['catalogSectionId']),
      section: readText(section['name']),
      counted: j['counted'] == true,
      left: readInt(j['stockQty']),
      low: j['stockLevel'] == 'LOW',
      hidden: j['hidden'] == true,
      hiddenByAzaman: j['hiddenByAzaman'] == true,
      soldOut: j['soldOut'] == true,
      countedGroup: readText(j['countedGroup']),
      leftBySize: readList(
        j['stockBySize'],
        (s) =>
            (name: readText(s['name']) ?? '—', left: readInt(s['left']) ?? 0),
      ),
      revision: readText(j['revision']),
    );
  }
}

/// All of one product, for its page.
@immutable
class WholeGood {
  const WholeGood({
    required this.good,
    this.pictures = const [],
    this.words,
    this.sizes = const [],
    this.extras = const [],
    this.cost,
    this.sku,
    this.barcode,
    this.lowAt,
    this.arrives,
  });

  final Good good;
  final List<String> pictures;
  final String? words;
  final List<ChoiceGroup> sizes;
  final List<ChoiceGroup> extras;

  /// What the business paid for it. Null when unknown or not for these eyes.
  final String? cost;
  final String? sku;
  final String? barcode;
  final int? lowAt;

  /// How long until a customer has it, in the business's own words.
  final String? arrives;

  /// The groups whose choices can be counted one by one.
  List<ChoiceGroup> get countable => [
    for (final g in sizes)
      if (g.must && g.choices.isNotEmpty) g,
  ];

  factory WholeGood.fromJson(Json j) => WholeGood(
    good: Good.fromJson(j),
    pictures: readTexts(j['imageUrls']),
    words: readText(j['description']),
    sizes: ChoiceGroup.sizes(j['variants']),
    extras: ChoiceGroup.extras(j['modifierGroups']),
    cost: readCedis(j['costPriceGhs']),
    sku: readText(j['sku']),
    barcode: readText(j['barcode']),
    lowAt: readInt(j['lowStockThreshold']),
    arrives: readText(j['estimatedDelivery']),
  );
}

typedef Section = ({String id, String name});

/// What the list is narrowed to.
@immutable
class Look {
  const Look({this.word = '', this.mark, this.sectionId});

  final String word;

  /// SOLD_OUT, LOW, HIDDEN or NO_PICTURE.
  final String? mark;
  final String? sectionId;

  @override
  bool operator ==(Object other) =>
      other is Look &&
      other.word == word &&
      other.mark == mark &&
      other.sectionId == sectionId;

  @override
  int get hashCode => Object.hash(word, mark, sectionId);
}

@immutable
class GoodsList {
  const GoodsList({
    required this.goods,
    this.counts = const {},
    this.next,
    this.moreFailed = false,
  });

  final List<Good> goods;

  /// How many fit the word and section, by mark; "all" for every one.
  final Map<String, int> counts;
  final String? next;
  final bool moreFailed;
}

class GoodsApi extends BusinessApi {
  GoodsApi(super.client, super.businessId, {super.upload});

  Future<GoodsList> list(Look look, {String? after}) async {
    final query = Uri(
      queryParameters: {
        'limit': '40',
        if (look.word.isNotEmpty) 'q': look.word,
        'marks': ?look.mark,
        'sectionId': ?look.sectionId,
        'cursor': ?after,
      },
    ).query;
    final body = await read('/business/products/manage?$query');
    if (body['products'] is! List) {
      throw const FormatException('The list did not come.');
    }
    return GoodsList(
      goods: readList(body['products'], Good.fromJson),
      counts: {
        for (final e in readMap(body['counts']).entries)
          e.key: ?readInt(e.value),
      },
      next: readText(body['nextCursor']),
    );
  }

  Future<WholeGood> one(String id) async => WholeGood.fromJson(
    readMap((await read('/business/products/manage/${inPath(id)}'))['product']),
  );

  /// [key] stays the same when the same save is tried again, so a lost answer
  /// never makes two of it.
  Future<void> add(Json fields, {required String key}) =>
      post('/business/products/save', {...fields, 'idempotencyKey': key});

  Future<void> correct(Good g, Json fields, {required String key}) => put(
    '/business/products/${inPath(g.id)}/save',
    {...fields, 'revision': g.revision, 'idempotencyKey': key},
  );

  Future<void> takeAway(String id) =>
      remove('/business/products/${inPath(id)}');

  /// [forToday] puts it back by itself at midnight in Accra.
  Future<void> soldOut(String id, {required bool out, bool forToday = false}) =>
      post('/business-os/restaurant/toggle-86', {
        'productId': id,
        'is86ed': out,
        if (out && forToday) 'until': 'TODAY',
      });

  Future<List<Section>> sections() async {
    final body = await read('/business/catalog/sections');
    return readList(
      body['sections'],
      (s) => (id: readText(s['id']) ?? '', name: readText(s['name']) ?? '—'),
    );
  }

  Future<Section> addSection(String name) async {
    final s = readMap(
      (await post('/business/catalog/sections', {'name': name}))['section'],
    );
    return (id: readText(s['id']) ?? '', name: readText(s['name']) ?? name);
  }
}

final goodsApiProvider = Provider.autoDispose.family<GoodsApi, String>(
  (ref, businessId) => GoodsApi(
    ref.watch(apiClientProvider),
    businessId,
    upload: ref.watch(businessServiceProvider),
  ),
);

/// The list for one business and one way of looking at it, longer as the
/// person goes down.
class GoodsNotifier
    extends AutoDisposeFamilyAsyncNotifier<GoodsList, (String, Look)> {
  bool _reading = false;

  @override
  Future<GoodsList> build((String, Look) arg) =>
      ref.watch(goodsApiProvider(arg.$1)).list(arg.$2);

  Future<void> more() async {
    final now = state.valueOrNull;
    if (_reading || now?.next == null || state.isLoading) return;
    _reading = true;
    try {
      final next = await ref
          .read(goodsApiProvider(arg.$1))
          .list(arg.$2, after: now!.next);
      // The list may have been read again meanwhile.
      if (!identical(state.valueOrNull, now)) return;
      final had = {for (final g in now.goods) g.id};
      state = AsyncData(
        GoodsList(
          goods: [
            ...now.goods,
            for (final g in next.goods)
              if (!had.contains(g.id)) g,
          ],
          counts: next.counts.isEmpty ? now.counts : next.counts,
          next: next.next,
        ),
      );
    } catch (_) {
      if (identical(state.valueOrNull, now)) {
        state = AsyncData(
          GoodsList(
            goods: now!.goods,
            counts: now.counts,
            next: now.next,
            moreFailed: true,
          ),
        );
      }
    } finally {
      _reading = false;
    }
  }
}

final goodsProvider = AsyncNotifierProvider.autoDispose
    .family<GoodsNotifier, GoodsList, (String, Look)>(GoodsNotifier.new);

final goodProvider = FutureProvider.autoDispose
    .family<WholeGood, (String, String)>(
      (ref, key) => ref.watch(goodsApiProvider(key.$1)).one(key.$2),
    );

final sectionsProvider = FutureProvider.autoDispose
    .family<List<Section>, String>(
      (ref, id) => ref.watch(goodsApiProvider(id)).sections(),
    );
