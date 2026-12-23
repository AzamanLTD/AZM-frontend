// Forwarding a message from the friend and group chats.
//
//   * every page of friends is offered, under the name the server nests in
//     `friend`; archived groups are not;
//   * choosing a chat sends nothing: only the Forward button does, once;
//   * "Forwarded" appears only after the server confirms, a refusal says why,
//     and an answer that never came is not reported as "not sent";
//   * both chat screens reach the picker from the long-press menu.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/screens/chat/forward_dialog.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/screens/group_chat/group_chat_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/message_action_service.dart';
import 'package:azaman/visual/az_tier.dart';

import '../../support/fixed_tier_support.dart';

http.Response _json(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json'},
);

Map<String, dynamic> _friend(String id, int userId, String name) => {
  'id': id,
  'friendshipId': id,
  'friend': {'id': userId, 'username': name},
};

class _Client extends ApiClient {
  final List<(String, Map<String, dynamic>)> posts = [];
  bool friendsFail = false;
  Future<http.Response> Function() onForward = () async => _json({
    'success': true,
    'data': {'id': 'copy-1'},
  });

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    switch (endpoint) {
      case '/friends?limit=100':
        if (friendsFail) throw ApiException(message: 'down', statusCode: 500);
        return _json({
          'friends': [_friend('f1', 7, 'ama')],
          'hasMore': true,
          'nextCursor': 'f1',
        });
      case '/friends?limit=100&cursor=f1':
        return _json({
          'friends': [_friend('f2', 8, 'kofi')],
          'hasMore': false,
          'nextCursor': null,
        });
      case '/group-chats':
        return _json({
          'groups': [
            {'id': 'g1', 'name': 'Market Team', 'status': 'ACTIVE'},
            {'id': 'g2', 'name': 'Old Team', 'status': 'ARCHIVED'},
          ],
        });
    }
    throw ApiException(message: 'not found', statusCode: 404);
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) {
    posts.add((endpoint, body));
    return onForward();
  }
}

final _confirm = find.byKey(const Key('forward-confirm'));
final _problem = find.byKey(const Key('forward-problem'));
final _ama = find.byKey(const ValueKey('forward-to-friend-f1'));
final _team = find.byKey(const ValueKey('forward-to-group-g1'));

class _SeededChat extends PremiumChatNotifier {
  _SeededChat(super.ref, super.params);

  @override
  Future<void> loadMessages({bool loadMore = false}) async {
    state = state.copyWith(
      messages: [
        ChatMessage(
          id: 'm1',
          localId: 'm1',
          senderId: '2',
          senderUsername: 'ama',
          isMe: false,
          text: 'Good morning',
          kind: MessageKind.text,
          timestamp: DateTime(2026, 12, 7, 10),
          status: MessageStatus.read,
        ),
      ],
      isLoading: false,
      hasMore: false,
    );
  }
}

