// Who works when: one day at a time, one question at a time, only what the
// viewer may do, whoever could not be planned named with the reason, and
// nothing called done before the server answered.

import 'package:azaman/business_people/shift_steps.dart';
import 'package:azaman/business_people/shifts_data.dart';
import 'package:azaman/business_people/shifts_screen.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';

/// A Friday, at noon.
final _now = DateTime(2026, 12, 25, 12);
final _friday = DateTime(2026, 12, 25);
final _monday = DateTime(2026, 12, 21);

Json _person(String id, String name, {String status = 'ACTIVE'}) => {
  'id': id,
  'role': 'WAITER',
  'status': status,
  'permissions': <String>[],
  'user': {'id': 1, 'displayName': name},
};

Json _shift(
  String id,
  String person,
  DateTime start,
  DateTime end, {
  String status = 'SCHEDULED',
  bool open = false,
  String? came,
  String branch = 'l1',
}) => {
  'id': id,
  'employeeId': person,
  'startTime': start.toUtc().toIso8601String(),
  'endTime': end.toUtc().toIso8601String(),
  'status': status,
  'isOpen': open,
  'locationId': branch,
  'breakMinutes': 30,
  'clockInTime': came,
  'employee': {
    'user': {'displayName': _names[person]},
  },
};

const _names = {'p1': 'Ama', 'p2': 'Kojo', 'p3': 'Yaw'};

DateTime _at(DateTime day, int hour) =>
    DateTime(day.year, day.month, day.day, hour);

class _Server extends BusinessServer {
  _Server({
    super.owner,
    super.rights,
    this.shifts = const [],
    this.swaps = const [],
    this.branches = 1,
    this.skipped = const [],
  });

  List<Json> shifts;
  List<Json> swaps;
  final int branches;
  List<Json> skipped;

  /// How often the week was asked for.
  int weeks = 0;

  @override
  String get kind => 'FOOD_BEVERAGE';

  @override
  Answer read(String path, Map<String, String> query) => switch (path) {
    '/shifts/swaps' => (200, {'success': true, 'swaps': swaps}),
    '/shifts' => () {
      weeks++;
      final from = DateTime.parse('${query['startDate']}');
      final to = DateTime.parse('${query['endDate']}');
      return (
        200,
        {
          'success': true,
          'shifts': [
            for (final s in shifts)
              if (DateTime.parse(s['startTime'] as String) case final at
                  when !at.isBefore(from) && !at.isAfter(to))
                s,
          ],
        },
      );
    }(),
    '/employees' => (
      200,
      {
        'success': true,
        'employees': [
          _person('p1', 'Ama'),
          _person('p2', 'Kojo'),
          _person('p3', 'Yaw', status: 'TERMINATED'),
        ],
      },
    ),
    '/business/locations' => (
      200,
      {
        'success': true,
        'locations': [
          for (var i = 1; i <= branches; i++)
            {'id': 'l$i', 'label': i == 1 ? 'Osu' : 'Tema', 'isActive': true},
        ],
      },
    ),
    '/permission-templates' => (
      200,
      {
        'staffRoles': [
          {
            'role': 'WAITER',
            'label': 'Waiter',
            'sentence': 'Takes orders.',
            'permissions': <String>[],
          },
        ],
        'rights': <Json>[],
        'groups': <Json>[],
      },
    ),
    _ => (404, {'success': false, 'message': 'No such door: $path'}),
  };

  @override
  Answer act(String method, String path, Json body) {
    if (path == '/shifts/rotation') {
      final all = body['rotationPattern'] as List;
      final not = {for (final s in skipped) s['index']};
      return (
        201,
        {
          'success': true,
          'shifts': [
            for (var i = 0; i < all.length; i++)
              if (!not.contains(i)) {'id': 'new$i'},
          ],
          'skipped': skipped,
        },
      );
    }
    if (path.startsWith('/shifts/swaps/')) swaps = const [];
    return (200, {'success': true});
  }
}

Future<void> _show(
  WidgetTester tester,
  _Server server, {
  double text = 1,
  Size size = const Size(390, 844),
}) => showPage(
  tester,
  server,
  const ShiftsScreen(businessId: 'b1'),
  text: text,
  size: size,
  more: [azClockProvider.overrideWithValue(() => _now.toUtc())],
);

