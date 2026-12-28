import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/data/demo_interceptor.dart';
import 'package:azaman/marketplace/browse/browse_card.dart';
import 'package:azaman/marketplace/browse/browse_gateway.dart';
import 'package:azaman/marketplace/browse/browse_grid.dart';
import 'package:azaman/marketplace/browse/browse_providers.dart';
import 'package:azaman/marketplace/browse/tilted_carousel.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/widgets/marketplace/product_banner.dart';
import 'package:azaman/visual/az_tier.dart';

BrowseCard _card(
  String id, {
  String shop = 'Osu Juice Bar',
  String? biz,
  String category = 'FOOD_BEVERAGE',
  double ratio = 1,
  bool saved = false,
  String? reason,
  bool testing = false,
}) => BrowseCard(
  id: id,
  bizId: biz ?? 'biz-$id',
  businessName: shop,
  businessCategory: category,
  name: 'Thing $id',
  amount: '18.00',
  canBuy: true,
  code: BrowseStateCode.canBuy,
  saved: saved,
  reason: reason,
  isTesting: testing,
  pictures: [
    BrowsePicture('p$id', width: (1000 * ratio).round(), height: 1000),
  ],
);

class _Server extends BrowseGateway {
  _Server({
    this.pages = const [],
    this.savedPages = const [],
    this.banner = const [],
    this.between = const [],
  });

  List<List<BrowseCard>> pages;
  List<List<BrowseCard>> savedPages;
  List<BrowseCard> banner;
  List<BrowseBanner> between;
  Object? refuse;
  Object? refuseMark;
  bool personal = true;
  Completer<void>? wait;
  final asked = <String>[];
  final sent = <({String batch, List<String> kinds})>[];

  BrowsePage _give(List<List<BrowseCard>> pages, String? cursor) {
    final at = int.parse(cursor ?? '0');
    return (
      cards: pages.isEmpty ? const [] : pages[at],
      next: at + 1 < pages.length ? '${at + 1}' : null,
    );
  }

  @override
  Future<BrowsePage> feed(
    String category, {
    String? subcategory,
    String? query,
    String? cursor,
  }) async {
    asked.add('$category|${subcategory ?? ''}|${query ?? ''}|${cursor ?? ''}');
    final (why, answer) = (refuse, pages);
    await wait?.future;
    if (why != null) throw why;
    return _give(answer, cursor);
  }

  @override
  Future<BrowsePage> saved({String? cursor}) async => _give(savedPages, cursor);

  @override
  Future<List<BrowseCard>> carousel(String category) async => banner;

  @override
  Future<List<BrowseBanner>> banners(String category) async => between;

  @override
  Future<List<BrowseSubcategory>> subcategories(String category) async =>
      const [BrowseSubcategory('DRINKS', 'Drinks')];

  @override
  Future<void> setSaved(String id, bool on) async {
    if (refuseMark case final why?) throw why;
    asked.add('save $id $on');
  }

  @override
  Future<void> setHidden(String id, bool on) async {
    if (refuseMark case final why?) throw why;
    asked.add('hide $id $on');
  }

  @override
  Future<bool> signals(
    String batchId,
    List<({String id, String kind})> events,
  ) async {
    sent.add((
      batch: batchId,
      kinds: [for (final e in events) '${e.kind} ${e.id}'],
    ));
    if (refuse case final why?) throw why;
    return personal;
  }
}

class _Shops extends BusinessSearchNotifier {
  _Shops() : super(BusinessService());

  @override
  Future<void> search(
    String query, {
    String? category,
    bool? verified,
    String? subcategory,
  }) async {
    state = BusinessSearchState(
      query: query,
      results: [
        for (var i = 0; i < 12; i++)
          BusinessProfile.fromJson({
            'id': '$i',
            'bizId': i == 0 ? 'osu' : 'shop-$i',
            'businessName': i == 0 ? 'Osu Kitchen' : 'Shop $i',
            'category': 'FOOD_BEVERAGE',
          }),
      ],
    );
  }
}

