import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/services/api_client.dart';

const _biz = 'BIZ-HOTEL-001';
final _in = DateTime.now().add(const Duration(days: 10));
final _out = _in.add(const Duration(days: 2));

String _d(DateTime t) => t.toIso8601String().substring(0, 10);

Future<Map<String, dynamic>> _json(Future<dynamic> f) async =>
    jsonDecode((await f).body) as Map<String, dynamic>;

Future<double> _balance() async {
  final b = await _json(DemoServer.get('/auth/me/1'));
  return (b['user']['availableBalance'] as num).toDouble();
}

void main() {
  setUp(() => DemoState.instance.reset());

  test('the hotel opens with bookable rooms and a cedi quote', () async {
    final hotel = await _json(DemoServer.get('/marketplace/business/$_biz'));
    final rooms = (hotel['data']['hotelRooms'] as List)
        .map((r) => HotelRoom.fromJson(r as Map<String, dynamic>))
        .toList();
    expect(rooms, hasLength(24));
    expect(rooms.first.isBookable, isTrue);
    expect(rooms.first.priceGhs, '1200.00');

    final q = StayQuote.fromJson(
      await _json(
        DemoServer.get(
          '/marketplace/business/$_biz/stay-quote'
          '?checkIn=${_d(_in)}&checkOut=${_d(_out)}&guests=2',
        ),
      ),
    );
    expect(q.nights, 2);
    expect(q.payInApp, isTrue);
    final deluxe = q.rooms.values.first;
    expect(deluxe.totalGhs, '2400.00');
    expect(deluxe.payTotalGhs, '2424.00');
  });

  test('booking charges after the answer; the room is then taken', () async {
    final before = await _balance();
    final body = {
      'roomId': 'room-hotel-001-101',
      'checkInDate': _in.toIso8601String(),
      'checkOutDate': _out.toIso8601String(),
      'partySize': 2,
      'payWith': 'WALLET',
      'expectedTotalGhs': '2424.00',
    };
    final res = await _json(
      DemoServer.post('/marketplace/business/$_biz/reservations', body),
    );
    expect(res['reservation']['escrow']['status'], 'FUNDED');
    expect(await _balance(), lessThan(before));

    final mine = await _json(DemoServer.get('/reservations/me?limit=50'));
    expect(mine['reservations'], hasLength(1));

    await expectLater(
      DemoServer.post('/marketplace/business/$_biz/reservations', body),
      throwsA(isA<ApiException>()),
    );
  });

  test('a changed price is refused and nothing is charged', () async {
    final before = await _balance();
    await expectLater(
      DemoServer.post('/marketplace/business/$_biz/reservations', {
        'roomId': 'room-hotel-001-101',
        'checkInDate': _in.toIso8601String(),
        'checkOutDate': _out.toIso8601String(),
        'payWith': 'WALLET',
        'expectedTotalGhs': '1.00',
      }),
      throwsA(isA<ApiException>()),
    );
    expect(await _balance(), before);
  });

  test('cancelling early refunds the price', () async {
    final before = await _balance();
    final res = await _json(
      DemoServer.post('/marketplace/business/$_biz/reservations', {
        'roomId': 'room-hotel-001-103',
        'checkInDate': _in.toIso8601String(),
        'checkOutDate': _out.toIso8601String(),
        'payWith': 'WALLET',
        'expectedTotalGhs': '1313.00',
      }),
    );
    final id = res['reservation']['id'] as String;
    await DemoServer.patch('/reservations/$id/cancel', {});
    final after = await _balance();
    expect(after, closeTo(before - 13 / 15.42, 0.05));
  });
}
