import 'package:azaman/marketplace/experiences/hotel/stay_needs.dart';
import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fixed_tier_support.dart';

HotelRoom room(
  String id,
  List<String> features, {
  int capacity = 3,
  String? beds,
}) => HotelRoom(
  id: id,
  roomNumber: id,
  businessProfileId: 'west',
  roomType: 'Deluxe',
  capacity: capacity,
  status: 'AVAILABLE',
  priceGhs: '50.00',
  dayHours: (from: '09:00', until: '16:00'),
  dayPriceGhs: '25.00',
  basePriceUsdc: 0,
  amenities: features,
  bedConfig: beds,
  imageUrls: const [],
);

RoomQuote price(
  String id,
  String? total, {
  bool open = true,
  int capacity = 3,
}) => RoomQuote(
  roomId: id,
  capacity: capacity,
  bookable: open,
  totalGhs: total,
  totalUsdc: 0,
);

void main() {
  final rooms = [
    room('A', [' Wi-Fi ', 'WiFi', 'Balcony', '', '—'], beds: '2 single beds'),
    room('B', ['Wi‑Fi', 'Private bathroom']),
    room('C', ['Wi-Fi in lobby', 'Balcony']),
    room('D', ['Pool']),
  ];
  final quote = StayQuote(
    nights: 2,
    guests: 2,
    rooms: {
      'A': price('A', '900.11'),
      'B': price('B', '900.10'),
      'C': price('C', '900.09'),
      'D': price('D', '300.00', open: false),
    },
  );
  const all = StayNeeds();
  test(
    'room choices agree across portal and mobile without matching shared facilities',
    () {
      const needs = StayNeeds(
        essentials: {'Private bathroom', 'Kitchen', 'AC'},
      );
      expect(
        needs.fitsFeatures(
          room('A', ['Own bathroom', 'Kitchen', 'Air conditioner']),
        ),
        isTrue,
      );
      expect(
        needs.fitsFeatures(room('A', ['Shared bathroom', 'Kitchen', 'AC'])),
        isFalse,
      );
      expect(
        needs.fitsFeatures(
          room('A', ['Private bathroom', 'Shared kitchen', 'AC']),
        ),
        isFalse,
      );
      expect(
        needs.fitsFeatures(
          room('A', ['Private bathroom', 'Kitchenette', 'AC']),
        ),
        isFalse,
      );
    },
  );

  test('uses only explicit features of the individual room', () {
    expect(stayRoomFeatures(rooms.first), [
      '2 single beds',
      'Wi-Fi',
      'Balcony',
    ]);
    final wifi = all.toggled('wifi');
    expect(wifi.matching(rooms, quote, 2), rooms.take(2));
    expect(wifi.toggled('Balcony').matching(rooms, quote, 2), [rooms.first]);
    expect(wifi.toggled('Wi-Fi').essentials, isEmpty);
    expect(
      all.toggled('Breakfast included').matching(rooms, quote, 2),
      isEmpty,
    );
    expect(wifi.fitsFeatures(rooms[2]), isFalse);
  });

  test(
    'compares the quoted whole stay down to the pesewa, without rounding',
    () {
      final cap = all.toggled('Wi-Fi').withBudget(90010);
      expect(cap.matching(rooms, quote, 2), [rooms[1]]);
      expect(cap.matching(rooms, quote, 2, ignoreBudget: true), rooms.take(2));
      expect(stayBudgetLabel(90010), contains('900.10'));
      for (final value in [null, '0.00', '200.009', '-45.00', '30', 'NaN']) {
        expect(stayTotalPesewas(price('A', value)), isNull);
      }
      expect(cap.matching(rooms, quote, 2, includeFees: true), isEmpty);
      const row = RoomQuote(
        roomId: 'A',
        totalUsdc: 0,
        totalGhs: '900.11',
        bookable: true,
        payTotalGhs: '909.52',
        payCurrency: 'GHS',
      );
      expect(stayTotalPesewas(row, includeFees: true), 90952);
      expect(stayTotalPesewas(row), 90011);
    },
  );

  test('missing, wrong, stale and over-capacity rows cannot qualify', () {
    expect(all.matching(rooms, quote, 3), isEmpty);
    expect(all.matching([room('A', [], capacity: 1)], quote, 2), isEmpty);
    for (final row in [
      price('B', '1.00'),
      price('A', null),
      price('A', '1.00', capacity: 1),
    ]) {
      final partial = StayQuote(nights: 2, guests: 2, rooms: {'A': row});
      expect(all.matching(rooms, partial, 2), isEmpty);
    }
    final dayQuote = StayQuote(nights: 0, guests: 2, rooms: quote.rooms);
    expect(all.matching(rooms, dayQuote, 2), isEmpty);
    final dayRooms = rooms.map((r) => r.sold(forDay: true)).toList();
    expect(all.matching(dayRooms, dayQuote, 2), dayRooms.take(3));
    expect(all.matching(dayRooms, quote, 2), isEmpty);
  });

  testWidgets(
    'guest can remove stale needs and budget stops use available prices',
    (t) async {
      var needs = all.toggled('Work desk');
      await t.pumpWidget(
        ProviderScope(
          overrides: [fixedTier(AzTier.still)],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: SizedBox(
                  width: 280,
                  child: StatefulBuilder(
                    builder: (context, update) => StayNeedsPanel(
                      rooms: rooms,
                      quote: quote,
                      guests: 2,
                      needs: needs,
                      onChanged: (next) => update(() => needs = next),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Pool'), findsNothing);
      expect(find.text('Unavailable for this stay'), findsOneWidget);
      await t.ensureVisible(find.text('Work desk'));
      await t.tap(find.text('Work desk'));
      await t.pumpAndSettle();
      expect(needs.essentials, isEmpty);
      await t.tap(find.text('Wi-Fi'));
      await t.pumpAndSettle();
      expect(needs.includes('WiFi'), isTrue);
      final slider = t.widget<Slider>(find.byType(Slider));
      expect(slider.divisions, 3);
      slider.onChanged!(1);
      await t.pumpAndSettle();
      expect(needs.budgetPesewas, 90010);
      expect(find.text(stayBudgetLabel(90010)), findsOneWidget);
      expect(needs.matching(rooms, quote, 2), [rooms[1]]);
      expect(t.takeException(), isNull);
    },
  );
}
