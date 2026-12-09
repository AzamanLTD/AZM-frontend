// The building on a hotel's marketplace stage: the hotel's real rooms on the
// floors they say they are on. Nothing is guessed from product names, and
// nothing is shown until the rooms are known.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/storefront_hotel_stay.dart'
    show storefrontHotelRoomsProvider;
import 'package:azaman/widgets/marketplace/hotel_floor_plan_preview.dart';

AzamanColors get _colors => ThemeProvider.getColors(AzamanTheme.dark);

HotelRoom _room(
  String id,
  String number,
  int? floor, {
  String status = 'AVAILABLE',
}) => HotelRoom.fromJson({
  'id': id,
  'businessProfileId': 'bp-h',
  'roomNumber': number,
  'roomType': 'DELUXE_KING',
  'floor': floor,
  'capacity': 2,
  'status': status,
  'basePriceUsdc': 0,
  'priceGhs': '900.00',
  'amenities': const [],
  'imageUrls': const [],
});

Future<void> _pump(
  WidgetTester tester,
  Future<List<HotelRoom>> Function() rooms, {
  ValueChanged<HotelRoom>? onRoom,
}) async {
  await tester.binding.setSurfaceSize(const Size(390, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        storefrontHotelRoomsProvider('BIZ-H').overrideWith((ref) => rooms()),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: HotelFloorPlanPreview(
              bizId: 'BIZ-H',
              colors: _colors,
              onRoom: onRoom ?? (_) {},
            ),
          ),
        ),
      ),
    ),
  );
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('the real floors, top first, and a room opens booking', (
    tester,
  ) async {
    HotelRoom? picked;
    await _pump(
      tester,
      () async => [
        _room('a', '201', 2),
        _room('b', '204', 2),
        _room('c', '305', 3),
        _room('d', '306', 3, status: 'MAINTENANCE'),
        _room('e', 'Annex', null),
      ],
      onRoom: (r) => picked = r,
    );
    expect(find.text('Explore the property'), findsOneWidget);
    expect(find.text('5 rooms · 2 floors'), findsOneWidget);
    expect(find.text('Floor 3'), findsOneWidget);
    expect(find.text('Floor 2'), findsOneWidget);
    // A room with no floor is not put on a made-up one.
    expect(find.text('Other rooms'), findsOneWidget);
    expect(find.text('Floor 1'), findsNothing);
    expect(
      tester.getTopLeft(find.text('Floor 3')).dy,
      lessThan(tester.getTopLeft(find.text('Floor 2')).dy),
    );

    // The top floor with an open room opens first; another floor opens on
    // a tap, and one tap on an open door picks it.
    expect(find.byKey(const ValueKey('hotel-room-c')), findsOneWidget);
    expect(find.byKey(const ValueKey('hotel-room-b')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('hotel-floor-tab-2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('hotel-room-b')));
    await tester.pumpAndSettle();
    expect(picked?.roomNumber, '204');
  });

  testWidgets('nothing while the rooms are unknown', (tester) async {
    await _pump(tester, () async => const []);
    expect(find.byKey(const Key('hotel-floor-plan')), findsNothing);
    expect(find.text('Explore the property'), findsNothing);
  });

  testWidgets('nothing when the rooms did not load', (tester) async {
    await _pump(tester, () async => throw Exception('offline'));
    expect(find.byKey(const Key('hotel-floor-plan')), findsNothing);
  });
}
