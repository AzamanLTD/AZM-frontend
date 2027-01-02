// =============================================================================
// STORE PAGE — opening a shop routes into its vertical experience.
//
// The menu book, order tray and commit surface were built and tested on
// their own but the store page never showed them (since PR #135 the page was
// a generic list). These tests pin the wiring on the REAL screen:
//   • a restaurant with a menu opens into its Eat menu (a pinned section
//     rail over rows of dishes), not a flat list, with the menu book one
//     tap away (EatMenuBook, printed from the same Eat page);
//   • a retail store opens onto the shelf (BusinessBookTab → the vertical
//     stage → RetailCollectionBox) with the rest of its catalogue below;
//   • a store with no catalogue yet, and every other store, gets the clean
//     generic page;
//   • the tray floats only for THIS store's cart lines;
//   • menu rows carry the server's cedi price from the storefront read.
// =============================================================================

import '../../support/enter_store.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:azaman/widgets/marketplace/eat_order_bag.dart';
import 'package:azaman/widgets/marketplace/profile_joystick.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/retail/retail_experience.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart'
    show followingListProvider;
import 'package:azaman/screens/marketplace/storefront_hotel_stay.dart'
    show storefrontHotelRoomsProvider;
import 'package:azaman/screens/marketplace/business_book_tab.dart';
import 'package:azaman/screens/marketplace/business_profile_screen.dart';
import 'package:azaman/screens/marketplace/storefront_frame.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/services/storefront_service.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_menu_book.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_menu.dart';
import 'package:azaman/marketplace/experiences/restaurant/restaurant_order_mode.dart';
import 'package:azaman/marketplace/shop/confirmed_fulfilment.dart';
import 'package:azaman/marketplace/shop/shop_product_page.dart';
import 'package:azaman/marketplace/shop/shop_storefront_render.dart';
import 'package:azaman/router/pending_deep_link.dart';
import 'package:azaman/storefront/models/store_presentation.dart';
import 'package:hugeicons_pro/hugeicons.dart';

http.Response _json(int status, Object body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

Map<String, dynamic> _product(String id, String name, double usdc) => {
  'id': id,
  'businessProfileId': 'biz-1',
  'name': name,
  'slug': id,
  'priceUsdc': usdc,
  'totalRevenue': 0,
  'imageUrls': const [],
  'isActive': true,
  'totalOrders': 5,
};

class _Client extends ApiClient {
  _Client({
    required this.menu,
    this.ghsById = const {},
    this.menuGhs,
    this.experience,
  });

  final List<Map<String, dynamic>> menu;
  final Map<String, String> ghsById;

  /// A #447 menu: each item carries priceGhs (this value, or null). Null
  /// map: an older server's menu with no priceGhs key.
  final Map<String, String?>? menuGhs;
  final requested = <String>[];
  Map<String, bool>? options;
  List<Map<String, dynamic>>? shelves;

  /// The `GET /business/:bizId/experience` answer (AZM-backend #448); null
  /// answers 404, as an older server does.
  final Map<String, dynamic>? experience;

  /// When set, the experience answer waits here (a slow read).
  Completer<void>? experienceGate;

  final followReply = Completer<bool>();
  bool followed = false;
  final followRequests = <String>[];

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    if (endpoint != '/follows') return _json(404, {'success': false});
    followRequests.add(body['businessProfileId'] as String);
    followed = await followReply.future;
    return _json(201, {'success': followed});
  }

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    requested.add(endpoint);
    if (endpoint == '/storefront/biz-1/fulfilment-options' && options != null) {
      return _json(200, {'success': true, 'options': options});
    }
    if (endpoint == '/storefront/biz-1/shelves' && shelves != null) {
      return _json(200, {
        'success': true,
        'data': {'shelves': shelves},
      });
    }
    if (endpoint == '/business/BIZ-TEST01/experience') {
      final answer = experience;
      await experienceGate?.future;
      return answer == null
          ? _json(404, {'success': false})
          : _json(200, {'success': true, 'bizId': 'BIZ-TEST01', ...answer});
    }
    if (endpoint == '/business/BIZ-TEST01/menu') {
      final ghs = menuGhs;
      return _json(200, {
        'success': true,
        'sections': const [],
        'uncategorised': ghs == null
            ? menu
            : [
                for (final p in menu) {...p, 'priceGhs': ghs[p['id']]},
              ],
      });
    }
    if (endpoint == '/storefront/biz-1/products') {
      return _json(200, {
        'success': true,
        'data': {
          'products': [
            for (final p in menu) {...p, 'priceGhs': ghsById[p['id']]},
          ],
        },
      });
    }
    if (endpoint.startsWith('/business/BIZ-TEST01/products')) {
      return _json(200, {
        'success': true,
        'products': menu,
        'hasMore': false,
        'nextCursor': null,
      });
    }
    if (endpoint.startsWith('/follows/following')) {
      return _json(200, {
        'success': true,
        'following': [
          if (followed) {'id': 'biz-1'},
        ],
      });
    }
    if (endpoint.startsWith('/follows/check/')) {
      return _json(200, {'success': true, 'isFollowing': followed});
    }
    if (endpoint.startsWith('/showcases/')) {
      return _json(200, {'success': true, 'items': const []});
    }
    return _json(404, {'success': false});
  }
}

