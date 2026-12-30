import 'dart:convert';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/hotel_staff_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../support/secure_storage_stub.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => stubSecureStorage(token: 'signed-in'));

  const moved = {
    'id': 'r1',
    'businessProfileId': 'b1',
    'status': 'CHECKED_IN',
    'serviceItemId': 'room2',
  };
  Future<void> move(HotelStaffService service) => service.moveRoom(
    'r1',
    newRoomId: 'room2',
    reason: '  AC broken  ',
    expectedRoomId: 'room1',
    expectedStatus: 'CHECKED_IN',
  );

  test(
    'a move sends the reviewed assignment for exactly the selected hotel',
    () async {
      final requests = <http.Request>[];
      final api = ApiClient(
        client: MockClient((request) async {
          requests.add(request);
          return http.Response(
            jsonEncode({
              'data': {'ok': true, 'reservation': moved},
            }),
            200,
          );
        }),
      );
      await expectLater(move(HotelStaffService(api)), throwsFormatException);
      expect(requests, isEmpty);
      await move(HotelStaffService(api, workplaceId: 'b1'));
      final sent = requests.single;
      expect(sent.method, 'POST');
      expect(
        sent.url.path,
        endsWith('/business-os/hotel/front-desk/r1/move-room'),
      );
      expect(sent.headers['x-azaman-business'], 'b1');
      expect(jsonDecode(sent.body), {
        'newRoomId': 'room2',
        'reason': 'AC broken',
        'expectedRoomId': 'room1',
        'expectedStatus': 'CHECKED_IN',
      });
    },
  );

  test('a 200 response alone cannot establish that this guest moved', () async {
    for (final answer in [
      {},
      {'ok': true},
      {'ok': false, 'reservation': moved},
      for (final bad in [
        {'id': 'someone-else'},
        {'businessProfileId': 'b2'},
        {'status': 'CHECKED_OUT'},
        {'serviceItemId': 'room1'},
      ])
        {
          'ok': true,
          'reservation': {...moved, ...bad},
        },
    ]) {
      var calls = 0;
      final api = ApiClient(
        client: MockClient((request) async {
          calls++;
          return http.Response(jsonEncode({'data': answer}), 200);
        }),
      );
      await expectLater(
        move(HotelStaffService(api, workplaceId: 'b1')),
        throwsFormatException,
      );
      expect(calls, 1);
    }
  });

  test('only available rooms in this hotel may be offered once', () async {
    const ready = {
      'id': 'room2',
      'roomNumber': '102',
      'businessProfileId': 'b1',
      'status': 'AVAILABLE',
    };
    var rooms = [
      ready,
      {...ready, 'id': 'room3', 'roomNumber': '103', 'status': 'CLEANING'},
    ];
    final api = ApiClient(
      client: MockClient((request) async {
        expect(request.headers['x-azaman-business'], 'b1');
        return http.Response(
          jsonEncode({'success': true, 'rooms': rooms}),
          200,
        );
      }),
    );
    final service = HotelStaffService(api, workplaceId: 'b1');
    expect((await service.freeRooms()).single.id, 'room2');
    rooms = [ready, ready];
    await expectLater(service.freeRooms(), throwsFormatException);
    rooms = [
      {...ready, 'businessProfileId': 'b2'},
    ];
    await expectLater(service.freeRooms(), throwsFormatException);
  });
}
