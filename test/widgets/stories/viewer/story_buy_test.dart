// Buying what a shop's story shows: the item is checked when the button is
// pressed, chosen in a short sheet, and taken to the normal checkout.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/story_shop.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/screens/marketplace/business_profile_screen.dart';
import 'package:azaman/screens/marketplace/cart_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/widgets/marketplace/product_options_sheet.dart';
import 'package:azaman/widgets/stories/viewer/story_shop_action.dart';

import '../../../support/chat_server_fake.dart' show useSecureStorage;

Map<String, dynamic> _item(
  String id, {
  String state = 'READY',
  String? price = '45.50',
}) => {
  'kind': 'PRODUCT',
  'id': id,
  'name': 'Item $id',
  'imageUrl': null,
  'priceGhs': price,
  'state': state,
};

class _Api extends ApiClient {
  List<Map<String, dynamic>> items = [_item('mug')];
  bool isOwner = false;
  bool gone = false;

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    if (!endpoint.endsWith('/action') || gone) {
      throw ApiException(message: 'x', statusCode: 410, code: 'STORY_GONE');
    }
    return http.Response(
      jsonEncode({
        'success': true,
        'action': {
          'business': {
            'id': 'uuid-1',
            'bizId': 'BIZ-1',
            'name': 'Corner shop',
            'vertical': 'RETAIL',
          },
          'state': 'READY',
          'items': items,
          'item': items.firstOrNull,
          'isOwner': isOwner,
          'following': false,
          'message': null,
        },
      }),
      200,
    );
  }
}

class _Products extends Fake implements BusinessService {
  Map<String, dynamic> extra = {};
  Object? fails;

  @override
  Future<BusinessProduct?> getProductById(String productId) async {
    if (fails != null) throw fails!;
    return BusinessProduct.fromJson({
      'id': productId,
      'businessProfileId': 'uuid-1',
      'name': 'Item $productId',
      'priceGhs': '45.50',
      ...extra,
    });
  }
}

