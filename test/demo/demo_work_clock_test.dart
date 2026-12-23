// The demo employer: clock-in answers with its own time and keeps the shift
// while open, clock-out reports what it knows and leaves the rest unknown, and
// every state of the Work shell can be reached from the seeded data.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/services/api_client.dart';

Future<Map> _get(String path) async =>
    jsonDecode((await DemoServer.get(path))!.body) as Map;

Future<Map> _post(String path, [Map<String, dynamic> body = const {}]) async =>
    jsonDecode((await DemoServer.post(path, body))!.body) as Map;

void main() {
  setUp(() {
    DemoState.instance.reset();
    DemoState.instance.workMode = true;
  });

  test(
    'workplaces carry today, device, role and colour as the shell reads them',
    () async {
      final jobs =
          ((await _get('/business-os/employees/my-workplaces'))['workplaces']
                  as List)
              .cast<Map>();
      final by = {for (final j in jobs) j['id']: j};
      expect(by['eat']!['todayShift'], isNotNull);
      expect(by['eat']!['hasPresenceDevice'], true);
      expect(
        by['shop']!['todayShift'],
        isNull,
        reason: 'staff may clock in with no shift',
      );
      expect(
        by['shop']!['hasPresenceDevice'],
        false,
        reason: 'and with no device',
      );
      expect(
        by['fuel']!['hasPresenceDevice'],
        isNull,
        reason: 'unknown is not false',
      );
      expect(by['stay']!['themeHex'], isNotNull);
      expect(
        by['eat']!['themeHex'],
        isNull,
        reason: 'Seal blue until a business sets one',
      );
      for (final j in jobs) {
        expect(j['highestRole'], true);
      }
    },
  );

  test('staff role: plain roles, no highest role, fewer rights', () async {
    DemoState.instance.workStaffRole = true;
    final jobs =
        ((await _get('/business-os/employees/my-workplaces'))['workplaces']
                as List)
            .cast<Map>();
    expect(
      [for (final j in jobs) j['roleLabel']],
      ['Waiter', 'Cashier', 'Receptionist', 'Counter clerk', 'Pump attendant'],
    );
    for (final j in jobs) {
      expect(j['highestRole'], false);
    }
    final biz = await _get('/business/me?workplace=eat');
    expect(
      ((biz['access'] as Map)['permissions'] as List).contains(
        'payroll.process',
      ),
      isFalse,
    );
  });

  test(
    'Shop managers can fulfil orders without guest check-in rights',
    () async {
      final biz = await _get('/business/me?workplace=shop');
      final rights = (biz['access'] as Map)['permissions'] as List;
      expect(rights, contains('orders.manage'));
      expect(rights, isNot(contains('reservations.manage')));
    },
  );

  test(
    'team messages stay at the chosen job and retries return one message',
    () async {
      const base = '/business-os/employees/team';
      expect((await _get('$base/inbox'))['canChat'], false);
      await _post('/business-os/employees/clock-in', {'workplace': 'shop'});
      expect((await _get('$base/inbox'))['conversations'], isEmpty);
      final members = (await _get('$base?workplace=shop'))['members'] as List;
      final member = members.firstWhere((m) => m['onDuty'] == false);
      final path = '$base/${member['id']}/messages?workplace=shop';
      for (var i = 0; i < 2; i++) {
        await _post(path, {'requestId': 'abc', 'text': 'Friday?'});
      }
      expect((await _get(path))['messages'], hasLength(1));
      expect((await _get('$base/inbox'))['conversations'], hasLength(1));
      await _post('/business-os/employees/shifts/ride-today/clock-in', {
        'workplace': 'ride',
      });
      expect(
        (await _get('$base/ride-0/messages?workplace=ride'))['messages'],
        isEmpty,
      );
      DemoState.instance.workStaffRole = true;
      await _post('/business-os/employees/clock-in', {'workplace': 'shop'});
      expect((await _get(path))['messages'], isEmpty);
    },
  );

  test('cover and claim stay pending and leave the rota alone', () async {
    const path = '/business-os/employees';
    final before = await _get('$path/my-shifts?workplace=shop');
    final asked = await _post(
      '$path/shifts/shop-s3/request-swap?workplace=shop',
    );
    expect(asked['swap']['status'], 'PENDING');
    final open =
        (await _get('$path/shifts/open?workplace=shop'))['swaps'] as List;
    final shift = open.single['requestingShift'];
    final reply = await _post(
      '/business-os/shifts/swaps/cover-shop/claim?workplace=shop',
      {
        'expectedStartTime': shift['startTime'],
        'expectedEndTime': shift['endTime'],
      },
    );
    expect(reply['swap']['status'], 'PENDING');
    expect(
      (await _get('$path/my-shift-swaps?workplace=shop'))['swaps'],
      hasLength(2),
    );
    expect((await _get('$path/shifts/open?workplace=shop'))['swaps'], isEmpty);
    expect(
      (await _get('$path/my-shifts?workplace=shop'))['shifts'],
      before['shifts'],
    );
  });
  test('my shifts lists today before, during and after the clock-in', () async {
    Future<Map> today() async {
      final r =
          (await _get(
                '/business-os/employees/my-shifts?workplace=eat',
              ))['shifts']
              as List;
      return r.cast<Map>().firstWhere((s) => s['id'] == 'eat-today');
    }

    expect((await today())['status'], 'SCHEDULED');
    await _post('/business-os/employees/shifts/eat-today/clock-in', {
      'workplace': 'eat',
    });
    expect((await today())['status'], 'CLOCKED_IN');
    await _post('/business-os/employees/shifts/eat-today/clock-out', {
      'workplace': 'eat',
    });
    expect((await today())['status'], 'CLOCKED_OUT');
  });

  test('clock in then out at a scheduled shift', () async {
    var dash =
        (await _get(
              '/business-os/employees/my-dashboard?workplace=eat',
            ))['dashboard']
            as Map;
    expect(dash['currentShift'], isNull);

    final inRes = await _post(
      '/business-os/employees/shifts/eat-today/clock-in',
      {'workplace': 'eat'},
    );
    expect(inRes['serverTime'], isNotNull);
    expect((inRes['shift'] as Map)['status'], 'CLOCKED_IN');

    dash =
        (await _get(
              '/business-os/employees/my-dashboard?workplace=eat',
            ))['dashboard']
            as Map;
    expect((dash['currentShift'] as Map)['id'], 'eat-today');
    expect((dash['currentShift'] as Map)['clockedInAt'], inRes['serverTime']);

    // Clocking in twice is one clock-in.
    final again = await _post(
      '/business-os/employees/shifts/eat-today/clock-in',
      {'workplace': 'eat'},
    );
    expect(again['serverTime'], inRes['serverTime']);

    final out = await _post(
      '/business-os/employees/shifts/eat-today/clock-out',
      {'workplace': 'eat'},
    );
    final rows = ((out['summary'] as Map)['rows'] as List).cast<Map>();
    expect(
      rows.firstWhere((r) => r['label'] == 'Tips')['value'],
      isNull,
      reason: 'tips are unknown until the till closes',
    );
    dash =
        (await _get(
              '/business-os/employees/my-dashboard?workplace=eat',
            ))['dashboard']
            as Map;
    expect(dash['currentShift'], isNull);
    final jobs =
        ((await _get('/business-os/employees/my-workplaces'))['workplaces']
                as List)
            .cast<Map>();
    expect(jobs.firstWhere((j) => j['id'] == 'eat')['todayShift'], isNull);
  });

  test('clock in with no scheduled shift uses the unscheduled path', () async {
    final inRes = await _post('/business-os/employees/clock-in', {
      'workplace': 'shop',
    });
    final shift = inRes['shift'] as Map;
    expect(shift['shiftLabel'], 'Unscheduled shift');
    expect((shift['id'] as String).startsWith('shop-open-'), isTrue);
    final out = await _post(
      '/business-os/employees/shifts/${shift['id']}/clock-out',
      {'workplace': 'shop'},
    );
    expect(out['success'], true);
  });

  test('clocking out when not clocked in is refused', () async {
    expect(
      () => DemoServer.post(
        '/business-os/employees/shifts/eat-today/clock-out',
        {'workplace': 'eat'},
      ),
      throwsA(isA<ApiException>()),
    );
  });

  test(
    'open items, today and the summary are seeded for every line of work',
    () async {
      for (final id in ['eat', 'shop', 'stay', 'ride', 'fuel']) {
        final open = await _get(
          '/business-os/employees/work/open-items?workplace=$id',
        );
        expect((open['items'] as List), isNotEmpty);
        expect((open['handOver'] as List), isNotEmpty);
        final today = await _get(
          '/business-os/employees/work/today?workplace=$id',
        );
        expect((today['metrics'] as List).length, 3);
      }
      final eat = await _get('/business-os/employees/work/today?workplace=eat');
      expect(eat['announcement'], isNotNull);
      expect(eat['target'], isNotNull);
    },
  );

  test(
    'offline: the clock-in does not reach the server and changes nothing',
    () async {
      DemoState.instance.network = DemoNetwork.offline;
      await expectLater(
        DemoServer.post('/business-os/employees/shifts/eat-today/clock-in', {
          'workplace': 'eat',
        }),
        throwsA(anything),
      );
      DemoState.instance.network = DemoNetwork.normal;
      final dash =
          (await _get(
                '/business-os/employees/my-dashboard?workplace=eat',
              ))['dashboard']
              as Map;
      expect(dash['currentShift'], isNull);
    },
  );
}
