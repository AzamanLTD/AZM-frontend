// Older history is asked for the way each server route reads it: friend chats
// by page number, group chats by the cursor of the last answer. A message in
// two pages is shown once.
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';

class _FixedAuth extends AuthProvider {
  @override
  User? get user => User(
    id: '7',
    username: 'me',
    email: 'me@example.com',
    token: 'tok',
    role: 'USER',
    availableBalance: 0,
  );
  @override
  Future<void> fetchUserDetails() async {}
}

Map<String, dynamic> _row(int n) => {
  'id': 'm$n',
  'senderId': 2,
  'messageType': 'TEXT',
  'content': 'Message $n',
  'createdAt': DateTime.utc(2025, 12, 1, 8, n).toIso8601String(),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final asked = <Map<String, String>>[];

  setUpAll(() {
    http.runWithClient(
      () => apiClient,
      () => MockClient((request) async {
        final query = request.url.queryParameters;
        asked.add(query);
        final group = request.url.path.contains('/group-chats/');
        final older = query['page'] == '2' || query['cursor'] == 'm3';
        return http.Response(
          jsonEncode({
            // m3 is in both pages, as when a message arrives between reads.
            'messages': older
                ? [_row(3), _row(2), _row(1)]
                : [_row(4), _row(3)],
            if (!group) 'hasMore': !older,
            if (group) 'nextCursor': older ? null : 'm3',
          }),
          200,
        );
      }),
    );
  });

  setUp(() {
    asked.clear();
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
    SocketService.instance.rawSocketForTesting = null;
  });

  for (final (context, key, value) in [
    (ChatContext.friend, 'page', '2'),
    (ChatContext.group, 'cursor', 'm3'),
  ]) {
    testWidgets('older ${context.name} messages load once each', (
      tester,
    ) async {
      final params = ChatContextParams(context: context, contextId: 'c1');
      final container = ProviderContainer(
        overrides: [authProvider.overrideWith((ref) => _FixedAuth())],
      );
      final sub = container.listen(premiumChatProvider(params), (_, __) {});
      Future<void> settle() async {
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 10));
        }
      }

      await settle();
      expect(sub.read().hasMore, isTrue);
      container
          .read(premiumChatProvider(params).notifier)
          .loadMessages(loadMore: true);
      await settle();

      expect(asked.last[key], value);
      expect(sub.read().messages.map((m) => m.id), ['m4', 'm3', 'm2', 'm1']);
      expect(sub.read().hasMore, isFalse);
      sub.close();
      container.dispose();
      await tester.pump(const Duration(seconds: 1));
    });
  }
}