void main() {
  late _Api api;
  late _Products products;
  late List<String> pauses;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    useSecureStorage({});
    api = _Api();
    products = _Products();
    pauses = [];
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<ProviderContainer> show(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          businessServiceProvider.overrideWithValue(products),
        ],
        child: MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: Align(
              alignment: Alignment.bottomCenter,
              child: StoryShopAction(
                storyId: '10',
                bizId: 'uuid-1',
                onPause: () => pauses.add('pause'),
                onResume: () => pauses.add('resume'),
              ),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    return ProviderScope.containerOf(
      tester.element(find.byType(StoryShopAction)),
    );
  }

  final main = find.byKey(const ValueKey('story-shop-main'));

  testWidgets('Buy opens a short sheet, then the checkout with that item', (
    tester,
  ) async {
    final container = await show(tester);
    expect(find.text('GH₵ 45.50'), findsOneWidget);
    await tester.tap(main);
    await settle(tester);
    expect(find.byType(ProductOptionsSheet), findsOneWidget);
    expect(pauses, ['pause'], reason: 'the story waits');
    expect(container.read(cartProvider).items, isEmpty);

    await tester.tap(find.byKey(const ValueKey('option-qty-plus')));
    await tester.pump();
    expect(find.text('Buy · ${AzMoney.ghsExact('91.00')}'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('option-add')));
    await settle(tester);
    expect(find.byType(CartScreen), findsOneWidget);
    final line = container.read(cartProvider).items.single;
    expect(
      (line.productId, line.quantity, line.unitPriceGhs),
      ('mug', 2, '45.50'),
    );
    expect(container.read(cartProvider).businessProfileId, 'uuid-1');

    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(pauses, ['pause', 'resume']);
  });

  testWidgets('a size is asked for first, and goes to the checkout', (
    tester,
  ) async {
    products.extra = {
      'variants': [
        {
          'name': 'Size',
          'options': [
            {'name': 'Small', 'priceDelta': 0},
            {'name': 'Large', 'priceDelta': 0},
          ],
        },
      ],
    };
    final container = await show(tester);
    await tester.tap(main);
    await settle(tester);
    expect(find.text('Choose your size'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('option-Size-Large')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('option-add')));
    await settle(tester);
    expect(container.read(cartProvider).items.single.variants, {
      'Size': 'Large',
    });
  });

  testWidgets('closing the sheet buys nothing and the story goes on', (
    tester,
  ) async {
    final container = await show(tester);
    await tester.tap(main);
    await settle(tester);
    await tester.tapAt(const Offset(10, 10));
    await settle(tester);
    expect(container.read(cartProvider).items, isEmpty);
    expect(find.byType(CartScreen), findsNothing);
    expect(pauses, ['pause', 'resume']);
  });

  for (final (what, change, words) in <(String, void Function(), String)>[
    (
      'sold meanwhile',
      () => api.items = [_item('mug', state: 'SOLD_OUT')],
      'Item mug has just sold out.',
    ),
    (
      'removed meanwhile',
      () => api.items = [],
      'Item mug is no longer on offer.',
    ),
    (
      'closed meanwhile',
      () => api.items = [_item('mug', state: 'CLOSED')],
      'Closed now',
    ),
    (
      'the story ended meanwhile',
      () => api.gone = true,
      'This story is no longer available.',
    ),
    (
      'it could not be checked',
      () => products.fails = TimeoutException('lost'),
      'We could not check this item. Try again.',
    ),
  ]) {
    testWidgets('$what: it is said, and nothing goes into the cart', (
      tester,
    ) async {
      final container = await show(tester);
      change();
      await tester.tap(main);
      await settle(tester);
      expect(
        find.descendant(of: find.byType(SnackBar), matching: find.text(words)),
        findsOneWidget,
      );
      expect(find.byType(ProductOptionsSheet), findsNothing);
      expect(container.read(cartProvider).items, isEmpty);
      expect(pauses, ['pause', 'resume']);
    });
  }

  testWidgets('with several items, a tap on a picture chooses one', (
    tester,
  ) async {
    api.items = [
      _item('mug'),
      _item('cap', price: '30.00'),
      _item('bag', state: 'SOLD_OUT'),
      _item('pen', state: 'NO_PRICE', price: null),
    ];
    final container = await show(tester);
    Finder item(String id) => find.byKey(ValueKey('story-shop-item-$id'));
    expect(tester.getSize(item('cap')).shortestSide, greaterThanOrEqualTo(44));
    await tester.tap(item('cap'));
    await tester.pump();
    expect(find.text('GH₵ 30.00'), findsOneWidget);
    expect(find.text('Buy'), findsOneWidget);

    await tester.tap(item('bag'));
    await tester.pump();
    expect(find.text('Sold out'), findsOneWidget);
    expect(find.text('View page'), findsOneWidget);
    await tester.tap(item('pen'));
    await tester.pump();
    expect(find.text('No price yet'), findsOneWidget);

    await tester.tap(item('cap'));
    await tester.pump();
    await tester.tap(main);
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('option-add')));
    await settle(tester);
    expect(container.read(cartProvider).items.single.productId, 'cap');
  });

  testWidgets('the shop\'s own owner is not offered to buy', (tester) async {
    api.isOwner = true;
    await show(tester);
    expect(find.text('Buy'), findsNothing);
    expect(find.text('View page'), findsOneWidget);
  });

  test('a room or a trip opens its own booking page', () {
    final shop = StoryShop.fromJson({
      'business': {'id': 'u', 'bizId': 'BIZ-1', 'vertical': 'HOSPITALITY'},
      'state': 'READY',
      'items': [
        {'kind': 'ROOM', 'id': 'r1', 'name': 'DELUXE', 'state': 'READY'},
        {'kind': 'ROOM', 'id': 'r2', 'name': 'SUITE', 'state': 'READY'},
      ],
    })!;
    final page = storyShopPage(shop, shop.items.last);
    expect((page as BusinessProfileScreen).initialRoomId, 'r2');
  });
}
