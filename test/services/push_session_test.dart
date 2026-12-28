import 'dart:async';
import 'dart:convert';

import 'package:azaman/config.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/push_notification_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ApiClient client;
  final sent = <http.Request>[];
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'auth_token': 'signed-in'});
    sent.clear();
    client = ApiClient(
      client: MockClient((request) async {
        sent.add(request);
        return http.Response('{}', 200);
      }),
    );
  });
  test('demo never asks Firebase for a device token', () async {
    AppConfig.enableDemoMode();
    addTearDown(AppConfig.clearDemoModeOverrideForTest);
    await PushNotificationService.instance.init();
    expect(
      await PushNotificationService.syncForSession(
        () => true,
        () async => fail('unexpected token read'),
        client,
      ),
      isNull,
    );
    expect(sent, isEmpty);
  });
  test('a late token cannot follow an account switch', () async {
    final token = Completer<String?>();
    var active = true;
    final pending = PushNotificationService.syncForSession(
      () => active,
      () => token.future,
      client,
    );
    active = false;
    token.complete('old-device');
    expect(await pending, isNull);
    expect(sent, isEmpty);
  });
  test(
    'the last check after secure storage prevents stale registration',
    () async {
      var active = true;
      final pending = client.registerPushToken('old-device', () => active);
      active = false;
      await expectLater(pending, throwsA(isA<ApiException>()));
      expect(sent, isEmpty);
    },
  );
  test(
    'a confirmed device is registered once with the current account',
    () async {
      expect(
        await PushNotificationService.syncForSession(
          () => true,
          () async => 'fresh',
          client,
        ),
        'fresh',
      );
      expect(sent.single.url.path, endsWith('/auth/fcm-token'));
      expect(sent.single.headers['Authorization'], 'Bearer signed-in');
      expect(jsonDecode(sent.single.body), {'fcmToken': 'fresh'});
    },
  );
}
