// =============================================================================
// HOTEL STORE PAGE — a hotel opens onto its stay, from its real rooms.
//
//   • the rooms are the hotel inventory the booking flow books
//     (GET /marketplace/business/:bizId → hotelRooms), shown by type;
//   • "from X USDC / night" is the lowest real server price of a type,
//     never 0; no price → "Price unavailable";
//   • every way in opens the booking flow; nothing here books or prices.
// =============================================================================

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/providers/hotel_marketplace_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/business_profile_screen.dart';
import 'package:azaman/screens/marketplace/storefront_hotel_stay.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/hotel_marketplace_service.dart';

HotelRoom _room(
  String id,
  String number,
  String type,
  double price, {
  int floor = 1,
  int capacity = 2,
  String status = 'AVAILABLE',
}) => HotelRoom(
  id: id,
  businessProfileId: 'biz-1',
  roomNumber: number,
  roomType: type,
  floor: floor,
  capacity: capacity,
  status: status,
  basePriceUsdc: price,
  amenities: const ['Wi-Fi', 'Air conditioning'],
  imageUrls: const [],
);

class _Client extends ApiClient {
  _Client(this.rooms);
  final List<Map<String, dynamic>>? rooms;

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    if (endpoint == '/marketplace/business/BIZ-STAY01') {
      if (rooms == null) {
        return http.Response(jsonEncode({'success': false}), 500);
      }
      return http.Response(
        jsonEncode({
          'success': true,
          'data': {
            'business': {'id': 'biz-1', 'bizId': 'BIZ-STAY01'},
            'hotelRooms': rooms,
          },
        }),
        200,
      );
    }
    return http.Response(jsonEncode({'success': false}), 404);
  }
}

Map<String, dynamic> _roomJson(
  String id,
  String number,
  String type,
  double price, {
  int floor = 1,
  String status = 'AVAILABLE',
  String? priceGhs,
}) => {
  'id': id,
  'priceGhs': ?priceGhs,
  'businessProfileId': 'biz-1',
  'roomNumber': number,
  'roomType': type,
  'floor': floor,
  'capacity': 2,
  'bedConfig': 'Queen bed',
  'status': status,
  'basePriceUsdc': price,
  'amenities': const ['Wi-Fi', 'Pool'],
  'imageUrls': const [],
};

