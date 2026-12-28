// lib/business_page/page_data.dart
// =============================================================================
// HOW A BUSINESS'S PAGE LOOKS, as its owner changes it from the phone.
//
//   GET  /business/me                        whose page, its own colour
//   GET  /storefront/me/experience           the settings being worked on, and
//                                            which version they are
//   PUT  /storefront/me/experience           these instead, from that version
//   GET  /storefront/me/draft | published    the whole page, to say what is live
//   POST /storefront/me/publish-safe         customers get it
//
// The web portal writes the same settings. What it knows and the phone does not
// is sent back untouched. A save that was made from an older version is refused
// by the server, so two people never undo each other unseen.
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_people/people_data.dart' show Hands;
import 'package:azaman/services/api_client.dart';
import 'package:azaman/storefront/models/store_presentation.dart';
import 'package:azaman/work/fuel/fuel_station_data.dart';

const kPageRight = 'storefront.manage';
const kPageHeading = 60;
const kPageFirst = 12;

bool mayChangePage(Hands? h) => h != null && h.can(kPageRight);

/// A ready layout: what it is called, and the words it puts at the top when
/// the owner wrote none. [pictures] is false where it lists in words only.
typedef PageLayout = ({String key, String name, String words, bool pictures});

const Map<String, List<PageLayout>> pageLayouts = {
  'RETAIL': [
    (
      key: 'lookbook',
      name: 'Lookbook',
      words: 'The new collection',
      pictures: true,
    ),
    (key: 'drop', name: 'Drop', words: 'The drop', pictures: true),
    (key: 'aisles', name: 'Aisles', words: 'Shop by aisle', pictures: true),
    (key: 'catalogue', name: 'Catalogue', words: 'All pieces', pictures: true),
    (
      key: 'spotlight',
      name: 'Spotlight',
      words: 'In the spotlight',
      pictures: true,
    ),
    (
      key: 'boutique',
      name: 'Boutique',
      words: 'The style board',
      pictures: true,
    ),
  ],
  'FOOD_BEVERAGE': [
    (key: 'dishbook', name: 'Dishbook', words: 'Kitchen picks', pictures: true),
    (
      key: 'counter',
      name: 'Quick counter',
      words: 'Order at the counter',
      pictures: true,
    ),
    (key: 'tasting', name: 'Tasting menu', words: 'The menu', pictures: false),
    (key: 'combos', name: 'Pairings', words: 'Build a plate', pictures: true),
    (key: 'cafe', name: 'Café', words: 'At the café', pictures: true),
    (
      key: 'market',
      name: 'Market stalls',
      words: 'The food hall',
      pictures: true,
    ),
  ],
  'HOSPITALITY': [
    (key: 'tower', name: 'By floor', words: 'Find your floor', pictures: true),
    (
      key: 'villas',
      name: 'Side by side',
      words: 'Pick your stay',
      pictures: true,
    ),
    (key: 'retreat', name: 'Retreat', words: 'A quieter place', pictures: true),
  ],
  'LOGISTICS': [
    (
      key: 'departures',
      name: 'Departure board',
      words: 'Departures',
      pictures: false,
    ),
    (
      key: 'route',
      name: 'Route guide',
      words: 'Plan your route',
      pictures: false,
    ),
    (
      key: 'fleet',
      name: 'Vehicle first',
      words: 'Meet your ride',
      pictures: true,
    ),
  ],
  'FUEL': [
    (
      key: 'pump_board',
      name: 'Pump board',
      words: 'Which pump are you at?',
      pictures: false,
    ),
    (
      key: 'pump_ticket',
      name: 'Pump ticket',
      words: 'Your fuel request',
      pictures: false,
    ),
  ],
};

/// A ready page built from parts, for Eat and Shop. [parts] in the order of
/// [StoreComponents.choices].
typedef PageBuild = ({String key, String name, List<String> parts});

const Map<String, List<PageBuild>> pageBuilds = {
  'FOOD_BEVERAGE': [
    (
      key: 'grill',
      name: 'Grill house',
      parts: [
        'split',
        'collage',
        'round',
        'cream',
        'editorial',
        'photos',
        'outline',
        'grid',
        'bar',
      ],
    ),
    (
      key: 'night',
      name: 'Night menu',
      parts: [
        'centered',
        'poster',
        'wave',
        'midnight',
        'bold',
        'chips',
        'solid',
        'rows',
        'pill',
      ],
    ),
    (
      key: 'lunch',
      name: 'Quick lunch',
      parts: [
        'compact',
        'panorama',
        'straight',
        'paper',
        'modern',
        'tiles',
        'colour',
        'shelf',
        'circle',
      ],
    ),
  ],
  'RETAIL': [
    (
      key: 'fashion',
      name: 'Fashion edit',
      parts: [
        'centered',
        'poster',
        'round',
        'paper',
        'bold',
        'chips',
        'outline',
        'grid',
        'circle',
      ],
    ),
    (
      key: 'street',
      name: 'Streetwear',
      parts: [
        'compact',
        'collage',
        'straight',
        'midnight',
        'modern',
        'tiles',
        'colour',
        'shelf',
        'bar',
      ],
    ),
  ],
};

