// A product on a story: drawn as a product, opened with a tap into Buy, Message
// the shop, Save and Open shop, and honest about what cannot be had now. The
// real viewer, gestures, feed models and services run; only the server is a
// stand-in, and the clock is pinned.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/shop/product_question_screen.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/story_model.dart';
import 'package:azaman/models/story_shop.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/business_profile_screen.dart';
import 'package:azaman/screens/marketplace/cart_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/story_actions.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/marketplace/saved_products_row.dart';
import 'package:azaman/widgets/stories/product/story_product_frame.dart';
import 'package:azaman/widgets/stories/product/story_product_sheet.dart';
import 'package:azaman/widgets/stories/story_rail_strip.dart';
import 'package:azaman/widgets/stories/viewer/story_viewer_screen.dart';

import '../../../support/chat_server_fake.dart';

const _shop = {
  'id': 'uuid-1',
  'bizId': 'BIZ-1',
  'name': 'Adwoa Leather',
  'logoUrl': null,
  'accentColor': '#14513F',
  'vertical': 'RETAIL',
};

Map<String, dynamic> _item(
  String id, {
  String state = 'READY',
  int pictures = 3,
  int? left,
  String? was,
  String? until,
  bool? saved = false,
  String price = '180.00',
}) => {
  'kind': 'PRODUCT',
  'id': id,
  'name': 'Item $id',
  'priceGhs': price,
  'imageUrl': 'https://cdn.example/$id-0.jpg',
  'pictures': [
    for (var i = 0; i < pictures; i++) 'https://cdn.example/$id-$i.jpg',
  ],
  'state': state,
  'stockLeft': left,
  'wasGhs': was,
  'heldUntil': until,
  'saved': saved,
};

StoryItem _story(String id, List<Map<String, dynamic>> offers, {String? at}) =>
    StoryItem.fromJson({
      'id': id,
      'mediaUrl':
          at ??
          'https://cdn.example/${offers.firstOrNull?['id'] ?? 'photo'}-0.jpg',
      if (offers.isNotEmpty) 'linkedBizId': 'uuid-1',
      'createdAt': '2026-12-24T09:00:00Z',
      'offers': offers,
      'shop': offers.isEmpty ? null : _shop,
    });

StoryGroup _group(int author, List<StoryItem> stories) => StoryGroup(
  authorId: author,
  authorUsername: 'user$author',
  hasUnseen: true,
  isBoosted: false,
  stories: stories,
);

class _Api extends ApiClient {
  List<Map<String, dynamic>> items = [_item('mug')];
  bool isOwner = false;
  int asked = 0;
  final changes = <String>[];
  Object? saveFails;
  Object? shopFails;
  Object savedList = {'success': true, 'products': <Object>[]};

  static http.Response _json(Object body) => http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    200,
    headers: {'content-type': 'application/json'},
  );

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    if (endpoint == '/bookmarks/products') {
      final answer = savedList;
      if (answer is ApiException) throw answer;
      return _json(answer);
    }
    if (!endpoint.endsWith('/action')) {
      throw ApiException(message: 'x', statusCode: 404);
    }
    asked++;
    if (shopFails != null) throw shopFails!;
    return _json({
      'action': {
        'business': _shop,
        'state': 'READY',
        'items': items,
        'isOwner': isOwner,
        'following': false,
        'message': isOwner ? null : 'PRODUCT',
        'reopensAt': '08:00',
      },
    });
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    if (saveFails != null) throw saveFails!;
    changes.add('save ${body['productId']}');
    return _json({'success': true, 'saved': true});
  }

  @override
  Future<http.Response> delete(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    changes.add('remove ${endpoint.split('/').last}');
    return _json({'success': true, 'saved': false});
  }
}

class _Products extends Fake implements BusinessService {
  bool sizes = false;

  @override
  Future<BusinessProduct?> getProductById(String id) async =>
      BusinessProduct.fromJson({
        'id': id,
        'businessProfileId': 'uuid-1',
        'name': 'Item $id',
        'priceGhs': '180.00',
        if (sizes)
          'variants': [
            {
              'name': 'Size',
              'options': [
                {'name': '41', 'priceDelta': 0},
                {'name': '42', 'priceDelta': 0},
              ],
            },
          ],
      });
}

