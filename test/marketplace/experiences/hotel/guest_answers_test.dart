// WHAT A GUEST ANSWERS: other dates the hotel offered, and cancelling, on the
// stay's own page and on its card; and a room by the day, which is one day
// between two hours and never a number of nights.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/marketplace/experiences/hotel/guest_booking_answers.dart';
import 'package:azaman/marketplace/experiences/hotel/hotel_experience.dart';
import 'package:azaman/marketplace/experiences/hotel/stay_timeline_section.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/screens/marketplace/orders_bookings_hub_screen.dart';
import 'package:azaman/screens/notifications/notification_feed.dart';
import 'package:azaman/screens/notifications/notification_ticket_actions.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/phone_lock.dart';

import '../../../support/business_page_harness.dart';
import '../../../support/secure_storage_stub.dart';
import '../../../support/unlock_test_support.dart';

final _now = DateTime.utc(2027, 1, 5, 9);

Json _row({
  String status = 'CONFIRMED',
  bool day = true,
  bool hotel = true,
  Json? other,
  String? paidDirectly,
}) => {
  'id': 'res-1',
  'reservationRef': 'RES-7Q2K',
  'status': status,
  if (hotel) 'kind': day ? 'DAY' : 'NIGHT',
  if (hotel && day) ...{'from': '09:00', 'until': '17:00'},
  'startDatetime': day
      ? '2027-01-12T09:00:00.000Z'
      : '2027-01-12T14:00:00.000Z',
  'endDatetime': day ? '2027-01-12T17:00:00.000Z' : '2027-01-14T11:00:00.000Z',
  'checkInTime': hotel ? '14:00' : null,
  'checkOutTime': hotel ? '11:00' : null,
  'partySize': 2,
  'currency': 'GHS',
  'amountGhs': '250.00',
  'businessProfile': {
    'businessName': 'Labadi Beach Hotel',
    'bizId': 'BIZ-H',
    'category': hotel ? 'HOSPITALITY' : 'FOOD',
  },
  if (hotel) 'room': {'id': 'r1', 'roomNumber': '204', 'roomType': 'DELUXE'},
  'otherDates': other,
  'metadata': {
    if (paidDirectly != null) 'directPayment': {'amountGhs': paidDirectly},
  },
};

const _anotherDay = {
  'startDatetime': '2027-01-13T09:00:00.000Z',
  'endDatetime': '2027-01-13T17:00:00.000Z',
  'checkIn': '2027-01-13',
  'checkOut': '2027-01-13',
  'nights': 0,
  'kind': 'DAY',
  'from': '09:00',
  'until': '17:00',
  'priceGhs': '300.00',
  'message': 'The 12th is full',
  'answerBy': '2027-01-05T09:30:00.000Z',
};

const _otherNights = {
  'startDatetime': '2027-01-20T14:00:00.000Z',
  'endDatetime': '2027-01-23T11:00:00.000Z',
  'checkIn': '2027-01-20',
  'checkOut': '2027-01-23',
  'nights': 3,
  'priceGhs': '900.00',
};

class _Server extends BusinessServer {
  _Server(this.row);

  @override
  String get kind => 'HOSPITALITY';

  Json row;

  @override
  Answer read(String path, Map<String, String> query) =>
      path == '/reservations/me'
      ? (
          200,
          {
            'success': true,
            'reservations': [row],
          },
        )
      : (404, {'success': false, 'message': 'Not found'});

  @override
  Answer act(String method, String path, Json body) {
    row = {
      ...row,
      'otherDates': null,
      if (path.endsWith('/cancel')) 'status': 'CANCELLED_CUSTOMER',
    };
    return (200, {'success': true});
  }
}

Future<void> _showStay(
  WidgetTester tester,
  _Server server, {
  Size size = const Size(390, 1400),
  double text = 1,
  FakePhone? phone,
}) => showPage(
  tester,
  server,
  YourStayScreen(reservationId: 'res-1', now: _now),
  size: size,
  text: text,
  more: [
    appUnlockGatewayProvider.overrideWithValue(FakeUnlockServer()),
    phoneLockProvider.overrideWithValue(phone ?? FakePhone()),
  ],
);

ReservationSummary _booking(Json row) => ReservationSummary.fromJson(row);

