// Reading the profile again (a pull on Home, a balance check) must not cost
// the person their live connection. It used to be dropped and made again each
// time, and dropping it also forgets every listener and every open chat room,
// so messages and banners stayed silent until the app was started again.

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:azaman/config.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';

final _refProbe = Provider<Ref>((ref) => ref);

User _person(String id, String token) =>
    User(id: id, username: id, email: '', token: token, role: 'user');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final live = SocketService.instance;
  late Map<String, String> stored;
  late AuthProvider auth;

  setUp(() {
    AppConfig.clearDemoModeOverrideForTest();
    stored = {'auth_token': 'tok-u1', 'user_id': 'u1'};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async {
            final key = call.arguments['key'] as String?;
            if (call.method == 'read') return stored[key];
            if (call.method == 'write') {
              stored[key!] = call.arguments['value'] as String;
            }
            return null;
          },
        );
    final container = ProviderContainer();
    addTearDown(container.dispose);
    auth = AuthProvider(
      ref: container.read(_refProbe),
      client: ApiClient(
        client: MockClient(
          (request) async => http.Response(
            jsonEncode({
              'data': {'id': request.url.pathSegments.last, 'username': 'ama'},
            }),
            200,
          ),
        ),
      ),
    );
  });
  tearDown(live.disconnect);

  test('reading the profile again keeps the connection and who listens to '
      'it', () async {
    await auth.setSessionFromLogin(_person('u1', 'tok-u1'));
    await pumpEventQueue();
    final open = live.rawSocket;
    expect(open, isNotNull);
    var heard = 0;
    live.onBizNotificationsUpdated((_) => heard++);

    await auth.fetchUserDetails();
    await pumpEventQueue();

    expect(identical(live.rawSocket, open), isTrue);
    live.dispatchTestEvent('biz_notifications_updated', {'unreadCount': 3});
    expect(heard, 1);
  });

  test('a new sign-in of the same person makes a new connection', () async {
    await auth.setSessionFromLogin(_person('u1', 'tok-u1'));
    await pumpEventQueue();
    final open = live.rawSocket;

    stored['auth_token'] = 'tok-u1-again';
    await auth.setSessionFromLogin(_person('u1', 'tok-u1-again'));
    await pumpEventQueue();
    expect(live.rawSocket, isNotNull);
    expect(identical(live.rawSocket, open), isFalse);
  });

  test('somebody else never hears through the first person\'s '
      'connection', () async {
    await auth.setSessionFromLogin(_person('u1', 'tok-u1'));
    await pumpEventQueue();
    final open = live.rawSocket;

    stored = {'auth_token': 'tok-u2', 'user_id': 'u2'};
    await auth.setSessionFromLogin(_person('u2', 'tok-u2'));
    await pumpEventQueue();
    expect(live.rawSocket, isNotNull);
    expect(identical(live.rawSocket, open), isFalse);
  });
}
