// Opening a chat again. What it showed when it was left is there in the first
// frame, and the server's answer then takes its place.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/services/direct_history.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/services/recent_chats.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/team_badge.dart';

import '../support/chat_server_fake.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeChatServer server;

  setUpAll(() => FakeChatServer.install(() => server));
  setUp(() {
    server = FakeChatServer()
      ..add(1, 40)
      ..person = {'id': friend, 'username': 'ama', 'teamBadge': 'ADMIN'};
    prepareChat();
  });
  tearDown(() => SocketService.instance.rawSocketForTesting = null);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Finder text(String value) => find.textContaining(value, findRichText: true);

  late ProviderContainer app;
  final screen = GlobalKey<NavigatorState>();
  Future<void> start(WidgetTester tester, {DirectHistory? history}) async {
    app = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) => SignedInMember()),
        if (history != null) directHistoryProvider.overrideWithValue(history),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: app,
        child: MaterialApp(
          navigatorKey: screen,
          home: const Scaffold(body: Text('The chat list')),
        ),
      ),
    );
  }

  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
    app.dispose();
  }

  void open() => screen.currentState!.push(
    PageRouteBuilder<void>(
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (_, __, ___) => const FriendChatScreen(
        friendshipId: 'f1',
        friendUsername: 'ama',
        friendId: friend,
      ),
    ),
  );

  Future<void> leave(WidgetTester tester) async {
    screen.currentState!.pop();
    await settle(tester);
    expect(find.byType(FriendChatScreen), findsNothing);
  }

  int reads() => server.requests
      .where((r) => r.contains('/friends/chat/f1/messages'))
      .length;

  testWidgets(
    'a slow local read has no spinner until the phone confirms an empty history',
    (t) async {
      final local = _HeldHistory();
      final gate = Completer<void>();
      server.holdHistoryResponse = gate.future;
      await start(t, history: local);
      app.read(friendProvider).friends = [
        {
          'friendshipId': 'f1',
          'friend': {'id': friend},
          'blockedByMe': false,
        },
      ];
      open();
      await settle(t);
      expect(find.byType(AzTurning), findsNothing);
      local.result.complete([]);
      await settle(t);
      expect(find.byType(AzTurning), findsOneWidget);
      gate.complete();
      await settle(t);
      expect(text('Message 40'), findsOneWidget);
      await end(t);
    },
  );

  testWidgets(
    'a cold opening reads the phone before a delayed server and never waits on a spinner',
    (tester) async {
      final kept = <String, String>{};
      await start(tester);
      useSecureStorage(kept);
      app.read(friendProvider).friends = [
        {
          'friendshipId': 'f1',
          'friend': {'id': friend},
          'blockedByMe': false,
        },
      ];
      await app.read(directHistoryProvider).save('$me', 'f1', '$friend', [
        ChatMessage.fromJson(row(39), myUserId: '$me'),
      ]);
      expect(
        await app.read(directHistoryProvider).restore('$me', 'f1', '$friend'),
        hasLength(1),
      );
      final gate = Completer<void>();
      server.holdHistoryResponse = gate.future;
      open();
      await settle(tester);
      expect(reads(), 1);
      expect(text('Message 39'), findsOneWidget);
      expect(find.byType(AzTurning), findsNothing);
      expect(text('Message 40'), findsNothing);
      gate.complete();
      await settle(tester);
      expect(text('Message 40'), findsOneWidget);
      expect(text('Message 39'), findsOneWidget);
      await end(tester);
    },
  );

  testWidgets('one opening reads the chat once', (tester) async {
    await start(tester);
    open();
    await settle(tester);
    expect(text('Message 40'), findsOneWidget);
    expect(reads(), 1);
    await end(tester);
  });

  testWidgets('the second opening shows it in its first frame, then what is '
      'new and without what is gone', (tester) async {
    await start(tester);
    open();
    await settle(tester);
    await leave(tester);

    server
      ..messages.removeWhere((r) => r['id'] == row(39)['id'])
      ..add(41, 41);
    open();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.byType(AzTurning), findsNothing);
    expect(text('Message 40'), findsOneWidget);
    expect(find.byType(TeamBadgePill), findsOneWidget);

    await settle(tester);
    expect(text('Message 41'), findsOneWidget);
    expect(text('Message 39'), findsNothing);
    expect(text('Message 38'), findsOneWidget);
    await end(tester);
  });

  testWidgets('with no network the last visit stays readable', (tester) async {
    await start(tester);
    open();
    await settle(tester);
    await leave(tester);
    server.offline = true;
    open();
    await settle(tester);
    expect(text('Message 40'), findsOneWidget);
    await end(tester);
  });

  testWidgets('messages older than the gap are not joined on to the new '
      'ones', (tester) async {
    await start(tester);
    open();
    await settle(tester);
    await leave(tester);
    server.add(41, 140);
    open();
    await settle(tester);
    expect(text('Message 140'), findsOneWidget);
    final kept = app.read(recentChatsProvider);
    await leave(tester);
    // The server's newest page took the place of the old one.
    final again = kept.of(
      const ChatContextParams(context: ChatContext.friend, contextId: 'f1'),
    )!;
    expect(again.messages.map((m) => m.id), isNot(contains(row(40)['id'])));
    expect(again.hasMore, isTrue);
    await end(tester);
  });

  test('only the last ten chats are kept, and an empty one is not', () {
    final chats = RecentChats();
    final message = ChatMessage.fromJson(row(1), myUserId: '1');
    KeptChat kept() => KeptChat(messages: [message], hasMore: false);
    for (var i = 0; i < 12; i++) {
      chats.keep(i, kept());
    }
    expect(chats.of(0), isNull);
    expect(chats.of(1), isNull);
    expect(chats.of(2), isNotNull);
    chats.keep(2, kept()); // open again: now the newest
    chats.keep(12, kept());
    expect(chats.of(2), isNotNull);
    expect(chats.of(3), isNull);
    chats.keep(2, const KeptChat(messages: [], hasMore: false));
    expect(chats.of(2), isNull);
  });

  test('another person starts with nothing', () async {
    final auth = _Somebody();
    final container = ProviderContainer(
      overrides: [authProvider.overrideWith((ref) => auth)],
    );
    addTearDown(container.dispose);
    final first = container.read(recentChatsProvider);
    auth.become('u2');
    expect(identical(container.read(recentChatsProvider), first), isFalse);
  });
}

class _Somebody extends AuthProvider {
  User _now = _person('u1');
  static User _person(String id) =>
      User(id: id, username: id, email: '', token: 't', role: 'user');
  @override
  User? get user => _now;
  void become(String id) {
    _now = _person(id);
    notifyListeners();
  }
}

class _HeldHistory extends DirectHistory {
  final result = Completer<List<ChatMessage>>();
  @override
  Future<List<ChatMessage>> restore(String user, String thread, String peer) =>
      result.future;
}