class _Feed extends StoryFeedNotifier {
  _Feed(List<StoryGroup> groups) {
    state = AsyncValue.data(groups);
  }
  @override
  Future<void> load() async {}
  @override
  Future<void> markViewed(String storyId) async {}
}

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + .05, y = b.computeLuminance() + .05;
  return x > y ? x / y : y / x;
}

void main() {
  late _Api api;
  late _Products products;
  late DateTime now;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    useSecureStorage({});
    api = _Api();
    products = _Products();
    now = DateTime.utc(2026, 12, 24, 18);
  });

  Finder key(String name) => find.byKey(ValueKey(name));
  final card = key('story-product');
  final buy = key('story-product-buy');

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 7; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<ProviderContainer> open(
    WidgetTester tester, {
    List<StoryGroup>? groups,
    Size size = const Size(390, 844),
    double textScale = 1,
    bool dark = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'azaman_theme': dark ? AzamanTheme.dark.index : AzamanTheme.light.index,
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => SignedInMember()),
          apiClientProvider.overrideWithValue(api),
          businessServiceProvider.overrideWithValue(products),
          storyFeedProvider.overrideWith((ref) => _Feed(const [])),
          storyClockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: true,
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => StoryViewerScreen.open(
                  context,
                  groups:
                      groups ??
                      [
                        _group(2, [
                          _story('1', api.items),
                          _story('2', const []),
                        ]),
                      ],
                ),
                child: const Text('OPEN'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('OPEN'));
    await settle(tester);
    return ProviderScope.containerOf(
      tester.element(find.byType(StoryViewerScreen)),
    );
  }

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(card);
    await settle(tester);
    expect(find.byType(StoryProductSheet), findsOneWidget);
  }

  group('on the story', () {
    testWidgets('a product has its own frame; a photo has none', (
      tester,
    ) async {
      await open(tester);
      expect(find.byType(StoryProductFrame), findsOneWidget);
      expect(find.text('Item mug'), findsOneWidget);
      expect(find.text('GH₵ 180.00'), findsOneWidget);
      expect(find.text('Adwoa Leather'), findsOneWidget);
      expect(key('story-shop-main'), findsNothing, reason: 'no button on it');
      await tester.tapAt(const Offset(385, 700)); // beside the card
      await settle(tester);
      expect(find.text('2 of 2'), findsOneWidget);
      expect(find.byType(StoryProductFrame), findsNothing);
    });

    testWidgets('an earlier price and "One left" are there only when real', (
      tester,
    ) async {
      api.items = [_item('mug', left: 1, was: '220.00')];
      await open(tester);
      final was = tester.widget<Text>(find.text('GH₵ 220.00'));
      expect(was.style?.decoration, TextDecoration.lineThrough);
      expect(find.text('One left'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      api.items = [_item('mug')];
      await open(tester);
      expect(find.textContaining('left'), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) => w is Text && w.style?.decoration == TextDecoration.lineThrough,
        ),
        findsNothing,
      );
    });

    testWidgets('its pictures are swiped without leaving the story', (
      tester,
    ) async {
      await open(
        tester,
        groups: [
          _group(2, [_story('1', api.items)]),
          _group(3, [_story('9', const [])]),
        ],
      );
      final pages = key('story-product-pictures-mug');
      double page() => tester.widget<PageView>(pages).controller!.page!;
      await tester.drag(pages, const Offset(-250, 0));
      await settle(tester);
      expect(page(), 1);
      expect(find.text('user2'), findsOneWidget);
      // Past the last one it stays, too.
      for (var i = 0; i < 3; i++) {
        await tester.drag(pages, const Offset(-250, 0));
        await settle(tester);
      }
      expect(page(), 2);
      expect(find.text('user2'), findsOneWidget);
      expect(find.byType(StoryProductSheet), findsNothing);
    });

    testWidgets('pulling the product down still closes the story', (
      tester,
    ) async {
      await open(tester);
      await tester.drag(card, const Offset(0, 420));
      await settle(tester);
      expect(find.byType(StoryViewerScreen), findsNothing);
    });

    testWidgets('the picture the shop chose leads, and small pictures choose '
        'between products', (tester) async {
      api.items = [_item('mug'), _item('cap', price: '95.00')];
      await open(
        tester,
        groups: [
          _group(2, [
            _story('1', api.items, at: 'https://cdn.example/cap-2.jpg'),
          ]),
        ],
      );
      expect(find.text('Item cap'), findsOneWidget);
      await tester.tap(key('story-product-mug'));
      await settle(tester);
      expect(find.text('Item mug'), findsOneWidget);
      expect(find.text('GH₵ 180.00'), findsOneWidget);
    });

    testWidgets('what the server says now replaces what the feed said', (
      tester,
    ) async {
      final feed = [
        _group(2, [_story('1', api.items)]),
      ];
      api.items = [_item('mug', state: 'SOLD_OUT', price: '150.00')];
      await open(tester, groups: feed);
      expect(find.text('Sold out'), findsOneWidget);
      expect(find.text('GH₵ 150.00'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      api.items = [];
      await open(tester, groups: feed);
      expect(find.text('No longer on offer'), findsOneWidget);
    });

    testWidgets('it reads as one button to a screen reader', (tester) async {
      final handle = tester.ensureSemantics();
      api.items = [_item('mug', left: 2, was: '220.00')];
      await open(tester);
      final product = find.bySemanticsLabel(
        'Item mug, GH₵ 180.00, was GH₵ 220.00, 2 left, from Adwoa Leather',
      );
      expect(product, findsOneWidget);
      tester.semantics.tap(find.semantics.byLabel(RegExp('^Item mug, GH')));
      await settle(tester);
      expect(find.byType(StoryProductSheet), findsOneWidget);
      handle.dispose();
    });
  });

  group('the choices', () {
    testWidgets('a tap opens them over the paused story, which goes on after', (
      tester,
    ) async {
      await open(tester);
      await openSheet(tester);
      for (final name in ['buy', 'message', 'save', 'shop']) {
        expect(key('story-product-$name').hitTestable(), findsOneWidget);
      }
      await tester.pump(const Duration(seconds: 20));
      expect(find.text('1 of 2'), findsOneWidget);
      await tester.tapAt(const Offset(195, 40));
      await settle(tester);
      expect(find.byType(StoryProductSheet), findsNothing);
      await tester.pump(const Duration(seconds: 10));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('2 of 2'), findsOneWidget);
    });

    testWidgets('size and number are chosen there, then the checkout', (
      tester,
    ) async {
      products.sizes = true;
      final container = await open(tester);
      await openSheet(tester);
      expect(tester.widget<FilledButton>(buy).onPressed, isNull);
      expect(find.text('Choose your size'), findsOneWidget);
      await tester.tap(key('option-Size-42'));
      await tester.pump();
      await tester.tap(key('story-product-more'));
      await tester.pump();
      expect(find.textContaining('360.00'), findsOneWidget);
      await tester.tap(buy);
      await settle(tester);
      expect(find.byType(CartScreen), findsOneWidget);
      final line = container.read(cartProvider).items.single;
      expect(
        (line.productId, line.quantity, line.variants['Size']),
        ('mug', 2, '42'),
      );
    });

    testWidgets('no more can be chosen than are left', (tester) async {
      api.items = [_item('mug', left: 2)];
      await open(tester);
      await openSheet(tester);
      await tester.tap(key('story-product-more'));
      await tester.pump();
      expect(
        tester.widget<IconButton>(key('story-product-more')).onPressed,
        isNull,
      );
    });

    testWidgets(
      'sold between opening and buying: said, and nothing is bought',
      (tester) async {
        final container = await open(tester);
        await openSheet(tester);
        api.items = [_item('mug', state: 'SOLD_OUT')];
        await tester.tap(buy);
        await settle(tester);
        expect(find.text('Item mug has just sold out.'), findsOneWidget);
        expect(key('story-product-state-soldOut'), findsOneWidget);
        expect(buy, findsNothing);
        expect(container.read(cartProvider).items, isEmpty);
      },
    );

    for (final (state, words) in [
      ('SOLD_OUT', 'Sold out'),
      ('CLOSED', 'Closed now, opens at 08:00'),
      ('PAUSED', 'Not taking orders right now'),
    ]) {
      testWidgets('$state says so, and offers the rest', (tester) async {
        api.items = [_item('mug', state: state)];
        await open(tester);
        await openSheet(tester);
        expect(
          find.descendant(
            of: find.byType(StoryProductSheet),
            matching: find.text(words),
          ),
          findsOneWidget,
        );
        expect(buy, findsNothing);
        expect(key('story-product-save'), findsOneWidget);
        expect(key('story-product-shop'), findsOneWidget);
      });
    }

    testWidgets('held by somebody else: the time that is left, then it is '
        'asked again', (tester) async {
      api.items = [
        _item(
          'mug',
          state: 'HELD',
          until: now
              .add(const Duration(minutes: 3, seconds: 12))
              .toIso8601String(),
        ),
      ];
      await open(tester);
      await openSheet(tester);
      expect(find.textContaining('Their time ends in 3:12'), findsOneWidget);
      expect(buy, findsNothing);
      now = now.add(const Duration(seconds: 10));
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('Their time ends in 3:02'), findsOneWidget);

      api.items = [_item('mug')];
      now = now.add(const Duration(minutes: 4));
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(buy, findsOneWidget);
      expect(find.textContaining('Their time'), findsNothing);
    });

    testWidgets('Message opens the conversation about this product', (
      tester,
    ) async {
      api.items = [_item('mug'), _item('cap')];
      await open(tester);
      await tester.tap(key('story-product-cap'));
      await settle(tester);
      await openSheet(tester);
      await tester.tap(key('story-product-message'));
      await settle(tester);
      final chat = tester.widget<ProductQuestionScreen>(
        find.byType(ProductQuestionScreen),
      );
      expect((chat.product?.id, chat.business?.id), ('cap', 'uuid-1'));
    });

    testWidgets('Save is said only once the server has it', (tester) async {
      api.saveFails = TimeoutException('lost');
      await open(tester);
      await openSheet(tester);
      await tester.tap(key('story-product-save'));
      await settle(tester);
      expect(find.text('It was not saved. Try again.'), findsOneWidget);
      expect(find.text('Saved'), findsNothing);
      api.saveFails = null;
      await tester.tap(key('story-product-save'));
      await settle(tester);
      expect(find.text('Saved'), findsOneWidget);
      await tester.tap(key('story-product-save'));
      await settle(tester);
      expect(find.text('Save'), findsOneWidget);
      expect(api.changes, ['save mug', 'remove mug']);
    });

    testWidgets('a server that cannot say leaves Save out', (tester) async {
      api.items = [_item('mug', saved: null)];
      await open(tester);
      await openSheet(tester);
      expect(key('story-product-save'), findsNothing);
      expect(key('story-product-shop'), findsOneWidget);
    });

    testWidgets('Open shop opens the shop', (tester) async {
      await open(tester);
      await openSheet(tester);
      await tester.tap(key('story-product-shop'));
      await settle(tester);
      expect(
        tester
            .widget<BusinessProfileScreen>(find.byType(BusinessProfileScreen))
            .bizId,
        'BIZ-1',
      );
    });

    testWidgets('the shop\'s own owner is offered only the shop', (
      tester,
    ) async {
      api.isOwner = true;
      await open(tester);
      await openSheet(tester);
      expect(buy, findsNothing);
      expect(key('story-product-message'), findsNothing);
      expect(key('story-product-save'), findsNothing);
      expect(key('story-product-shop'), findsOneWidget);
    });

    testWidgets('a check that failed is not called sold out', (tester) async {
      api.shopFails = TimeoutException('lost');
      await open(tester);
      await openSheet(tester);
      expect(find.text('We could not check this item.'), findsOneWidget);
      expect(find.text('Sold out'), findsNothing);
      expect(buy, findsNothing);
      api.shopFails = null;
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(buy, findsOneWidget);
    });
  });

  group('it can be read', () {
    for (final dark in [false, true]) {
      testWidgets('small phone, 1.5x text, ${dark ? 'dark' : 'light'}', (
        tester,
      ) async {
        api.items = [_item('mug', left: 1, was: '220.00'), _item('cap')];
        await open(
          tester,
          size: const Size(360, 640),
          textScale: 1.5,
          dark: dark,
        );
        expect(tester.takeException(), isNull);
        await openSheet(tester);
        expect(tester.takeException(), isNull);
        expect(buy.hitTestable(), findsOneWidget);
        // The three others are whole rows, one under another.
        await tester.ensureVisible(key('story-product-shop'));
        await tester.pump();
        expect(
          tester.getTopLeft(key('story-product-shop')).dy,
          greaterThan(tester.getBottomLeft(key('story-product-save')).dy),
        );
      });

      test('any shop colour, ${dark ? 'dark' : 'light'}', () {
        for (final hex in [
          '#14513F', '#FFFFFF', '#000000', '#FFE600', '#7B5CD6', '#808080', //
        ]) {
          final t = StoryProductTones.of(
            accent: storyShopColor(hex),
            dark: dark,
          );
          expect(_contrast(t.shop, t.shopInk), greaterThan(4.5), reason: hex);
          expect(_contrast(t.ground, Colors.white), greaterThan(4.5));
          expect(_contrast(t.paper, t.shop), greaterThan(1.25), reason: hex);
        }
      });
    }

    testWidgets('a small phone shows the sizes and Buy together', (
      tester,
    ) async {
      products.sizes = true;
      await open(tester, size: const Size(360, 640));
      await openSheet(tester);
      expect(key('option-Size-41').hitTestable(), findsOneWidget);
      expect(buy.hitTestable(), findsOneWidget);
    });

    testWidgets('Full swings once and settles; Still does not move', (
      tester,
    ) async {
      Future<void> show(AzTier tier) => tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: StoryProductFrame(
              key: ValueKey(tier),
              brand: StoryShopBrand.fromJson(_shop)!,
              items: [
                StoryShopItem.fromJson(_item('mug'), StoryShopState.ready)!,
              ],
              chosen: StoryShopItem.fromJson(
                _item('mug'),
                StoryShopState.ready,
              )!,
              dark: false,
              tier: tier,
            ),
          ),
        ),
      );
      Finder turning() => find.ancestor(
        of: card,
        matching: find.byWidgetPredicate(
          (w) => w is Transform && w.transform.storage[1].abs() > 0.0001,
        ),
      );
      await show(AzTier.full);
      await tester.pump(const Duration(milliseconds: 50));
      expect(turning(), findsWidgets);
      await tester.pump(const Duration(seconds: 2));
      expect(turning(), findsNothing);
      await show(AzTier.still);
      await tester.pump(const Duration(milliseconds: 50));
      expect(turning(), findsNothing);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  testWidgets('the story row marks who has something for sale', (tester) async {
    Future<void> row(List<StoryGroup> groups) => tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          authProvider.overrideWith((ref) => SignedInMember()),
          apiClientProvider.overrideWithValue(api),
          storyFeedProvider.overrideWith((ref) => _Feed(groups)),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: StoryRailStrip(onOpenGroup: (_, _) {}, onCreate: () {}),
          ),
        ),
      ),
    );
    await row([
      _group(2, [_story('1', api.items)]),
      _group(3, [_story('2', const [])]),
    ]);
    await settle(tester);
    expect(key('story-selling-mark'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('^user2, something for sale, story')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('^user3 story')), findsOneWidget);
  });

  group('saved products', () {
    Future<void> show(WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiClientProvider.overrideWithValue(api)],
          child: const MaterialApp(home: Scaffold(body: SavedProductsRow())),
        ),
      );
      await settle(tester);
    }

    testWidgets('are found again, each as it is now', (tester) async {
      api.savedList = {
        'success': true,
        'products': [
          {'item': _item('mug'), 'shop': _shop},
          {
            'item': {
              'kind': 'PRODUCT',
              'id': 'cap',
              'name': 'Cap',
              'state': 'GONE',
            },
            'shop': null,
          },
        ],
      };
      await show(tester);
      expect(find.text('GH₵ 180.00'), findsOneWidget);
      expect(find.text('No longer on offer'), findsOneWidget);
      await tester.tap(find.byTooltip('Remove Cap from saved'));
      await settle(tester);
      expect(api.changes, ['remove cap']);
    });

    testWidgets('a failure is said; an older server shows nothing', (
      tester,
    ) async {
      api.savedList = ApiException(message: 'x', statusCode: 500);
      await show(tester);
      expect(find.text('Your saved products did not load.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      api.savedList = ApiException(message: 'x', statusCode: 404);
      await show(tester);
      expect(find.byType(Text), findsNothing);
    });
  });

  test('a story that sells nothing, or could not say, is a photo', () {
    expect(_story('1', const []).isProduct, isFalse);
    expect(
      StoryItem.fromJson({'id': 1, 'mediaUrl': 'x', 'offers': null}).isProduct,
      isFalse,
    );
    expect(
      StoryItem.fromJson({
        'id': 1,
        'mediaUrl': 'x.mp4',
        'mediaType': 'VIDEO',
        'offers': [_item('mug')],
      }).isProduct,
      isFalse,
      reason: 'a video keeps the whole screen',
    );
  });
}
