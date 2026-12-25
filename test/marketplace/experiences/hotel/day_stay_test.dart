// A ROOM FOR THE DAY, as a guest finds and books it: offered only where the
// hotel sells it, priced and checked for that day, and requested once.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/marketplace/experiences/hotel/stay_decision.dart';
import 'package:azaman/marketplace/experiences/hotel/stay_hotel_page.dart';
import 'package:azaman/marketplace/experiences/hotel/stay_room_explorer.dart';
import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/providers/hotel_marketplace_provider.dart';
import 'package:azaman/screens/marketplace/hotel_booking_screen.dart';
import 'package:azaman/services/hotel_marketplace_service.dart';
import 'package:azaman/widgets/marketplace/stay_date_ribbon.dart';
import 'package:azaman/widgets/marketplace/stay_kind_switch.dart';

import '../../../support/business_page_harness.dart';

const _hours = (from: '09:00', until: '17:00');

Json _roomRow(
  String number, {
  String? day = '250.00',
  bool bookable = true,
  String? why,
  String status = 'AVAILABLE',
}) => {
  'id': 'r$number',
  'businessProfileId': 'bp',
  'roomNumber': number,
  'roomType': 'DELUXE',
  'floor': 1,
  'capacity': 2,
  'status': status,
  'priceGhs': '450.00',
  'dayPriceGhs': day,
  'bookable': bookable,
  'notBookableText': why,
};

HotelRoom _room(Json row, {bool sells = true}) =>
    HotelRoom.fromJson(row, dayHours: sells ? _hours : null);

class _Hotel extends BusinessServer {
  _Hotel({this.dayStay = true});

  @override
  String get kind => 'HOSPITALITY';

  final bool dayStay;
  final quotes = <String>[];

  /// Refuses the next price with (code, words).
  (String, String)? noDay;

  @override
  Answer read(String path, Map<String, String> query) {
    if (path == '/marketplace/business/BIZ-H') {
      return (
        200,
        {
          'success': true,
          'data': {
            'business': {
              'id': 'bp',
              'bizId': 'BIZ-H',
              'businessName': 'Labadi Beach Hotel',
              'category': 'HOSPITALITY',
              'dayStay': dayStay ? {'from': '09:00', 'until': '17:00'} : null,
            },
            'hotelRooms': [
              _roomRow('101', day: dayStay ? '250.00' : null),
              _roomRow('102', day: null),
            ],
          },
        },
      );
    }
    if (path == '/marketplace/business/BIZ-H/stay-quote') {
      quotes.add(query.entries.map((e) => '${e.key}=${e.value}').join('&'));
      if (noDay case final no?) {
        return (409, {'success': false, 'code': no.$1, 'message': no.$2});
      }
      return (
        200,
        {
          'success': true,
          'nights': 0,
          'guests': 1,
          'payAt': 'HOTEL',
          'rooms': [
            {'roomId': 'r101', 'bookable': true, 'totalGhs': '250.00'},
            {'roomId': 'r102', 'bookable': false, 'reason': 'NO_PRICE'},
          ],
        },
      );
    }
    return (404, {'success': false, 'message': 'Not found'});
  }

  @override
  Answer act(String method, String path, Json body) => (
    201,
    {
      'success': true,
      'reservation': {
        'id': 'res-9',
        'reservationRef': 'RES-9',
        'status': 'PENDING',
        'amountGhs': '250.00',
        'currency': 'GHS',
      },
    },
  );
}

Future<void> _book(
  WidgetTester tester,
  _Hotel hotel, {
  Size size = const Size(430, 1600),
  double text = 1,
}) => showPage(
  tester,
  hotel,
  const HotelBookingScreen(bizId: 'BIZ-H'),
  size: size,
  text: text,
  more: [
    hotelMarketplaceServiceProvider.overrideWithValue(
      HotelMarketplaceService(apiClient: hotel.client),
    ),
    launchEditionServerProvider.overrideWith((ref) => false),
  ],
);

Future<void> _pickToday(WidgetTester tester) async {
  await tapKey(tester, 'hotel-pick-day');
  await tester.tap(find.text('OK'));
  await settle(tester);
}

