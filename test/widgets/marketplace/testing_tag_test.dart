// The "Testing" tag: Azaman's own testing businesses are told apart from real
// ones everywhere a shop is named, and nothing about a real shop changes.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/transit/ride_models.dart';
import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/saved_carts_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/storefront/models/storefront_models.dart';
import 'package:azaman/widgets/marketplace/business_grid_card.dart';
import 'package:azaman/widgets/marketplace/category_merchant_card.dart';
import 'package:azaman/widgets/marketplace/discovery/trust_mark.dart';
import 'package:azaman/widgets/marketplace/nearby_business_row.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';

BusinessProfile _biz({bool? testing, bool verified = false, int reviews = 0}) =>
    BusinessProfile.fromJson({
      'id': 'b-1',
      'bizId': 'BIZ-1',
      'businessName': 'Azaman Shop',
      'category': 'RETAIL',
      'isVerified': verified,
      'averageRating': 4.9,
      'reviewCount': reviews,
      if (testing != null) 'isTesting': testing,
    });

class _Api extends ApiClient {
  final asked = <Uri>[];
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    asked.add(Uri.parse(endpoint));
    return http.Response(
      jsonEncode({
        'success': true,
        'businesses': <Object>[],
        'locations': <Object>[],
      }),
      200,
    );
  }
}

Widget _app(Widget child) => ProviderScope(
  child: MaterialApp(home: Scaffold(body: child)),
);

