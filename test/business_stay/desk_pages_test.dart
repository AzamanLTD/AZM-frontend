// The hotel's daily work: requests that wait are answered with one tap, one
// reason or other dates; a walk-in gets a room one question at a time; the desk
// says who is late and what another room costs before anything is saved.

import 'package:azaman/business_stay/desk_data.dart';
import 'package:azaman/business_stay/request_screen.dart';
import 'package:azaman/business_stay/request_steps.dart';
import 'package:azaman/business_stay/walk_in_steps.dart';
import 'package:azaman/models/stay_when.dart';
import 'package:azaman/screens/worker/hotel/front_desk_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';

Json _ask(
  String id, {
  String guest = 'Ama K',
  bool day = false,
  bool account = true,
  String waitingFor = 'BUSINESS',
  Json? other,
  String? note,
}) => {
  'id': id,
  'reservationRef': 'RSV-$id',
  'status': 'PENDING',
  'kind': day ? 'DAY' : 'NIGHT',
  if (day) ...{'from': '09:00', 'until': '17:00'},
  'startDatetime': day
      ? '2031-01-12T09:00:00.000Z'
      : '2031-01-12T14:00:00.000Z',
  'endDatetime': day ? '2031-01-12T17:00:00.000Z' : '2031-01-14T11:00:00.000Z',
  'partySize': 2,
  'guest': {'name': guest, 'phone': '+233241234567', 'hasAzaman': account},
  'room': {'id': 'r1', 'roomNumber': '101', 'roomType': 'DELUXE'},
  'amountGhs': 900,
  'note': note,
  'waitingFor': waitingFor,
  'answerBy': '2031-01-11T12:00:00.000Z',
  'otherDates': other,
};

const _offered = {
  'startDatetime': '2031-01-20T14:00:00.000Z',
  'endDatetime': '2031-01-22T11:00:00.000Z',
  'priceGhs': '950.00',
  'message': 'We are full that week.',
};

Json _stay(
  String id,
  String guest, {
  String status = 'CHECKED_IN',
  bool day = false,
  bool late = false,
  bool account = true,
  String number = '101',
}) => {
  'id': id,
  'status': status,
  'kind': day ? 'DAY' : 'NIGHT',
  if (day) ...{'from': '09:00', 'until': '17:00'},
  'startDatetime': day
      ? '2031-01-12T09:00:00.000Z'
      : '2031-01-12T14:00:00.000Z',
  'endDatetime': day ? '2031-01-12T17:00:00.000Z' : '2031-01-14T11:00:00.000Z',
  'partySize': 2,
  'lateDeparture': late,
  'amountGhs': '900.00',
  'customer': {'username': guest},
  'guest': {'name': guest, 'hasAzaman': account},
  'room': {'id': 'room-$id', 'roomNumber': number, 'status': 'AVAILABLE'},
};

class _Desk extends BusinessServer {
  _Desk({super.rights, super.owner, this.waiting = const []});

  @override
  String get kind => 'HOSPITALITY';

  List<Json> waiting;
  bool dayOn = true;
  Json? walkInOverride;
  Json desk = {};
  final asked = <String>[];

  List<Json> rooms = [
    {
      'id': 'r1',
      'roomNumber': '101',
      'roomType': 'DELUXE',
      'capacity': 2,
      'status': 'AVAILABLE',
      'dayPriceGhs': 250,
      'basePriceGhs': 450,
      'ready': true,
      'bookable': true,
      'stayPriceGhs': '900.00',
    },
    {
      'id': 'r2',
      'roomNumber': '102',
      'roomType': 'DELUXE',
      'capacity': 2,
      'status': 'CLEANING',
      'ready': false,
      'bookable': true,
      'stayPriceGhs': '900.00',
    },
    {
      'id': 'r3',
      'roomNumber': '103',
      'roomType': 'STANDARD',
      'capacity': 2,
      'status': 'AVAILABLE',
      'ready': true,
      'bookable': false,
      'notBookableText': 'Somebody has this room on one of those nights.',
      'stayPriceGhs': '600.00',
    },
  ];

