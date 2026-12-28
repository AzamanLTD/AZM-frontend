// Bookings and the waiting list at the restaurant's door, and the owner's page
// they stand on: what is said to the server, word for word, and that nothing
// shows as done before the server said so.
import 'package:azaman/services/business_service.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/work/eat/bookings_data.dart';
import 'package:azaman/work/eat/service_screen.dart';
import 'package:azaman/work/eat/work_bookings_tab.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';

final _now = DateTime.utc(2026, 12, 25, 18);

Json _booking(
  String id,
  String at, {
  String status = 'BOOKED',
  bool yes = false,
  bool app = true,
  String? note,
}) => {
  'id': id,
  'ref': 'TB-$id',
  'table': {'id': 't2', 'label': 'T2'},
  'customer': app ? {'id': 7, 'username': 'ama'} : null,
  'guestName': app ? null : 'Kojo',
  'phone': app ? null : '0240000000',
  'partySize': 4,
  'startsAt': at,
  'endsAt': at,
  'status': status,
  'note': note,
  'confirmedAt': yes ? '2026-12-25T08:00:00.000Z' : null,
};

class _Door extends BusinessServer {
  _Door({super.rights, super.owner});

  @override
  String get kind => 'FOOD_BEVERAGE';

  List<Json> booked = [];
  List<Json> waiting = [];
  bool guestTold = true;
  final asked = <(String, Map<String, String>)>[];
  Answer? slots;

  final _free = <Json>[
    {'id': 't1', 'label': 'T1', 'seats': 2},
    {'id': 't2', 'label': 'T2', 'seats': 6},
    {'id': 't3', 'label': 'T3', 'seats': 4},
  ];

  @override
  Answer read(String path, Map<String, String> query) {
    asked.add((path, query));
    return switch (path) {
      '/dine-in/bookings/business' => (
        200,
        {'success': true, 'bookings': booked},
      ),
      '/restaurant/waitlist' => (200, {'success': true, 'data': waiting}),
      '/dine-in/floor' => (
        200,
        {
          'success': true,
          'floor': {
            'me': {'userId': 1},
            'tables': <Json>[],
            'freeTables': _free,
          },
        },
      ),
      '/dine-in/bookings/slots' =>
        slots ??
            (
              200,
              {
                'success': true,
                'date': query['date'],
                'partySize': 4,
                'largestTable': 6,
                'tooLarge': false,
                'slots': [
                  for (final (h, free) in [('19', true), ('20', false)])
                    {
                      'startsAt': '${query['date']}T$h:00:00.000Z',
                      'endsAt': '${query['date']}T$h:30:00.000Z',
                      'available': free,
                    },
                ],
              },
            ),
      _ => (404, {'success': false, 'message': 'Not here.'}),
    };
  }

  @override
  Answer act(String method, String path, Json body) => (
    200,
    {
      'success': true,
      'guestTold': guestTold,
      'data': {'id': 'w9'},
      'booking': _booking('b1', '2026-12-25T19:00:00.000Z', yes: true),
    },
  );
}

const _all = {
  'reservations.manage',
  'restaurant.tables.manage',
  'restaurant.floor.serve',
};

Widget _page([Set<String> rights = _all]) => Scaffold(
  body: SingleChildScrollView(
    padding: const EdgeInsets.all(16),
    child: WorkBookingsTab(
      access: StaffAccess(
        business: BusinessProfile.fromJson({
          'id': 'b1',
          'businessName': 'Ours',
          'category': 'FOOD_BEVERAGE',
        }),
        permissions: rights,
      ),
      tone: WorkTone.of(null),
      clock: () => _now,
    ),
  ),
);

