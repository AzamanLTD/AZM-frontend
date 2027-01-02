import 'dart:async';
import 'dart:convert';
import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/screens/marketplace/storefront_hotel_stay.dart'
    show storefrontHotelRoomsProvider;
import 'package:azaman/marketplace/experiences/hotel/stay_room_explorer.dart'
    show StayGuide;
import 'package:azaman/storefront/widgets/business_tide.dart';
import 'package:azaman/storefront/widgets/store_entry.dart';
import 'package:azaman/widgets/two_tone/tone_tide.dart';

import 'package:azaman/marketplace/fuel/pump_note_page.dart';
import 'package:azaman/marketplace/fuel/station_page.dart';

import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_visit.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_menu.dart'
    show EatModeSwitch;
import 'package:azaman/marketplace/experiences/restaurant/restaurant_order_mode.dart';
import 'package:azaman/marketplace/shop/shop_product_page.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart'
    show myDineInTabsProvider;
import 'package:azaman/screens/marketplace/business_profile_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/storefront/models/store_welcome.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/services/storefront_service.dart';
import 'package:azaman/storefront/widgets/business_welcome.dart';
import 'package:azaman/storefront/widgets/store_arrival.dart'
    show arrivalOptionsProvider;
import 'package:azaman/visual/az_tier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fixed_tier_support.dart';

const _bizId = 'BIZ-WELCOME';
const _profileId = 'profile-one';

StoreWelcome _published([bool left = false]) => StoreWelcome.fromExperience({
  if (left) 'welcomePlacement': 'left',
  'welcome': {
    'version': 1,
    'template': 'curtain',
    'palette': 'brand',
    'motion': 'reveal',
  },
})!;

class _Client implements ApiClient {
  _Client(String category)
    : item = {
        'id': 'item-one',
        'businessProfileId': _profileId,
        'name': category == 'RETAIL' ? 'Market bag' : 'Rice bowl',
        'slug': 'item-one',
        'isActive': true,
        'priceGhs': '25.00',
        'imageUrls': const [],
      };

  final Map<String, dynamic> item;

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    final data = switch (endpoint) {
      '/business/$_bizId/menu' => {
        'sections': const [],
        'uncategorised': [item],
      },
      '/storefront/$_profileId/products' => {
        'data': {
          'products': [item],
        },
      },
      '/follows/check/$_profileId' => {'isFollowing': false},
      '/loyalty/business/$_profileId/programs' => {'data': const []},
      '/showcases/$_profileId' => {'items': const []},
      _ => null,
    };
    return http.Response(
      jsonEncode({'success': data != null, ...?data}),
      data == null ? 404 : 200,
      headers: {'content-type': 'application/json'},
    );
  }

  @override
  Never noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Unexpected request: ${invocation.memberName}');
}

class _Service extends BusinessService {
  _Service(
    _Client client,
    this.category,
    this.paused,
    this.vertical,
    this.stations,
  ) : super(apiClient: client);
  final String category;
  final List<BusinessLocation> stations;
  final bool paused;
  final String? vertical;
  bool selfServiceDineIn = false;

  @override
  Future<StoreExperience?> getStoreExperience(String bizId) async =>
      StoreExperience(
        vertical: vertical ?? category,
        source: 'merchant',
        pausedByOwner: paused,
      );

  @override
  Future<BusinessProfile?> getBusinessByBizId(String bizId) async =>
      BusinessProfile.fromJson({
        'id': _profileId,
        'bizId': bizId,
        'businessName': 'Palm',
        'selfServiceDineIn': selfServiceDineIn,
        'category': category,
        'isVerified': true,
        'isSuspended': false,
        'kybStatus': 'VERIFIED',
      });

  @override
  Future<List<BusinessLocation>> getPublicLocations(String bizId) async =>
      stations;

  @override
  Future<InvoicePage> getMyInvoices({
    String? status,
    int limit = 20,
    String? cursor,
  }) async => (invoices: <BusinessInvoice>[], hasMore: false, nextCursor: null);
}

class _Delayed extends _Service {
  _Delayed(_Client client) : super(client, 'RETAIL', false, null, const []);
  final gate = Completer<void>();
  final outlets = Completer<void>();
  @override
  Future<List<BusinessLocation>> getPublicLocations(String bizId) async {
    await outlets.future;
    return const [];
  }