void main() {
  group('a room by the day', () {
    test('is read as one day between two hours, never as nights', () {
      final r = _booking(_row());
      expect(r.forDay, isTrue);
      expect(r.isStay, isTrue);
      expect(r.nights, 0);
      expect(r.when!.words, '12 Jan, 09:00 to 17:00');
    });

    test('a table is no stay and has no nights', () {
      final r = _booking(_row(hotel: false));
      expect(r.when, isNull);
      expect(r.isStay, isFalse);
      expect(r.forDay, isFalse);
    });

    testWidgets('the stay page says the day and its hours, and no night', (
      tester,
    ) async {
      await _showStay(tester, _Server(_row()));
      expect(find.text('12 Jan, 09:00 to 17:00'), findsOneWidget);
      expect(find.text('Room for the day'), findsOneWidget);
      expect(
        find.text('The room is yours from 09:00 to 17:00.'),
        findsOneWidget,
      );
      expect(find.text('Leave at 17:00'), findsOneWidget);
      expect(find.textContaining('night'), findsNothing);
      expect(find.text('CHECK-OUT'), findsNothing);
    });

    test('nights keep the times the hotel gave', () {
      final steps = buildStayTimeline(_booking(_row(day: false)));
      expect(steps.first.detail, 'Check-in from 14:00.');
      expect(steps.last.detail, 'Please leave the room by 11:00.');
    });
  });

  group('other dates', () {
    testWidgets('say what is offered, for how much and until when; yes books', (
      tester,
    ) async {
      final server = _Server(_row(status: 'PENDING', other: _anotherDay));
      await _showStay(tester, server);
      expect(
        find.text('Labadi Beach Hotel offers you other dates'),
        findsOneWidget,
      );
      expect(find.text('13 Jan, 09:00 to 17:00'), findsOneWidget);
      expect(find.text('GH₵\u00a0300.00 in all'), findsOneWidget);
      expect(find.text('“The 12th is full”'), findsOneWidget);
      expect(find.textContaining('Answer within 30 minutes'), findsOneWidget);
      expect(
        find.textContaining('your own request still waits'),
        findsOneWidget,
      );

      final yes = byKey('other-dates-yes-res-1');
      await tester.ensureVisible(yes);
      await tester.tap(yes);
      await tester.tap(yes, warnIfMissed: false);
      await settle(tester);
      expect(server.said, hasLength(1));
      expect(server.last.method, 'POST');
      expect(server.last.path, '/reservations/res-1/accept-counter');
      expect(server.last.body, isEmpty);
      expect(find.text('Booked: 13 Jan, 09:00 to 17:00.'), findsOneWidget);
      expect(byKey('other-dates-res-1'), findsNothing);
    });

    testWidgets('no leaves a confirmed booking as it was', (tester) async {
      final server = _Server(_row(day: false, other: _otherNights));
      await _showStay(tester, server);
      expect(find.text('20 Jan to 23 Jan · 3 nights'), findsOneWidget);
      await tapKey(tester, 'other-dates-no-res-1');
      expect(server.last.path, '/reservations/res-1/decline-counter');
      expect(find.text('Your booking stays as it was.'), findsOneWidget);
    });

    testWidgets(
      'a refusal is said in the server words and can be tried again',
      (tester) async {
        final server = _Server(_row(day: false, other: _otherNights))
          ..refuse = (409, 'BOOKED', 'Someone else took those dates.');
        await _showStay(tester, server);
        await tapKey(tester, 'other-dates-yes-res-1');
        expect(find.text('Someone else took those dates.'), findsOneWidget);
        expect(find.textContaining('Booked:'), findsNothing);
        await tapKey(tester, 'other-dates-yes-res-1');
        expect(server.said, hasLength(2));
      },
    );

    testWidgets('fit a narrow phone with large words', (tester) async {
      await _showStay(
        tester,
        _Server(_row(status: 'PENDING', other: _anotherDay)),
        size: const Size(320, 3000),
        text: 1.6,
      );
      expect(byKey('other-dates-yes-res-1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('wait first among the bookings, and are answered on the notice', () {
      final tasks = hubTasks(
        reservations: [
          _booking(_row(status: 'PENDING', other: _anotherDay)),
          _booking(_row(hotel: false, other: _anotherDay)),
        ],
        now: _now,
      );
      expect(tasks.first.kind, HubTaskKind.answerDates);
      expect(tasks.first.route, '/stays/res-1');
      expect(
        tasks.first.detail,
        'Labadi Beach Hotel · 13 Jan, 09:00 to 17:00 · GH₵\u00a0300.00',
      );
      // A table has no page of its own: its card in the bookings answers.
      expect(tasks.last.route, isNull);
      expect(tasks.last.detail, contains('13 Jan at 09:00'));

      final ticket = bookingTickets(tasks).first;
      expect(ticket.primary.label, 'Accept');
      expect(ticket.primary.verb, NeedsYouVerb.acceptDates);
      expect(ticket.secondary!.verb, NeedsYouVerb.declineDates);
    });
  });

  group('on the notice', () {
    ProviderContainer reader(_Server server) {
      stubSecureStorage(token: 'signed-in');
      final c = ProviderContainer(
        overrides: [apiClientProvider.overrideWithValue(server.client)],
      );
      addTearDown(c.dispose);
      return c;
    }

    final item = bookingTickets(
      hubTasks(
        reservations: [_booking(_row(status: 'PENDING', other: _anotherDay))],
        now: _now,
      ),
    ).single;

    test('accept and decline ask the server and say what is so now', () async {
      final server = _Server(_row(other: _anotherDay));
      final answer = reader(server).read(ticketAnswerProvider);
      expect(
        await answer(item, NeedsYouVerb.acceptDates),
        'Booked. The new dates are in your bookings.',
      );
      expect(server.last.path, '/reservations/res-1/accept-counter');
      expect(
        await answer(item, NeedsYouVerb.declineDates),
        'Declined. Your own booking stays as it was.',
      );
      expect(server.last.path, '/reservations/res-1/decline-counter');
    });

    test('a refusal keeps the server words', () async {
      final server = _Server(_row(other: _anotherDay))
        ..refuse = (409, 'BOOKED', 'Someone else took that day.');
      final answer = reader(server).read(ticketAnswerProvider);
      Object? said;
      try {
        await answer(item, NeedsYouVerb.acceptDates);
      } catch (e) {
        said = ticketFailure(e);
      }
      expect(said, 'Someone else took that day.');
    });
  });

  group('cancelling says what happens to the money', () {
    test('paid to the hotel directly: the hotel gives it back', () {
      expect(
        cancelWords(_booking(_row(paidDirectly: '250.00')), _now),
        'Labadi Beach Hotel is told you are not coming. You paid them '
        'GH₵\u00a0250.00 directly, so ask them to give it back. Azaman does '
        'not hold it.',
      );
    });

    testWidgets('nothing paid: said, then sent once, without a PIN', (
      tester,
    ) async {
      final server = _Server(_row());
      await _showStay(tester, server);
      await tapKey(tester, 'your-stay-cancel');
      expect(
        find.textContaining('Azaman holds no money for this booking.'),
        findsOneWidget,
      );
      await tapKey(tester, 'reservation-cancel-confirm-res-1');
      expect(unlockPage(), findsNothing);
      expect(server.said, hasLength(1));
      expect(server.last.method, 'PATCH');
      expect(server.last.path, '/reservations/res-1/cancel');
      expect(find.text('You cancelled this stay.'), findsOneWidget);
    });

    testWidgets('paid: the person proves it is them first', (tester) async {
      final server = _Server(_row(paidDirectly: '250.00'));
      final phone = FakePhone(answer: true);
      await _showStay(tester, server, phone: phone);
      await tapKey(tester, 'your-stay-cancel');
      await tapKey(tester, 'reservation-cancel-confirm-res-1');
      await tester.pumpAndSettle();
      expect(phone.asked, 1);
      expect(server.last.path, '/reservations/res-1/cancel');
    });

    testWidgets('a refusal is said and the stay stays', (tester) async {
      final server = _Server(_row())
        ..refuse = (409, 'TOO_LATE', 'You are already checked in.');
      await _showStay(tester, server);
      await tapKey(tester, 'your-stay-cancel');
      await tapKey(tester, 'reservation-cancel-confirm-res-1');
      expect(find.text('You are already checked in.'), findsOneWidget);
      expect(find.text('Cancelled.'), findsNothing);
    });
  });
}