class _Service extends BusinessService {
  _Service(this.category, ApiClient client, this.selfServiceDineIn)
    : super(apiClient: client);
  final String category;
  final bool selfServiceDineIn;

  @override
  Future<BusinessProfile?> getBusinessByBizId(String bizId) async =>
      BusinessProfile.fromJson({
        'id': 'biz-1',
        'bizId': 'BIZ-TEST01',
        'businessName': 'Asanka Kitchen',
        'category': category,
        'selfServiceDineIn': selfServiceDineIn,
        'isVerified': true,
        'isSuspended': false,
        'kybStatus': 'VERIFIED',
        'averageRating': 4.7,
        'reviewCount': 31,
      });

  @override
  Future<List<BusinessLocation>> getPublicLocations(String bizId) async =>
      const [];

  @override
  Future<InvoicePage> getMyInvoices({
    String? status,
    int limit = 20,
    String? cursor,
  }) async => (invoices: <BusinessInvoice>[], hasMore: false, nextCursor: null);
}

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  required String category,
  bool selfServiceDineIn = false,
  StorePresentation? publishedDesign,
  String? sharedProduct,
  List<Map<String, dynamic>>? menu,
  Map<String, String> ghsById = const {},
  Map<String, String?>? menuGhs,
  void Function(_Client client)? onClient,
  bool legacyRestaurant = false,
  Map<String, dynamic>? experience,
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final client = _Client(
    menu: menu ?? [_product('p1', 'Jollof rice', 6.5)],
    ghsById: ghsById,
    menuGhs: menuGhs,
    // The paused experience keeps the original restaurant shell available
    // for its printed menu, service recovery and Studio regression tests.
    // The live welcome and searchable menu are covered in business_welcome_entry_test.
    experience: legacyRestaurant && category == 'FOOD_BEVERAGE'
        ? const {
            'options': {'pausedByOwner': true},
          }
        : experience,
  );
  onClient?.call(client);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(client),
        if (category == 'HOSPITALITY')
          storefrontHotelRoomsProvider.overrideWith((ref, id) async => []),
        storefrontServiceProvider.overrideWithValue(
          StorefrontService(apiClient: client),
        ),
      ],
      child: MaterialApp(
        home: BusinessProfileScreen(
          bizId: 'BIZ-TEST01',
          initialProductId: sharedProduct,
          publishedDesign: publishedDesign,
          service: _Service(category, client, selfServiceDineIn),
        ),
      ),
    ),
  );
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  await enterStoreIfOffered(tester);
  return ProviderScope.containerOf(
    tester.element(find.byType(BusinessProfileScreen, skipOffstage: false)),
  );
}

