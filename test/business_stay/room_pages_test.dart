// The rooms and prices of a hotel: each hotel prices its own way, one question
// at a time, and nothing it does not sell is shown.

import 'package:azaman/business_stay/room_data.dart';
import 'package:azaman/business_stay/rooms_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';

Json _room(
  String id,
  String number, {
  String type = 'DELUXE',
  Object? price = 450,
  Object? weekend,
  Object? day,
  String status = 'AVAILABLE',
  bool retired = false,
  List<Json> blocks = const [],
}) => {
  'id': id,
  'roomNumber': number,
  'roomType': type,
  'capacity': 2,
  'status': status,
  'amenities': ['Fan'],
  'imageUrls': <String>[],
  'basePriceGhs': price,
  'weekendPriceGhs': weekend,
  'dayPriceGhs': day,
  'retired': retired,
  'blocks': blocks,
};

/// Answers as routes/businessOSRoutes.js does for a hotel.
class _Hotel extends BusinessServer {
  _Hotel({super.rights, super.owner});

  @override
  String get kind => 'HOSPITALITY';

  Json choices = {
    'weekendPriceOn': false,
    'weekendNights': [5, 6],
    'checkInTime': null,
    'checkOutTime': null,
    'dayStayOn': false,
    'dayStayFrom': null,
    'dayStayUntil': null,
  };
  List<Json> calendar = [];
  Json? statusReply;
  final rooms = <String, Json>{
    'r1': _room('r1', '101'),
    'r2': _room('r2', '102', status: 'CLEANING'),
    'r3': _room('r3', '201', type: 'STANDARD', price: null),
    'r4': _room('r4', 'Garden room', retired: true),
  };

  @override
  Answer read(String path, Map<String, String> query) => switch (path) {
    '/hotel/rooms' => (200, {'success': true, 'rooms': rooms.values.toList()}),
    '/hotel/settings' => (200, {'success': true, 'settings': choices}),
    '/hotel/rate-calendar' => (
      200,
      {
        'data': {'calendar': calendar},
      },
    ),
    _ => (404, {'success': false, 'message': 'No $path'}),
  };

  @override
  Answer act(String method, String path, Json body) {
    if (path == '/hotel/settings') {
      choices = {...choices, ...body};
      return (200, {'success': true, 'settings': choices});
    }
    if (path == '/hotel/rooms/bulk') {
      return (
        200,
        {
          'data': {
            'count': 3,
            'skipped': ['102'],
          },
        },
      );
    }
    final parts = path.split('/');
    if (path.endsWith('/status') && rooms.containsKey(parts[3])) {
      if (statusReply case final reply?) return (200, reply);
      rooms[parts[3]] = {...rooms[parts[3]]!, ...body};
      return (200, {'success': true, 'room': rooms[parts[3]]});
    }
    if (parts.length == 4 && rooms.containsKey(parts[3])) {
      rooms[parts[3]] = {...rooms[parts[3]]!, ...body};
      return (200, {'data': rooms[parts[3]]});
    }
    if (path.endsWith('/retire')) {
      rooms[parts[3]] = {...rooms[parts[3]]!, 'retired': true};
    }
    return (200, {'success': true, 'data': <String, dynamic>{}});
  }
}

Future<void> _show(
  WidgetTester tester,
  _Hotel hotel, {
  double text = 1,
  Size size = const Size(390, 844),
}) => showPage(
  tester,
  hotel,
  const RoomsScreen(businessId: 'b1'),
  text: text,
  size: size,
);

