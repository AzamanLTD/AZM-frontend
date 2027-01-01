// Star a message from its menu, see the star once the server has it, and find
// it again in Starred messages, which leads back to its chat.
import 'dart:async';
import 'dart:convert';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/screens/chat/starred_messages_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/message_action_service.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/az_pull_to_refresh.dart';
import 'package:azaman/widgets/chat/chat_message_menu.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/chat_server_fake.dart' show SignedInMember, me;
import '../../support/fixed_tier_support.dart';

ChatMessage _message({bool? starred, String id = 'm1'}) => ChatMessage(
  id: id,
  localId: 'l1',
  senderId: '2',
  isMe: false,
  text: 'The gate code is 4417',
  kind: MessageKind.text,
  timestamp: DateTime(2026, 12, 1, 10),
  status: MessageStatus.read,
  isStarred: starred,
);

class _Member extends SignedInMember {
  String id = '1';
  @override
  User get user => super.user!.copyWith(id: id);

  void switchAccount() {
    id = '2';
    notifyListeners();
  }
}

class _Stars extends ApiClient {
  final patches = <String>[];
  bool fails = false;
  List<Map<String, dynamic>>? rows;
  Completer<void>? pending;

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async => http.Response(
    jsonEncode({
      'success': true,
      'data':
          rows ??
          [
            {
              'id': 'm1',
              'context': 'direct',
              'content': 'The gate code is 4417',
              'messageType': 'TEXT',
              'createdAt': '2026-12-01T10:00:00Z',
              'senderId': 2,
              'senderName': 'Ama',
              'conversationId': 'f1',
            },
            {
              'id': 'm2',
              'context': 'group',
              'content': '',
              'messageType': 'AUDIO',
              'createdAt': '2026-11-01T10:00:00Z',
              'senderId': me,
              'senderName': 'me',
              'conversationId': 'g1',
              'groupName': 'Hikers',
            },
          ],
    }),
    200,
  );

  @override
  Future<http.Response> patch(
    String endpoint, {
    Map<String, dynamic>? body,
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    patches.add(endpoint);
    if (pending != null) await pending!.future;
    if (fails) throw ApiException(message: 'Busy', statusCode: 503);
    return http.Response(
      jsonEncode({
        'success': true,
        'data': {'id': 'm1', 'isStarred': false},
      }),
      200,
    );
  }
}

class _People extends FriendProvider {
  _People(super.ref) {
    friends = [
      {
        'friendshipId': 'f1',
        'friend': {'id': 2, 'username': 'ama', 'displayName': 'Ama'},
      },
    ];
  }

  @override
  Future<void> fetchFriends() async {}
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Finder key(String k) => find.byKey(ValueKey(k));

