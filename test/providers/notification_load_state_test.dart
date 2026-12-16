// The notification list says where it stands against the server, so a screen
// can show a stand-in while loading and an honest "couldn't load" when the
// server could not be reached, instead of an empty list that looks like
// "nothing happened". It also asks again when the member's token appears,
// because a cold start builds the list before sign-in has finished.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';

class _Api extends ApiClient {
  _Api() : super();

  int gets = 0;
  Future<http.Response> Function() onGet = () async =>
      http.Response('{"notifications": []}', 200);

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) {
    gets++;
    return onGet();
  }
}

class _Socket implements SocketService {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Auth extends AuthProvider {
  _Auth(this._token);

  String? _token;

  void signIn(String token) {
    _token = token;
    notifyListeners();
  }

  @override
  User? get user => _token == null
      ? null
      : User.fromJson({
          'id': 'u1',
          'username': 'u',
          'email': 'u@example.com',
          'token': _token,
          'role': 'USER',
        });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ProviderContainer make(_Api api, _Auth auth) {
    final c = ProviderContainer(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        socketServiceProvider.overrideWithValue(_Socket()),
        authProvider.overrideWith((ref) => auth),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('a fetch that is in flight is loading, then loaded', () async {
    final api = _Api();
    final reply = Completer<http.Response>();
    api.onGet = () => reply.future;
    final c = make(api, _Auth('tok'));
    c.listen(notificationProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(notificationLoadProvider), NotificationLoadState.loading);
    reply.complete(http.Response('{"notifications": []}', 200));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(notificationLoadProvider), NotificationLoadState.loaded);
  });

  test('a refused fetch is failed, never an empty "all caught up"', () async {
    final api = _Api()..onGet = () async => http.Response('nope', 500);
    final c = make(api, _Auth('tok'));
    c.listen(notificationProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(notificationLoadProvider), NotificationLoadState.failed);
  });

  test('a fetch that throws is failed', () async {
    final api = _Api()..onGet = () async => throw Exception('offline');
    final c = make(api, _Auth('tok'));
    c.listen(notificationProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(notificationLoadProvider), NotificationLoadState.failed);
  });

  test('without a token nothing is asked and the state stays idle', () async {
    final api = _Api();
    final c = make(api, _Auth(null));
    c.listen(notificationProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    expect(api.gets, 0);
    expect(c.read(notificationLoadProvider), NotificationLoadState.idle);
  });

  test(
    'the list is asked for when the token appears after the build',
    () async {
      final api = _Api();
      final auth = _Auth(null);
      final c = make(api, auth);
      c.listen(notificationProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      expect(api.gets, 0);
      auth.signIn('tok');
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(api.gets, 1);
      expect(c.read(notificationLoadProvider), NotificationLoadState.loaded);
    },
  );
}