  @override
  Future<BusinessProfile?> getBusinessByBizId(String bizId) async {
    await gate.future;
    return super.getBusinessByBizId(bizId);
  }
}

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 75));
  }
}

Future<ValueNotifier<int>> _open(
  WidgetTester tester, {
  String category = 'FOOD_BEVERAGE',
  bool published = true,
  bool left = false,
  AzTier tier = AzTier.still,
  bool paused = false,
  bool preview = false,
  bool selfServiceDineIn = false,
  bool fromDirectory = false,
  bool fromProfile = false,
  Future<Map<String, dynamic>?>? style,
  String? vertical,
  String? productId,
  String? stationId,
  List<HotelRoom>? availableRooms,
  List<BusinessLocation> stations = const [],
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  final client = _Client(category);
  final service = _Service(client, category, paused, vertical, stations)
    ..selfServiceDineIn = selfServiceDineIn;
  final revision = ValueNotifier(0);
  addTearDown(revision.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        fixedTier(tier),
        if (availableRooms != null)
          storefrontHotelRoomsProvider.overrideWith(
            (ref, id) async => availableRooms,
          ),
        apiClientProvider.overrideWithValue(client),
        storefrontServiceProvider.overrideWithValue(
          StorefrontService(apiClient: client),
        ),
        storefrontExperienceProvider.overrideWith(
          (ref, id) async => style != null
              ? await style
              : fromProfile && id == _profileId
              ? {
                  'welcome': {
                    'version': 1,
                    'template': 'signature',
                    'palette': 'brand',
                    'motion': 'settle',
                  },
                }
              : null,
        ),
        storefrontProductsProvider.overrideWith(
          (ref, id) async => {
            'products': [client.item],
          },
        ),
        storeFulfilmentOptionsProvider.overrideWith(
          (ref, id) async => const ShopFulfilmentOptions(),
        ),
        arrivalOptionsProvider.overrideWith(
          (ref, id) async => const ShopFulfilmentOptions(),
        ),
        myDineInTabsProvider.overrideWith((ref) async => const []),
      ],
      child: MaterialApp(
        initialRoute: fromDirectory ? '/store' : '/',
        routes: {
          if (fromDirectory)
            '/': (_) => const Scaffold(body: Text('Directory')),
          (fromDirectory ? '/store' : '/'): (_) => ValueListenableBuilder<int>(
            valueListenable: revision,
            builder: (_, _, _) => BusinessProfileScreen(
              bizId: _bizId,
              service: service,
              publishedWelcome: published ? _published(left) : null,
              asPreview: preview,
              initialProductId: productId,
              initialStationId: stationId,
            ),
          ),
        },
      ),
    ),
  );
  await _frames(tester);
  return revision;
}