  Future<void> hold(
    WidgetTester tester,
    ChatMessage m,
    void Function(ChatMessage)? onStar,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [fixedTier(AzTier.still)],
        child: MaterialApp(
          home: Scaffold(
            body: ChatForwardScope(
              onForward: (_) {},
              onStar: onStar,
              child: PremiumMessageBubble(message: m, myUserId: me),
            ),
          ),
        ),
      ),
    );
    await tester.longPress(find.text('The gate code is 4417'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('the menu stars a message, and says when it has one', (
    tester,
  ) async {
    final asked = <String>[];
    await hold(tester, _message(), (m) => asked.add(m.id));
    expect(key('bubble_star'), findsNothing);
    await tester.tap(key('chat_menu_star'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(asked, ['m1']);

    await hold(tester, _message(starred: true), (m) => asked.add(m.id));
    expect(key('bubble_star'), findsOneWidget);
    expect(find.text('Remove star'), findsOneWidget);
    expect(key('chat_menu_star'), findsNothing);
  });

  testWidgets('no star for an unsent message, nor where a chat has none', (
    tester,
  ) async {
    await hold(tester, _message(id: ''), (_) {});
    expect(key('chat_menu_star'), findsNothing);
    // Dismiss the first menu so the second press reaches its own bubble.
    await tester.tapAt(const Offset(6, 600));
    await tester.pumpAndSettle();
    await hold(tester, _message(), null);
    expect(key('chat_menu_star'), findsNothing);
  });

  Map<String, dynamic> row(
    String id,
    String? expiry, {
    String room = 'direct',
  }) => {
    'id': id,
    'content': 'Body $id',
    'expiresAt': expiry,
    'context': room,
    'conversationId': room == 'direct' ? 'f1' : 'g1',
    'senderName': 'Ama',
    'senderId': 2,
    'messageType': expiry == null ? 'TRANSFER_COMPLETED' : 'TEXT',
  };

  Future<void> openStars(
    WidgetTester tester,
    _Stars api,
    DateTime Function() now, {
    SignedInMember? member,
  }) async {
    MessageActionService.testClientOverride = api;
    addTearDown(() => MessageActionService.testClientOverride = null);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => member ?? SignedInMember()),
          friendProvider.overrideWith(_People.new),
        ],
        child: MaterialApp(home: StarredMessagesScreen(now: now)),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('an old unstar failure cannot restore another account’s star', (
    tester,
  ) async {
    final member = _Member();
    final api = _Stars()
      ..rows = [row('old', null)]
      ..pending = Completer<void>()
      ..fails = true;
    await openStars(tester, api, DateTime.now, member: member);
    await tester.tap(find.byTooltip('Remove star'));
    await tester.pump();
    api.rows = [row('new', null)];
    member.switchAccount();
    await tester.pump();
    await tester.pump();
    api.pending!.complete();
    await tester.pump();
    expect(key('starred-old'), findsNothing);
    expect(key('starred-new'), findsOneWidget);
  });

  testWidgets(
    'stars expire at their own deadlines and a stale refresh keeps only lasting records',
    (tester) async {
      var now = DateTime.utc(2026, 12);
      final api = _Stars()
        ..rows = [
          row('past', now.toIso8601String()),
          row('broken', 'bad deadline'),
          row('first', now.add(const Duration(seconds: 1)).toIso8601String()),
          row(
            'second',
            now.add(const Duration(seconds: 2)).toIso8601String(),
            room: 'group',
          ),
          row('receipt', null),
        ];
      await openStars(tester, api, () => now);
      expect(key('starred-past'), findsNothing);
      expect(key('starred-broken'), findsNothing);
      expect(key('starred-first'), findsOneWidget);
      expect(key('starred-second'), findsOneWidget);
      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(key('starred-first'), findsNothing);
      expect(key('starred-second'), findsOneWidget);
      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(key('starred-second'), findsNothing);
      await tester
          .widget<AzPullToRefresh>(find.byType(AzPullToRefresh))
          .onRefresh();
      await tester.pump();
      expect(key('starred-first'), findsNothing);
      expect(key('starred-second'), findsNothing);
      expect(key('starred-receipt'), findsOneWidget);
      expect(api.patches, isEmpty);
    },
  );

  testWidgets('resume removes overdue stars before a suspended timer runs', (
    tester,
  ) async {
    var now = DateTime.utc(2026, 12);
    final api = _Stars()
      ..rows = [row('a', now.add(const Duration(hours: 1)).toIso8601String())];
    await openStars(tester, api, () => now);
    expect(key('starred-a'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    now = now.add(const Duration(hours: 2));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(key('starred-a'), findsNothing);
    expect(find.text('No starred messages'), findsOneWidget);
  });

  testWidgets('a refused unstar cannot resurrect an expired message', (
    tester,
  ) async {
    var now = DateTime.utc(2026, 12);
    final api = _Stars()
      ..rows = [row('a', now.add(const Duration(hours: 1)).toIso8601String())]
      ..pending = Completer<void>()
      ..fails = true;
    await openStars(tester, api, () => now);
    await tester.tap(find.byTooltip('Remove star'));
    await tester.pump();
    now = now.add(const Duration(hours: 2));
    api.pending!.complete();
    await tester.pump();
    expect(api.patches, ['/messages/direct/a/star']);
    expect(key('starred-a'), findsNothing);
    expect(find.textContaining('Still starred.'), findsNothing);
  });

  testWidgets('the list says whose, what and where; the star takes it off', (
    tester,
  ) async {
    final api = _Stars();
    MessageActionService.testClientOverride = api;
    addTearDown(() => MessageActionService.testClientOverride = null);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => SignedInMember()),
          friendProvider.overrideWith(_People.new),
        ],
        child: const MaterialApp(home: StarredMessagesScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Ama'), findsOneWidget);
    expect(find.text('You'), findsOneWidget);
    expect(find.text('Voice note'), findsOneWidget);
    expect(find.textContaining('Hikers'), findsOneWidget);
    expect(tester.widget<ListTile>(key('starred-m1')).onTap, isNotNull);

    final star = find.descendant(
      of: key('starred-m1'),
      matching: find.byTooltip('Remove star'),
    );
    api.fails = true;
    await tester.tap(star);
    await tester.pump(const Duration(milliseconds: 300));
    expect(key('starred-m1'), findsOneWidget, reason: 'it came back');
    api.fails = false;
    await tester.tap(star);
    await tester.pump(const Duration(milliseconds: 300));
    expect(api.patches.last, '/messages/direct/m1/star');
    expect(key('starred-m1'), findsNothing);
  });
}