Future<List<String>> _open(
  WidgetTester tester,
  _Server server, {
  String category = 'FOOD_BEVERAGE',
  bool openItems = true,
  double scale = 1,
  Size size = const Size(390, 844),
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final opened = <String>[];
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => MarketplaceHomeScreen(initialCategory: category),
      ),
      GoRoute(
        path: '/business/:id',
        builder: (_, state) {
          opened.add(state.uri.toString());
          return const Scaffold(body: Text('shop page'));
        },
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        browseGatewayProvider.overrideWithValue(server),
        businessSearchProvider.overrideWith((ref) => _Shops()),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: true,
            textScaler: TextScaler.linear(scale),
          ),
          child: child!,
        ),
      ),
    ),
  );
  await _settle(tester);
  if (openItems && category != 'HOSPITALITY') {
    await tester.tap(find.byKey(const ValueKey('marketplace-items')));
    await _settle(tester);
  }
  return opened;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

final _feed = find.byKey(const ValueKey('browse-feed'));
final _shopList = find.byKey(const ValueKey('marketplace_results_list'));

void main() {
  group('what the server says', () {
    test('a full card is read, money stays as it was written', () {
      final card = BrowseCard.tryParse({
        'id': 'a',
        'bizId': 'osu',
        'businessName': 'Osu',
        'item': {'name': 'Juice'},
        'pricing': {'amount': '1200.50', 'currency': 'GHS'},
        'pictures': [
          {'url': 'u', 'width': 800, 'height': 1200, 'color': '#C9A27B'},
        ],
        'state': {'code': 'LAST_ONES', 'canBuy': true, 'left': 1},
        'reason': 'SHOP_YOU_FOLLOW',
      })!;
      expect(card.amount, '1200.50');
      expect(card.picture!.ratio, closeTo(.667, .001));
      expect(card.picture!.color, const Color(0xffc9a27b));
      expect(card.stateWords, 'Last one');
      expect(card.reasonWords, 'You follow Osu');
    });

    test('a thing of a testing shop is marked, together with its state', () {
      Map<String, Object?> row(Object? testing, String code) => {
        'id': 'a',
        'bizId': 'BIZ-1',
        'businessName': 'Try Out',
        'isTesting': ?testing,
        'item': {'name': 'Mug'},
        'state': {'code': code, 'canBuy': code == 'CAN_BUY'},
      };
      final plain = BrowseCard.tryParse(row(true, 'CAN_BUY'))!;
      expect(plain.markWords, 'Testing');
      expect(plain.withSaved(true).isTesting, isTrue);
      expect(
        BrowseCard.tryParse(row(true, 'SOLD_OUT'))!.markWords,
        'Testing · Sold out',
      );
      expect(BrowseCard.tryParse(row(null, 'CAN_BUY'))!.markWords, isNull);
    });

    test('what is not known is left out, not guessed', () {
      final card = BrowseCard.tryParse({
        'id': 'a',
        'bizId': 'osu',
        'businessName': 'Osu',
        'item': {'name': 'Juice'},
        'pricing': {'amount': '3.00', 'currency': 'USD'},
        'pictures': [
          {'url': 'u', 'width': null, 'height': null, 'color': null},
        ],
        'state': {'code': 'SOMETHING_NEW'},
        'reason': 'SOMETHING_NEW',
      })!;
      expect(card.amount, isNull);
      expect(card.picture!.ratio, 1);
      expect(card.stateWords, isNull);
      expect(card.reasonWords, isNull);
      expect(card.canBuy, isFalse);
      expect(BrowseCard.tryParse({'id': 'a'}), isNull);
    });
  });

  group('banners between the pictures', () {
    Map<String, dynamic> row(String id, {bool canBuy = true}) => {
      'id': id,
      'bizId': 'biz-$id',
      'businessName': 'Shop $id',
      'item': {'name': 'Thing $id'},
      'pricing': {'amount': '30.00', 'currency': 'GHS'},
      'pictures': [
        {'url': 'https://x.test/$id.jpg'},
      ],
      'state': {'code': canBuy ? 'CAN_BUY' : 'SOLD_OUT', 'canBuy': canBuy},
    };

    test('the reason is said in words; an unknown one is not shown', () {
      BrowseBanner? read(String kind, [Object? upTo]) => BrowseBanner.tryParse({
        'kind': kind,
        'upTo': upTo,
        'items': [row('a'), row('b', canBuy: false), row('c')],
      });
      expect(read('BOUGHT_MOST')!.title, 'Bought most this month');
      expect(read('NEW')!.title, 'New this week');
      expect(
        read('LOW_PRICE', {'amount': '40.00', 'currency': 'GHS'})!.title,
        allOf(contains('40 or less'), isNot(contains('.00'))),
      );
      expect(read('LOW_PRICE'), isNull);
      expect(read('LOW_PRICE', {'amount': '4', 'currency': 'USD'}), isNull);
      expect(read('MAGIC'), isNull);
      expect(read('NEW')!.cards.map((c) => c.id), ['a', 'c']);
    });

    test('a banner of one shop says whose it is and holds only its things', () {
      final own = BrowseBanner(
        kind: 'SHOP',
        cards: [for (var i = 0; i < 6; i++) _card('$i', biz: 'one')],
      );
      expect(own.title, 'Osu Juice Bar');
      expect(own.id, 'SHOP-one');
      expect(own.without({'0'})!.cards, hasLength(5));
      expect(own.without({'0', '1', '2', '3'}), isNull);
      final mixed = BrowseBanner(
        kind: 'SHOP',
        cards: [for (var i = 0; i < 6; i++) _card('$i')],
      );
      expect(mixed.without({}), isNull);
    });

    test('what turns at the top is left out, and too few is no banner', () {
      final banner = BrowseBanner(
        kind: 'NEW',
        cards: [for (var i = 0; i < 7; i++) _card('$i')],
      );
      expect(banner.without({'0'})!.cards.map((c) => c.id), [
        for (var i = 1; i < 6; i++) '$i',
      ]);
      expect(banner.without({'0', '1', '2', '3', '4'}), isNull);
    });
  });

  test('demo mode serves the feed, the banner and the kinds', () {
    Map<String, dynamic> get(String path) =>
        jsonDecode(DemoInterceptor.tryGet(path)!.body) as Map<String, dynamic>;
    for (final category in browseCategories) {
      final rows = get('/discovery/feed?category=$category')['items'] as List;
      final cards = [for (final row in rows) BrowseCard.tryParse(row)!];
      expect(cards, isNotEmpty);
      expect(cards.every((c) => c.businessCategory == category), isTrue);
      expect(cards.every((c) => c.amount != null && c.canBuy), isTrue);
    }
    for (final row in get(
      '/discovery/banners?category=FOOD_BEVERAGE',
    )['banners']) {
      expect(BrowseBanner.tryParse(row), isNotNull);
    }
    final kinds = get('/discovery/subcategories?category=FOOD_BEVERAGE');
    expect(kinds['categories'][0]['subcategories'], isNotEmpty);
    expect(
      get('/discovery/carousel?category=FOOD_BEVERAGE')['items'],
      hasLength(greaterThanOrEqualTo(3)),
    );
  });

  group('two columns', () {
    BrowseGridLayout layout(List<double> ratios, {double across = 390}) =>
        BrowseGridDelegate(ratios: ratios, captionHeight: 50).getLayout(
          SliverConstraints(
            axisDirection: AxisDirection.down,
            growthDirection: GrowthDirection.forward,
            userScrollDirection: ScrollDirection.idle,
            scrollOffset: 0,
            precedingScrollExtent: 0,
            overlap: 0,
            remainingPaintExtent: 800,
            crossAxisExtent: across,
            crossAxisDirection: AxisDirection.right,
            viewportMainAxisExtent: 800,
            remainingCacheExtent: 1000,
            cacheOrigin: 0,
          ),
        );

    test('the next one goes under the shorter column and none overlap', () {
      final l = layout([.7, 1.3, 1, 1, .8, 1.2, .1, 9]);
      expect(l.tiles[0].crossAxisOffset, 0);
      expect(l.tiles[1].crossAxisOffset, 200);
      // The first is tall, so the third goes under the second.
      expect(l.tiles[2].crossAxisOffset, 200);
      expect(l.tiles[2].scrollOffset, l.tiles[1].trailingScrollOffset);
      for (var a = 0; a < l.tiles.length; a++) {
        for (var b = a + 1; b < l.tiles.length; b++) {
          final (x, y) = (l.tiles[a], l.tiles[b]);
          if (x.crossAxisOffset != y.crossAxisOffset) continue;
          expect(y.scrollOffset, greaterThanOrEqualTo(x.trailingScrollOffset));
        }
      }
    });

    test('every tile that touches the screen is in the range asked for', () {
      final l = layout([for (var i = 0; i < 80; i++) .6 + (i * 7 % 10) / 10]);
      final end = l.computeMaxScrollOffset(80);
      for (var at = 0.0; at < end; at += 137) {
        final first = l.getMinChildIndexForScrollOffset(at);
        final last = l.getMaxChildIndexForScrollOffset(at + 600);
        for (var i = 0; i < 80; i++) {
          final t = l.tiles[i];
          if (t.trailingScrollOffset > at && t.scrollOffset < at + 600) {
            expect(i, inInclusiveRange(first, last));
          }
        }
        expect(last - first, lessThan(20), reason: 'only what is near');
      }
    });

    test('a banner goes across where both columns end on one line', () {
      final ratios = [for (var i = 0; i < 40; i++) .6 + (i * 7 % 10) / 10];
      BrowseGridLayout make(int things, {required bool ended}) =>
          BrowseGridDelegate(
            ratios: ratios.take(things).toList(),
            captionHeight: 50,
            banners: const [250, 190],
            ended: ended,
          ).layoutFor(390);
      final l = make(40, ended: true);
      expect(l.slots.where((s) => s >= 0), [for (var i = 0; i < 40; i++) i]);
      for (final (b, least, most) in [(-1, 6, 10), (-2, 10, 14)]) {
        final at = l.slots.indexOf(b);
        final from = b == -1 ? 0 : l.slots.indexOf(-1) + 1;
        expect(at - from, inInclusiveRange(least, most));
        final banner = l.tiles[at];
        expect(banner.crossAxisExtent, 390);
        for (final side in [0.0, 200.0]) {
          final last = l.tiles
              .take(at)
              .lastWhere((t) => t.crossAxisOffset == side);
          expect(
            last.trailingScrollOffset,
            moreOrLessEquals(banner.scrollOffset),
          );
        }
        for (final t in l.tiles.skip(at + 1)) {
          expect(
            t.scrollOffset,
            greaterThanOrEqualTo(banner.trailingScrollOffset),
          );
        }
      }
      // More things arriving never move what is already there.
      final early = make(20, ended: false);
      final placed = early.slots.indexOf(-1);
      for (var i = 0; i <= placed; i++) {
        expect(early.tiles[i].scrollOffset, l.tiles[i].scrollOffset);
        expect(early.tiles[i].mainAxisExtent, l.tiles[i].mainAxisExtent);
      }
      expect(early.slots, isNot(contains(-2)));
      expect(make(9, ended: false).slots, isNot(contains(-1)));
      expect(make(5, ended: true).slots, isNot(contains(-1)));
      expect(make(6, ended: true).slots.last, -1);
    });

    test('a wide screen gets more columns', () {
      final l = layout([1, 1, 1, 1], across: 900);
      expect({for (final t in l.tiles) t.crossAxisOffset}, hasLength(3));
    });
  });

  group('the feed', () {
    BrowseNotifier open(_Server server) {
      final n = BrowseNotifier(server, 'FOOD_BEVERAGE');
      addTearDown(n.dispose);
      return n;
    }

    test('switched off, unreachable or empty: there is no feed', () async {
      for (final server in [
        _Server()..refuse = const BrowseOffException(),
        _Server()..refuse = TimeoutException('slow'),
        _Server(pages: [[]]),
      ]) {
        final n = open(server);
        await pumpEventQueue();
        expect(n.state.phase, BrowsePhase.none);
      }
    });

    test('empty and short pages are walked through, repeats dropped', () async {
      final n = open(
        _Server(
          pages: [
            [],
            [_card('1')],
            [_card('1'), for (var i = 2; i < 9; i++) _card('$i')],
            [_card('9')],
          ],
        ),
      );
      await pumpEventQueue();
      expect(n.state.cards.map((c) => c.id), [
        for (var i = 1; i < 9; i++) '$i',
      ]);
      expect(n.state.next, isNotNull);
      await n.more();
      expect(n.state.cards.last.id, '9');
      expect(n.state.next, isNull);
    });

    test('a place that is no longer kept starts again from the top', () async {
      final server = _Server(
        pages: [
          [for (var i = 0; i < 8; i++) _card('$i')],
          [_card('x')],
        ],
      );
      final n = open(server);
      await pumpEventQueue();
      server.refuse = const BrowseCursorException();
      final more = n.more();
      server.refuse = null;
      await more;
      await pumpEventQueue();
      expect(server.asked.last, 'FOOD_BEVERAGE|||');
      expect(n.state.cards, hasLength(8));
    });

    test('an answer to an older choice is dropped', () async {
      final server = _Server(
        pages: [
          [_card('1')],
        ],
      );
      final n = open(server);
      await pumpEventQueue();
      n.showSubcategory('DRINKS');
      server.pages = [
        [_card('2')],
      ];
      n.search('juice');
      await pumpEventQueue();
      expect(n.state.query, 'juice');
      expect(n.state.subcategory, 'DRINKS');
      expect(n.state.cards.single.id, '2');
    });

    test('Saved shows only the things of this category', () async {
      final n = open(
        _Server(
          pages: [
            [_card('1')],
          ],
          savedPages: [
            [_card('s', category: 'RETAIL')],
            [_card('f', saved: true)],
          ],
        ),
      );
      await pumpEventQueue();
      n.showSaved();
      await pumpEventQueue();
      expect(n.state.cards.single.id, 'f');
    });

    test('a heart the server refused goes back', () async {
      final server = _Server(
        pages: [
          [_card('1')],
        ],
      );
      final n = open(server);
      await pumpEventQueue();
      server.refuseMark = TimeoutException('slow');
      final done = n.setSaved(n.state.cards.single, true);
      expect(n.state.cards.single.saved, isTrue);
      expect(await done, isFalse);
      expect(n.state.cards.single.saved, isFalse);
      expect(await n.hide(n.state.cards.single), isFalse);
      expect(n.state.cards, hasLength(1));
    });
  });

  group('what was looked at', () {
    test('once per thing, and again under the same name when lost', () async {
      final server = _Server()..refuse = TimeoutException('slow');
      final signals = BrowseSignals(server)
        ..seen('1')
        ..seen('1');
      await signals.flush();
      server.refuse = null;
      await signals.flush();
      expect(server.sent.map((s) => s.kinds), [
        ['SEEN 1'],
        ['SEEN 1'],
      ]);
      expect(server.sent[0].batch, server.sent[1].batch);
    });

    test('nothing more is sent once "Picks for you" is off', () async {
      final server = _Server()..personal = false;
      final signals = BrowseSignals(server)..seen('1');
      await signals.flush();
      signals.opened('2');
      await signals.flush();
      expect(server.sent, hasLength(1));
    });
  });

  group('on the page', () {
    final cards = [
      for (var i = 0; i < 30; i++) _card('$i', ratio: .7 + (i % 5) / 8),
    ];
    final banner = [for (var i = 100; i < 105; i++) _card('$i')];

    testWidgets('Eat opens on places and shows pictures only after a tap', (
      tester,
    ) async {
      final opened = await _open(
        tester,
        _Server(pages: [cards], banner: banner),
        openItems: false,
      );
      expect(_feed, findsNothing);
      expect(_shopList, findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('marketplace-items')));
      await _settle(tester);
      expect(_feed, findsOneWidget);
      expect(find.byKey(const ValueKey('tilted-carousel')), findsOneWidget);
      expect(find.byKey(const ValueKey('entrance-hero-eat')), findsNothing);

      await tester.tap(find.text('Thing 0'));
      await _settle(tester);
      expect(opened.last, '/business/biz-0?product=0');
      tester.state<NavigatorState>(find.byType(Navigator).last).pop();
      await _settle(tester);

      await tester.tap(find.byKey(const ValueKey('marketplace-places')));
      await _settle(tester);
      expect(_feed, findsNothing);
      expect(_shopList, findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('marketplace-items')));
      await _settle(tester);
      expect(_feed, findsOneWidget);
    });

    testWidgets('a thing of a testing shop says so, on every kind of card', (
      tester,
    ) async {
      final testing = [
        for (var i = 0; i < 4; i++)
          _card('$i', biz: 'try', shop: 'Try Out', testing: true),
      ];
      await _open(
        tester,
        _Server(
          pages: [
            [_card('real'), ...testing],
          ],
          banner: [for (var i = 5; i < 8; i++) _card('$i', testing: true)],
        ),
      );
      Finder tag(Finder inside) =>
          find.descendant(of: inside, matching: find.text('Testing'));
      expect(tag(find.byKey(const ValueKey('carousel-5'))), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Thing 0'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await _settle(tester);
      expect(tag(_feed), findsWidgets);
      expect(
        find.bySemanticsLabel(
          RegExp(r'^Thing 0, .*Testing business\. No real payments\.'),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp(r'^Thing real, .*Testing')),
        findsNothing,
      );
    });

    testWidgets('changing sides moves nothing but what the top shows', (
      tester,
    ) async {
      for (final top in [banner, <BrowseCard>[]]) {
        await _open(tester, _Server(pages: [cards], banner: top));
        double panel() => tester
            .getTopLeft(find.byKey(const ValueKey('marketplace-places')))
            .dy;
        final things = panel();
        await tester.tap(find.byKey(const ValueKey('marketplace-places')));
        await tester.pump();
        expect(panel(), things);
        await _settle(tester);
        expect(panel(), things);
        expect(find.byKey(const ValueKey('tilted-carousel')), findsNothing);
        expect(find.byKey(const ValueKey('entrance-hero-eat')), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a banner stands in the feed and opens what it shows', (
      tester,
    ) async {
      final server = _Server(
        pages: [cards],
        banner: banner,
        between: [
          BrowseBanner(
            kind: 'NEW',
            cards: [for (var i = 200; i < 205; i++) _card('$i', shop: 'S$i')],
          ),
        ],
      );
      final opened = await _open(tester, server);
      final row = find.byKey(const ValueKey('banner-NEW'));
      await tester.scrollUntilVisible(
        row,
        300,
        scrollable: find
            .descendant(of: _feed, matching: find.byType(Scrollable))
            .first,
      );
      await tester.ensureVisible(row);
      await _settle(tester);
      expect(find.text('New this week'), findsOneWidget);
      expect(find.text('From 5 restaurants'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(
        find.descendant(
          of: row,
          matching: find.byKey(const ValueKey('carousel-200')),
        ),
      );
      await _settle(tester);
      expect(opened.last, '/business/biz-200?product=200');
      tester.state<NavigatorState>(find.byType(Navigator).last).pop();
      await _settle(tester);

      // A narrowed feed is only what was asked for.
      await tester.drag(_feed, const Offset(0, 4000));
      await _settle(tester);
      await tester.tap(find.text('Drinks'));
      await _settle(tester);
      await tester.drag(_feed, const Offset(0, -700));
      await _settle(tester);
      expect(row, findsNothing);
    });

    testWidgets('a shop has its own banner in the feed, at every text size', (
      tester,
    ) async {
      for (final (scale, width) in [(1.0, 390.0), (2.0, 320.0)]) {
        final opened = await _open(
          tester,
          _Server(
            pages: [cards],
            between: [
              BrowseBanner(
                kind: 'SHOP',
                cards: [
                  for (var i = 300; i < 304; i++)
                    _card('$i', shop: 'Chef Abby and Daughters', biz: 'abby'),
                ],
              ),
            ],
          ),
          scale: scale,
          size: Size(width, 844),
        );
        final row = find.byKey(const ValueKey('banner-SHOP-abby'));
        await tester.scrollUntilVisible(
          row,
          250,
          scrollable: find
              .descendant(of: _feed, matching: find.byType(Scrollable))
              .first,
        );
        await tester.ensureVisible(row);
        await _settle(tester);
        expect(tester.takeException(), isNull);
        Finder inside(Finder what) =>
            find.descendant(of: row, matching: what).hitTestable();
        expect(inside(find.text('Chef Abby and Daughters')), findsOneWidget);
        await tester.tap(inside(find.byTooltip('Next product')));
        await _settle(tester);
        await tester.tap(inside(find.text('Thing 301')));
        await _settle(tester);
        expect(opened.last, '/business/abby?product=301');
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('banners take turns, and two shops do not look the same', (
      tester,
    ) async {
      BrowseBanner shop(String biz, int from) => BrowseBanner(
        kind: 'SHOP',
        cards: [
          for (var i = from; i < from + 3; i++)
            _card('$i', shop: 'Shop $biz', biz: biz),
        ],
      );
      await _open(
        tester,
        _Server(
          pages: [
            [for (var i = 0; i < 60; i++) _card('$i', shop: 'S$i')],
          ],
          between: [
            shop('one', 300),
            BrowseBanner(
              kind: 'NEW',
              cards: [for (var i = 200; i < 205; i++) _card('$i', shop: 'S$i')],
            ),
            shop('two', 400),
          ],
        ),
      );
      final piled = <bool>[];
      for (final id in ['SHOP-one', 'NEW', 'SHOP-two']) {
        final row = find.byKey(ValueKey('banner-$id'));
        await tester.scrollUntilVisible(
          row,
          250,
          scrollable: find
              .descendant(of: _feed, matching: find.byType(Scrollable))
              .first,
        );
        final own = find.descendant(
          of: row,
          matching: find.byType(ProductBanner),
        );
        if (id == 'NEW') {
          expect(own, findsNothing);
        } else {
          piled.add(!tester.widget<ProductBanner>(own).mosaic);
        }
      }
      expect(piled, [false, true]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('only the tiles near the screen are built', (tester) async {
      await _open(
        tester,
        _Server(
          pages: [
            [for (var i = 0; i < 300; i++) _card('$i')],
          ],
        ),
      );
      expect(find.byType(InkWell).evaluate().length, lessThan(60));
      expect(find.textContaining('Thing '), findsWidgets);
      expect(
        find.textContaining('Thing ', skipOffstage: false).evaluate().length,
        lessThan(20),
      );
    });

    testWidgets('no feed on the server: the page is the one it was', (
      tester,
    ) async {
      await _open(
        tester,
        _Server()..refuse = const BrowseOffException(),
        openItems: false,
      );
      expect(_feed, findsNothing);
      expect(_shopList, findsOneWidget);
      expect(find.byKey(const ValueKey('entrance-hero-eat')), findsOneWidget);
    });

    testWidgets('a slow feed holds up nobody, and takes no page away', (
      tester,
    ) async {
      final server = _Server(pages: [cards], banner: banner)
        ..wait = Completer<void>();
      await _open(tester, server, openItems: false);
      expect(_shopList, findsOneWidget);
      tester.widget<ListView>(_shopList).controller!.jumpTo(1);
      server.wait!.complete();
      await _settle(tester);
      expect(_shopList, findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('marketplace-items')));
      await _settle(tester);
      expect(_feed, findsOneWidget);
    });

    testWidgets('Stay never asks for a feed', (tester) async {
      final server = _Server(pages: [cards], banner: banner);
      await _open(tester, server, category: 'HOSPITALITY');
      expect(server.asked, isEmpty);
      expect(_feed, findsNothing);
      expect(find.byKey(const ValueKey('entrance-hero-stay')), findsOneWidget);
    });

    testWidgets('a kind narrows it and Shop keeps My sizes', (tester) async {
      final server = _Server(pages: [cards], banner: banner);
      await _open(tester, server, category: 'RETAIL');
      expect(find.text('My sizes'), findsOneWidget);
      await tester.ensureVisible(find.text('Drinks'));
      await tester.tap(find.text('Drinks'));
      await _settle(tester);
      expect(server.asked.last, 'RETAIL|DRINKS||');
    });

    testWidgets('a search shows things and the shops it fits', (tester) async {
      final server = _Server(pages: [cards], banner: banner);
      final opened = await _open(tester, server);
      await tester.enterText(find.byType(TextField).first, 'osu');
      await _settle(tester);
      expect(server.asked.last, 'FOOD_BEVERAGE||osu|');
      expect(find.text('Osu Kitchen'), findsOneWidget);
      await tester.tap(find.text('Osu Kitchen'));
      await _settle(tester);
      expect(opened.last, '/business/osu');
    });

    testWidgets('"do not show me this" can be undone', (tester) async {
      final server = _Server(
        pages: [
          [_card('0', reason: 'NEAR_YOU'), ...cards.skip(1).take(3)],
        ],
      );
      await _open(tester, server);
      await tester.tap(find.byKey(const ValueKey('more-0')));
      await _settle(tester);
      expect(find.textContaining('From a shop near you'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('browse-act-hide')));
      await _settle(tester);
      expect(find.text('Thing 0'), findsNothing);
      await tester.tap(find.text('Undo'));
      await _settle(tester);
      expect(find.text('Thing 0'), findsOneWidget);
      expect(server.asked.last, 'hide 0 false');
    });

    testWidgets('fits a small phone with large type', (tester) async {
      for (final scale in [1.0, 1.6, 2.0]) {
        await _open(
          tester,
          _Server(pages: [cards], banner: banner),
          scale: scale,
          size: const Size(320, 640),
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await _settle(tester);
      }
    });
  });

  group('the banner', () {
    final cards = [for (var i = 0; i < 4; i++) _card('$i')];
    Future<List<String>> show(WidgetTester tester, AzTier tier) async {
      final opened = <String>[];
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: TiltedCarousel(
                cards: cards,
                tier: tier,
                buyWord: 'Order',
                onOpen: (c) => opened.add(c.id),
              ),
            ),
          ),
        ),
      );
      return opened;
    }

    Finder middle(String id) => find.byKey(ValueKey('carousel-$id'));

    testWidgets('the middle opens; a side one comes to the middle first', (
      tester,
    ) async {
      final opened = await show(tester, AzTier.still);
      await tester.tap(middle('0'));
      expect(opened, ['0']);
      final centre = tester.getCenter(find.byType(TiltedCarousel));
      await tester.tapAt(centre + const Offset(150, 0));
      await tester.pump();
      expect(opened, ['0']);
      expect(middle('1'), findsOneWidget);
    });

    testWidgets('it has no end, and one flick is one card', (tester) async {
      await show(tester, AzTier.still);
      await tester.fling(
        find.byType(TiltedCarousel),
        const Offset(60, 0),
        1500,
      );
      await tester.pump();
      expect(middle('3'), findsOneWidget);
    });

    testWidgets('Full turns by itself until it is touched', (tester) async {
      await show(tester, AzTier.full);
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 1));
      expect(middle('1'), findsOneWidget);
      await tester.tap(middle('1'));
      await tester.pump(const Duration(seconds: 11));
      expect(middle('1'), findsOneWidget);
    });

    testWidgets('Lite and Still wait for a hand', (tester) async {
      for (final tier in [AzTier.lite, AzTier.still]) {
        await show(tester, tier);
        await tester.pump(const Duration(seconds: 11));
        expect(middle('0'), findsOneWidget);
      }
    });
  });
}
