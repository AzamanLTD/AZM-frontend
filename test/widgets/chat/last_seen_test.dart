// Under a friend's name: here now, or when they last were, in words. Somebody
// who hides it leaves nothing there.
import 'dart:convert';

import 'package:azaman/providers/presence_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../../support/chat_server_fake.dart';

class _Status extends ApiClient {
  Map<String, Object?> body = {'success': true};
  int reads = 0;
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    reads++;
    expect(endpoint, '/users/2/status');
    return http.Response(jsonEncode(body), 200);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 26, 15);

  group('the words', () {
    test('today, yesterday, a date, and a date in another year', () {
      String words(DateTime at) => lastSeenWords(at, now);
      expect(words(DateTime(2026, 12, 26, 9, 5)), 'Last seen today at 9:05 am');
      expect(
        words(DateTime(2026, 12, 26, 0, 1)),
        'Last seen today at 12:01 am',
      );
      expect(
        words(DateTime(2026, 12, 25, 23, 59)),
        'Last seen yesterday at 11:59 pm',
      );
      expect(words(DateTime(2026, 12, 3)), 'Last seen on 3 Dec');
      expect(words(DateTime(2025, 5, 3)), 'Last seen on 3 May 2025');
    });
    test('nothing known, nothing said', () {
      expect(presenceWords(null, now), isNull);
      expect(presenceWords((online: false, lastSeen: null), now), isNull);
      expect(presenceWords((online: true, lastSeen: null), now), 'Online');
    });
  });

  group('what the server says', () {
    late _Status api;
    late FakeChatSocket socket;
    late ProviderContainer container;

    setUp(() {
      api = _Status();
      socket = FakeChatSocket();
      SocketService.instance.rawSocketForTesting = socket;
      container = ProviderContainer(
        overrides: [apiClientProvider.overrideWithValue(api)],
      );
    });
    tearDown(() {
      container.dispose();
      SocketService.instance.rawSocketForTesting = null;
    });

    Presence? read() => container.read(presenceProvider(2));

    test('is kept true by what happens next', () async {
      api.body = {'isOnline': false, 'lastSeenAt': '2026-12-26T08:00:00.000Z'};
      container.listen(presenceProvider(2), (_, _) {});
      await Future<void>.delayed(Duration.zero);
      expect(read()?.lastSeen, DateTime.utc(2026, 12, 26, 8));

      socket.receive('user_online', {'userId': 2});
      expect(read(), (online: true, lastSeen: null));
      socket.receive('user_offline', {'userId': 5});
      expect(read()?.online, isTrue, reason: 'that was somebody else');
      socket.receive('user_offline', {
        'userId': 2,
        'lastSeenAt': '2026-12-26T09:00:00.000Z',
      });
      expect(read(), (online: false, lastSeen: DateTime.utc(2026, 12, 26, 9)));
    });

    test('somebody who hides it, and a break in the line', () async {
      api.body = {'isOnline': false, 'lastSeenAt': null};
      container.listen(presenceProvider(2), (_, _) {});
      await Future<void>.delayed(Duration.zero);
      expect(presenceWords(read(), now), isNull);
      expect(api.reads, 1);
      socket.receive('connect');
      expect(api.reads, 2);
    });
  });
}
