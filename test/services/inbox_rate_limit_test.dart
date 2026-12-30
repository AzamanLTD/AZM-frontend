import 'dart:async';

import 'package:azaman/services/api_client.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const storage = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final limited = throwsA(
    isA<ApiException>().having((e) => e.statusCode, 'status', 429),
  );
  setUp(() {
    ApiClient.sessionChanged();
    messenger.setMockMethodCallHandler(storage, (call) async => 'test-token');
  });
  tearDown(() {
    ApiClient.sessionChanged();
    messenger.setMockMethodCallHandler(storage, null);
  });

  test(
    'one rate limit quiets list and badge reads across tabs until retry, leaving messages available',
    () async {
      var now = DateTime.utc(2026);
      final seen = <String>[];
      final client = MockClient((req) async {
        seen.add('${req.method} ${req.url.path}');
        if (seen.length == 1) {
          return http.Response('{}', 429, headers: {'retry-after': '32'});
        }
        return http.Response('{}', 200);
      });
      final friends = ApiClient(client: client, now: () => now);
      final work = ApiClient(client: client, now: () => now);
      await expectLater(friends.get('/friends?limit=100'), limited);
      now = now.add(const Duration(seconds: 31));
      for (final path in [
        '/business-os/employees/team/unread',
        '/friends/requests?page=1',
        '/friends/chat/unread-count',
        '/group-chats',
      ]) {
        await expectLater(work.get(path), limited);
      }
      expect(seen, hasLength(1));
      await friends.get('/friends/chat/one/messages');
      await friends.post('/friends/chat/one/messages', {'text': 'test'});
      await friends.get('/friends', requireAuth: false);
      expect(seen, hasLength(4));
      now = now.add(const Duration(seconds: 1));
      expect((await work.get('/friends')).statusCode, 200);
      expect(seen, hasLength(5));
    },
  );

  test(
    'an earlier session cannot block its successor even when the old request finishes late',
    () async {
      final started = Completer<void>();
      final delayed = Completer<http.Response>();
      final client = ApiClient(
        client: MockClient((req) async {
          if (!started.isCompleted) {
            started.complete();
            return delayed.future;
          }
          return http.Response('{}', 200);
        }),
      );
      final old = expectLater(client.get('/friends'), limited);
      await started.future;
      ApiClient.sessionChanged();
      delayed.complete(http.Response('{}', 429));
      await old;
      expect((await client.get('/friends')).statusCode, 200);
    },
  );

  test(
    'a malformed retry interval expires and a session switch clears a fresh pause',
    () async {
      var now = DateTime.utc(2026);
      var calls = 0;
      final client = ApiClient(
        now: () => now,
        client: MockClient((req) async {
          if (++calls <= 2) {
            return http.Response('{}', 429, headers: {'retry-after': 'bad'});
          }
          return http.Response('{}', 200);
        }),
      );
      await expectLater(client.get('/friends'), limited);
      await expectLater(client.get('/friends'), limited);
      expect(calls, 1);
      now = now.add(const Duration(seconds: 15));
      await expectLater(client.get('/friends'), limited);
      expect(calls, 2);
      ApiClient.sessionChanged();
      expect((await client.get('/friends')).statusCode, 200);
    },
  );
}