void main() {
  testWidgets('Find a room enters the guide directly from the hotel welcome', (
    tester,
  ) async {
    await _open(
      tester,
      category: 'HOSPITALITY',
      published: false,
      availableRooms: const [
        HotelRoom(
          id: 'r',
          roomNumber: '6',
          businessProfileId: 'b',
          roomType: 'DELUXE',
          capacity: 2,
          status: 'AVAILABLE',
          basePriceUsdc: 0,
          priceGhs: '120',
          amenities: ['Balcony'],
          imageUrls: [],
        ),
      ],
    );
    await tester.tap(find.text('Find a room'));
    await _frames(tester);
    expect(find.byType(StayGuide), findsOneWidget);
    expect(find.text('When are you staying?'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final tier in [AzTier.full, AzTier.lite]) {
    testWidgets('visible services respond before route completion in $tier', (
      tester,
    ) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [fixedTier(tier)],
          child: MaterialApp(
            navigatorKey: navigator,
            home: const Scaffold(body: Text('Marketplace')),
          ),
        ),
      );
      var taps = 0;
      pushStoreEntry(
        tester.element(find.text('Marketplace')),
        BusinessWelcome(
          name: 'Palm',
          brand: Colors.blue,
          template: 'signature',
          motion: 'reveal',
          question: 'Your visit?',
          choices: [
            WelcomeChoice(
              label: 'Pick up',
              detail: 'Order ahead',
              icon: const Icon(Icons.shopping_bag),
              onTap: () => taps++,
            ),
          ],
          browseLabel: 'Browse',
          onBrowse: () {},
          onBack: () {},
        ),
      );
      await tester.pump();
      final choice = find.text('Pick up');
      expect(choice.hitTestable(), findsNothing);
      await tester.pump(
        Duration(milliseconds: tier == AzTier.full ? 530 : 280),
      );
      await tester.tap(choice);
      expect(taps, 1);
      navigator.currentState!.pop();
      await tester.pump();
      expect(choice.hitTestable(), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('Marketplace'), findsOneWidget);
    });
  }

  for (final slow in [false, true]) {
    testWidgets(
      'the route takes over the source tide once, slow profile = $slow',
      (tester) async {
        final client = _Client('RETAIL');
        final service = _Delayed(client);
        final navigator = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              fixedTier(AzTier.full),
              apiClientProvider.overrideWithValue(client),
              arrivalOptionsProvider.overrideWith(
                (ref, id) async => const ShopFulfilmentOptions(),
              ),
            ],
            child: ToneTideHost(
              enabled: true,
              child: MaterialApp(
                navigatorKey: navigator,
                navigatorObservers: [ToneTideObserver()],
                home: const Scaffold(
                  body: Stack(
                    fit: StackFit.expand,
                    children: [
                      Text('Marketplace'),
                      ToneTide(
                        upper: Colors.white,
                        lower: Colors.blue,
                        fromTop: 240,
                        anchor: true,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final source = tester.element(find.text('Marketplace'));
        final screen = BusinessProfileScreen(
          bizId: _bizId,
          service: service,
          publishedWelcome: _published(),
        );
        if (slow) {
          pushStoreEntry(source, screen);
        } else {
          navigator.currentState!.push(
            StoreEntryPage(child: screen).createRoute(source),
          );
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        final clip = tester.widget<ClipPath>(
          find.byKey(const ValueKey('store-entry-rise')),
        );
        final edge = clip.clipper!.getClip(const Size(800, 600)).getBounds();
        expect(edge.top, inInclusiveRange(210, 245));
        expect(find.text('Marketplace'), findsOneWidget);
        expect(find.byKey(const Key('storefront-loading')), findsNothing);
        if (slow) {
          await tester.pump(const Duration(seconds: 1));
          expect(find.text('Opening store…'), findsOneWidget);
        }
        service.gate.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 90));
        final identity = find.byKey(const Key('welcome-fill'));
        expect(find.byType(BusinessWelcome), findsOneWidget);
        expect(find.text('Palm'), findsOneWidget);
        expect(find.text('Browse the collection'), findsNothing);
        expect(identity, findsNothing);
        final original = tester.element(find.byType(BusinessWelcome));
        service.outlets.complete();
        await tester.pump();
        await tester.pump();
        expect(tester.element(find.byType(BusinessWelcome)), same(original));
        expect(identity, findsNothing);
        await _frames(tester);
        expect(find.text('Browse the collection'), findsOneWidget);
        navigator.currentState!.pop();
        await tester.pumpAndSettle();
        expect(find.text('Marketplace'), findsOneWidget);
      },
    );
  }

  BusinessLocation station(
    String id, {
    bool active = true,
    String profile = _profileId,
  }) => BusinessLocation(
    id: id,
    label: 'Station $id',
    businessProfileId: profile,
    address: 'Accra',
    galleryUrls: const [],
    isActive: active,
    isPrimary: id == 'main',
  );

  for (final (category, browse) in [
    ('FOOD_BEVERAGE', 'Browse the menu'),
    ('RETAIL', 'Browse the collection'),
    ('HOSPITALITY', 'Explore the hotel'),
    ('LOGISTICS', 'View the operator'),
    ('FUEL', 'Browse stations'),
  ]) {
    testWidgets('a $category without Studio styling welcomes by default', (
      tester,
    ) async {
      await _open(
        tester,
        category: category,
        published: false,
        stations: [station('main')],
      );
      final welcome = tester.widget<BusinessWelcome>(
        find.byType(BusinessWelcome),
      );
      expect(welcome.template, 'signature');
      expect(welcome.motion, 'settle');
      expect(welcome.browseLabel, browse);
      await tester.tap(find.text(browse));
      await _frames(tester);
      expect(find.byType(BusinessWelcome), findsNothing);
      final mark = find.byKey(const Key('business-header-mark'));
      expect(mark, findsOneWidget);
      expect(tester.getCenter(mark).dx, closeTo(195, 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'the published marketplace welcome reaches the branded header for $category',
      (tester) async {
        await _open(
          tester,
          category: category,
          published: false,
          fromProfile: true,
          stations: [station('main')],
          tier: AzTier.full,
        );
        expect(find.byType(BusinessWelcome), findsOneWidget);
        await tester.tap(find.text(browse));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const Key('welcome-flying-mark')), findsOneWidget);
        await _frames(tester);
        expect(find.byType(BusinessWelcome), findsNothing);
        expect(find.byKey(const Key('business-header-mark')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'slow Studio reads keep the default and do not hide services or reopen the store',
    (tester) async {
      final style = Completer<Map<String, dynamic>?>();
      await _open(tester, published: false, style: style.future);
      await _frames(tester);
      final welcome = tester.widget<BusinessWelcome>(
        find.byType(BusinessWelcome),
      );
      expect(welcome.template, 'signature');
      expect(welcome.choices, hasLength(2));
      await tester.tap(find.text('Browse the menu'));
      await _frames(tester);
      style.complete({'welcome': null});
      await _frames(tester);
      expect(find.byType(BusinessWelcome), findsNothing);
      expect(find.byKey(const Key('eat-section-rail')), findsOneWidget);
    },
  );

  testWidgets(
    'See the station welcomes the chosen outlet and routes its request there',
    (tester) async {
      await _open(
        tester,
        category: 'FUEL',
        stationId: 'east',
        stations: [station('main'), station('east')],
      );
      expect(find.byType(BusinessWelcome), findsOneWidget);
      expect(find.text('STATION EAST'), findsOneWidget);
      expect(find.text('STATION MAIN'), findsNothing);
      await tester.tap(find.text('Request fuel'));
      await _frames(tester);
      expect(
        tester.widget<PumpNotePage>(find.byType(PumpNotePage)).station.id,
        'east',
      );
    },
  );

  for (final state in ['missing', 'inactive', 'foreign', 'duplicate']) {
    testWidgets('a $state station cannot redirect fuel to the primary branch', (
      tester,
    ) async {
      await _open(
        tester,
        category: 'FUEL',
        stationId: 'east',
        stations: [
          station('main'),
          if (state == 'inactive') station('east', active: false),
          if (state == 'foreign') station('east', profile: 'another'),
          if (state == 'duplicate') ...[station('east'), station('east')],
        ],
      );
      expect(find.text('No station available'), findsOneWidget);
      await tester.tap(find.text('Request fuel'), warnIfMissed: false);
      await _frames(tester);
      expect(find.byType(PumpNotePage), findsNothing);
      expect(find.byType(BusinessWelcome), findsOneWidget);
    });
  }

  testWidgets('the default welcome keeps the selected station', (tester) async {
    await _open(
      tester,
      category: 'FUEL',
      stationId: 'east',
      published: false,
      stations: [station('main'), station('east')],
    );
    expect(find.byType(BusinessWelcome), findsOneWidget);
    await tester.tap(find.text('Browse stations'));
    await _frames(tester);
    expect(
      tester.widget<StationPage>(find.byType(StationPage)).stationId,
      'east',
    );
    expect(find.byType(BusinessWelcome), findsNothing);
  });

  testWidgets(
    'Eat search and shortlist lead back to service selection, preserving the draft',
    (tester) async {
      await _open(tester);
      await tester.tap(find.text('Browse the menu'));
      await _frames(tester);
      expect(find.text('The full menu'), findsOneWidget);
      final field = find.byType(TextField);
      await tester.enterText(field, 'mango');
      await tester.pump();
      expect(find.text('No dishes match your search.'), findsOneWidget);
      await tester.enterText(field, 'RICE');
      await tester.pump();
      await tester.tap(find.text('Rice bowl'));
      await _frames(tester);
      await tester.tap(find.byKey(const Key('eat-qty-plus')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('eat-save-dish')));
      await _frames(tester);
      await tester.tap(find.text('Shortlist (1)'));
      await _frames(tester);
      expect(find.text('Your shortlist'), findsOneWidget);
      await tester.tap(find.text('Start order'));
      await _frames(tester);
      expect(find.byType(BusinessWelcome), findsOneWidget);
      await tester.tap(find.text('Order ahead'));
      await _frames(tester);
      await tester.tap(find.text('Delivery'));
      await _frames(tester);
      final visit = tester.widget<EatVisit>(find.byType(EatVisit));
      expect(visit.saved!.values.single.quantity, 2);
      expect(find.text('Shortlist (1)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (label, mode) in [
    ('Dine in', RestaurantOrderMode.dineIn),
    ('Takeaway', RestaurantOrderMode.takeaway),
  ]) {
    testWidgets(
      'Starting $label from the full menu selects the service without adding a dish',
      (tester) async {
        await _open(tester, selfServiceDineIn: true);
        await tester.tap(find.text('Browse the menu'));
        await _frames(tester);
        await tester.tap(find.text('Start order'));
        await _frames(tester);
        if (mode == RestaurantOrderMode.takeaway) {
          await tester.tap(find.text('Order ahead'));
          await _frames(tester);
        }
        await tester.tap(find.text(label));
        await _frames(tester);
        final visit = find.byType(EatVisit);
        expect(tester.widget<EatVisit>(visit).mode, mode);
        expect(
          ProviderScope.containerOf(
            tester.element(visit),
            listen: false,
          ).read(cartProvider).isEmpty,
          isTrue,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final left in [true, false]) {
    testWidgets('a single mark travels to the measured banner for left=$left', (
      tester,
    ) async {
      await _open(tester, left: left, tier: AzTier.full);
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tap(find.text('Browse the menu'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 340));
      final flight = find.byKey(const Key('welcome-flying-mark'));
      expect(flight, findsOneWidget);
      final halfway = tester.getRect(flight);
      expect(halfway.width, lessThan(106));
      final target = find.byKey(const Key('business-header-mark'));
      expect(target, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 360));
      final drain =
          tester
                  .widget<CustomPaint>(find.byKey(const Key('welcome-drain')))
                  .painter!
              as BusinessWater;
      final seam = tester.getTopLeft(
        find.byKey(const Key('storefront-sheet-water')),
      );
      expect(drain.level * 844, closeTo(seam.dy, 2));
      final landed = tester.getRect(flight);
      expect((landed.center - tester.getCenter(target)).distance, lessThan(8));
      await tester.pump(const Duration(milliseconds: 80));
      expect(flight, findsNothing);
      expect(find.byKey(const Key('welcome-drain')), findsNothing);
      expect(
        tester.getCenter(target).dx,
        left ? lessThan(110) : closeTo(195, 1),
      );
      expect(tester.takeException(), isNull);
    });
  }

  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final (reason, published, paused, preview) in [
    ('while paused by the owner', true, true, false),
    ('in the editor preview', true, false, true),
  ]) {
    testWidgets('the menu opens directly $reason', (tester) async {
      await _open(
        tester,
        published: published,
        paused: paused,
        preview: preview,
      );
      expect(find.byType(BusinessWelcome), findsNothing);
      expect(find.byKey(const Key('eat-section-rail')), findsOneWidget);
    });
  }

  for (final (category, destination) in [
    ('FOOD_BEVERAGE', 'eat-section-rail'),
    ('RETAIL', 'storefront-retail'),
  ]) {
    testWidgets(
      '$category browse dismisses the welcome for the current visit',
      (tester) async {
        final revision = await _open(tester, category: category);
        final screen = find.byType(BusinessProfileScreen);
        final visit = tester.state(screen);
        final welcome = tester.widget<BusinessWelcome>(
          find.byType(BusinessWelcome),
        );
        expect(welcome.name, 'Palm');
        expect(welcome.template, 'curtain');
        expect(welcome.motion, 'reveal');
        expect(
          welcome.browseLabel,
          category == 'RETAIL' ? 'Browse the collection' : 'Browse the menu',
        );
        expect(
          welcome.choices.where((choice) => choice.onTap != null),
          isNotEmpty,
        );
        final browse = find.text(welcome.browseLabel);
        await tester.ensureVisible(browse);
        await tester.tap(browse);
        await _frames(tester);
        expect(find.byType(BusinessWelcome), findsNothing);
        expect(find.byKey(Key(destination)), findsOneWidget);

        // Reparse the same Studio document on a parent rebuild.
        revision.value++;
        await _frames(tester);
        expect(tester.state(screen), same(visit));
        expect(find.byType(BusinessWelcome), findsNothing);
        expect(find.byKey(Key(destination)), findsOneWidget);
      },
    );
  }

  testWidgets(
    'a direct visit carries the chosen service into the first basket only',
    (tester) async {
      await _open(
        tester,
        category: 'RETAIL',
        published: false,
        fromProfile: true,
      );
      expect(
        tester.widget<BusinessWelcome>(find.byType(BusinessWelcome)).template,
        'signature',
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(BusinessWelcome)),
        listen: false,
      );
      await tester.tap(find.text('Delivery'));
      await _frames(tester);
      expect(find.byType(BusinessWelcome), findsNothing);
      expect(container.read(cartProvider).isEmpty, isTrue);
      final cart = container.read(cartProvider.notifier);
      void add() => expect(
        cart.addItem(
          businessProfileId: _profileId,
          businessName: 'Palm',
          productId: 'item-one',
          name: 'Market bag',
          unitPriceGhs: '25.00',
        ),
        isTrue,
      );
      add();
      await _frames(tester);
      expect(container.read(cartProvider).fulfilment, 'DELIVERY');
      cart.clearCart();
      add();
      await _frames(tester);
      expect(container.read(cartProvider).fulfilment, 'PICKUP');
    },
  );

  testWidgets(
    'back from the first guided step returns directly to the directory',
    (tester) async {
      await _open(tester, fromDirectory: true);
      await tester.tap(find.text('Order ahead'));
      await _frames(tester);
      await tester.tap(find.text('Delivery'));
      await _frames(tester);
      expect(find.byType(EatVisit), findsOneWidget);
      await tester.binding.handlePopRoute();
      await _frames(tester);
      expect(find.text('Directory'), findsOneWidget);
      expect(find.byType(BusinessProfileScreen), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('changing from delivery to takeaway before the first dish wins', (
    tester,
  ) async {
    await _open(tester);
    await tester.tap(find.text('Order ahead'));
    await _frames(tester);
    await tester.tap(find.text('Delivery'));
    await _frames(tester);
    final selector = find.byType(EatModeSwitch);
    final initial = tester.widget<EatModeSwitch>(selector);
    expect(initial.mode, RestaurantOrderMode.delivery);
    initial.onChanged(RestaurantOrderMode.takeaway);
    await _frames(tester);
    expect(
      tester.widget<EatModeSwitch>(selector).mode,
      RestaurantOrderMode.takeaway,
    );
    final container = ProviderScope.containerOf(
      tester.element(selector),
      listen: false,
    );
    expect(
      container
          .read(cartProvider.notifier)
          .addItem(
            businessProfileId: _profileId,
            businessName: 'Palm',
            productId: 'item-one',
            name: 'Rice bowl',
            unitPriceGhs: '25.00',
            notes: RestaurantOrderMode.takeaway.cartNote,
          ),
      isTrue,
    );
    await _frames(tester);
    expect(container.read(cartProvider).fulfilment, 'PICKUP');
  });

  test(
    'unsupported welcome versions and fields never intercept a storefront',
    () {
      const good = {
        'version': 1,
        'template': 'signature',
        'palette': 'brand',
        'motion': 'reveal',
      };
      expect(
        StoreWelcome.fromExperience({'welcome': good, 'schemaVersion': 2}),
        isNull,
      );
      for (final invalid in [
        null,
        {},
        {...good, 'version': 2},
        {...good, 'script': 'unsafe'},
        {...good, 'motion': 'unknown'},
      ]) {
        expect(StoreWelcome.fromExperience({'welcome': invalid}), isNull);
      }
    },
  );

  testWidgets('a secondary Fuel offering cannot request against a shop', (
    tester,
  ) async {
    await _open(tester, category: 'RETAIL', vertical: 'FUEL');
    expect(find.byType(BusinessWelcome), findsNothing);
    expect(find.text('Request fuel'), findsNothing);
  });

  testWidgets('a shared product opens directly and goes back to the shelf', (
    tester,
  ) async {
    await _open(tester, category: 'RETAIL', productId: 'item-one');
    final page = find.byType(ShopProductPage);
    expect(tester.widget<ShopProductPage>(page).product.id, 'item-one');
    expect(find.byType(BusinessWelcome, skipOffstage: false), findsNothing);
    Navigator.of(tester.element(page)).pop();
    await _frames(tester);
    expect(page, findsNothing);
    expect(find.byType(BusinessWelcome), findsNothing);
    expect(find.byKey(const Key('storefront-retail')), findsOneWidget);
  });

  testWidgets('a shared dish opens its order page without a welcome', (
    tester,
  ) async {
    await _open(tester, productId: 'item-one');
    final dish = tester.widget<Text>(find.byKey(const Key('serve-dish-name')));
    expect(dish.data, 'Rice bowl');
    expect(find.byType(BusinessWelcome, skipOffstage: false), findsNothing);
  });
}