  @override
  Answer read(String path, Map<String, String> query) {
    asked.add(
      query.isEmpty
          ? path
          : '$path?${query.entries.map((e) => '${e.key}=${e.value}').join('&')}',
    );
    return switch (path) {
      '/reservations/waiting' =>
        rights.contains('*') || rights.any(answerRights.contains)
            ? (200, {'success': true, 'waiting': waiting})
            : (403, {'success': false, 'message': 'Not yours'}),
      '/hotel/rooms' => (200, {'success': true, 'rooms': rooms}),
      '/hotel/settings' => (
        200,
        {
          'success': true,
          'settings': {
            'weekendPriceOn': false,
            'weekendNights': [5, 6],
            'dayStayOn': dayOn,
            'dayStayFrom': '09:00',
            'dayStayUntil': '17:00',
          },
        },
      ),
      '/hotel/front-desk' => (200, {'success': true, 'overview': desk}),
      '/marketplace/checkin/search' =>
        query['azamanId'] == 'AZM-000000123'
            ? (
                200,
                {
                  'customer': {'id': 77, 'username': 'kojo.m'},
                  'reservations': <Json>[],
                },
              )
            : (400, {'success': false, 'message': 'Customer not found.'}),
      _ => (404, {'success': false, 'message': 'No $path'}),
    };
  }

  @override
  Answer act(String method, String path, Json body) {
    if (path == '/hotel/front-desk/walk-in') {
      final day = body['stay'] == 'DAY';
      return (
        200,
        {
          'data': {
            'id': 'stay-101',
            'businessProfileId': 'b1',
            'serviceItemId': body['roomId'],
            'customerId': body['customerId'],
            'guestName': body['guestName'],
            'partySize': body['partySize'],
            'depositGhs': body['depositGhs'],
            'currency': 'GHS',
            'amountGhs': '900',
            'startDatetime': day
                ? '2031-01-12T10:00:00Z'
                : '2031-01-12T00:00:00Z',
            'endDatetime': day
                ? '2031-01-12T17:00:00Z'
                : '2031-01-14T00:00:00Z',
            'status': 'CHECKED_IN',
            'kind': day ? 'DAY' : 'NIGHT',
            ...?walkInOverride,
          },
        },
      );
    }
    if (path.startsWith('/reservations/')) waiting = [];
    return (200, {'success': true});
  }
}

Future<void> _openRequest(
  WidgetTester tester,
  _Desk desk, {
  String id = 'q1',
  double text = 1,
  Size size = const Size(390, 844),
}) => showPage(
  tester,
  desk,
  RequestScreen(businessId: 'b1', requestId: id),
  text: text,
  size: size,
);

Future<void> _openWalkIn(
  WidgetTester tester,
  _Desk desk, {
  double text = 1,
  Size size = const Size(390, 844),
}) => showPage(
  tester,
  desk,
  WalkInSteps(businessId: 'b1', today: DateTime(2031, 1, 12)),
  text: text,
  size: size,
);

/// Walks to the rooms with a name and two nights.
Future<void> _toRooms(WidgetTester tester) async {
  await typeIn(tester, 'walk-name', 'Yaa Asante');
  await tapKey(tester, 'walk-next');
  await tapKey(tester, 'walk-next');
  await tapKey(tester, 'walk-nights-2 nights');
  await tapKey(tester, 'walk-next');
  await tapKey(tester, 'walk-people-2');
  await tapKey(tester, 'walk-next');
}

