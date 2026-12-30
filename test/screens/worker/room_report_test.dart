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

  const photo = 'https://example.test/room.jpg';
  const report = {
    'id': 'task',
    'status': 'PENDING',
    'taskType': 'MAINTENANCE',
    'room': {'id': 'room-1', 'roomNumber': '101'},
    'description': 'AC leaks \u00b7 reported by Kofi',
    'beforePhotoUrl': photo,
  };
  Future<void> submit(Map response) async {
    final api = ApiClient(
      client: MockClient((req) async {
        expect(req.url.path, endsWith('/hotel/rooms/room-1/problem'));
        expect(jsonDecode(req.body), {'note': 'AC   leaks', 'photoUrl': photo});
        return http.Response.bytes(utf8.encode(jsonEncode(response)), 201);
      }),
    );
    final task = await HotelStaffService(
      api,
      workplaceId: 'h1',
    ).reportProblem('room-1', note: 'AC   leaks', photoUrl: photo);
    expect(task.id, 'task');
  }

  test('a repair can include the reporting worker', () async {
    await submit({'success': true, 'data': report});
  });
  test('a success response must describe this report and this room', () async {
    for (final change in [
      {
        'room': {'id': 'room-2'},
      },
      {'businessProfileId': 'h2'},
      {'id': ''},
      {'taskType': 'DAILY_REFRESH'},
      {'status': 'COMPLETED'},
      {'status': null},
      {'description': 'Loose door'},
      {'beforePhotoUrl': null},
    ]) {
      await expectLater(
        submit({
          'success': true,
          'data': {...report, ...change},
        }),
        throwsFormatException,
        reason: change.toString(),
      );
    }
    await expectLater(
      submit({'success': false, 'data': report}),
      throwsFormatException,
    );
  });
}
