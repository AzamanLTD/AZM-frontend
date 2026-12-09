import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/marketplace/marketplace_vertical_experience_stage.dart';
import 'package:azaman/widgets/marketplace/restaurant_native_menu_journey.dart';
import 'package:azaman/widgets/marketplace/service_experience_stage.dart';
import 'package:azaman/marketplace/experiences/retail/retail_experience.dart';
import 'package:azaman/widgets/marketplace/hotel_floor_plan_preview.dart';
import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/screens/marketplace/storefront_hotel_stay.dart'
    show storefrontHotelRoomsProvider;

AzamanColors get _colors => ThemeProvider.getColors(AzamanTheme.dark);

BusinessProduct _product(
  String name, {
  double price = 12,
  int orders = 0,
  List<String> tags = const [],
}) {
  return BusinessProduct(
    id: name.toLowerCase().replaceAll(' ', '-'),
    businessProfileId: 'bp-1',
    name: name,
    slug: name.toLowerCase().replaceAll(' ', '-'),
    priceUsdc: price,
    totalRevenue: 0,
    imageUrls: const [],
    isActive: true,
    totalOrders: orders,
    tags: tags,
  );
}

BusinessProfile _business(
  String category, {
  List<BusinessProduct> products = const [],
}) {
  return BusinessProfile(
    id: 'bp-1',
    bizId: 'BIZ-1',
    businessName: 'Test Business',
    category: category,
    isVerified: true,
    isSuspended: false,
    kybStatus: 'VERIFIED',
    totalEscrows: 0,
    completedEscrows: 0,
    userId: 1,
    totalVolume: 0,
    averageRating: 4.8,
    username: 'test-business',
    products: products,
  );
}

Future<void> _pump(
  WidgetTester tester, {
  required BusinessProfile business,
  VoidCallback? onOrder,
  VoidCallback? onCatalog,
  void Function(String)? onNavigate,
  List<CatalogSection> menuSections = const [],
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        transitTripsProvider(business.id).overrideWith((ref) async => const []),
        storefrontHotelRoomsProvider(business.bizId).overrideWith(
          (ref) async => [
            for (final (id, number, floor) in const [
              ('r1', '101', 1),
              ('r2', '102', 1),
              ('r3', '201', 2),
            ])
              HotelRoom.fromJson({
                'id': id,
                'businessProfileId': business.id,
                'roomNumber': number,
                'roomType': 'STANDARD',
                'floor': floor,
                'capacity': 2,
                'status': 'AVAILABLE',
                'basePriceUsdc': 0,
                'priceGhs': '450.00',
                'amenities': const <String>[],
                'imageUrls': const <String>[],
              }),
          ],
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: MarketplaceVerticalExperienceStage(
            business: business,
            colors: _colors,
            onNavigate: onNavigate,
            onOpenOrderSheet: onOrder,
            onOpenCatalogView: onCatalog,
            menuSections: menuSections,
            onOrderProduct: (_) => onOrder?.call(),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

CatalogSection _section(String name, List<BusinessProduct> products) =>
    CatalogSection(
      id: name.toLowerCase(),
      businessProfileId: 'bp-1',
      name: name,
      description: null,
      displayOrder: 0,
      isActive: true,
      products: products,
    );

void main() {
  testWidgets('retail businesses get the shelf experience', (tester) async {
    var catalogOpened = false;
    await _pump(
      tester,
      business: _business(
        'RETAIL',
        products: [
          _product('Sneakers', orders: 40),
          _product('Backpack', orders: 12),
        ],
      ),
      onCatalog: () => catalogOpened = true,
    );
    // The vertical no longer claims an authoritative bestseller ordering;
    // this shelf is a general store collection unless backend popularity data
    // is explicitly provided.
    // One header: the shelf's own.
    expect(find.text('Shop this store'), findsNothing);
    expect(find.text('Bestsellers'), findsNothing);
    expect(find.text('Shelf'), findsOneWidget);
    expect(find.byType(RetailCollectionBox), findsOneWidget);
    // One way to the catalogue: the store page's own row, not a second
    // button under the shelf.
    expect(find.text('Open full catalog'), findsNothing);
    expect(catalogOpened, isFalse);
  });

  testWidgets('hotel businesses get the floor-plan experience', (tester) async {
    String? route;
    await _pump(
      tester,
      business: _business(
        'HOSPITALITY',
        products: [
          _product('Room 101', price: 80, tags: ['Standard']),
          _product('Room 102', price: 120, tags: ['Deluxe']),
        ],
      ),
      onNavigate: (value) => route = value,
    );
    expect(find.text('Explore the property'), findsOneWidget);
    expect(find.byType(HotelFloorPlanPreview), findsOneWidget);
    // The hotel's real floors, not ones guessed from product names.
    expect(find.text('3 rooms · 2 floors'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('hotel-room-r3')));
    expect(route, '/business-market/BIZ-1/hotel-booking?roomId=r3');
    expect(find.text('Continue to rooms'), findsOneWidget);
    await tester.tap(find.text('Continue to rooms'));
    expect(route, '/business-market/BIZ-1/hotel-booking');
  });

  testWidgets('restaurant businesses use the canonical native menu journey', (
    tester,
  ) async {
    await _pump(
      tester,
      business: _business('FOOD_BEVERAGE'),
      menuSections: [
        _section('Mains', [_product('Jollof Rice')]),
      ],
      onOrder: () {},
    );
    expect(find.byType(RestaurantNativeMenuJourney), findsOneWidget);
    expect(find.text('MENU'), findsOneWidget);
    expect(find.text('Turn from the edge to browse'), findsOneWidget);
  });

  testWidgets(
    'transit businesses expose schedule fallback when no trips exist',
    (tester) async {
      await _pump(tester, business: _business('LOGISTICS'));
      expect(find.text('No upcoming trips yet'), findsOneWidget);
    },
  );

  testWidgets('unknown categories use the native service journey', (
    tester,
  ) async {
    var opened = false;
    await _pump(
      tester,
      business: _business(
        'TECHNOLOGY',
        products: [_product('Strategy session', price: 65)],
      ),
      onOrder: () => opened = true,
    );
    expect(find.byType(ServiceExperienceStage), findsOneWidget);
    expect(find.text('Explore Test Business'), findsOneWidget);
    expect(find.text('Strategy session'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('service-offering-strategy-session')),
    );
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Continue with this'), findsOneWidget);
    await tester.tap(find.text('Continue with this'));
    expect(opened, isTrue);
  });

  testWidgets(
    'unknown categories with no offerings show an intentional empty state',
    (tester) async {
      await _pump(tester, business: _business('TECHNOLOGY'));
      expect(find.byType(ServiceExperienceStage), findsOneWidget);
      expect(find.text('Explore this business'), findsOneWidget);
      expect(
        find.text(
          'The business has not published offerings for this experience yet.',
        ),
        findsOneWidget,
      );
    },
  );
}