void main() {
  group('a request', () {
    testWidgets('says who, when, how much and until when', (tester) async {
      await _openRequest(
        tester,
        _Desk(waiting: [_ask('q1', note: 'Late, after 21:00.')]),
      );
      expect(find.text('Ama K'), findsOneWidget);
      expect(find.text('12 Jan to 14 Jan · 2 nights'), findsOneWidget);
      expect(find.text('Room 101, Deluxe'), findsOneWidget);
      expect(find.text('GH₵\u00a0900.00'), findsOneWidget);
      expect(find.text('Late, after 21:00.'), findsOneWidget);
      expect(find.textContaining('Answer by 12:00'), findsOneWidget);
    });

    testWidgets('a room for the day never speaks of nights', (tester) async {
      await _openRequest(tester, _Desk(waiting: [_ask('q1', day: true)]));
      expect(find.text('12 Jan, 09:00 to 17:00'), findsOneWidget);
      expect(find.textContaining('night'), findsNothing);
      expect(find.text('Offer another day'), findsOneWidget);
    });

    testWidgets('accepting sends once, even on a double tap', (tester) async {
      final desk = _Desk(waiting: [_ask('q1')]);
      await _openRequest(tester, desk);
      await tester.ensureVisible(byKey('request-accept'));
      await tester.pump();
      await tester.tap(byKey('request-accept'));
      await tester.tap(byKey('request-accept'), warnIfMissed: false);
      await settle(tester);
      expect(desk.said, hasLength(1));
      expect(desk.last.method, 'PATCH');
      expect(desk.last.path, '/reservations/q1/confirm');
      expect(desk.last.body, isEmpty);
    });

    testWidgets('a refusal is shown in the server\'s words', (tester) async {
      final desk = _Desk(waiting: [_ask('q1')])
        ..refuse = (409, 'ROOM_TAKEN', 'Somebody has that room now.');
      await _openRequest(tester, desk);
      await tapKey(tester, 'request-accept');
      expect(find.text('Somebody has that room now.'), findsOneWidget);
      expect(byKey('request-accept'), findsOneWidget);
    });

    testWidgets('declining asks why and sends the reason', (tester) async {
      final desk = _Desk(waiting: [_ask('q1')]);
      await _openRequest(tester, desk);
      await tapKey(tester, 'request-decline');
      await tapKey(tester, 'decline-send');
      expect(desk.said, isEmpty);
      await tapKey(tester, 'decline-why-We are full on those dates');
      await tapKey(tester, 'decline-send');
      expect(desk.said, hasLength(1));
      expect(desk.last.path, '/reservations/q1/decline');
      expect(desk.last.body, {'reason': 'We are full on those dates'});
    });

    testWidgets('other dates go out as days, with words to the guest', (
      tester,
    ) async {
      final desk = _Desk(waiting: [_ask('q1')]);
      final asked = StayRequest.fromJson(_ask('q1'));
      final api = DeskApi(desk.client, 'b1');
      await api.offer(
        asked.id,
        StayWhen.nights(DateTime(2031, 1, 20), DateTime(2031, 1, 22)),
        message: 'We are full that week.',
      );
      expect(desk.last.path, '/reservations/q1/propose-reschedule');
      expect(desk.last.body, {
        'proposedStartDatetime': '2031-01-20',
        'proposedEndDatetime': '2031-01-22',
        'message': 'We are full that week.',
      });
      await api.offer(
        asked.id,
        StayWhen.day(DateTime(2031, 1, 20), from: '09:00', until: '17:00'),
      );
      expect(desk.last.body, {'proposedStartDatetime': '2031-01-20'});
    });

    testWidgets('another day is picked, priced and offered', (tester) async {
      final desk = _Desk(waiting: [_ask('q1', day: true)]);
      await showPage(
        tester,
        desk,
        OfferSteps(
          businessId: 'b1',
          today: DateTime(2031, 1, 5),
          request: StayRequest.fromJson(_ask('q1', day: true)),
        ),
      );
      await tapKey(tester, 'offer-dates');
      await tester.tap(find.text('20'));
      await tester.tap(find.text('OK'));
      await settle(tester);
      expect(find.text('20 Jan, 09:00 to 17:00'), findsOneWidget);
      expect(find.text('They would pay GH₵\u00a0900.00.'), findsOneWidget);
      expect(desk.asked, contains('/hotel/rooms?day=2031-01-20'));
      await tapKey(tester, 'offer-next');
      await tapKey(tester, 'offer-send');
      expect(desk.last.body, {'proposedStartDatetime': '2031-01-20'});
      expect(desk.said, hasLength(1));
    });

    testWidgets('while the guest thinks there is nothing to accept', (
      tester,
    ) async {
      final desk = _Desk(
        waiting: [_ask('q1', waitingFor: 'GUEST', other: _offered)],
      );
      await _openRequest(tester, desk);
      expect(find.text('Waiting for the guest'), findsOneWidget);
      expect(find.text('20 Jan to 22 Jan · 2 nights'), findsOneWidget);
      expect(byKey('request-accept'), findsNothing);
      expect(byKey('request-offer'), findsNothing);
      await tapKey(tester, 'request-take-back');
      await tester.tap(find.text('Take them back'));
      await settle(tester);
      expect(desk.last.path, '/reservations/q1/respond-reschedule');
      expect(desk.last.body, {'accept': false});
    });

    testWidgets('a guest without an account is called, not asked in the app', (
      tester,
    ) async {
      await _openRequest(tester, _Desk(waiting: [_ask('q1', account: false)]));
      expect(byKey('request-offer'), findsNothing);
      expect(
        find.textContaining('Call them about other dates'),
        findsOneWidget,
      );
      expect(byKey('request-call'), findsOneWidget);
    });

    testWidgets(
      'a refused refresh removes guest details and actions until a successful read',
      (tester) async {
        final rights = ['reservations.manage'];
        final desk = _Desk(owner: false, rights: rights, waiting: [_ask('q1')]);
        await _openRequest(tester, desk);
        final scope = ProviderScope.containerOf(
          tester.element(find.byType(RequestScreen)),
          listen: false,
        );
        expect(find.text('Ama K'), findsOneWidget);
        rights.clear();
        scope.invalidate(waitingProvider('b1'));
        await settle(tester);
        expect(find.text('Ama K'), findsNothing);
        expect(byKey('request-accept'), findsNothing);
        expect(byKey('request-call'), findsNothing);
        rights.add('reservations.manage');
        scope.invalidate(waitingProvider('b1'));
        await settle(tester);
        expect(find.text('Ama K'), findsOneWidget);
        expect(byKey('request-accept'), findsOneWidget);
        expect(desk.said, isEmpty);
      },
    );

    for (final action in ['decline', 'offer']) {
      testWidgets('an open $action step hides guest details after withdrawal', (
        tester,
      ) async {
        final desk = _Desk(waiting: [_ask('q1')]);
        await _openRequest(tester, desk);
        final scope = ProviderScope.containerOf(
          tester.element(find.byType(RequestScreen)),
          listen: false,
        );
        await tapKey(tester, 'request-$action');
        expect(
          action == 'offer' ? byKey('offer-dates') : byKey('decline-words'),
          findsOneWidget,
        );
        desk.waiting = [];
        scope.invalidate(waitingProvider('b1'));
        await settle(tester);
        expect(find.textContaining('Go back to check'), findsOneWidget);
        expect(find.textContaining('Ama K'), findsNothing);
        expect(byKey('decline-words'), findsNothing);
        expect(byKey('offer-dates'), findsNothing);
        expect(desk.said, isEmpty);
      });
    }

    testWidgets('a denied decline rechecks the request before another answer', (
      tester,
    ) async {
      final rights = ['reservations.manage'];
      final desk = _Desk(owner: false, rights: rights, waiting: [_ask('q1')]);
      await _openRequest(tester, desk);
      await tapKey(tester, 'request-decline');
      await tapKey(tester, 'decline-why-We are full on those dates');
      rights.clear();
      desk.refuse = (403, 'FORBIDDEN', 'Not yours');
      await tapKey(tester, 'decline-send');
      expect(desk.said, hasLength(1));
      expect(find.textContaining('Go back to check'), findsOneWidget);
      expect(byKey('decline-send'), findsNothing);
      expect(find.textContaining('Ama K'), findsNothing);
    });

    testWidgets('a settled one says so and leads to the desk', (tester) async {
      await _openRequest(tester, _Desk(), id: 'gone');
      expect(find.text('Nothing waits for you here'), findsOneWidget);
      expect(byKey('request-accept'), findsNothing);
      await tapKey(tester, 'request-desk');
      expect(byKey('front-desk-title'), findsOneWidget);
    });

    testWidgets('a worker with the right answers as the owner does', (
      tester,
    ) async {
      final desk = _Desk(
        waiting: [_ask('q1')],
        owner: false,
        rights: const ['reservations.manage'],
      );
      await _openRequest(tester, desk);
      await tapKey(tester, 'request-accept');
      expect(desk.last.path, '/reservations/q1/confirm');
    });

    testWidgets('fits a small phone with large words', (tester) async {
      await _openRequest(
        tester,
        _Desk(waiting: [_ask('q1', note: 'We arrive late in the evening.')]),
        size: const Size(320, 640),
        text: 1.6,
      );
      expect(tester.takeException(), isNull);
      await tapKey(tester, 'request-decline');
      expect(tester.takeException(), isNull);
    });
  });

  group('a walk-in', () {
    for (final changes in [
      {'stayPriceGhs': '901.00'},
      {'ready': false},
      {'bookable': false},
      {'currentReservationId': 'another-stay'},
      {'capacity': 1},
      {'status': 'MAINTENANCE'},
      {'stayPriceGhs': null},
    ]) {
      testWidgets('rechecks a changed room before giving a key: $changes', (
        tester,
      ) async {
        final desk = _Desk();
        await _openWalkIn(tester, desk);
        await _toRooms(tester);
        await tapKey(tester, 'walk-room-r1');
        await tapKey(tester, 'walk-next');
        desk.rooms.first.addAll(changes);
        await tapKey(tester, 'walk-next');
        expect(desk.said, isEmpty);
        expect(find.text('Which room?'), findsOneWidget);
        expect(find.textContaining('Choose again'), findsOneWidget);
        expect(
          byKey('walk-room-r1'),
          changes['stayPriceGhs'] == '901.00' ? findsOneWidget : findsNothing,
        );
      });
    }

    testWidgets('never posts a deposit above the displayed room price', (
      tester,
    ) async {
      final desk = _Desk();
      await _openWalkIn(tester, desk);
      await _toRooms(tester);
      await tapKey(tester, 'walk-room-r1');
      await tapKey(tester, 'walk-next');
      await typeIn(tester, 'walk-deposit', '900.01');
      await tapKey(tester, 'walk-next');
      expect(desk.said, isEmpty);
      expect(find.textContaining('cannot exceed'), findsOneWidget);
    });

    for (final changes in [
      {'serviceItemId': 'r2'},
      {'businessProfileId': 'b2'},
      {'status': 'PENDING'},
      {'guestName': 'Another guest'},
      {'partySize': 1},
      {'depositGhs': '8.00'},
      {'amountGhs': '777.00'},
      {'endDatetime': '2031-01-13T00:00:00Z'},
    ]) {
      testWidgets(
        'requires a desk check after a mismatched confirmation: $changes',
        (tester) async {
          final desk = _Desk()..walkInOverride = changes;
          await _openWalkIn(tester, desk);
          await _toRooms(tester);
          await tapKey(tester, 'walk-room-r1');
          await tapKey(tester, 'walk-next');
          await tapKey(tester, 'walk-next');
          expect(desk.said, hasLength(1));
          expect(
            find.textContaining('Check-in could not be confirmed'),
            findsOneWidget,
          );
          expect(find.text('Back to desk'), findsOneWidget);
          expect(byKey('walk-next'), findsNothing);
        },
      );
    }

    testWidgets('gets a room by name, one question at a time', (tester) async {
      final desk = _Desk();
      await _openWalkIn(tester, desk);
      await _toRooms(tester);
      expect(
        desk.asked,
        contains('/hotel/rooms?from=2031-01-12&to=2031-01-14&guests=2'),
      );
      // Only a room that is clean, empty and free.
      expect(byKey('walk-room-r1'), findsOneWidget);
      expect(byKey('walk-room-r2'), findsNothing);
      expect(byKey('walk-room-r3'), findsNothing);
      await tapKey(tester, 'walk-room-r1');
      await tapKey(tester, 'walk-next');
      await typeIn(tester, 'walk-deposit', '200');
      await tester.ensureVisible(byKey('walk-next'));
      await tester.pump();
      expect(desk.said, isEmpty);
      await tester.tap(byKey('walk-next'));
      await tester.tap(byKey('walk-next'), warnIfMissed: false);
      await settle(tester);
      expect(desk.said, hasLength(1));
      expect(find.text('Back to desk'), findsNothing);
      expect(desk.last.path, '/hotel/front-desk/walk-in');
      expect(desk.last.body, {
        'guestName': 'Yaa Asante',
        'roomId': 'r1',
        'nights': 2,
        'partySize': 2,
        'expectedTotalGhs': '900.00',
        'expectedArrivalDay': '2031-01-12',
        'depositGhs': '200.00',
      });
    });

    testWidgets('is found by AZM-ID and stays for the day', (tester) async {
      final desk = _Desk();
      await _openWalkIn(tester, desk);
      await tapKey(tester, 'walk-account');
      await typeIn(tester, 'walk-azm', 'AZM-9');
      await tapKey(tester, 'walk-next');
      expect(find.textContaining('Nobody has that AZM-ID'), findsOneWidget);
      await typeIn(tester, 'walk-azm', 'AZM-000000123');
      await tapKey(tester, 'walk-next');
      expect(find.text('kojo.m'), findsOneWidget);
      await tapKey(tester, 'walk-next');
      // An account has a phone number already.
      expect(byKey('walk-phone'), findsNothing);
      await tapKey(tester, 'walk-day');
      await tapKey(tester, 'walk-next');
      await tapKey(tester, 'walk-people-1');
      await tapKey(tester, 'walk-next');
      expect(desk.asked, contains('/hotel/rooms?day=2031-01-12&guests=1'));
      expect(find.text('For the day · 1 guest'), findsOneWidget);
      await tapKey(tester, 'walk-room-r1');
      await tapKey(tester, 'walk-next');
      await tapKey(tester, 'walk-next');
      expect(desk.last.body, {
        'customerId': 77,
        'roomId': 'r1',
        'stay': 'DAY',
        'expectedTotalGhs': '900.00',
        'expectedArrivalDay': '2031-01-12',
        'partySize': 1,
      });
    });

    testWidgets('the day is not offered by a hotel that does not sell it', (
      tester,
    ) async {
      await _openWalkIn(tester, _Desk()..dayOn = false);
      await typeIn(tester, 'walk-name', 'Yaa');
      await tapKey(tester, 'walk-next');
      await tapKey(tester, 'walk-next');
      expect(byKey('walk-day'), findsNothing);
      expect(byKey('walk-nights-1 night'), findsOneWidget);
    });

    testWidgets('goes back to the rooms when one was taken meanwhile', (
      tester,
    ) async {
      final desk = _Desk();
      await _openWalkIn(tester, desk);
      await _toRooms(tester);
      await tapKey(tester, 'walk-room-r1');
      await tapKey(tester, 'walk-next');
      desk.refuse = (409, 'ROOM_NOT_READY', 'Room 101 is not empty any more.');
      await tapKey(tester, 'walk-next');
      expect(find.text('Room 101 is not empty any more.'), findsOneWidget);
      expect(find.text('Which room?'), findsOneWidget);
      expect(byKey('walk-room-r1'), findsOneWidget);
    });

    testWidgets('says plainly that no room is free', (tester) async {
      final desk = _Desk()..rooms = [];
      await _openWalkIn(tester, desk);
      await _toRooms(tester);
      expect(byKey('walk-no-rooms'), findsOneWidget);
      expect(byKey('walk-next'), findsOneWidget);
      await tapKey(tester, 'walk-next');
      expect(find.text('Which room?'), findsOneWidget);
    });

    testWidgets('fits a small phone with large words', (tester) async {
      await _openWalkIn(tester, _Desk(), size: const Size(320, 640), text: 1.6);
      await _toRooms(tester);
      await tapKey(tester, 'walk-room-r1');
      await tapKey(tester, 'walk-next');
      expect(tester.takeException(), isNull);
    });
  });

  group('the desk of one hotel', () {
    Future<void> open(
      WidgetTester tester,
      _Desk desk, {
      double text = 1,
      Size size = const Size(390, 1600),
    }) => showPage(
      tester,
      desk,
      const FrontDeskOf(businessId: 'b1'),
      text: text,
      size: size,
    );

    _Desk busy({List<String> rights = const ['*'], bool owner = true}) =>
        _Desk(
            waiting: [_ask('q1', guest: 'Efua S')],
            rights: rights,
            owner: owner,
          )
          ..desk = {
            'arrivalList': [
              _stay('q1', 'Efua S', status: 'PENDING'),
              _stay('a1', 'Kofi B', status: 'CONFIRMED', account: false),
            ],
            'inHouseList': [
              _stay('h1', 'Esi T', day: true, late: true),
              _stay('h2', 'Kwesi O'),
            ],
            'departureList': [_stay('h1', 'Esi T', day: true, late: true)],
          };

    testWidgets('puts what waits first and says nobody twice', (tester) async {
      await open(tester, busy());
      expect(find.text('1 request waits for you'), findsOneWidget);
      expect(find.text('Efua S'), findsOneWidget);
      expect(find.text('Late to leave'), findsOneWidget);
      expect(find.text('Esi T'), findsOneWidget);
      expect(find.text('Should have left at 17:00'), findsOneWidget);
      expect(find.textContaining('12 Jan, 09:00 to 17:00'), findsOneWidget);
      final waiting = tester.getTopLeft(byKey('waiting-q1')).dy;
      expect(waiting, lessThan(tester.getTopLeft(byKey('stay-h1')).dy));
      expect(
        tester.getTopLeft(byKey('stay-h1')).dy,
        lessThan(tester.getTopLeft(byKey('stay-a1')).dy),
      );
    });

    testWidgets('a guest without an account is checked in by their papers', (
      tester,
    ) async {
      final desk = busy();
      await open(tester, desk);
      await tapKey(tester, 'stay-checkin-a1');
      expect(find.byKey(const Key('checkin-azm-id')), findsNothing);
      await tester.tap(find.byKey(const Key('checkin-looked')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('checkin-by-id')));
      await settle(tester);
      expect(desk.last.method, 'PATCH');
      expect(desk.last.path, '/reservations/a1/checkin');
    });

    testWidgets('another room says its price before it is saved', (
      tester,
    ) async {
      final desk = busy();
      desk.rooms[0]['stayPriceGhs'] = '1100.00';
      await open(tester, desk);
      await tapKey(tester, 'stay-move-h2');
      expect(find.byKey(const Key('move-price')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('move-to-r1')));
      await settle(tester);
      expect(
        find.text(
          'Room 101 costs GH₵\u00a01,100.00 for these dates. The guest keeps the '
          'price they agreed, GH₵\u00a0900.00.',
        ),
        findsOneWidget,
      );
      expect(desk.said, isEmpty);
    });

    testWidgets('offers walk-in and rooms only to who may do it', (
      tester,
    ) async {
      await open(
        tester,
        busy(owner: false, rights: const ['hotel.front_desk.manage']),
      );
      expect(byKey('front-desk-walk-in'), findsOneWidget);
      expect(byKey('front-desk-rooms'), findsNothing);
    });

    testWidgets('a worker without the rights sees no request', (tester) async {
      await open(
        tester,
        busy(owner: false, rights: const ['hotel.rooms.manage']),
      );
      expect(byKey('front-desk-walk-in'), findsNothing);
      expect(byKey('front-desk-rooms'), findsOneWidget);
      expect(byKey('waiting-q1'), findsNothing);
      expect(byKey('waiting-again'), findsNothing);
    });

    testWidgets('fits a small phone with large words', (tester) async {
      await open(tester, busy(), size: const Size(320, 640), text: 1.6);
      expect(tester.takeException(), isNull);
    });
  });
}
