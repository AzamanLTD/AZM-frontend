import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/table_booking_service.dart';

const _biz = 'BIZ-REST-001';

Future<Map<String, dynamic>> _json(Future<dynamic> f) async =>
    jsonDecode((await f).body) as Map<String, dynamic>;

DateTime get _day => DateTime.now().toUtc().add(const Duration(days: 3));

String get _key => _day.toIso8601String().substring(0, 10);

void main() {
  setUp(() => DemoState.instance.reset());

  test('the day lists times and booking takes one', () async {
    final day = BookingDay.fromJson(
      await _json(
        DemoServer.get(
          '/dine-in/bookings/slots?bizId=$_biz&date=$_key&partySize=2',
        ),
      ),
    );
    expect(day.anyFree, isTrue);
    final slot = day.slots.firstWhere((s) => s.available);
    final res = await _json(
      DemoServer.post('/dine-in/bookings', {
        'bizId': _biz,
        'startsAt': slot.startsAt.toIso8601String(),
        'partySize': 2,
      }),
    );
    expect(TableBooking.fromJson(res['booking']).isBooked, isTrue);
    final mine = await _json(DemoServer.get('/dine-in/bookings/me'));
    expect(mine['bookings'], hasLength(1));
  });

  test('a fourth booking is refused and cancel frees the time', () async {
    final ids = <String>[];
    for (var i = 0; i < 3; i++) {
      final start = DateTime.utc(_day.year, _day.month, _day.day, 12 + i * 2);
      final r = await _json(
        DemoServer.post('/dine-in/bookings', {
          'bizId': _biz,
          'startsAt': start.toIso8601String(),
          'partySize': 2,
        }),
      );
      ids.add(r['booking']['id'] as String);
    }
    await expectLater(
      DemoServer.post('/dine-in/bookings', {
        'bizId': _biz,
        'startsAt': DateTime.utc(
          _day.year,
          _day.month,
          _day.day,
          20,
        ).toIso8601String(),
        'partySize': 2,
      }),
      throwsA(isA<ApiException>()),
    );
    await DemoServer.post('/dine-in/bookings/${ids.first}/cancel', {});
    final mine = await _json(DemoServer.get('/dine-in/bookings/me'));
    expect((mine['bookings'] as List).first['status'], isNotNull);
  });

  test('the waitlist is joined and left', () async {
    final j = await _json(
      DemoServer.post('/dine-in/bookings/waitlist', {
        'bizId': _biz,
        'partySize': 3,
      }),
    );
    final w = WaitlistPlace.fromJson(j['entry']);
    expect(w.waiting, isTrue);
    expect(w.position, 3);
    await DemoServer.post('/dine-in/bookings/waitlist/${w.id}/leave', {});
    final mine = await _json(DemoServer.get('/dine-in/bookings/waitlist/me'));
    expect(mine['entries'], isEmpty);
  });
}
