// =============================================================================
// CHAT PRODUCT PREVIEW — pins the in-chat product preview contract.
//
//   • chatProductRef recognises ONLY /business/<bizId>?product=<id> links, so
//     store, room, ride and non-marketplace links keep their old behaviour.
//   • The live lookup is the gate: a suspended store, an inactive item, or an
//     item that does not belong to the store shows the unavailable state and
//     offers no way into the store.
//   • A valid lookup shows the product, swipes its photos, opens the exact
//     product on "Open in store" (the sheet resolves true), and leaves the
//     chat untouched on dismissal (resolves false).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/widgets/chat_product_preview.dart';

/// A BusinessService that answers the two public lookups from fixtures, so the
/// preview's gate is tested against controlled store/item states.
class _FakeBusinessService extends BusinessService {
  _FakeBusinessService({required this.business, required this.product})
    : super(apiClient: ApiClient());

  final BusinessProfile? business;
  final BusinessProduct? product;

  @override
  Future<BusinessProfile?> getBusinessByBizId(String bizId) async => business;

  @override
  Future<BusinessProduct?> getProductById(String productId) async => product;
}

BusinessProfile _business({bool suspended = false}) =>
    BusinessProfile.fromJson({
      'id': 'biz-1',
      'bizId': 'BIZ-SHOP01',
      'businessName': 'Kwame Phones',
      'brandAccentColor': '#ffcc00',
      'category': 'RETAIL',
      'isSuspended': suspended,
      'kybStatus': 'VERIFIED',
    });

BusinessProduct _product({
  bool active = true,
  String businessProfileId = 'biz-1',
  List<String> imageUrls = const [],
}) => BusinessProduct.fromJson({
  'id': 'p1',
  'businessProfileId': businessProfileId,
  'name': 'Tecno Spark 20',
  'slug': 'tecno-spark-20',
  'description': 'A clean mid-range phone.',
  'priceGhs': '1850.00',
  'imageUrls': imageUrls,
  'isActive': active,
});

Future<bool? Function()> _openPreview(
  WidgetTester tester, {
  required BusinessProfile? business,
  required BusinessProduct? product,
}) async {
  SharedPreferences.setMockInitialValues({});
  bool? result;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        businessServiceProvider.overrideWithValue(
          _FakeBusinessService(business: business, product: product),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await showChatProductPreview(
                    context,
                    const ChatProductRef(
                      bizId: 'BIZ-SHOP01',
                      productId: 'p1',
                      listing: '/business/BIZ-SHOP01?product=p1',
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return () => result;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('chatProductRef', () {
    test('recognises a product link', () {
      final ref = chatProductRef('/business/BIZ-SHOP01?product=p1');
      expect(ref, isNotNull);
      expect(ref!.bizId, 'BIZ-SHOP01');
      expect(ref.productId, 'p1');
      expect(ref.listing, '/business/BIZ-SHOP01?product=p1');
    });

    test('ignores a plain store link', () {
      expect(chatProductRef('/business/BIZ-SHOP01'), isNull);
    });

    test('ignores a room link (hotels stay on the storefront)', () {
      expect(chatProductRef('/business/BIZ-SHOP01?room=r9'), isNull);
    });

    test('ignores a ride link', () {
      expect(chatProductRef('/ride/TRIP-1'), isNull);
    });

    test('ignores an empty product id', () {
      expect(chatProductRef('/business/BIZ-SHOP01?product='), isNull);
    });

    test('ignores null and junk', () {
      expect(chatProductRef(null), isNull);
      expect(chatProductRef(''), isNull);
    });
  });

  group('showChatProductPreview gate', () {
    testWidgets('a live, active item shows the product and opens the store', (
      tester,
    ) async {
      final result = await _openPreview(
        tester,
        business: _business(),
        product: _product(),
      );

      // The product is shown, not the unavailable state.
      expect(find.text('Tecno Spark 20'), findsOneWidget);
      expect(find.byKey(const ValueKey('listing-identity')), findsOneWidget);
      expect(tester.widget<Text>(find.text('KP')).style!.color, Colors.black);
      expect(find.text('This item isn’t available'), findsNothing);
      expect(find.text('Open in store'), findsOneWidget);
      expect(result(), isNull); // not resolved while the sheet is still open

      await tester.tap(find.text('Open in store'));
      await tester.pumpAndSettle();
      expect(
        result(),
        isTrue,
        reason: 'Open in store resolves true so the caller pushes the product',
      );
    });

    testWidgets('dismissing keeps the chat (resolves false)', (tester) async {
      final result = await _openPreview(
        tester,
        business: _business(),
        product: _product(),
      );
      expect(find.text('Not now'), findsOneWidget);

      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(result(), isFalse);
    });

    testWidgets('a suspended store is unavailable', (tester) async {
      await _openPreview(
        tester,
        business: _business(suspended: true),
        product: _product(),
      );
      expect(find.text('This item isn’t available'), findsOneWidget);
      expect(find.text('Open in store'), findsNothing);
    });

    testWidgets('an inactive item is unavailable', (tester) async {
      await _openPreview(
        tester,
        business: _business(),
        product: _product(active: false),
      );
      expect(find.text('This item isn’t available'), findsOneWidget);
      expect(find.text('Open in store'), findsNothing);
    });

    testWidgets('an item from another store is unavailable', (tester) async {
      await _openPreview(
        tester,
        business: _business(),
        product: _product(businessProfileId: 'someone-else'),
      );
      expect(find.text('This item isn’t available'), findsOneWidget);
      expect(find.text('Open in store'), findsNothing);
    });

    testWidgets('a missing item (404 → null) is unavailable', (tester) async {
      await _openPreview(tester, business: _business(), product: null);
      expect(find.text('This item isn’t available'), findsOneWidget);
    });

    testWidgets('photos swipe when there is more than one', (tester) async {
      // Live photos never settle in a test (CachedNetworkImage keeps a stream
      // open), so this opens with bounded pumps rather than pumpAndSettle,
      // following the capture-test convention for network imagery.
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessServiceProvider.overrideWithValue(
              _FakeBusinessService(
                business: _business(),
                product: _product(
                  imageUrls: const [
                    'https://cdn.azaman.me/a.jpg',
                    'https://cdn.azaman.me/b.jpg',
                  ],
                ),
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: ElevatedButton(
                    onPressed: () => showChatProductPreview(
                      context,
                      const ChatProductRef(
                        bizId: 'BIZ-SHOP01',
                        productId: 'p1',
                        listing: '/business/BIZ-SHOP01?product=p1',
                      ),
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }

      final pageView = find.byType(PageView);
      expect(pageView, findsOneWidget, reason: 'two photos make a swiper');
      expect(find.text('Open in store'), findsOneWidget);

      // A horizontal drag advances the strip; the preview stays intact.
      await tester.drag(pageView, const Offset(-400, 0));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(find.byType(PageView), findsOneWidget);
      expect(find.text('Open in store'), findsOneWidget);
    });
  });
}