Future<void> _close(WidgetTester tester) async {
  // The page asks again on its own clock: take it down with the test.
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('today by time, what is new, late or settled', (tester) async {
    final server = _Door()
      ..booked = [
        _booking('b2', '2026-12-25T20:00:00.000Z', yes: true),
        _booking('b1', '2026-12-25T19:00:00.000Z'),
        _booking('b3', '2026-12-25T17:00:00.000Z', yes: true, app: false),
        _booking('b4', '2026-12-25T16:00:00.000Z', status: 'NO_SHOW'),
      ];
    await showPage(tester, server, _page());
    expect(
      server.asked.firstWhere((a) => a.$1.endsWith('/bookings/business')).$2,
      {'date': '2026-12-25'},
    );
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('3 bookings · 12 people'), findsOneWidget);
    double top(String id) => tester.getTopLeft(byKey('booking-$id')).dy;
    expect(top('b3') < top('b1') && top('b1') < top('b2'), isTrue);
    expect(top('b2') < top('b4'), isTrue, reason: 'settled ones go below');
    expect(find.text('Late'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
    expect(find.text('Did not come'), findsOneWidget);
    expect(find.text('Nobody is waiting.'), findsOneWidget);

    await tapKey(tester, 'booking-day-after');
    expect(find.text('Tomorrow'), findsOneWidget);
    expect(server.asked.last.$2, {'date': '2026-12-26'});
    await _close(tester);
  });

  testWidgets('a live floor change never silently substitutes another table', (
    tester,
  ) async {
    final server = _Door()..booked = [_booking('b1', '2026-12-25T19:00:00Z')];
    await showPage(tester, server, _page());
    await tapKey(tester, 'booking-b1');
    await tapKey(tester, 'booking-arrived');
    await tapKey(tester, 'pick-table-t3');
    server._free.removeWhere((row) => row['id'] == 't3');
    await tester.pump(const Duration(seconds: 31));
    await settle(tester);
    expect(
      find.text('That table is no longer free. Choose another table.'),
      findsOneWidget,
    );
    expect(tester.widget<WorkButton>(byKey('table-open')).onTap, isNull);
    expect(server.said, isEmpty);
    await tapKey(tester, 'pick-table-t2');
    await tapKey(tester, 'table-open');
    expect(server.last.body, {'tableId': 't2'});
    await _close(tester);
  });

  testWidgets('they are here: the booked table is offered first and opened', (
    tester,
  ) async {
    final server = _Door()..booked = [_booking('b1', '2026-12-25T19:00:00Z')];
    await showPage(tester, server, _page());
    await tapKey(tester, 'booking-b1');
    await tapKey(tester, 'booking-arrived');
    expect(find.text('Booked for them'), findsOneWidget);
    expect(server.said, isEmpty, reason: 'nothing before a table is chosen');
    await tester.tap(byKey('table-open'));
    await tester.tap(byKey('table-open'), warnIfMissed: false);
    await settle(tester);
    expect(server.said, hasLength(1));
    expect(server.last.path, '/dine-in/bookings/business/b1/arrive');
    expect(server.last.body, {'tableId': 't2'});
    expect(find.text('T2 is open for them.'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('a table that is still taken is refused in words', (
    tester,
  ) async {
    final server = _Door()
      ..booked = [_booking('b1', '2026-12-25T19:00:00Z', yes: true)]
      ..refuse = (409, 'TABLE_NOT_CLEARED', 'x');
    await showPage(tester, server, _page());
    await tapKey(tester, 'booking-b1');
    await tapKey(tester, 'booking-arrived');
    await tapKey(tester, 'table-open');
    expect(
      find.text('That table still has an open bill. Choose another.'),
      findsOneWidget,
    );
    await tapKey(tester, 'pick-table-t3');
    await tapKey(tester, 'table-open');
    expect(server.last.body, {'tableId': 't3'});
    await _close(tester);
  });

  testWidgets('a guest without the app has to be called, and it says so', (
    tester,
  ) async {
    final server = _Door()
      ..guestTold = false
      ..booked = [
        _booking(
          'b1',
          '2026-12-25T19:00:00Z',
          app: false,
          note: 'By the window',
        ),
      ];
    await showPage(tester, server, _page());
    await tapKey(tester, 'booking-b1');
    expect(find.text('By the window'), findsOneWidget);
    expect(find.text('Call 0240000000'), findsOneWidget);
    await tapKey(tester, 'booking-confirm');
    expect(server.last.path, '/dine-in/bookings/business/b1/confirm');
    expect(find.text('Confirmed. Call Kojo to say so.'), findsOneWidget);

    await tapKey(tester, 'booking-b1');
    await tapKey(tester, 'booking-cancel');
    expect(server.said, hasLength(1), reason: 'asked first');
    await tapKey(tester, 'sure-yes');
    expect(server.last.path, '/dine-in/bookings/business/b1/cancel');
    await _close(tester);
  });

  testWidgets('a party at the door: told, seated at the best table, gone', (
    tester,
  ) async {
    final server = _Door()
      ..waiting = [
        {
          'id': 'w1',
          'partyName': 'Esi',
          'partySize': 3,
          'status': 'WAITING',
          'customerId': 9,
          'createdAt': '2026-12-25T17:48:00.000Z',
        },
      ];
    await showPage(tester, server, _page());
    expect(find.text('3 people · 12 min'), findsOneWidget);
    await tapKey(tester, 'waiting-w1');
    await tapKey(tester, 'waiting-call');
    expect(server.last.method, 'PATCH');
    expect(server.last.path, '/restaurant/waitlist/w1');
    expect(server.last.body, {'status': 'NOTIFIED'});
    expect(find.text('Esi was told.'), findsOneWidget);

    await tapKey(tester, 'waiting-w1');
    await tapKey(tester, 'waiting-seat');
    await tapKey(tester, 'table-open');
    expect(server.last.path, '/restaurant/waitlist/w1/seat');
    // Four chairs fit three better than six; two are too few.
    expect(server.last.body, {'tableId': 't3'});

    await tapKey(tester, 'waiting-w1');
    await tapKey(tester, 'waiting-gone');
    await tapKey(tester, 'sure-yes');
    expect(server.last.body, {'status': 'LEFT'});
    await _close(tester);
  });

  testWidgets('a booking by phone, one question at a time', (tester) async {
    final server = _Door();
    await showPage(tester, server, _page());
    await tapKey(tester, 'booking-new');
    expect(find.text('How many people?'), findsOneWidget);
    await tapKey(tester, 'party-4');
    await tapKey(tester, 'booking-next');
    expect(find.text('Which day?'), findsOneWidget);
    await tapKey(tester, 'day-Tomorrow');
    await tapKey(tester, 'booking-next');
    expect(server.asked.last.$2, {
      'bizId': 'b1',
      'date': '2026-12-26',
      'partySize': '4',
    });
    expect(byKey('time-20:00'), findsNothing, reason: 'no table then');
    await tapKey(tester, 'time-19:00');
    await tapKey(tester, 'booking-next');
    await typeIn(tester, 'guest-name', 'Kojo');
    await typeIn(tester, 'guest-number', '024 000 0000');
    await tapKey(tester, 'booking-next');
    expect(server.last.path, '/dine-in/bookings/business');
    expect(server.last.body, {
      'startsAt': '2026-12-26T19:00:00.000Z',
      'partySize': 4,
      'guestName': 'Kojo',
      'phone': '024 000 0000',
    });
    // Back on the list, at the day that was booked.
    expect(find.text('Tomorrow at 19:00 is booked for Kojo.'), findsOneWidget);
    expect(find.text('Tomorrow'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('with bookings in the app off, a time can still be set', (
    tester,
  ) async {
    final server = _Door()
      ..slots = (
        409,
        {'success': false, 'code': 'BOOKINGS_OFF', 'message': 'Off.'},
      );
    await showPage(tester, server, _page());
    await tapKey(tester, 'booking-new');
    await tapKey(tester, 'party-2');
    await tapKey(tester, 'booking-next');
    await tapKey(tester, 'booking-next');
    expect(find.text('Set the time'), findsOneWidget);
    expect(byKey('time-words'), findsNothing);
    await _close(tester);
  });

  testWidgets('somebody at the door goes on the list', (tester) async {
    final server = _Door();
    await showPage(tester, server, _page());
    await tapKey(tester, 'waiting-add');
    await tapKey(tester, 'party-More');
    await typeIn(tester, 'party-number', '12');
    await tapKey(tester, 'booking-next');
    await typeIn(tester, 'guest-name', 'Esi');
    await tapKey(tester, 'booking-next');
    expect(server.last.path, '/restaurant/waitlist');
    expect(server.last.body, {'partyName': 'Esi', 'partySize': 12});
    await _close(tester);
  });

  testWidgets('without the right there is no button', (tester) async {
    final server = _Door()..booked = [_booking('b1', '2026-12-25T19:00:00Z')];
    await showPage(tester, server, _page({'restaurant.floor.serve'}));
    expect(find.text('Waiting now'), findsNothing);
    expect(byKey('booking-new'), findsNothing);
    await tapKey(tester, 'booking-b1');
    for (final key in ['arrived', 'confirm', 'cancel', 'missed']) {
      expect(byKey('booking-$key'), findsNothing);
    }
    await _close(tester);
  });

  testWidgets('a small phone with large text shows everything', (tester) async {
    final server = _Door()
      ..booked = [_booking('b1', '2026-12-25T19:00:00Z')]
      ..waiting = [
        {
          'id': 'w1',
          'partyName': 'A very long name for a party',
          'partySize': 3,
          'status': 'NOTIFIED',
        },
      ];
    await showPage(
      tester,
      server,
      _page(),
      text: 1.6,
      size: const Size(320, 700),
    );
    expect(tester.takeException(), isNull);
    await tapKey(tester, 'booking-b1');
    expect(tester.takeException(), isNull);
    await _close(tester);
  });

  group('the page of the owner', () {
    testWidgets('opens the floor for this business, with every place of work', (
      tester,
    ) async {
      final server = _Door();
      await showPage(
        tester,
        server,
        const ServiceScreen(businessId: 'b1'),
        text: 1.3,
        size: const Size(320, 700),
      );
      for (final v in ['floor', 'kitchen', 'bookings', 'till']) {
        expect(byKey('eat-view-$v'), findsOneWidget);
      }
      expect(byKey('floor-table-t1'), findsOneWidget);
      await tapKey(tester, 'eat-view-bookings');
      expect(find.text('Waiting now'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _close(tester);
    });

    testWidgets('a role with nothing here is told so', (tester) async {
      final server = _Door(rights: const ['finance.view'], owner: false);
      await showPage(tester, server, const ServiceScreen(businessId: 'b1'));
      expect(byKey('service-none'), findsOneWidget);
      await _close(tester);
    });
  });

  test('days are named from Accra, wherever the phone is', () {
    final today = accraToday(DateTime.utc(2026, 12, 25, 23, 59));
    expect(bookingDayText(today, today), 'Today');
    expect(bookingDayText(DateTime.utc(2027, 1, 1), today), 'Friday 1 January');
    expect(clockOf(DateTime.utc(2026, 12, 25, 7, 5)), '07:05');
  });
}
