// The Stay room page: what the hotel itself said about the room (photos,
// amenities, bed, capacity), "—" where it said nothing, the 3D room when there
// are no photos, and a Reserve button that opens booking only when a room is
// open and the rate is known.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/hotel/stay_room_page.dart';
import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/screens/marketplace/storefront_hotel_stay.dart';

HotelRoom _room(
  String id, {
  String? ghs = '450.00',
  String status = 'AVAILABLE',
  int capacity = 2,
  String? bed,
  List<String> amenities = const [],
  List<String> images = const [],
}) => HotelRoom(
  id: id,
  businessProfileId: 'biz-1',
  roomNumber: id,
  roomType: 'Deluxe',
  capacity: capacity,
  status: status,
  basePriceUsdc: 0,
  priceGhs: ghs,
  bedConfig: bed,
  amenities: amenities,
  imageUrls: images,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('amenities and photos are the union over the rooms, once each', () {
    final t = HotelRoomTypeSummary('Deluxe', [
      _room(
        '1',
        amenities: ['Wi-Fi', ' Air conditioning '],
        images: ['a', 'b'],
      ),
      _room('2', amenities: ['wi-fi', 'Balcony'], images: ['b', 'c']),
    ]);
    expect(stayRoomAmenities(t), ['Wi-Fi', 'Air conditioning', 'Balcony']);
    expect(stayRoomPhotos(t), ['a', 'b', 'c']);
  });

  test(
    'wireless spellings collapse but prices and availability stay distinct',
    () {
      final rooms = HotelRoomTypeSummary('Suite', [
        _room('1', amenities: ['Wi-Fi', 'Free Wi-Fi', 'Breakfast']),
        _room(
          '2',
          amenities: [
            'WiFi',
            'Wi\u2011Fi',
            'Free  wi fi',
            'Paid Wi-Fi',
            'Breakfast included',
          ],
        ),
      ]);
      expect(stayRoomAmenities(rooms), [
        'Wi-Fi',
        'Free Wi-Fi',
        'Breakfast',
        'Paid Wi-Fi',
        'Breakfast included',
      ]);
    },
  );

  test('sleeps is a dash when the capacity is unknown', () {
    expect(
      staySleepsLabel(HotelRoomTypeSummary('D', [_room('1', capacity: 3)])),
      'Sleeps 3',
    );
    expect(
      staySleepsLabel(HotelRoomTypeSummary('D', [_room('1', capacity: 0)])),
      'Sleeps —',
    );
  });

  Future<void> pump(
    WidgetTester t,
    List<HotelRoom> rooms, {
    VoidCallback? onReserve,
  }) async {
    await t.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: StayRoomPage(
            hotelName: 'The Gallery',
            type: HotelRoomTypeSummary('Deluxe', rooms),
            onReserve: onReserve ?? () {},
          ),
        ),
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
  }

  testWidgets('no photos: the 3D room shows, with a dash for an unknown bed', (
    t,
  ) async {
    await pump(t, [_room('1')]);
    expect(find.byKey(const Key('stay-room-3d')), findsOneWidget);
    expect(find.byKey(const Key('stay-room-photos')), findsNothing);
    expect(find.text('Bed —'), findsOneWidget);
    expect(find.byKey(const Key('stay-room-no-amenities')), findsOneWidget);
    expect(find.text('from GH₵ 450.00 / night'), findsOneWidget);
  });

  testWidgets('with photos: photos first, and the guest can switch to 3D', (
    t,
  ) async {
    await pump(t, [
      _room(
        '1',
        images: ['art:room:suite:1'],
        bed: 'King',
        amenities: ['Wi-Fi'],
      ),
    ]);
    expect(find.byKey(const Key('stay-room-photos')), findsOneWidget);
    expect(find.byKey(const Key('stay-room-3d')), findsNothing);
    expect(find.text('King'), findsOneWidget);
    expect(find.byKey(const Key('stay-room-amenities')), findsOneWidget);
    await t.tap(find.byKey(const Key('stay-room-show-3d')));
    await t.pump();
    expect(find.byKey(const Key('stay-room-3d')), findsOneWidget);
  });

  testWidgets('Reserve opens booking when a room is open and priced', (
    t,
  ) async {
    var reserved = 0;
    await pump(t, [_room('1')], onReserve: () => reserved++);
    await t.tap(find.byKey(const Key('stay-room-reserve')));
    expect(reserved, 1);
  });

  testWidgets('fully booked or unpriced cannot be reserved', (t) async {
    await pump(t, [_room('1', status: 'OCCUPIED')]);
    expect(find.text('Fully booked'), findsOneWidget);
    expect(
      t
          .widget<FilledButton>(find.byKey(const Key('stay-room-reserve')))
          .onPressed,
      isNull,
    );
    await pump(t, [_room('1', ghs: null)]);
    expect(find.text('Price unavailable'), findsOneWidget);
    expect(
      t
          .widget<FilledButton>(find.byKey(const Key('stay-room-reserve')))
          .onPressed,
      isNull,
    );
  });
}