bool _add(CartNotifier cart, String store) => cart.addItem(
  businessProfileId: store,
  businessName: store,
  productId: 'p-1',
  name: 'Soup',
  unitPriceGhs: '20.00',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the mark is read wherever the server sends a business', () {
    test(
      'a profile keeps it when copied; missing or odd means not testing',
      () {
        expect(_biz(testing: true).isTesting, isTrue);
        expect(
          _biz(testing: true).withExperienceCategory('FUEL').isTesting,
          isTrue,
        );
        expect(_biz(testing: false).isTesting, isFalse);
        expect(_biz().isTesting, isFalse);
        expect(
          BusinessProfile.fromJson({'id': 'x', 'isTesting': 'true'}).isTesting,
          isFalse,
        );
      },
    );

    for (final testing in [true, false]) {
      final mark = testing ? {'isTesting': true} : <String, dynamic>{};
      test('orders, bookings, bills and trips (testing: $testing)', () {
        final biz = {'id': 'b-1', 'businessName': 'Azaman Shop', ...mark};
        expect(
          BusinessLocation.fromJson({
            'id': 'l',
            'businessProfile': biz,
          }).businessTesting,
          testing,
        );
        expect(
          BusinessInvoice.fromJson({
            'id': 'i',
            'businessProfile': biz,
          }).isTesting,
          testing,
        );
        expect(BusinessOrder.fromJson({'id': 'o', ...mark}).isTesting, testing);
        expect(
          TransitTrip.fromJson({
            'id': 't',
            'departureAt': '2026-12-24T08:00:00Z',
            'operator': {'name': 'Azaman Ride', ...mark},
          }).isTesting,
          testing,
        );
        expect(
          TransitTrip.fromJson({
            'id': 't',
            'departureAt': '2026-12-24T08:00:00Z',
            'businessProfile': biz,
          }).isTesting,
          testing,
        );
        expect(
          TransitBookingSummary.fromJson({
            'id': 'r',
            'businessProfile': biz,
          }).isTesting,
          testing,
        );
        expect(
          ReservationSummary.fromJson({
            'id': 'r',
            'businessProfile': biz,
          }).isTesting,
          testing,
        );
        final tab = DineInTab.fromJson({
          'id': 'd',
          'openedAt': '2026-12-24T08:00:00Z',
          'businessProfile': biz,
        });
        expect(tab.isTesting, testing);
        expect(tab.withItems(const []).isTesting, testing);
        expect(
          RideDeparture.fromJson({
            'id': 'd',
            'operator': {'name': 'Azaman Ride', ...mark},
          }).isTesting,
          testing,
        );
        expect(
          ShopOrderView.fromJson({
            'id': '12345678',
            'store': {'id': 'b-1', 'name': 'Azaman Shop', ...mark},
          }).isTesting,
          testing,
        );
        expect(
          StorefrontBusinessInfo.fromJson({'name': 'S', ...mark}).isTesting,
          testing,
        );
      });
    }
  });

  group('cards', () {
    test('a testing business gets no word of praise on its picture', () {
      expect(businessGridBadge(_biz(reviews: 200), null), 'Top rated');
      expect(
        businessGridBadge(_biz(testing: true, reviews: 200), null),
        'Testing',
      );
    });

    testWidgets('the tag stands where the verified mark would', (tester) async {
      await tester.pumpWidget(
        _app(TrustMark(business: _biz(testing: true, verified: true))),
      );
      expect(find.text('Testing'), findsOneWidget);
      expect(find.byKey(const ValueKey('trust_mark_verified')), findsNothing);
      expect(find.bySemanticsLabel(kTestingBusinessLabel), findsOneWidget);

      await tester.pumpWidget(_app(TrustMark(business: _biz(verified: true))));
      expect(find.text('Testing'), findsNothing);
      expect(find.byKey(const ValueKey('trust_mark_verified')), findsOneWidget);
    });

    testWidgets('the merchant card and the nearby row carry it', (
      tester,
    ) async {
      Widget card(bool testing) => CategoryMerchantCard(
        vertical: PortholeVertical.shop,
        title: 'Azaman Shop',
        description: 'Shop',
        eyebrow: '',
        testing: testing,
        onTap: () {},
      );
      await tester.pumpWidget(_app(card(true)));
      expect(find.byType(TestingTag), findsOneWidget);
      await tester.pumpWidget(_app(card(false)));
      expect(find.byType(TestingTag), findsNothing);

      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        _app(
          NearbyBusinessRow(
            location: BusinessLocation.fromJson({
              'id': 'l-1',
              'label': 'Osu',
              'businessProfile': {
                'businessName': 'Azaman Shop',
                'category': 'RETAIL',
                'isVerified': true,
                'isTesting': true,
              },
            }),
          ),
        ),
      );
      expect(find.byType(TestingTag), findsOneWidget);
      expect(find.byIcon(Icons.verified_rounded), findsNothing);
      expect(find.bySemanticsLabel(RegExp('No real payments')), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('a long name and large text do not overflow', (tester) async {
      await tester.pumpWidget(
        _app(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2.4)),
            child: SizedBox(
              width: 220,
              child: NameWithTestingTag(
                isTesting: true,
                name: Text('Azaman Testing Supermarket and Bakery' * 2),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Testing'), findsOneWidget);
    });
  });

  group('the basket', () {
    test('remembers a testing store, and forgets it with the store', () {
      final cart = CartNotifier();
      addTearDown(cart.dispose);
      expect(_add(cart, 'a'), isTrue);
      expect(cart.state.isTesting, isFalse);
      cart.markTestingStore('other', true);
      expect(cart.state.isTesting, isFalse, reason: 'not this basket’s store');
      cart.markTestingStore('a', true);
      expect(cart.state.isTesting, isTrue);
      expect(_add(cart, 'a'), isTrue);
      expect(cart.state.isTesting, isTrue);

      final line = cart.state.items.single.lineKey;
      cart.removeLine(line);
      expect(cart.state.isTesting, isFalse);
      expect(_add(cart, 'b'), isTrue);
      expect(cart.state.isTesting, isFalse);
      cart.markTestingStore('b', true);
      cart.startNewCart(businessProfileId: 'c', businessName: 'c');
      expect(cart.state.isTesting, isFalse);
    });

    test('the mark survives saving to the phone; a plain basket is stored as '
        'before', () {
      final cart = CartNotifier();
      addTearDown(cart.dispose);
      _add(cart, 'a');
      expect(cart.state.toPersistJson().containsKey('isTesting'), isFalse);
      expect(
        CartState.fromPersistJson(cart.state.toPersistJson()).isTesting,
        isFalse,
      );
      cart.markTestingStore('a', true);
      expect(
        CartState.fromPersistJson(cart.state.toPersistJson()).isTesting,
        isTrue,
      );
    });

    test('a basket kept for later keeps it', () {
      final cart = CartNotifier();
      final saved = SavedBasketsNotifier();
      addTearDown(cart.dispose);
      addTearDown(saved.dispose);
      _add(cart, 'a');
      cart.markTestingStore('a', true);
      expect(saved.save(cart.state), isTrue);
      cart.clearCart();
      expect(cart.state.isTesting, isFalse);
      cart.restore(saved.take('a')!.cart);
      expect(cart.state.isTesting, isTrue);
    });
  });

  test(
    'only the verified fuel list asks for the testing station too',
    () async {
      final api = _Api();
      final service = BusinessService(apiClient: api);
      await service.searchBusinesses(category: 'FUEL', verified: true);
      await service.searchNearby(
        lat: 5.6,
        lng: -.2,
        category: 'FUEL',
        verified: true,
      );
      await service.searchBusinesses(category: 'RETAIL', verified: true);
      await service.searchBusinesses(category: 'FUEL');
      expect(
        [for (final u in api.asked) u.queryParameters['includeTesting']],
        ['true', 'true', null, null],
      );
    },
  );
}