Future<void> _pump(
  WidgetTester tester,
  List<Map<String, dynamic>>? rooms, {
  VoidCallback? onBook,
  ValueChanged<HotelRoom>? onBookRoom,
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        hotelMarketplaceServiceProvider.overrideWithValue(
          HotelMarketplaceService(apiClient: _Client(rooms)),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StorefrontHotelStay(
              bizId: 'BIZ-STAY01',
              colors: ThemeProvider.getColors(AzamanTheme.light),
              onBook: onBook ?? () {},
              onBookRoom: onBookRoom,
            ),
          ),
        ),
      ),
    ),
  );
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  test('a hotel opens onto its stay, whatever its catalogue', () {
    final hotel = BusinessProfile.fromJson({
      'id': 'biz-1',
      'bizId': 'BIZ-STAY01',
      'businessName': 'Labadi Bay Lodge',
      'category': 'HOSPITALITY',
    });
    expect(
      storefrontExperienceFor(hotel, hasMenu: false),
      StorefrontExperience.hotel,
    );
  });

  group('room types', () {
    test('grouped by type, cheapest first, priced from open rooms', () {
      final types = hotelRoomTypes([
        _room('1', '201', 'DELUXE_SEA_VIEW', 95, floor: 2),
        _room('2', '101', 'STANDARD', 70),
        _room('3', '102', 'STANDARD', 60),
        _room('4', '103', 'STANDARD', 40, status: 'MAINTENANCE'),
      ]);
      expect(types.map((t) => t.type), ['Standard', 'Deluxe Sea View']);
      final standard = types.first;
      expect(standard.openCount, 2);
      expect(standard.fromPriceUsdc, 60, reason: 'the closed room is not it');
      expect(standard.priceLabel, 'from 60.00 USDC / night');
    });

    test('types priced in cedis come first, by their cedi rate', () {
      HotelRoom cedi(String id, String type, String ghs) => HotelRoom.fromJson({
        'id': id,
        'roomNumber': id,
        'roomType': type,
        'status': 'AVAILABLE',
        'priceGhs': ghs,
      });
      final types = hotelRoomTypes([
        _room('1', '101', 'OLD_RATE', 20),
        cedi('2', 'SUITE', '1200.00'),
        cedi('3', 'STANDARD', '450.00'),
        _room('4', '104', 'NO_PRICE', 0),
      ]);
      expect(types.map((t) => t.type), [
        'Standard',
        'Suite',
        'Old Rate',
        'No Price',
      ]);
    });

    test('a zero price is not a price', () {
      final types = hotelRoomTypes([_room('1', '101', 'SUITE', 0)]);
      expect(types.single.fromPriceUsdc, isNull);
      expect(types.single.priceLabel, 'Price unavailable');
    });
  });

  testWidgets('shows the stay by room type and opens booking', (tester) async {
    var booked = 0;
    await _pump(tester, [
      _roomJson('1', '101', 'STANDARD', 60),
      _roomJson('2', '102', 'STANDARD', 60, status: 'OCCUPIED'),
      _roomJson('3', '201', 'FAMILY_SUITE', 140, floor: 2),
    ], onBook: () => booked++);

    expect(find.text('Rooms & suites'), findsOneWidget);
    expect(
      find.text('3 rooms · 2 floors · 2 open for booking'),
      findsOneWidget,
    );
    expect(find.text('Standard'), findsOneWidget);
    expect(find.text('Family Suite'), findsOneWidget);
    expect(find.text('from 60.00 USDC / night'), findsOneWidget);
    expect(find.text('from 140.00 USDC / night'), findsOneWidget);
    expect(find.text('1 of 2 open'), findsOneWidget);
    expect(find.text('Pool'), findsOneWidget);

    await tester.tap(find.byKey(const Key('storefront-hotel-type-Standard')));
    await tester.tap(find.byKey(const Key('storefront-hotel-book')));
    expect(booked, 2);
  });

  testWidgets('no rooms listed is said plainly, with no booking button', (
    tester,
  ) async {
    await _pump(tester, const []);
    expect(find.text('No rooms listed yet'), findsOneWidget);
    expect(find.byKey(const Key('storefront-hotel-book')), findsNothing);
  });

  testWidgets('a failed load offers a retry, not an empty hotel', (
    tester,
  ) async {
    await _pump(tester, null);
    expect(find.text('Couldn\'t load the rooms'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('No rooms listed yet'), findsNothing);
  });

  group('the building', () {
    testWidgets('floors top first; an open room opens booking on it', (
      tester,
    ) async {
      final picked = <String>[];
      await _pump(tester, [
        _roomJson('1', '101', 'STANDARD', 0, priceGhs: '450.00'),
        _roomJson('2', '102', 'STANDARD', 0, status: 'MAINTENANCE'),
        _roomJson('3', '204', 'DELUXE', 0, floor: 2, priceGhs: '900.50'),
        _roomJson('4', '205', 'DELUXE', 0, floor: 2),
      ], onBookRoom: (r) => picked.add(r.id));

      expect(find.text('Pick your room'), findsOneWidget);
      final floor2 = tester.getTopLeft(
        find.byKey(const ValueKey('hotel-floor-2')),
      );
      final floor1 = tester.getTopLeft(
        find.byKey(const ValueKey('hotel-floor-1')),
      );
      expect(floor2.dy, lessThan(floor1.dy), reason: 'top floor first');

      // Cedis exactly; a room with no rate says so (never 0). The top floor
      // with an open room is the one open first.
      expect(find.text('GH₵\u00a0900.50'), findsOneWidget);
      expect(find.text('No price'), findsOneWidget);
      expect(find.text('GH₵\u00a0450'), findsNothing);

      // A room not open for booking is shown closed and dimmed, and a tap on
      // it picks nothing.
      await tester.ensureVisible(
        find.byKey(const ValueKey('hotel-floor-tab-1')),
      );
      await tester.tap(find.byKey(const ValueKey('hotel-floor-tab-1')));
      await tester.pump();
      expect(find.text('GH₵\u00a0450'), findsOneWidget);
      expect(find.text('Closed'), findsOneWidget);
      final closed = tester.widget<Opacity>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('hotel-room-2')),
              matching: find.byType(Opacity),
            )
            .first,
      );
      expect(closed.opacity, lessThan(1));
      await tester.ensureVisible(find.byKey(const ValueKey('hotel-room-2')));
      await tester.tap(find.byKey(const ValueKey('hotel-room-2')));
      await tester.pumpAndSettle();
      expect(picked, isEmpty);

      await tester.tap(find.byKey(const ValueKey('hotel-floor-tab-2')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const ValueKey('hotel-room-3')));
      await tester.tap(find.byKey(const ValueKey('hotel-room-3')));
      await tester.pumpAndSettle();
      expect(picked, ['3']);
    });

    testWidgets('without a booking route the building is not shown', (
      tester,
    ) async {
      await _pump(tester, [_roomJson('1', '101', 'STANDARD', 60)]);
      expect(find.text('Pick your room'), findsNothing);
      expect(find.byKey(const Key('hotel-building')), findsNothing);
    });
  });
}
