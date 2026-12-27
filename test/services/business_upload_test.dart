import 'dart:io';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/workplace_headers.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late File photo;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({
      'auth_token': 'old',
      'refresh_token': 'r1',
    });
    directory = await Directory.systemTemp.createTemp('merchant-upload');
    photo = await File(
      '${directory.path}/frame.png',
    ).writeAsString('framed-picture');
  });
  tearDown(() async {
    await directory.delete(recursive: true);
  });

  Future<String> upload(MockClient client) =>
      BusinessService(apiClient: ApiClient(client: client)).uploadBusinessImage(
        photo,
        folder: 'rooms',
        headers: workplaceHeaders('hotel-42'),
      );

  const saved = '{"success":true,"url":"https://media.example/room.png"}';

  test('photo-only staff upload to the selected catalogue', () async {
    final client = MockClient((request) async {
      expect(request.headers['x-azaman-business'], 'second');
      expect(request.url.queryParameters['folder'], 'products');
      return http.Response(saved, 200);
    });
    final service = BusinessService(
      apiClient: ApiClient(client: client),
      catalogueWorkplace: 'second',
    );
    expect(
      await service.uploadBusinessImage(photo),
      'https://media.example/room.png',
    );
  });

  test('renewal sends the framed bytes and the same workplace twice', () async {
    var attempts = 0;
    final result = await upload(
      MockClient((request) async {
        if (request.url.path.endsWith('/auth/refresh')) {
          return http.Response(
            '{"accessToken":"new","refreshToken":"r2"}',
            200,
          );
        }
        attempts++;
        expect(request.headers['x-azaman-business'], 'hotel-42');
        expect(request.url.queryParameters['folder'], 'rooms');
        expect(request.body, contains('framed-picture'));
        if (attempts == 1) {
          return http.Response('{"code":"TOKEN_EXPIRED"}', 401);
        }
        expect(request.headers['Authorization'], 'Bearer new');
        return http.Response(saved, 200);
      }),
    );
    expect(attempts, 2);
    expect(result, 'https://media.example/room.png');
  });

  test('a late upload cannot be attached after changing accounts', () async {
    await expectLater(
      upload(
        MockClient((_) async {
          ApiClient.sessionChanged();
          return http.Response(saved, 200);
        }),
      ),
      throwsA(isA<ApiException>()),
    );
  });

  test('a refused upload is not retried, even with a valid session', () async {
    var calls = 0;
    await expectLater(
      upload(
        MockClient((_) async {
          calls++;
          return http.Response('{"message":"Access changed"}', 403);
        }),
      ),
      throwsA(isA<ApiException>()),
    );
    expect(calls, 1);
  });

  test(
    'unconfirmed or unusable photo addresses never reach the gallery',
    () async {
      for (final body in [
        '{"success":true}',
        '{"success":false,"url":"https://media.example/room.png"}',
        '{"success":true,"url":"null"}',
      ]) {
        await expectLater(
          upload(MockClient((_) async => http.Response(body, 200))),
          throwsA(isA<BusinessServiceException>()),
        );
      }
    },
  );
}
