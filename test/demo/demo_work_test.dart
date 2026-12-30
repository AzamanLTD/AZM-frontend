// Work mode in the demo: off means no employer, on means five jobs, one in
// each line of work, each with the rights and the tools that belong to it.
import 'dart:convert';
import 'package:azaman/services/api_client.dart' show ApiException;

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/services/business_service.dart';

final _noBusiness = BusinessProfile.fromJson({'id': 'x'});

Future<Map> _get(String path) async {
  final res = await DemoServer.get(path);
  return jsonDecode(res!.body) as Map;
}

void main() {
  setUp(() => DemoState.instance.reset());

  test('off: the member is not an employee', () async {
    final body = await _get('/business-os/employees/me');
    expect(body['employee'], isNull);
    expect(body, {'success': true, 'employee': null});
    expect(await _get('/business-os/employees/my-dashboard'), {
      'success': true,
      'dashboard': null,
    });
    expect(await _get('/business-os/employees/my-workplaces'), {
      'success': true,
      'workplaces': [],
      'past': [],
    });
  });

  test('switching Work off removes the selected job and its rights', () async {
    DemoState.instance.workMode = true;
    const job = '?workplace=stay';
    final before = await _get('/business/me$job');
    expect(before['access']['permissions'], isNotEmpty);
    DemoState.instance.workMode = false;
    expect(await _get('/business-os/employees/me$job'), {
      'success': true,
      'employee': null,
    });
    expect(await _get('/business-os/employees/my-dashboard$job'), {
      'success': true,
      'dashboard': null,
    });
    expect(await _get('/business-os/employees/team/inbox$job'), {
      'success': true,
      'canChat': false,
      'conversations': [],
    });
    for (final suffix in ['', job]) {
      await expectLater(
        DemoServer.get('/business/me$suffix'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'status', 404)
              .having((e) => e.body?['access'], 'access', isNull),
        ),
      );
    }
  });

  test('on: five jobs, one in each line of work, at general manager', () async {
    DemoState.instance.workMode = true;
    final body = await _get('/business-os/employees/my-workplaces');
    final jobs = (body['workplaces'] as List).cast<Map>();
    expect(
      [for (final j in jobs) j['vertical']],
      ['Eat', 'Shop', 'Stay', 'Ride', 'Fuel'],
    );
    for (final j in jobs) {
      expect(j['roleLabel'], 'General manager');
    }
  });

  test('each job answers as its own employer', () async {
    DemoState.instance.workMode = true;
    for (final id in ['eat', 'shop', 'stay', 'ride', 'fuel']) {
      final me = await _get('/business-os/employees/me?workplace=$id');
      expect((me['employee'] as Map)['id'], 'emp-$id');
      final biz = await _get('/business/me?workplace=$id');
      expect((biz['access'] as Map)['isOwner'], false);
    }
  });

  test('the rights open the tools of that line of work only', () async {
    DemoState.instance.workMode = true;
    Future<StaffAccess> access(String id) async {
      final biz = await _get('/business/me?workplace=$id');
      return StaffAccess(
        business: _noBusiness,
        permissions: {
          for (final p in (biz['access'] as Map)['permissions'] as List)
            p.toString(),
        },
      );
    }

    final eat = await access('eat');
    expect(eat.canWaitTables, isTrue);
    expect(eat.canRunFrontDesk, isFalse);
    expect(eat.canRunTrips, isFalse);

    final stay = await access('stay');
    expect(stay.canRunFrontDesk, isTrue);
    expect(stay.canKeepRooms, isTrue);
    expect(stay.canWaitTables, isFalse);

    final ride = await access('ride');
    expect(ride.canRunTrips, isTrue);
    expect(ride.canCheckIn, isTrue);

    final shop = await access('shop');
    expect(shop.canSeeOrders, isTrue);
    expect(shop.canShootProducts, isTrue);

    final fuel = await access('fuel');
    expect(fuel.hasWorkInApp, isTrue); // orders only; no fuel tool exists yet
    expect(fuel.canRunTrips, isFalse);
  });

  test('a time off request is kept for the session at its own job', () async {
    DemoState.instance.workMode = true;
    await DemoServer.post('/business-os/employees/time-off?workplace=stay', {
      'type': 'SICK',
      'startDate': DateTime(2027, 1, 4).toIso8601String(),
      'endDate': DateTime(2027, 1, 5).toIso8601String(),
      'reason': 'Flu',
    });
    final stay = await _get('/business-os/time-off/my-requests?workplace=stay');
    final eat = await _get('/business-os/time-off/my-requests?workplace=eat');
    expect((stay['requests'] as List).length, 3);
    expect((eat['requests'] as List).length, 2);
  });

  test('stay: checking a guest in moves them in house', () async {
    DemoState.instance.workMode = true;
    var desk = await _get('/business-os/hotel/front-desk?date=2026-12-16');
    final arrivals = (desk['overview'] as Map)['arrivalList'] as List;
    final id = (arrivals.first as Map)['id'];
    expect(arrivals.first['room']['status'], 'CLEANING');
    await expectLater(
      DemoServer.post('/reservations/$id/checkin-by-id', {'azamanId': 'AZM-1'}),
      throwsA(
        isA<ApiException>().having((e) => e.code, 'code', 'ROOM_NOT_READY'),
      ),
    );
    await DemoServer.post('/business-os/hotel/housekeeping/t3/done', {});
    final ready = await _get('/business-os/hotel/front-desk?date=2026-12-16');
    expect(
      ready['overview']['arrivalList'].first['room']['status'],
      'AVAILABLE',
    );
    await DemoServer.post('/reservations/$id/checkin-by-id', {
      'azamanId': 'AZM-1',
    });
    desk = await _get('/business-os/hotel/front-desk?date=2026-12-16');
    final after = (desk['overview'] as Map)['arrivalList'] as List;
    expect(after.length, arrivals.length - 1);
    expect(
      (desk['overview']['inHouseList'] as List)
          .where((s) => s['id'] == id)
          .single['room']['status'],
      'OCCUPIED',
    );
  });

  test('reset turns Work mode off again', () async {
    DemoState.instance.workMode = true;
    DemoState.instance.reset();
    expect(DemoState.instance.workMode, isFalse);
  });
}