List<Json> _today() => [
  _shift(
    's1',
    'p1',
    _at(_friday, 8),
    _at(_friday, 16),
    status: 'CLOCKED_IN',
    came: _at(_friday, 8).toUtc().toIso8601String(),
  ),
  _shift('s2', 'p2', _at(_friday, 18), _at(dayAfter(_friday, 1), 2)),
  _shift('s3', 'p3', _at(_friday, 14), _at(_friday, 20), open: true),
];

void main() {
  test('an end that is not later is the next day', () {
    expect(hoursOn(_friday, '22:00', '06:00'), (
      _at(_friday, 22),
      _at(dayAfter(_friday, 1), 6),
    ));
    expect(hoursOn(_friday, '08:00', '16:00').$2, _at(_friday, 16));
  });

  testWidgets('today, with who is at work and who nobody replaced', (
    tester,
  ) async {
    await _show(tester, _Server(shifts: _today()));
    expect(find.text('This week'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Ama'), findsOneWidget);
    expect(find.text('At work'), findsOneWidget);
    expect(find.text('18:00 to 02:00, next day'), findsOneWidget);
    expect(find.text('Yaw, who left'), findsOneWidget);
    expect(find.text('Nobody has it'), findsOneWidget);
    // Not empty, so nothing is offered to copy.
    expect(byKey('shifts-again'), findsNothing);

    await tapKey(tester, 'day-2026-12-24');
    expect(find.text('Nobody was planned on this day.'), findsOneWidget);
    expect(byKey('shifts-add'), findsNothing);
    await tapKey(tester, 'week-after');
    expect(find.text('Next week'), findsOneWidget);
    expect(find.text('Monday 28 December'), findsOneWidget);
    expect(byKey('shifts-again'), findsOneWidget);
  });

  testWidgets('several people on several days, with hours used lately', (
    tester,
  ) async {
    final server = _Server(shifts: _today());
    await _show(tester, server);
    await tapKey(tester, 'shifts-add');
    // Somebody who left cannot be planned.
    expect(byKey('who-p3'), findsNothing);
    await tapKey(tester, 'who-p1');
    await tapKey(tester, 'who-p2');
    await tapKey(tester, 'shift-next');
    // Days that are over are not there.
    expect(find.text('Thu 24'), findsNothing);
    await tapKey(tester, 'on-Fri 25');
    await tapKey(tester, 'on-Sat 26');
    await tapKey(tester, 'on-Sun 27');
    await tapKey(tester, 'shift-next');
    expect(find.text('Ama, Kojo · Sat 26, Sun 27'), findsOneWidget);
    await tapKey(tester, 'lately-18:00 to 02:00');
    await tapKey(tester, 'break-1 hour');
    expect(find.text('Plan 4 shifts'), findsOneWidget);
    await tapKey(tester, 'shift-next');

    final body = server.last.body;
    expect(server.last.path, '/shifts/rotation');
    expect(body['skipRefused'], true);
    final all = (body['rotationPattern'] as List).cast<Json>();
    expect(all, hasLength(4));
    final saturday = dayAfter(_friday, 1);
    expect(all.first, {
      'employeeId': 'p1',
      'date': _at(saturday, 18).toUtc().toIso8601String(),
      'startTime': _at(saturday, 18).toUtc().toIso8601String(),
      'endTime': _at(dayAfter(saturday, 1), 2).toUtc().toIso8601String(),
      'breakMinutes': 60,
      'locationId': 'l1',
    });
    expect(find.text('4 shifts planned. They have been told.'), findsOneWidget);
    expect(byKey('week-title'), findsOneWidget);
  });

  testWidgets('more than one branch asks which', (tester) async {
    final server = _Server(shifts: _today(), branches: 2);
    await _show(tester, server);
    expect(find.text('08:00 to 16:00 · Osu'), findsOneWidget);
    await tapKey(tester, 'shifts-add');
    await tapKey(tester, 'who-p1');
    await tapKey(tester, 'shift-next');
    await tapKey(tester, 'shift-next');
    await tapKey(tester, 'lately-08:00 to 16:00');
    await tapKey(tester, 'shift-next');
    expect(server.said, isEmpty);
    await tapKey(tester, 'where-l2');
    await tapKey(tester, 'shift-next');
    final all = server.last.body['rotationPattern'] as List;
    expect((all.single as Json)['locationId'], 'l2');
  });

  testWidgets('whoever could not be planned is named, with why', (
    tester,
  ) async {
    final server = _Server(
      shifts: _today(),
      skipped: [
        {'index': 1, 'code': 'ON_LEAVE', 'message': 'On leave.'},
      ],
    );
    await _show(tester, server);
    await tapKey(tester, 'shifts-add');
    await tapKey(tester, 'who-p1');
    await tapKey(tester, 'who-p2');
    await tapKey(tester, 'shift-next');
    await tapKey(tester, 'shift-next');
    await tapKey(tester, 'lately-08:00 to 16:00');
    await tapKey(tester, 'shift-next');
    expect(find.text('1 shift planned'), findsOneWidget);
    expect(find.text('Kojo, Fri 25 Dec'), findsOneWidget);
    expect(find.text('08:00 to 16:00: has the day off'), findsOneWidget);
    await tapKey(tester, 'planned-done');
    expect(byKey('week-title'), findsOneWidget);
  });

  testWidgets('a refusal stays on the page with what was chosen', (
    tester,
  ) async {
    final server = _Server(shifts: _today());
    await _show(tester, server);
    await tapKey(tester, 'shifts-add');
    await tapKey(tester, 'who-p1');
    await tapKey(tester, 'shift-next');
    await tapKey(tester, 'shift-next');
    await tapKey(tester, 'lately-08:00 to 16:00');
    server.refuse = (403, 'PERMISSION_DENIED', 'You cannot plan shifts here.');
    await tapKey(tester, 'shift-next');
    expect(byKey('shift-error'), findsOneWidget);
    expect(find.text('Plan 1 shift'), findsOneWidget);
    await tapKey(tester, 'shift-next');
    expect(find.text('1 shift planned. They have been told.'), findsOneWidget);
  });

  testWidgets('an empty week is planned like the one before', (tester) async {
    final server = _Server(
      shifts: [
        _shift('a', 'p1', _at(_monday, 8), _at(_monday, 16)),
        _shift('b', 'p1', _at(_friday, 22), _at(dayAfter(_friday, 1), 6)),
        _shift('c', 'p3', _at(_friday, 8), _at(_friday, 16), open: true),
      ],
    );
    await _show(tester, server);
    await tapKey(tester, 'week-after');
    await tapKey(tester, 'shifts-again');
    // Not the shift of somebody who left.
    expect(find.text('Plan 2 shifts like the week before?'), findsOneWidget);
    expect(find.text('Mon, Fri'), findsOneWidget);
    await tapKey(tester, 'again-save');
    final all = (server.last.body['rotationPattern'] as List).cast<Json>();
    expect(all.map((s) => s['startTime']), [
      _at(dayAfter(_monday, 7), 8).toUtc().toIso8601String(),
      _at(dayAfter(_friday, 7), 22).toUtc().toIso8601String(),
    ]);
    expect(
      all.last['endTime'],
      _at(dayAfter(_friday, 8), 6).toUtc().toIso8601String(),
    );
  });

  testWidgets('a planned shift goes to somebody else, or is taken off', (
    tester,
  ) async {
    final server = _Server(shifts: _today());
    await _show(tester, server);
    await tapKey(tester, 'shift-s2');
    expect(byKey('shift-missed'), findsNothing);
    expect(byKey('shift-left'), findsNothing);
    await tapKey(tester, 'shift-give');
    expect(byKey('who-p2'), findsNothing);
    await tapKey(tester, 'who-p1');
    final weeks = server.weeks;
    await tapKey(tester, 'shift-save');
    expect(server.last.method, 'PATCH');
    expect(server.last.path, '/shifts/s2');
    expect(server.last.body, {'employeeId': 'p1'});
    expect(
      find.text('Ama has the shift now, and has been told.'),
      findsOneWidget,
    );
    expect(byKey('week-title'), findsOneWidget);
    expect(server.weeks, greaterThan(weeks));

    await tapKey(tester, 'shift-s2');
    await tapKey(tester, 'shift-off');
    expect(server.said, hasLength(1));
    await tapKey(tester, 'shift-save');
    expect(server.last.method, 'DELETE');
    expect(server.last.path, '/shifts/s2');
  });

  testWidgets('somebody who forgot to end it, and somebody who never came', (
    tester,
  ) async {
    final thursday = dayAfter(_friday, -1);
    final server = _Server(
      shifts: [
        _shift(
          'x',
          'p1',
          _at(thursday, 8),
          _at(thursday, 16),
          status: 'LATE',
          came: _at(thursday, 9).toUtc().toIso8601String(),
        ),
        _shift('y', 'p2', _at(thursday, 8), _at(thursday, 16)),
      ],
    );
    await _show(tester, server);
    await tapKey(tester, 'day-2026-12-24');
    expect(find.text('Not ended yet'), findsOneWidget);
    expect(find.text('Never started'), findsOneWidget);
    await tapKey(tester, 'shift-x');
    expect(byKey('shift-off'), findsNothing);
    await tapKey(tester, 'shift-left');
    // Nothing is made up: the time has to be chosen first.
    await tapKey(tester, 'shift-save');
    expect(server.said, isEmpty);
    await tapKey(tester, 'left-time');
    await tester.tap(find.text('OK'));
    await settle(tester);
    await tapKey(tester, 'shift-save');
    expect(server.last.path, '/shifts/x/clock-out');
    expect(server.last.body['at'], _at(thursday, 16).toUtc().toIso8601String());
    expect(server.last.body['reason'], isNotEmpty);

    await tapKey(tester, 'shift-y');
    expect(byKey('shift-give'), findsNothing);
    await tapKey(tester, 'shift-missed');
    await tapKey(tester, 'shift-save');
    expect(server.last.path, '/shifts/y/no-show');
  });

  testWidgets('a change two people agreed on waits for one answer', (
    tester,
  ) async {
    Json times(DateTime day) => {
      'startTime': _at(day, 8).toUtc().toIso8601String(),
      'endTime': _at(day, 16).toUtc().toIso8601String(),
    };
    Json who(String name) => {
      'user': {'displayName': name},
    };
    final server = _Server(
      shifts: _today(),
      swaps: [
        // Nobody agreed to this one yet: nothing to decide.
        {
          'id': 'w0',
          'requestingEmployee': who('Kojo'),
          'requestingShift': times(_friday),
          'claimingEmployee': null,
        },
        {
          'id': 'w1',
          'requestingEmployee': who('Ama'),
          'requestingShift': times(dayAfter(_friday, 1)),
          'claimingEmployee': who('Kojo'),
          'reason': 'A wedding',
        },
      ],
    );
    await _show(tester, server);
    expect(find.text('Kojo wants to work for Ama'), findsOneWidget);
    await tapKey(tester, 'swap-yes');
    expect(server.last.path, '/shifts/swaps/w1/approve');
    expect(byKey('swap-yes'), findsNothing);
  });

  testWidgets('whoever may only look is offered nothing', (tester) async {
    final server = _Server(
      owner: false,
      rights: ['shifts.view'],
      shifts: _today(),
      swaps: [
        {'id': 'w1'},
      ],
    );
    await _show(tester, server);
    expect(find.text('Ama'), findsOneWidget);
    expect(byKey('shifts-add'), findsNothing);
    await tapKey(tester, 'shift-s2');
    for (final key in ['time', 'give', 'off', 'missed', 'left']) {
      expect(byKey('shift-$key'), findsNothing);
    }
  });

  testWidgets('a small phone with large letters', (tester) async {
    final server = _Server(shifts: _today(), branches: 2);
    await _show(tester, server, text: 1.6, size: const Size(320, 640));
    expect(tester.takeException(), isNull);
    await tapKey(tester, 'shifts-add');
    await tapKey(tester, 'who-p1');
    await tapKey(tester, 'shift-next');
    await tapKey(tester, 'shift-next');
    expect(tester.takeException(), isNull);
  });
}