void main() {
  late _Client client;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    client = _Client();
    MessageActionService.testClientOverride = client;
    addTearDown(() => MessageActionService.testClientOverride = null);
  });

  group('the picker', () {
    late List<bool> results;

    Future<void> open(WidgetTester tester) async {
      results = [];
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiClientProvider.overrideWithValue(client)],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async => results.add(
                    await ForwardDialog.show(
                      context: context,
                      messageId: 'm1',
                      fromContext: 'direct',
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    testWidgets('names every friend page and the active groups', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('ama'), findsOneWidget);
      expect(find.text('kofi'), findsOneWidget);
      expect(find.text('Market Team'), findsOneWidget);
      expect(find.text('Old Team'), findsNothing);
      expect(find.text('Unknown'), findsNothing);
    });

    testWidgets('search reaches a friend from a later page', (tester) async {
      await open(tester);
      await tester.enterText(find.byKey(const Key('forward-search')), 'KOF');
      await tester.pumpAndSettle();
      expect(find.text('kofi'), findsOneWidget);
      expect(_ama, findsNothing);
      await tester.enterText(find.byKey(const Key('forward-search')), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('No chat matches your search.'), findsOneWidget);
    });

    testWidgets('sends once, only from the button, and waits for the server', (
      tester,
    ) async {
      final answer = Completer<http.Response>();
      client.onForward = () => answer.future;
      await open(tester);
      expect(tester.widget<FilledButton>(_confirm).onPressed, isNull);

      await tester.tap(_team);
      await tester.pumpAndSettle();
      expect(client.posts, isEmpty);
      expect(find.text('Forward to Market Team'), findsOneWidget);

      await tester.tap(_confirm);
      await tester.pump();
      expect(tester.widget<FilledButton>(_confirm).onPressed, isNull);
      expect(find.text('Forwarded to Market Team'), findsNothing);

      answer.complete(
        _json({
          'success': true,
          'data': {'id': 'copy-1'},
        }),
      );
      await tester.pumpAndSettle();
      expect(client.posts.single.$1, '/messages/forward');
      expect(client.posts.single.$2, {
        'messageId': 'm1',
        'fromContext': 'direct',
        'toContext': 'group',
        'toConversationId': 'g1',
      });
      expect(find.text('Forwarded to Market Team'), findsOneWidget);
      expect(_confirm, findsNothing);
      expect(results, [true]);
    });

    testWidgets('a friend is addressed by friendship, not by user', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(_ama);
      await tester.pumpAndSettle();
      await tester.tap(_confirm);
      await tester.pumpAndSettle();
      expect(client.posts.single.$2['toContext'], 'direct');
      expect(client.posts.single.$2['toConversationId'], 'f1');
    });

    testWidgets('a refusal stays open and another chat can be chosen', (
      tester,
    ) async {
      client.onForward = () async =>
          throw ApiException(message: 'no', statusCode: 403);
      await open(tester);
      await tester.tap(_ama);
      await tester.pumpAndSettle();
      await tester.tap(_confirm);
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(_problem).data,
        'Not forwarded. You can no longer send to ama.',
      );
      expect(find.text('Forwarded to ama'), findsNothing);

      await tester.tap(_team);
      await tester.pumpAndSettle();
      expect(_problem, findsNothing);
      expect(tester.widget<FilledButton>(_confirm).onPressed, isNotNull);
    });

    testWidgets('closing it mid-way still reports the outcome, and keeps the '
        'page', (tester) async {
      final answer = Completer<http.Response>();
      client.onForward = () => answer.future;
      await open(tester);
      await tester.tap(_ama);
      await tester.pumpAndSettle();
      await tester.tap(_confirm);
      await tester.pump();
      await tester.tapAt(const Offset(195, 10));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(_confirm, findsNothing);
      expect(results, [false]);

      answer.complete(
        _json({
          'success': true,
          'data': {'id': 'copy-1'},
        }),
      );
      await tester.pumpAndSettle();
      expect(find.text('Forwarded to ama'), findsOneWidget);
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('a list that did not load says so and can be tried again', (
      tester,
    ) async {
      client.friendsFail = true;
      await open(tester);
      expect(find.text('Some chats could not be loaded.'), findsOneWidget);
      expect(find.text('Market Team'), findsOneWidget);

      client.friendsFail = false;
      await tester.tap(find.byKey(const Key('forward-retry')));
      await tester.pumpAndSettle();
      expect(find.text('Some chats could not be loaded.'), findsNothing);
      expect(find.text('ama'), findsOneWidget);
    });
  });

  test('only a clear refusal is called "not forwarded"', () {
    String text(int status, {String? code}) => forwardProblemText(
      ApiException(message: 'x', statusCode: status, code: code),
      'ama',
    );
    expect(
      text(400, code: 'MESSAGE_NOT_FORWARDABLE'),
      'This message can’t be forwarded.',
    );
    expect(text(404), contains('no longer available'));
    expect(text(429), startsWith('Not forwarded.'));
    for (final unsure in [
      text(408),
      text(500),
      text(502),
      forwardProblemText(TimeoutException('slow'), 'ama'),
      forwardProblemText(const FormatException('no id'), 'ama'),
    ]) {
      expect(unsure, startsWith('We could not confirm'));
      expect(unsure, contains('ama'));
    }
  });

  group('from a chat', () {
    Future<void> forwardFrom(WidgetTester tester, Widget page) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      AppConfig.enableDemoMode();
      addTearDown(AppConfig.clearDemoModeOverrideForTest);
      final container = ProviderContainer(
        overrides: [
          fixedTier(AzTier.still),
          premiumChatProvider.overrideWith((ref, p) => _SeededChat(ref, p)),
          groupDetailProvider.overrideWith(
            (ref, id) async => GroupSummary(
              id: id,
              name: 'Market Mamas',
              status: 'ACTIVE',
              members: const [],
              updatedAt: DateTime(2026, 12, 1),
            ),
          ),
          susuInitiationStatusProvider.overrideWith((ref, id) async => null),
        ],
      );
      container
          .read(authProvider)
          .setUser(
            User(
              id: DemoSeedData.demoUserId,
              username: DemoSeedData.demoUsername,
              email: 'x@demo.azaman.app',
              token: DemoSeedData.demoToken,
              role: 'USER',
              azmBalance: 0,
              availableBalance: 0,
            ),
          );
      // Bounded: the chat has animations that never settle.
      Future<void> settle() async {
        for (var i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: page),
        ),
      );
      await settle();
      await tester.longPress(find.text('Good morning'));
      // The bubble is captured with the engine, which needs real time.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await settle();
      await tester.tap(find.byKey(const ValueKey('chat_menu_forward')));
      await settle();
      expect(_confirm, findsOneWidget);

      final chats = find.byWidgetPredicate((w) {
        final key = w.key;
        return key is ValueKey<String> && key.value.startsWith('forward-to-');
      });
      await tester.tap(chats.first);
      await settle();
      await tester.tap(_confirm);
      await settle();
      expect(client.posts.single.$1, '/messages/forward');
      expect(client.posts.single.$2['messageId'], 'm1');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 5));
      container.dispose();
    }

    testWidgets('a friend chat forwards as direct', (tester) async {
      await forwardFrom(
        tester,
        const FriendChatScreen(
          friendshipId: 'demo-friendship-2',
          friendUsername: 'Bella',
          friendId: 2,
        ),
      );
      expect(client.posts.single.$2['fromContext'], 'direct');
    });

    testWidgets('a group chat forwards as group', (tester) async {
      await forwardFrom(tester, const GroupChatScreen(groupId: 'g1'));
      expect(client.posts.single.$2['fromContext'], 'group');
    });
  });
}