void main() {
  testWidgets(
    'QR ordering stays available on a failed service read and retry restores only confirmed modes',
    (tester) async {
      late _Client api;
      await _pump(
        tester,
        legacyRestaurant: true,
        category: 'FOOD_BEVERAGE',
        selfServiceDineIn: true,
        menuGhs: {'p1': '35.00'},
        onClient: (client) => api = client,
      );
      EatModeSwitch modes() =>
          tester.widget<EatModeSwitch>(find.byType(EatModeSwitch));
      expect(modes().pickup, isFalse);
      expect(modes().delivery, isFalse);
      expect(find.text('Scan'), findsOneWidget);
      expect(
        find.text('Could not confirm pickup and delivery.'),
        findsOneWidget,
      );
      api.options = {'pickup': false, 'delivery': true};
      final retry = find.text('Try again');
      await tester.ensureVisible(retry);
      await tester.pumpAndSettle();
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(retry, findsNothing);
      expect(modes().pickup, isFalse);
      expect(modes().delivery, isTrue);
      expect(modes().mode, RestaurantOrderMode.delivery);
    },
  );

  for (final (pickup, delivery, expected) in [
    (false, false, RestaurantOrderMode.dineIn),
    (false, true, RestaurantOrderMode.delivery),
    (true, false, RestaurantOrderMode.takeaway),
  ]) {
    testWidgets(
      'the public menu respects the available services for $expected',
      (tester) async {
        final container = await _pump(
          tester,
          legacyRestaurant: true,
          category: 'FOOD_BEVERAGE',
          selfServiceDineIn: true,
          menuGhs: {'p1': '35.00'},
          onClient: (api) =>
              api.options = {'pickup': pickup, 'delivery': delivery},
        );
        final modes = tester.widget<EatModeSwitch>(find.byType(EatModeSwitch));
        expect(modes.mode, expected);
        expect(modes.pickup, pickup);
        expect(modes.delivery, delivery);
        if (!pickup && !delivery) {
          expect(find.byKey(const Key('eat-scan-row')), findsOneWidget);
          expect(find.text('Scan'), findsOneWidget);
        }
        final row = find.byKey(const Key('eat-dish-p1')).first;
        await tester.ensureVisible(row);
        await tester.pumpAndSettle();
        await tester.tap(row);
        await tester.pump();
        expect(
          container.read(cartProvider).itemCount,
          pickup || delivery ? 1 : 0,
        );
        if (pickup || delivery) {
          expect(
            container.read(cartProvider).fulfilment,
            expected.basketChoice,
          );
          container.read(cartProvider.notifier).clearCart();
        }
      },
    );
  }

  testWidgets(
    'a shared dish cannot use the old tray action after the restaurant goes table-only',
    (tester) async {
      late _Client api;
      final container = await _pump(
        tester,
        legacyRestaurant: true,
        category: 'FOOD_BEVERAGE',
        selfServiceDineIn: true,
        sharedProduct: 'p1',
        menuGhs: {'p1': '35.00'},
        onClient: (client) {
          api = client;
          client.options = {'pickup': true, 'delivery': false};
        },
      );
      final put = find.byKey(const Key('serve-put'));
      final old = tester.widget<FilledButton>(put).onPressed!;
      api.options = {'pickup': false, 'delivery': false};
      container.invalidate(arrivalOptionsProvider('biz-1'));
      await tester.pump();
      await tester.pump();
      expect(tester.widget<FilledButton>(put).onPressed, isNull);
      old();
      await tester.pump();
      expect(container.read(cartProvider).items, isEmpty);
    },
  );

  testWidgets(
    'a hotel follow refreshes the rail only after the server confirms it',
    (tester) async {
      late _Client api;
      final container = await _pump(
        tester,
        category: 'HOSPITALITY',
        onClient: (client) => api = client,
      );
      final rail = container.listen(followingListProvider, (_, __) {});
      addTearDown(rail.close);
      await tester.pump();
      expect(rail.read().valueOrNull, isEmpty);
      final follow = find.byKey(const Key('storefront-follow'));
      await tester.tap(follow);
      await tester.pump();
      await tester.tap(follow);
      await tester.pump();
      expect(api.followRequests, ['biz-1']);
      expect(rail.read().valueOrNull, isEmpty);
      api.followReply.complete(true);
      await tester.pump();
      await tester.pump();
      expect(rail.read().valueOrNull?.single['id'], 'biz-1');
      expect(
        api.requested.where((path) => path == '/follows/check/biz-1'),
        hasLength(2),
      );
      expect(tester.getSize(follow).width, greaterThanOrEqualTo(48));
    },
  );

  for (final category in ['FOOD_BEVERAGE', 'RETAIL']) {
    testWidgets(
      'Published components own the $category header and retain store actions',
      (tester) async {
        final design = StorePresentation.fromExperience({
          'presentation': {
            'version': 1,
            'template': category == 'RETAIL' ? 'lookbook' : 'counter',
            'palette': 'brand',
            'density': 'airy',
            'media': 'square',
            'heading': 'Today',
            'showDescription': true,
            'selection': <String>[],
          },
          'components': {
            'version': 1,
            'header': 'split',
            'banner': 'collage',
            'edge': 'round',
            'body': 'cream',
            'type': 'editorial',
            'categories': 'photos',
            'icons': 'outline',
            'cards': 'grid',
            'action': 'bar',
          },
        }, category)!;
        final scope = await _pump(
          tester,
          legacyRestaurant: true,
          category: category,
          publishedDesign: design,
          ghsById: const {'p1': '42.00'},
        );
        expect(find.byKey(const Key('components-header')), findsOneWidget);
        expect(find.byKey(const Key('storefront-actions')), findsOneWidget);
        expect(
          tester.getTopLeft(find.byKey(const Key('components-header'))).dy,
          lessThan(160),
        );
        expect(find.byKey(const Key('component-item-p1')), findsOneWidget);
        if (category == 'FOOD_BEVERAGE') {
          expect(find.text('Full menu book'), findsOneWidget);
        }
        expect(find.byTooltip('Open cart'), findsOneWidget);
        final cart = scope.read(cartProvider.notifier);
        cart.addItem(
          businessProfileId: 'other',
          businessName: 'Other shop',
          productId: 'other-product',
          name: 'Other item',
          unitPrice: 5,
        );
        await tester.pumpAndSettle();
        expect(find.byTooltip('Open cart'), findsNothing);
        cart.clearCart();
        await tester.pumpAndSettle();
        expect(find.byTooltip('Open cart'), findsOneWidget);
      },
    );
  }

  for (final (category, template, named) in [
    ('RETAIL', 'lookbook', true),
    ('RETAIL', 'drop', true),
    ('RETAIL', 'boutique', true),
    ('RETAIL', 'aisles', false),
    ('FOOD_BEVERAGE', 'dishbook', true),
    ('FOOD_BEVERAGE', 'tasting', true),
    ('FOOD_BEVERAGE', 'counter', false),
    ('LOGISTICS', 'route', false),
  ]) {
    testWidgets(
      '$template replaces the stock cover and keeps one store identity',
      (tester) async {
        final experience = <String, dynamic>{
          'presentation': {
            'version': 1,
            'template': template,
            'palette': 'forest',
            'density': 'airy',
            'media': 'square',
            'heading': 'Today',
            'showDescription': true,
            'selection': <String>[],
          },
        };
        await _pump(
          tester,
          legacyRestaurant: true,
          category: category,
          publishedDesign: StorePresentation.fromExperience(
            experience,
            category,
          )!,
          ghsById: const {'p1': '42.00'},
        );
        final header = find.byKey(const Key('storefront-header'));
        final frame = tester.widget<StorefrontFrame>(
          find.byType(StorefrontFrame),
        );
        expect(frame.designed, isTrue);
        expect(frame.namesStore, named);
        expect(
          find.descendant(
            of: header,
            matching: find.byWidgetPredicate(
              (w) => w is ClipPath && w.clipper is StoreCoverClipper,
            ),
          ),
          findsNothing,
        );
        expect(find.byKey(const Key('storefront-actions')), findsOneWidget);
        expect(find.byKey(const Key('storefront-back')), findsOneWidget);
        expect(
          find.descendant(of: header, matching: find.text('Asanka Kitchen')),
          named ? findsNothing : findsOneWidget,
        );
        if (named) {
          expect(
            find.text(
              category == 'RETAIL' ? 'ASANKA KITCHEN' : 'Asanka Kitchen',
            ),
            findsOneWidget,
          );
        }
        if (category == 'FOOD_BEVERAGE') {
          expect(find.text('Full menu book'), findsOneWidget);
          expect(find.byKey(const Key('eat-serving-line')), findsOneWidget);
        }
      },
    );
  }

  group('storefrontExperienceFor', () {
    BusinessProfile biz(String category) => BusinessProfile.fromJson({
      'id': 'biz-1',
      'bizId': 'BIZ-1',
      'businessName': 'Store',
      'category': category,
    });

    test('a restaurant with a menu opens into the menu book', () {
      expect(
        storefrontExperienceFor(biz('FOOD_BEVERAGE'), hasMenu: true),
        StorefrontExperience.restaurant,
      );
    });

    test('a restaurant without a menu yet gets the generic page', () {
      expect(
        storefrontExperienceFor(biz('FOOD_BEVERAGE'), hasMenu: false),
        StorefrontExperience.generic,
      );
    });

    test('a retail store with a catalogue opens onto the shelf', () {
      expect(
        storefrontExperienceFor(biz('RETAIL'), hasMenu: true),
        StorefrontExperience.retail,
      );
      expect(
        storefrontExperienceFor(biz('RETAIL'), hasMenu: false),
        StorefrontExperience.generic,
      );
    });

    test('a coach operator opens onto its departure board, menu or not', () {
      expect(
        storefrontExperienceFor(biz('LOGISTICS'), hasMenu: true),
        StorefrontExperience.ride,
      );
      expect(
        storefrontExperienceFor(biz('LOGISTICS'), hasMenu: false),
        StorefrontExperience.ride,
      );
    });

    test('a store with no experience of its own gets the generic page', () {
      expect(
        storefrontExperienceFor(biz('HEALTH_WELLNESS'), hasMenu: true),
        StorefrontExperience.generic,
      );
    });
  });

  group('the store page', () {
    testWidgets('a restaurant opens into its menu, not a list', (tester) async {
      await _pump(tester, legacyRestaurant: true, category: 'FOOD_BEVERAGE');
      expect(find.byKey(const Key('storefront-header')), findsOneWidget);
      expect(find.byKey(const Key('eat-section-rail')), findsOneWidget);
      expect(find.byType(BusinessBookTab), findsNothing);
      expect(find.byKey(const Key('storefront-generic')), findsNothing);
      // The category is an icon beside the name, not a word pill.
      expect(find.text('Restaurants'), findsNothing);
      expect(find.byTooltip('Restaurants'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is Hero && w.tag == storefrontCoverHeroTag('biz-1'),
        ),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate(
          (w) => w is Hero && w.tag == storefrontLogoHeroTag('biz-1'),
        ),
        findsOneWidget,
      );
    });

    for (final published in [false, true]) {
      testWidgets(
        'profile Menu opens the live Eat book, published = $published',
        (tester) async {
          final scope = await _pump(
            tester,
            legacyRestaurant: true,
            category: 'FOOD_BEVERAGE',
            publishedDesign: published
                ? StorePresentation.fromExperience({
                    'presentation': {
                      'version': 1,
                      'template': 'counter',
                      'palette': 'forest',
                      'density': 'airy',
                      'media': 'square',
                      'heading': 'Today',
                      'showDescription': true,
                      'selection': <String>[],
                    },
                  }, 'FOOD_BEVERAGE')!
                : null,
            menuGhs: {'p1': '35.00'},
            onClient: (api) =>
                api.options = {'pickup': false, 'delivery': true},
          );
          final logo = find.byType(ProfileJoystick);
          if (published) {
            await tester.tap(logo);
            await tester.pumpAndSettle();
            await tester.tap(
              find.byKey(const ValueKey('profile-dial-satellite-menu')),
            );
          } else {
            final drag = await tester.startGesture(tester.getCenter(logo));
            await tester.pump();
            await drag.moveBy(const Offset(0, -36));
            await tester.pump();
            await drag.up();
          }
          await tester.pumpAndSettle();
          final page = tester
              .widget<EatMenuBook>(find.byType(EatMenuBook))
              .config;
          expect(page.business.id, 'biz-1');
          expect(page.mode, RestaurantOrderMode.delivery);
          expect(page.pickup, isFalse);
          expect(page.delivery, isTrue);
          expect(page.data.sections.first.items.first.product.id, 'p1');
          expect(scope.read(cartProvider).isEmpty, isTrue);
          await tester.tap(find.byTooltip('Close the menu'));
          await tester.pumpAndSettle();
          expect(find.byType(StorefrontFrame), findsOneWidget);
        },
      );
    }

    testWidgets('the menu book opens from the section rail', (tester) async {
      await _pump(tester, legacyRestaurant: true, category: 'FOOD_BEVERAGE');
      await tester.tap(find.byKey(const Key('eat-open-menu-book')));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      // The printed book, built from the same Eat page the store shows: its
      // pages and the cover's contents.
      expect(find.byType(EatMenuBook), findsOneWidget);
      expect(find.byKey(const Key('eat-book-pages')), findsOneWidget);
      expect(find.byKey(const Key('eat-book-page-0')), findsOneWidget);
    });

    testWidgets('the logo has a hairline cut-out, no frame, no shadow', (
      tester,
    ) async {
      await _pump(tester, legacyRestaurant: true, category: 'FOOD_BEVERAGE');
      final logo = find.byWidgetPredicate(
        (w) => w is Hero && w.tag == storefrontLogoHeroTag('biz-1'),
      );
      final decorations = tester
          .widgetList<Container>(
            find.descendant(of: logo, matching: find.byType(Container)),
          )
          .map((c) => c.decoration)
          .whereType<Decoration>()
          .toList();
      expect(decorations, isNotEmpty);
      for (final d in decorations) {
        if (d is ShapeDecoration) {
          expect(d.shadows ?? const [], isEmpty, reason: 'no under-shadow');
          final shape = d.shape;
          if (shape is OutlinedBorder) {
            expect(shape.side.width, lessThanOrEqualTo(1.5));
          }
        }
        if (d is BoxDecoration) {
          expect(d.boxShadow ?? const [], isEmpty, reason: 'no under-shadow');
          expect((d.border as Border?)?.top.width ?? 0, lessThanOrEqualTo(1.5));
        }
      }
    });

    testWidgets('the tray subtotal uses normal tracking', (tester) async {
      final container = await _pump(
        tester,
        legacyRestaurant: true,
        category: 'FOOD_BEVERAGE',
      );
      container
          .read(cartProvider.notifier)
          .addItem(
            businessProfileId: 'biz-1',
            businessName: 'Asanka Kitchen',
            productId: 'p1',
            name: 'Jollof rice',
            unitPrice: 5,
          );
      await tester.pump(const Duration(milliseconds: 400));
      final text = tester.widget<Text>(
        find.byKey(const ValueKey('tray-rail-subtotal')),
      );
      expect(text.data, '5.00 USDC');
      expect(text.style?.letterSpacing ?? 0, 0);

      // Compact at the trailing edge (never across the menu book's centred
      // text), with a hairline edge and no under-shadow.
      final pill = find.byKey(const ValueKey('restaurant-tray-rail-collapsed'));
      final rect = tester.getRect(pill);
      expect(rect.width, lessThan(390 * 0.6));
      expect(rect.right, greaterThan(390 - 32));
      final box = tester.widget<Container>(
        find.descendant(of: pill, matching: find.byType(Container)).first,
      );
      final deco = box.decoration! as BoxDecoration;
      expect(deco.boxShadow ?? const [], isEmpty);
      expect(rect.height, greaterThan(80));
      await tester.drag(pill, const Offset(-500, -500));
      await tester.pumpAndSettle();
      final moved = tester.getRect(pill);
      expect(moved.left, greaterThanOrEqualTo(0));
      expect(moved.left, lessThan(rect.left));
      expect(moved.top, greaterThanOrEqualTo(70));
      await tester.tap(pill);
      await tester.pumpAndSettle();
      final title = find.byKey(const ValueKey('cart-title'));
      expect(title, findsOneWidget);
      expect(
        find.byKey(const ValueKey('restaurant-tray-rail-expanded')),
        findsNothing,
      );
      expect(find.text('Jollof rice'), findsWidgets);
      final start = tester.getCenter(title);
      final pull = await tester.startGesture(start);
      await pull.moveBy(const Offset(0, 36));
      await tester.pump();
      await pull.moveBy(const Offset(0, 260));
      await tester.pump();
      final released = tester.getCenter(title).dy;
      expect(released, greaterThan(start.dy + 110));
      await pull.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      if (title.evaluate().isNotEmpty) {
        expect(tester.getCenter(title).dy, greaterThanOrEqualTo(released));
      }
      await tester.pumpAndSettle();
      expect(title, findsNothing);
      final info = find.byKey(const Key('storefront-action-Info'));
      expect(tester.getRect(pill), moved);
      expect(container.read(cartProvider).itemCount, 1);
      expect(find.byKey(const Key('storefront-info-sheet')), findsNothing);
      await tester.tap(info);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('storefront-info-sheet')), findsOneWidget);
      container.read(cartProvider.notifier).clearCart();
    });

    test('chat only routes public listing identifiers into the app', () {
      expect(
        marketplaceLocation(
          Uri.parse(
            'https://azaman.me/business/BIZ-TEST01?product=p1&unrelated=ignored',
          ),
        ),
        '/business/BIZ-TEST01?product=p1',
      );
      for (final url in [
        'https://example.org/business/BIZ-TEST01',
        'https://azaman.me/business/register',
        'https://azaman.me/business/BIZ-TEST01/other',
      ]) {
        expect(marketplaceLocation(Uri.parse(url)), isNull);
      }
    });

    testWidgets(
      'merchant placement wins and switching a shelf resets its focus',
      (tester) async {
        final one = _product('p1', 'Kente shirt', 30);
        final two = _product('p2', 'Tote bag', 10);
        await _pump(
          tester,
          category: 'RETAIL',
          menu: [one, two],
          onClient: (client) {
            client.shelves = [
              {
                'id': 'first',
                'name': 'Weekend',
                'featured': true,
                'products': [two, one],
              },
              {
                'id': 'next',
                'name': 'Summer',
                'products': [one],
              },
            ];
          },
        );
        expect(find.byKey(const Key('shop-shelf-first')), findsOneWidget);
        expect(find.byKey(const Key('shop-walk-aisles')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(RetailCollectionBox),
            matching: find.text('Tote bag'),
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Summer'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('shop-shelf-next')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(RetailCollectionBox),
            matching: find.text('Kente shirt'),
          ),
          findsOneWidget,
        );
        expect(find.byTooltip('Next product'), findsNothing);
      },
    );

    test('store cover leaves a real portrait recess at bottom left', () {
      final path = const StoreCoverClipper().getClip(const Size(328, 252));
      expect(path.contains(const Offset(38, 214)), isFalse);
      expect(path.contains(const Offset(110, 214)), isTrue);
      expect(path.contains(const Offset(1, 1)), isFalse);
    });
    testWidgets(
      'a long shop pins its identity in the centre and returns to its cover',
      (tester) async {
        await _pump(
          tester,
          category: 'RETAIL',
          menu: List.generate(18, (i) => _product('p$i', 'Item $i', 24)),
        );
        final scroll = find.byKey(const Key('storefront-scroll'));
        final controller = tester.widget<CustomScrollView>(scroll).controller!;
        controller.jumpTo(720);
        await tester.pumpAndSettle();
        final pill = find.byKey(const Key('store-return-to-top'));
        expect(
          tester.getCenter(pill).dx,
          closeTo(tester.getCenter(scroll).dx, 1),
        );
        expect(tester.getSize(pill).height, greaterThanOrEqualTo(48));
        await tester.tap(pill);
        await tester.pumpAndSettle();
        expect(controller.offset, 0);
        expect(find.byKey(const ValueKey('share-product-p0')), findsWidgets);
      },
    );
    testWidgets('swiping the rack browses without changing the bag', (
      tester,
    ) async {
      final container = await _pump(
        tester,
        category: 'RETAIL',
        menu: [
          _product('p1', 'Kente shirt', 30),
          _product('p2', 'Tote bag', 10),
        ],
      );
      expect(find.byType(ShopStorefrontHero), findsNothing);
      final rack = find.byKey(const Key('shop-product-rack'));
      await tester.ensureVisible(rack);
      await tester.pump();
      await tester.drag(rack, const Offset(-192, 0));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      expect(container.read(cartProvider).items, isEmpty);
      await tester.tap(find.byKey(const ValueKey('rack-item-p2')));
      await tester.pumpAndSettle();
      expect(find.byType(ShopProductPage), findsOneWidget);
      expect(container.read(cartProvider).items, isEmpty);
    });

    testWidgets('sharing a dish opens the right plate without ordering', (
      tester,
    ) async {
      final container = await _pump(
        tester,
        category: 'FOOD_BEVERAGE',
        menu: [_product('p1', 'Starter', 10), _product('p2', 'Soup', 12)],
        sharedProduct: 'p2',
        menuGhs: {'p1': '10.00', 'p2': '12.00'},
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('serve-dish-name'))).data,
        'Soup',
      );
      expect(find.byTooltip('Share dish'), findsOneWidget);
      expect(container.read(cartProvider).items, isEmpty);
    });

    testWidgets('a shared item opens its current store listing once', (
      tester,
    ) async {
      await _pump(
        tester,
        category: 'RETAIL',
        sharedProduct: 'p1',
        menu: [_product('p1', 'Kente shirt', 30)],
        menuGhs: {'p1': '450.00'},
      );
      final page = tester.widget<ShopProductPage>(find.byType(ShopProductPage));
      expect(page.product.id, 'p1');
      expect(page.product.priceGhs, '450.00');
      Navigator.of(tester.element(find.byType(ShopProductPage))).pop();
      await tester.pumpAndSettle();
      expect(find.byType(ShopProductPage), findsNothing);
    });

    testWidgets('a shared item opens when the store type arrives after the '
        'menu', (tester) async {
      final gate = Completer<void>();
      final container = await _pump(
        tester,
        category: 'HEALTH_WELLNESS',
        experience: {'vertical': 'RETAIL', 'source': 'merchant'},
        onClient: (client) => client.experienceGate = gate,
        sharedProduct: 'p2',
        menu: [
          _product('p1', 'Kente shirt', 30),
          _product('p2', 'Tote bag', 10),
        ],
        menuGhs: {'p1': '450.00', 'p2': '150.00'},
      );
      expect(find.byType(ShopProductPage), findsNothing);

      gate.complete();
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final page = tester.widget<ShopProductPage>(find.byType(ShopProductPage));
      expect(page.product.id, 'p2');
      expect(page.business.bizId, 'BIZ-TEST01');
      expect(container.read(cartProvider).items, isEmpty);
    });

    testWidgets('a shared item on a plain store page opens without ordering', (
      tester,
    ) async {
      final container = await _pump(
        tester,
        category: 'HEALTH_WELLNESS',
        sharedProduct: 'p2',
        menu: [_product('p1', 'Balm', 3), _product('p2', 'Soap', 2)],
        menuGhs: {'p1': '45.00', 'p2': '30.00'},
      );
      final page = tester.widget<ShopProductPage>(find.byType(ShopProductPage));
      expect(page.product.id, 'p2');
      expect(page.business.id, 'biz-1');
      expect(container.read(cartProvider).items, isEmpty);
    });

    testWidgets('a shared item from a now empty shop says so', (tester) async {
      await _pump(
        tester,
        category: 'RETAIL',
        sharedProduct: 'p1',
        menu: const [],
      );
      expect(find.byType(ShopProductPage), findsNothing);
      expect(find.text('This product is no longer listed.'), findsOneWidget);
    });

    testWidgets('a removed product link leaves the store usable', (
      tester,
    ) async {
      await _pump(tester, category: 'RETAIL', sharedProduct: 'removed');
      expect(find.byType(ShopProductPage), findsNothing);
      expect(find.text('This product is no longer listed.'), findsOneWidget);
    });

    testWidgets('a retail store opens onto the shelf, cedi first', (
      tester,
    ) async {
      final container = await _pump(
        tester,
        category: 'RETAIL',
        menu: [
          _product('p1', 'Kente shirt', 30),
          _product('p2', 'Tote bag', 10),
        ],
        ghsById: {'p1': '450.00'},
      );
      expect(find.byKey(const Key('storefront-retail')), findsOneWidget);
      expect(find.byType(BusinessBookTab), findsOneWidget);
      expect(find.byType(RetailCollectionBox), findsOneWidget);
      expect(find.text(AzMoney.ghsExact('450.00')!), findsWidgets);
      expect(find.text('10.00 USDC'), findsWidgets);
      expect(find.text('Price unavailable'), findsNothing);
      expect(find.byKey(const Key('storefront-generic')), findsNothing);

      container
          .read(cartProvider.notifier)
          .addItem(
            businessProfileId: 'biz-1',
            businessName: 'Asanka Kitchen',
            productId: 'p2',
            name: 'Tote bag',
            unitPrice: 10,
          );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('storefront-tray')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('storefront-tray')),
          matching: find.byIcon(HugeIconsStroke.shoppingBag01),
        ),
        findsOneWidget,
        reason: 'a shop tray is a bag, not a plate',
      );
      final bag = find.byKey(const ValueKey('restaurant-tray-rail-collapsed'));
      expect(
        find.descendant(of: bag, matching: find.byType(EatOrderBag)),
        findsOneWidget,
      );
      final retailBag = tester.widget<EatOrderBag>(
        find.descendant(of: bag, matching: find.byType(EatOrderBag)),
      );
      expect(retailBag.retail, isTrue);
      expect(retailBag.animateOnMount, isTrue);
      final before = tester.getTopLeft(bag);
      await tester.drag(bag, const Offset(-200, -200));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(bag), isNot(before));
      final moved = tester.getTopLeft(bag);
      await tester.tap(bag);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cart-title')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('restaurant-tray-rail-expanded')),
        findsNothing,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cart-title')), findsNothing);
      expect(tester.getTopLeft(bag), moved);
      expect(container.read(cartProvider).itemCount, 1);
      container.read(cartProvider.notifier).clearCart();
    });

    testWidgets('the server\'s vertical wins over the category', (
      tester,
    ) async {
      final container = await _pump(
        tester,
        category: 'FOOD_BEVERAGE',
        experience: {
          'vertical': 'RETAIL',
          'source': 'merchant',
          'options': {
            'escrowProtectionAvailable': true,
            'pausedByOwner': false,
          },
        },
      );
      expect(find.byKey(const Key('storefront-retail')), findsOneWidget);
      expect(find.byKey(const Key('eat-section-rail')), findsNothing);
      container.read(cartProvider.notifier).clearCart();
    });

    for (final (label, answer) in [
      ('404 (an older server)', null),
      ('a null vertical', <String, dynamic>{'vertical': null, 'source': null}),
    ]) {
      testWidgets('$label falls back to the category', (tester) async {
        final container = await _pump(
          tester,
          category: 'FOOD_BEVERAGE',
          experience: answer,
        );
        expect(find.byKey(const Key('eat-section-rail')), findsOneWidget);
        expect(find.byKey(const Key('storefront-retail')), findsNothing);
        container.read(cartProvider.notifier).clearCart();
      });
    }

    testWidgets('another store gets the generic page', (tester) async {
      await _pump(tester, category: 'HEALTH_WELLNESS');
      expect(find.byKey(const Key('storefront-generic')), findsOneWidget);
      expect(find.byType(BusinessBookTab), findsNothing);
    });

    testWidgets('the tray floats only for this store\'s cart lines', (
      tester,
    ) async {
      final container = await _pump(
        tester,
        legacyRestaurant: true,
        category: 'FOOD_BEVERAGE',
      );
      expect(find.byKey(const Key('storefront-tray')), findsNothing);

      final cart = container.read(cartProvider.notifier);
      cart.addItem(
        businessProfileId: 'biz-other',
        businessName: 'Elsewhere',
        productId: 'x',
        name: 'Other dish',
        unitPrice: 3,
      );
      await tester.pump();
      expect(
        find.byKey(const Key('storefront-tray')),
        findsNothing,
        reason: 'another store\'s cart is not this store\'s tray',
      );

      cart.clearCart();
      cart.addItem(
        businessProfileId: 'biz-1',
        businessName: 'Asanka Kitchen',
        productId: 'p1',
        name: 'Jollof rice',
        unitPrice: 6.5,
        quantity: 2,
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('storefront-tray')), findsOneWidget);
      expect(find.text('13.00 USDC'), findsOneWidget);
      cart.clearCart();
    });

    testWidgets('generic rows show the server cedi price, else USDC', (
      tester,
    ) async {
      await _pump(
        tester,
        category: 'HEALTH_WELLNESS',
        menu: [
          _product('p1', 'Knotless braids', 30),
          _product('p2', 'Wash and set', 10),
        ],
        ghsById: {'p1': '450.00'},
      );
      expect(find.text(AzMoney.ghsExact('450.00')!), findsWidgets);
      expect(find.text('10.00 USDC'), findsWidgets);
      expect(find.text('Price unavailable'), findsNothing);
    });

    testWidgets('a #447 menu is read as sent: its priceGhs, no second read', (
      tester,
    ) async {
      late _Client client;
      await _pump(
        tester,
        category: 'HEALTH_WELLNESS',
        menu: [
          _product('p1', 'Knotless braids', 30),
          _product('p2', 'Wash and set', 10),
        ],
        // The menu's own cedi price wins; a null stays null (USDC shown),
        // even though the storefront read would have filled it.
        menuGhs: {'p1': '455.50', 'p2': null},
        ghsById: {'p1': '450.00', 'p2': '150.00'},
        onClient: (c) => client = c,
      );
      expect(find.text(AzMoney.ghsExact('455.50')!), findsWidgets);
      expect(find.text(AzMoney.ghsExact('450.00')!), findsNothing);
      expect(find.text(AzMoney.ghsExact('150.00')!), findsNothing);
      expect(find.text('10.00 USDC'), findsWidgets);
      expect(
        client.requested.where((e) => e == '/storefront/biz-1/products'),
        isEmpty,
      );
    });

    testWidgets('Info opens the store information sheet', (tester) async {
      await _pump(tester, legacyRestaurant: true, category: 'FOOD_BEVERAGE');
      await tester.tap(find.byKey(const Key('storefront-action-Info')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(find.byKey(const Key('storefront-info-sheet')), findsOneWidget);
      expect(find.text('Show less of this store'), findsOneWidget);
    });
  });
}