void main() {
  group('what can be booked', () {
    test('is what the server says, not what the room does today', () {
      final cleaning = _room(_roomRow('1', status: 'CLEANING'));
      expect(cleaning.isBookable, isTrue);
      final closed = _room(
        _roomRow('2', bookable: false, why: 'Closed for repairs'),
      );
      expect(closed.isBookable, isFalse);
      final said = stayRoomStatus(closed, guests: 1);
      expect(said.light, StayRoomLight.closed);
      expect(said.label, 'Closed for repairs');
    });

    test('for the day needs the hotel hours and a price for the day', () {
      final both = _room(_roomRow('1'));
      expect(both.sold(forDay: true).nightly!.label, 'GH₵\u00a0250.00');
      expect(both.nightly!.label, 'GH₵\u00a0450.00');
      final unpriced = _room(_roomRow('2', day: null)).sold(forDay: true);
      expect(unpriced.isBookable, isFalse);
      expect(unpriced.nightly, isNull);
      final off = _room(_roomRow('3'), sells: false);
      expect(off.dayPrice, isNull);
      expect(daysSold([off]), isNull);
      expect(daysSold([unpriced, both]), _hours);
      expect(stayFromDayPriceLabel([both, unpriced]), 'GH₵\u00a0250.00');
    });

    test('the chosen day is said with its hours', () {
      final d = const StayDecision().forKind(_hours);
      expect(d.datesChosen, isFalse);
      final chosen = d.copyWith(checkIn: DateTime(2031, 1, 12));
      expect(chosen.datesChosen, isTrue);
      expect(chosen.when!.words, '12 Jan, 09:00 to 17:00');
      expect(chosen.forKind(null).datesChosen, isFalse);
    });
  });

  testWidgets('a hotel that sells no days never asks night or day', (
    tester,
  ) async {
    await _book(tester, _Hotel(dayStay: false));
    expect(find.byType(StayDateRibbon), findsOneWidget);
    expect(find.byType(StayKindSwitch), findsNothing);
  });

  testWidgets('day: priced for that day, then requested once', (tester) async {
    final hotel = _Hotel();
    await _book(tester, hotel);
    await tapKey(tester, 'stay-kind-day');
    expect(find.byType(StayDateRibbon), findsNothing);
    expect(find.text('Choose a day, 09:00 to 17:00'), findsOneWidget);
    expect(hotel.quotes, isEmpty);

    await _pickToday(tester);
    final now = DateTime.now();
    final sent = DateFormat('yyyy-MM-dd').format(now);
    final words = '${DateFormat('d MMM').format(now)}, 09:00 to 17:00';
    expect(hotel.quotes, ['day=$sent&guests=1']);
    expect(find.text(words), findsOneWidget);

    await tester.tap(find.text('101'));
    await settle(tester);
    await tester.ensureVisible(find.text('Select this room'));
    await tester.pump();
    await tester.tap(find.text('Select this room'));
    await settle(tester);
    expect(find.text('GH₵\u00a0250.00 · for the day'), findsOneWidget);
    expect(find.textContaining('night'), findsNothing);

    final ask = find.text('Request stay');
    await tester.tap(ask);
    await tester.tap(ask, warnIfMissed: false);
    for (var i = 0; i < 4; i++) {
      await settle(tester);
    }
    expect(hotel.said, hasLength(1));
    expect(hotel.last.path, '/marketplace/business/BIZ-H/reservations');
    expect(hotel.last.body, {
      'roomId': 'r101',
      'stay': 'DAY',
      'day': sent,
      'partySize': 1,
    });
    expect(find.text('Your stay is requested'), findsOneWidget);
    expect(find.textContaining('09:00 to 17:00'), findsWidgets);
    expect(find.textContaining('night'), findsNothing);
  });

  testWidgets('a day that is too late is said in the server words', (
    tester,
  ) async {
    final hotel = _Hotel()
      ..noDay = ('DAY_STAY_TOO_LATE', 'It is too late for today.');
    await _book(tester, hotel);
    await tapKey(tester, 'stay-kind-day');
    await _pickToday(tester);
    expect(find.textContaining('It is too late for today.'), findsWidgets);
    expect(hotel.said, isEmpty);
  });

  testWidgets('back to nights asks for the dates again', (tester) async {
    final hotel = _Hotel();
    await _book(tester, hotel);
    await tapKey(tester, 'stay-kind-day');
    await _pickToday(tester);
    await tapKey(tester, 'stay-kind-night');
    expect(find.byType(StayDateRibbon), findsOneWidget);
    expect(
      find.text('Pick your dates first to see which rooms are free.'),
      findsOneWidget,
    );
    expect(hotel.quotes, hasLength(1));
  });

  testWidgets('fits a narrow phone with large words', (tester) async {
    await _book(tester, _Hotel(), size: const Size(320, 2200), text: 1.6);
    await tapKey(tester, 'stay-kind-day');
    expect(byKey('hotel-pick-day'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