/// The parts the phone changes one by one. The others stay as they are.
const Map<String, (String, Map<String, String>)> pageParts = {
  'banner': (
    'At the top',
    {
      'none': 'No banner',
      'panorama': 'Wide',
      'poster': 'Poster',
      'collage': 'Collage',
    },
  ),
  'categories': (
    'Categories',
    {'chips': 'Words', 'photos': 'Pictures', 'tiles': 'Tiles'},
  ),
  'cards': (
    'What you sell',
    {'rows': 'Rows', 'grid': 'Grid', 'shelf': 'Shelf'},
  ),
};

/// The colour of words and buttons, and the pale one behind them.
const Map<String, (String, int, int)> pagePalettes = {
  'ink': ('Ink', 0xff202330, 0xffe4e4eb),
  'clay': ('Clay', 0xff883619, 0xfffae4cf),
  'forest': ('Forest', 0xff12483c, 0xffdfede6),
  'plum': ('Plum', 0xff64234d, 0xfff5e3ed),
  'ocean': ('Ocean', 0xff174c72, 0xffe2edf5),
};

const pageShapes = {
  'square': 'Square',
  'portrait': 'Tall',
  'landscape': 'Wide',
};
const pageSpacing = {'airy': 'Roomy', 'compact': 'Close together'};

/// Whether two answers of the server say the same, whatever the order of their
/// keys.
bool sameJson(Object? a, Object? b) => switch ((a, b)) {
  (final Map a, final Map b) =>
    a.length == b.length &&
        a.keys.every((k) => b.containsKey(k) && sameJson(a[k], b[k])),
  (final List a, final List b) =>
    a.length == b.length && a.indexed.every((e) => sameJson(e.$2, b[e.$1])),
  _ => a == b,
};

/// The settings as the server keeps them. Every change gives a new one, and
/// what this app does not know stays in it.
@immutable
class PageLook {
  const PageLook(this.kind, this.all);

  /// FOOD_BEVERAGE, RETAIL, HOSPITALITY, LOGISTICS or FUEL.
  final String kind;
  final Json all;

  static const _parts = ['presentation', 'styling', 'components', 'sections'];

  Json? _map(String key) =>
      all[key] is Map ? (all[key] as Map).cast<String, dynamic>() : null;

  Json? get _base => _map('presentation');
  Json? get _built => _map('components');

  /// What the customer's page is drawn from. Null keeps the page it has.
  StorePresentation? get design => StorePresentation.fromExperience(all, kind);

  bool get chosen => _base != null;
  bool get built => _built != null;
  String? get layout => readText(_base?['template']);
  String get palette => readText(_base?['palette']) ?? 'brand';
  String get heading => readText(_base?['heading']) ?? '';
  String get shape => readText(_base?['media']) ?? 'square';
  String get spacing => readText(_base?['density']) ?? 'airy';
  bool get describes => _base?['showDescription'] != false;
  List<String> get first => readTexts(_base?['selection']);
  String? part(String name) => readText(_built?[name]);

  PageLayout? get ready =>
      (pageLayouts[kind] ?? const []).where((l) => l.key == layout).firstOrNull;

  /// The ready page these parts are, when none was changed.
  String? get madeFrom => (pageBuilds[kind] ?? const [])
      .where((b) => sameJson(_partsOf(b), _built))
      .firstOrNull
      ?.key;

  bool get sells => kind == 'RETAIL' || kind == 'FOOD_BEVERAGE';

  /// Whether the web portal put more into this page than the phone can show.
  bool get madeOnWeb => built && (_map('sections') != null || madeFrom == null);

  static Json _partsOf(PageBuild b) => {
    'version': 1,
    for (final (i, key) in StoreComponents.choices.keys.indexed)
      key: b.parts[i],
  };

  static Json _new(String layout) => {
    'version': 1,
    'template': layout,
    'palette': layout.startsWith('pump_') ? 'forest' : 'brand',
    'heading': '',
    'selection': const <String>[],
    'media': const {'lookbook', 'boutique'}.contains(layout)
        ? 'portrait'
        : const {'villas', 'retreat', 'fleet', 'tower'}.contains(layout)
        ? 'landscape'
        : 'square',
    'density':
        const {'counter', 'catalogue', 'aisles', 'departures'}.contains(layout)
        ? 'compact'
        : 'airy',
    'showDescription': true,
  };

  PageLook _with(Json changed) => PageLook(kind, {...all, ...changed});

  PageLook _set(String key, Object value) => _base == null
      ? this
      : _with({
          'presentation': {..._base!, key: value},
        });

  /// A ready layout. The words, the colour and what stands first stay; the
  /// shape of the pictures is the new layout's own.
  PageLook wearing(String layout) {
    final fresh = _new(layout);
    final had = _base;
    return _with({
      'presentation': had == null
          ? fresh
          : {
              ...had,
              'template': layout,
              'media': fresh['media'],
              'density': fresh['density'],
            },
      'styling': StoreStyling.read(all['styling'], layout) == null
          ? null
          : all['styling'],
      'components': null,
      'sections': null,
    });
  }