void main() {
  testWidgets(
    'room details preserve existing amenities and distinguish shared facilities',
    (tester) async {
      final hotel = _Hotel();
      await _show(tester, hotel);
      await tapKey(tester, 'room-r1');
      await tapKey(tester, 'room-details');
      await tapKey(tester, 'room-has-row');
      await tapKey(tester, 'room-has-Shared bathroom');
      await tapKey(tester, 'room-has-Own bathroom');
      await tapKey(tester, 'room-has-Kitchenette');
      await tapKey(tester, 'room-next');
      expect(hotel.last.body['amenities'], [
        'Fan',
        'Own bathroom',
        'Kitchenette',
      ]);
    },
  );

  testWidgets('rooms stand by type and say how they are now', (tester) async {
    await _show(tester, _Hotel());
    expect(find.text('Room 101'), findsOneWidget);
    expect(find.textContaining('450.00'), findsNWidgets(2));
    expect(find.text('Being cleaned'), findsOneWidget);
    expect(find.text('No price, so nobody can book it'), findsOneWidget);
    expect(find.text('Garden room'), findsNothing);
    await tapKey(tester, 'rooms-away');
    expect(find.text('Garden room'), findsOneWidget);
  });

  testWidgets('adding asks five things and saves once', (tester) async {
    final hotel = _Hotel();
    await _show(tester, hotel);
    await tapKey(tester, 'room-add');
    await typeIn(tester, 'room-number', '103');
    await tapKey(tester, 'room-next');
    await tapKey(tester, 'room-type-Deluxe');
    await tapKey(tester, 'room-next');
    await tapKey(tester, 'room-sleeps-2');
    await tapKey(tester, 'room-next');
    await tapKey(tester, 'room-beds-One king bed');
    await tapKey(tester, 'room-next');
    expect(hotel.said, isEmpty);
    await typeIn(tester, 'room-price', '500');
    await tapKey(tester, 'room-next');
    expect(hotel.said, hasLength(1));
    expect(hotel.last.path, '/hotel/rooms');
    expect(hotel.last.body, {
      'roomNumber': '103',
      // The word this hotel's rooms have already, not a second "Deluxe".
      'roomType': 'DELUXE',
      'capacity': 2,
      'bedConfig': 'One king bed',
      'basePriceGhs': '500.00',
    });
    expect(find.text('The room is added.'), findsOneWidget);
  });

  testWidgets('several alike go in one save, and numbers it had are named', (
    tester,
  ) async {
    final hotel = _Hotel();
    await _show(tester, hotel);
    await tapKey(tester, 'room-add');
    await tapKey(tester, 'room-several');
    await typeIn(tester, 'room-number', '102');
    await typeIn(tester, 'room-last', '105');
    await tapKey(tester, 'room-next');
    await tapKey(tester, 'room-type-Suite');
    await tapKey(tester, 'room-next');
    await tapKey(tester, 'room-sleeps-4');
    await tapKey(tester, 'room-next');
    await tapKey(tester, 'room-next');
    await typeIn(tester, 'room-price', '900');
    expect(find.text('Add 4 rooms'), findsOneWidget);
    await tapKey(tester, 'room-next');
    expect(hotel.last.path, '/hotel/rooms/bulk');
    expect(hotel.last.body['startNumber'], 102);
    expect(hotel.last.body['endNumber'], 105);
    expect(
      find.text('3 rooms are added. You had 102 already.'),
      findsOneWidget,
    );
  });

  testWidgets('a number the hotel has goes back to that question', (
    tester,
  ) async {
    final hotel = _Hotel();
    await _show(tester, hotel);
    await tapKey(tester, 'room-add');
    await typeIn(tester, 'room-number', '101');
    await tapKey(tester, 'room-next');
    await tapKey(tester, 'room-type-Deluxe');
    await tapKey(tester, 'room-next');
    await tapKey(tester, 'room-sleeps-2');
    await tapKey(tester, 'room-next');
    await tapKey(tester, 'room-next');
    await typeIn(tester, 'room-price', '500');
    hotel.refuse = (409, 'ROOM_NUMBER_TAKEN', 'You already have a room 101.');
    await tapKey(tester, 'room-next');
    expect(find.text('You already have a room 101.'), findsOneWidget);
    expect(byKey('room-number'), findsOneWidget);
  });

  testWidgets('a hotel with one price a night sees no other price', (
    tester,
  ) async {
    await _show(tester, _Hotel());
    await tapKey(tester, 'room-r1');
    expect(find.text('A night'), findsOneWidget);
    expect(find.text('A weekend night'), findsNothing);
    expect(find.text('For the day'), findsNothing);
  });

  testWidgets('the weekend price is the hotel’s own switch and nights', (
    tester,
  ) async {
    final hotel = _Hotel();
    await _show(tester, hotel);
    await tapKey(tester, 'rooms-prices');
    expect(byKey('price-DELUXE-WEEKEND'), findsNothing);
    await tapKey(tester, 'price-weekend');
    expect(hotel.last.body, {'weekendPriceOn': true});
    expect(find.text('Friday and Saturday nights'), findsOneWidget);
    await tapKey(tester, 'price-weekend-nights');
    await tapKey(tester, 'night-Sunday');
    await tapKey(tester, 'price-save');
    expect(hotel.last.body, {
      'weekendNights': [0, 5, 6],
    });
    await tapKey(tester, 'price-DELUXE-WEEKEND');
    await typeIn(tester, 'price-typed', '600');
    await tapKey(tester, 'price-save');
    expect(hotel.last.path, '/hotel/room-price');
    expect(hotel.last.body, {
      'kind': 'WEEKEND',
      'roomType': 'DELUXE',
      'priceGhs': '600.00',
    });
  });

  testWidgets('rooms for the day ask for the hours before they are on', (
    tester,
  ) async {
    final hotel = _Hotel();
    await _show(tester, hotel);
    await tapKey(tester, 'rooms-prices');
    await tapKey(tester, 'price-day');
    expect(hotel.said, isEmpty);
    Future<void> choose(String key) async {
      await tapKey(tester, key);
      await tester.tap(find.text('OK'));
      await settle(tester);
    }

    await choose('time-from');
    await choose('time-until');
    // This hotel never said when night guests come and leave.
    await tapKey(tester, 'price-save');
    expect(find.text('When do night guests come and leave?'), findsOneWidget);
    await choose('time-in');
    await choose('time-out');
    await tapKey(tester, 'price-save');
    expect(hotel.last.body, {
      'dayStayOn': true,
      'dayStayFrom': '09:00',
      'dayStayUntil': '17:00',
      'checkInTime': '14:00',
      'checkOutTime': '11:00',
    });
    expect(find.text('09:00 to 17:00'), findsOneWidget);
    expect(find.text('Not sold'), findsWidgets);
    await tapKey(tester, 'price-day');
    expect(hotel.last.body, {'dayStayOn': false});
  });

  testWidgets('a switch the server refused stays off and says why', (
    tester,
  ) async {
    final hotel = _Hotel();
    await _show(tester, hotel);
    await tapKey(tester, 'rooms-prices');
    hotel.refuse = (403, 'FORBIDDEN', 'You cannot change prices.');
    await tapKey(tester, 'price-weekend');
    expect(find.text('You cannot change prices.'), findsOneWidget);
    expect(byKey('price-weekend-nights'), findsNothing);
  });

  testWidgets('somebody who may only look finds nothing to change', (
    tester,
  ) async {
    await _show(
      tester,
      _Hotel(owner: false, rights: const ['hotel.rooms.view']),
    );
    expect(byKey('room-add'), findsNothing);
    expect(byKey('rooms-prices'), findsNothing);
    await tapKey(tester, 'room-r1');
    expect(byKey('room-close'), findsNothing);
    expect(byKey('room-maintenance'), findsNothing);
    await tapKey(tester, 'room-details');
    expect(byKey('room-away'), findsNothing);
    expect(byKey('room-picture-add'), findsNothing);
  });

  testWidgets('maintenance changes only the confirmed room status', (
    tester,
  ) async {
    final hotel = _Hotel();
    hotel.rooms['r1']!['blocks'] = [
      {'id': 'b', 'firstDay': '2030-01-03', 'lastDay': '2030-01-04'},
    ];
    await _show(tester, hotel);
    await tapKey(tester, 'room-r1');
    await tapKey(tester, 'room-maintenance');
    expect(hotel.said, isEmpty);
    await tester.tap(find.text('Start maintenance'));
    await settle(tester);
    expect(hotel.last.method, 'PATCH');
    expect(hotel.last.path, '/hotel/rooms/r1/status');
    expect(hotel.last.body, {'status': 'MAINTENANCE'});
    expect(find.text('End maintenance'), findsOneWidget);
    await tapKey(tester, 'room-maintenance');
    expect(hotel.said, hasLength(1));
    await tester.tap(find.text('Mark ready'));
    await settle(tester);
    expect(hotel.said, hasLength(2));
    expect(hotel.last.body, {'status': 'AVAILABLE'});
    expect(find.text('Close for maintenance'), findsOneWidget);
    expect(byKey('closed-b'), findsOneWidget);
  });

  testWidgets('a different room cannot confirm maintenance', (tester) async {
    final hotel = _Hotel()
      ..statusReply = {
        'success': true,
        'room': _room('r2', '102', status: 'MAINTENANCE'),
      };
    await _show(tester, hotel);
    await tapKey(tester, 'room-r1');
    await tapKey(tester, 'room-maintenance');
    await tester.tap(find.text('Start maintenance'));
    await settle(tester);
    expect(hotel.said, hasLength(1));
    expect(find.text('Room 101 is out of service.'), findsNothing);
    expect(find.text('Close for maintenance'), findsOneWidget);
  });

  test('maintenance leaves held, retired and unknown rooms alone', () {
    for (final row in [
      _room('r', '101', retired: true, status: 'MAINTENANCE'),
      _room('r', '101')..['currentReservationId'] = 'guest',
      for (final status in ['OCCUPIED', 'RESERVED', 'CLEANING', ''])
        _room('r', '101', status: status),
    ]) {
      expect(Room.fromJson(row).canChangeMaintenance, isFalse);
    }
  });

  testWidgets('a room is put away after a word, and comes back', (
    tester,
  ) async {
    final hotel = _Hotel();
    await _show(tester, hotel);
    await tapKey(tester, 'room-r1');
    await tapKey(tester, 'room-details');
    await tapKey(tester, 'room-away');
    expect(hotel.said, isEmpty);
    await tester.tap(find.text('Put it away'));
    await settle(tester);
    expect(hotel.last.path, '/hotel/rooms/r1/retire');
    expect(byKey('room-back'), findsOneWidget);
    await tapKey(tester, 'room-back');
    expect(hotel.last.path, '/hotel/rooms/r1/bring-back');
  });

  testWidgets('one price for every room asks which price, then how much', (
    tester,
  ) async {
    final hotel = _Hotel()
      ..choices = {
        'weekendPriceOn': false,
        'weekendNights': [5, 6],
        'checkInTime': '14:00',
        'checkOutTime': '11:00',
        'dayStayOn': true,
        'dayStayFrom': '12:00',
        'dayStayUntil': '13:30',
      };
    await _show(tester, hotel);
    await tapKey(tester, 'rooms-prices');
    // The day fits between check-out and check-in, so nothing is said.
    expect(byKey('price-clash'), findsNothing);
    await tapKey(tester, 'price-every');
    expect(byKey('price-kind-WEEKEND'), findsNothing);
    await tapKey(tester, 'price-kind-DAY');
    await typeIn(tester, 'price-typed', '180');
    await tester.tap(byKey('price-save'));
    await tester.tap(byKey('price-save'), warnIfMissed: false);
    await settle(tester);
    expect(hotel.said, hasLength(1));
    expect(hotel.last.path, '/hotel/room-price');
    expect(hotel.last.body, {
      'kind': 'DAY',
      'allRooms': true,
      'priceGhs': '180.00',
    });
  });

  testWidgets('hours that touch the night are said in a plain sentence', (
    tester,
  ) async {
    final hotel = _Hotel()
      ..choices = {
        'weekendPriceOn': false,
        'weekendNights': [5, 6],
        'checkInTime': '14:00',
        'checkOutTime': '11:00',
        'dayStayOn': true,
        'dayStayFrom': '11:00',
        'dayStayUntil': '17:00',
      };
    await _show(tester, hotel);
    await tapKey(tester, 'rooms-prices');
    const why =
        'A room let for the day cannot be let for that night too: the day '
        'ends at 17:00 and night guests come from 14:00.';
    expect(find.text(why), findsOneWidget);
    await tapKey(tester, 'price-day-hours');
    expect(find.text(why), findsOneWidget);
  });

  testWidgets('who may only price sets one room’s price', (tester) async {
    final hotel = _Hotel(owner: false, rights: const ['hotel.rates.manage']);
    await _show(tester, hotel);
    await tapKey(tester, 'room-r1');
    expect(byKey('room-close'), findsNothing);
    await tapKey(tester, 'room-price');
    await typeIn(tester, 'price-typed', '480');
    await tapKey(tester, 'price-save');
    expect(hotel.last.path, '/hotel/room-price');
    expect(hotel.last.body, {
      'kind': 'NIGHT',
      'roomId': 'r1',
      'priceGhs': '480.00',
    });
  });

  testWidgets('a night priced for every room is one line and clears as one', (
    tester,
  ) async {
    Json cell(String whose) => {
      'hasOverride': true,
      'overrideFor': whose,
      'overrideNote': whose == 'ALL' ? 'Christmas' : null,
      'samePrice': true,
      'priceGhs': whose == 'ALL' ? '900.00' : '650.00',
    };
    final hotel = _Hotel()
      ..calendar = [
        {
          'date': '2027-12-24',
          'cells': {'DELUXE': cell('ALL'), 'STANDARD': cell('ALL')},
        },
        {
          'date': '2027-12-25',
          'cells': {'DELUXE': cell('ALL'), 'STANDARD': cell('TYPE')},
        },
      ];
    await _show(tester, hotel);
    await tapKey(tester, 'rooms-prices');
    expect(find.text('Every room · Christmas'), findsOneWidget);
    expect(byKey('special-STANDARD-2027-12-25'), findsOneWidget);
    await tapKey(tester, 'special-all-2027-12-24');
    expect(
      find.textContaining('Prices of single types for those nights go too.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Usual price'));
    await settle(tester);
    expect(hotel.last.path, '/hotel/rates');
    expect(hotel.last.body, {
      'from': '2027-12-24',
      'to': '2027-12-25',
      'allRooms': true,
      'clear': true,
    });
    await tapKey(tester, 'special-STANDARD-2027-12-25');
    await tester.tap(find.text('Usual price'));
    await settle(tester);
    expect(hotel.last.body['roomType'], 'STANDARD');
  });

  test('a price of single rooms is said so and clears with their type', () {
    final all = SpecialNights.of([
      {
        'date': '2027-01-01',
        'cells': {
          'DELUXE': {
            'hasOverride': false,
            'overrideFor': 'ROOM',
            'samePrice': false,
            'priceGhs': '450.00',
          },
        },
      },
    ]);
    expect(all.single.name, 'Some rooms of Deluxe');
    expect(all.single.price, isNull);
    expect(all.single.meant.sent, {'roomType': 'DELUXE'});
  });

  testWidgets('large words fit on a small phone', (tester) async {
    final hotel = _Hotel()
      ..choices = {
        'weekendPriceOn': true,
        'weekendNights': [5, 6, 0],
        'checkInTime': '14:00',
        'checkOutTime': '11:00',
        'dayStayOn': true,
        'dayStayFrom': '09:00',
        'dayStayUntil': '17:00',
      };
    await _show(tester, hotel, text: 1.6, size: const Size(320, 640));
    await tapKey(tester, 'rooms-prices');
    await tapKey(tester, 'price-STANDARD-DAY');
    expect(tester.takeException(), isNull);
  });

  test('nights in a row with one price are one line', () {
    Json night(String date, String price) => {
      'date': date,
      'cells': {
        'DELUXE': {'hasOverride': true, 'samePrice': true, 'priceGhs': price},
        'STANDARD': {'hasOverride': false, 'priceGhs': '200.00'},
      },
    };
    final all = SpecialNights.of([
      night('2026-12-30', '900.00'),
      night('2026-12-31', '900.00'),
      night('2027-01-01', '900.00'),
      night('2027-01-02', '700.00'),
    ]);
    expect(all, hasLength(2));
    expect(all.first.nights, '30 Dec to 1 Jan');
    expect(all.last.nights, 'Night of 2 Jan');
  });
}