  /// A page built from parts. It still needs a layout under it for its words
  /// and its colour.
  PageLook from(PageBuild b) => _with({
    'presentation': _base ?? _new(pageLayouts[kind]!.first.key),
    'components': _partsOf(b),
    'sections': null,
  });

  PageLook withPart(String name, String value) => _built == null
      ? this
      : _with({
          'components': {..._built!, name: value},
        });

  PageLook inColour(String palette) => _set('palette', palette);
  PageLook saying(String heading) => _set('heading', heading);
  PageLook shaped(String media) => _set('media', media);
  PageLook spaced(String density) => _set('density', density);
  PageLook describing(bool on) => _set('showDescription', on);
  PageLook leadingWith(List<String> ids) => _set('selection', ids);

  bool sameAs(PageLook? other) =>
      other != null && _parts.every((k) => sameJson(all[k], other.all[k]));

  /// What goes to the server: a part left out would be kept, so one that is
  /// gone is named as gone.
  Json get wire => {...all, for (final k in _parts) k: all[k]};
}

@immutable
class PageDesk {
  const PageDesk({
    required this.businessId,
    required this.code,
    required this.kind,
    required this.look,
    required this.version,
    this.brand,
    this.businessName,
    this.live,
    this.liveSince,
    this.everLive = false,
    this.more = false,
  });

  final String businessId;

  /// The public code customers open the page by.
  final String code;
  final String kind;

  /// The settings being worked on, and which version of them this is.
  final PageLook look;
  final String version;

  /// The business's own colour, when it chose one.
  final int? brand;
  final String? businessName;

  /// What customers see.
  final PageLook? live;
  final DateTime? liveSince;
  final bool everLive;

  /// The web portal changed something else on the page that is not live yet.
  final bool more;
}

/// Somebody else saved the page after it was read here.
class PageMoved implements Exception {
  const PageMoved();

  @override
  String toString() => 'Somebody else changed this page meanwhile.';
}

class PageApi extends BusinessApi {
  PageApi(super.client, super.businessId);

  static const _root = '/storefront/me';

  static int? _colour(Object? v) {
    final m = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch(readText(v) ?? '');
    return m == null ? null : int.parse('ff${m[1]}', radix: 16);
  }

  Future<PageDesk> desk() async {
    // The settings first: asking for them starts a draft where there is none.
    final own = await read('$_root/experience');
    final (me, draft, live) = await (
      read('/business/me'),
      read('$_root/draft'),
      read('$_root/published'),
    ).wait;
    final data = readMap(own['data']);
    final business = readMap(me['business']);
    final kind = readText(data['category']) ?? '';
    final version = readText(data['draftUpdatedAt']);
    final code = readText(business['bizId']);
    if (version == null || code == null || data['blueprint'] is! Map) {
      throw const FormatException('The page did not come.');
    }
    final now = readMap(draft['data']);
    final out = readMap(live['data']);
    final outLayout = readMap(out['layoutJson']);
    Object? rest(Json page) => [
      page['themeId'],
      readMap(page['layoutJson'])['tiles'],
    ];
    return PageDesk(
      businessId: readText(business['id']) ?? businessId ?? '',
      code: code,
      businessName: readText(business['businessName']),
      kind: kind,
      look: PageLook(kind, readMap(data['blueprint'])),
      version: version,
      brand:
          _colour(business['brandAccentColor']) ??
          _colour(business['adAccentColor']),
      everLive: out.isNotEmpty,
      live: out.isEmpty
          ? null
          : PageLook(kind, readMap(outLayout['experience'])),
      liveSince: readTime(out['publishedAt']),
      more: out.isNotEmpty && !sameJson(rest(now), rest(out)),
    );
  }

  Future<T> _mine<T>(Future<T> Function() act) async {
    try {
      return await act();
    } on ApiException catch (e) {
      if (e.statusCode == 409) throw const PageMoved();
      rethrow;
    }
  }

  /// Keeps it without showing it. Gives the version it became.
  Future<String> keep(PageLook look, String version) => _mine(() async {
    final body = await put('$_root/experience', {
      ...look.wire,
      'expectedUpdatedAt': version,
    });
    return readText(body['draftUpdatedAt']) ??
        (throw const FormatException('The server did not confirm this.'));
  });

  Future<void> goLive(String version) =>
      _mine(() => post('$_root/publish-safe', {'expectedUpdatedAt': version}));
}

final pageApiProvider = Provider.autoDispose.family<PageApi, String>(
  (ref, businessId) => PageApi(ref.watch(apiClientProvider), businessId),
);

final pageDeskProvider = FutureProvider.autoDispose.family<PageDesk, String>(
  (ref, id) => ref.watch(pageApiProvider(id)).desk(),
);

/// A station to show the pump page with.
final pageStationProvider = FutureProvider.autoDispose
    .family<StationDetails?, ({String businessId, String bizId})>(
      (ref, at) async =>
          (await StationReader(ref.watch(apiClientProvider)).read((
            businessId: at.businessId,
            bizId: at.bizId,
            manage: false,
          ))).firstOrNull,
    );
