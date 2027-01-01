// Finding one message: search inside a chat, a tap on a quoted message and a
// chat opened at a message all go to it, however old it is.
import 'dart:async';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/screens/chat/message_search_screen.dart';
import 'package:azaman/screens/friends/friend_chat_gate.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/screens/group_chat/group_chat_screen.dart';
import 'package:azaman/services/chat_files.dart';
import 'package:azaman/services/chat_outbox.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/widgets/chat/chat_message_list.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../support/chat_server_fake.dart';

class _SearchMember extends SignedInMember {
  @override
  bool get isAuthenticated => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeChatServer server;
  late FakeChatSocket socket;

  setUpAll(() => FakeChatServer.install(() => server));
  setUp(() {
    server = FakeChatServer()
      ..add(1, 230)
      ..person = {'id': friend, 'username': 'ama'};
    socket = prepareChat();
  });
  tearDown(() => SocketService.instance.rawSocketForTesting = null);

  Future<void> settle(WidgetTester tester, [int steps = 16]) async {
    for (var i = 0; i < steps; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> open(
    WidgetTester tester,
    Widget page, {
    GoRouter? router,
  }) async {
    if (page is MessageSearchScreen || router != null) {
      useSecureStorage({'auth_token': 'session'});
    }
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          chatFilesProvider.overrideWithValue(
            ChatFiles(folder: () async => null),
          ),
          authProvider.overrideWith(
            (ref) => page is MessageSearchScreen || router != null
                ? _SearchMember()
                : SignedInMember(),
          ),
          groupDetailProvider.overrideWith(
            (ref, id) async => GroupSummary(
              id: id,
              name: 'Hikers',
              status: 'ACTIVE',
              members: const [],
              updatedAt: DateTime(2025, 12, 1),
            ),
          ),
          susuInitiationStatusProvider.overrideWith((ref, id) async => null),
        ],
        child: router == null
            ? MaterialApp(home: page)
            : MaterialApp.router(routerConfig: router),
      ),
    );
    await settle(tester);
  }

  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  }

  Finder bubble(int n) => find.byWidgetPredicate(
    (w) => w is PremiumMessageBubble && w.message.id == 'm$n',
  );

  bool lit(WidgetTester tester, int n) =>
      tester.widget<PremiumMessageBubble>(bubble(n)).isHighlighted;

  void expectOnScreen(WidgetTester tester, int n) {
    final list = tester.getRect(find.byType(ChatMessageList));
    final at = tester.getRect(bubble(n));
    expect(at.top, greaterThan(list.top));
    expect(at.bottom, lessThan(list.bottom));
  }

  FriendChatScreen friendChat({String? at}) => FriendChatScreen(
    friendshipId: 'f1',
    friendUsername: 'ama',
    friendId: friend,
    messageId: at,
  );

  testWidgets('a chat opened at an old message reads back to it, stands at '
      'it and lights it for a moment', (tester) async {
    await open(tester, friendChat(at: 'm40'));
    await settle(tester);
    expectOnScreen(tester, 40);
    expect(lit(tester, 40), isTrue);
    // Two hundred messages are between it and the end.
    expect(server.requests.where((r) => r.contains('page=')).length, 3);

    await tester.pump(const Duration(seconds: 3));
    expect(lit(tester, 40), isFalse);
    expectOnScreen(tester, 40);

    // The way back to the newest message stands there.
    await tester.tap(find.byKey(const ValueKey('chat_to_newest')));
    await settle(tester);
    expectOnScreen(tester, 230);
    await end(tester);
  });

  testWidgets('a message close to the end stays above the composer', (
    tester,
  ) async {
    await open(tester, friendChat(at: 'm229'));
    await settle(tester);
    expectOnScreen(tester, 229);
    expectOnScreen(tester, 230);
    await end(tester);
  });

  testWidgets('a deleted message says so and the chat stays as it was', (
    tester,
  ) async {
    server.messages.removeRange(0, 170);
    await open(tester, friendChat(at: 'm3'));
    await settle(tester);
    expect(find.text('That message is no longer here.'), findsOneWidget);
    expectOnScreen(tester, 230);
    await end(tester);
  });

  testWidgets('tapping a quoted message goes to it', (tester) async {
    server.messages.last.addAll({
      'replyToId': 'm100',
      'replyTo': {'id': 'm100', 'content': 'Message 100', 'senderId': friend},
    });
    await open(tester, friendChat());
    await tester.tap(find.byKey(const ValueKey('bubble_reply_quote')));
    await settle(tester);
    expectOnScreen(tester, 100);
    expect(lit(tester, 100), isTrue);
    await end(tester);
  });

  testWidgets('group search stays in the chat and goes to the found message', (
    tester,
  ) async {
    await open(tester, const GroupChatScreen(groupId: 'g1'));
    await tester.tap(find.byTooltip('Chat options'));
    await settle(tester);
    await tester.tap(find.text('Search messages'));
    await settle(tester);
    expect(find.byType(MessageSearchScreen), findsNothing);
    expect(find.byType(ChatMessageList), findsOneWidget);
    final field = find.byKey(const ValueKey('group-search-field'));
    expect(
      tester.widget<TextField>(field).decoration?.focusedBorder,
      InputBorder.none,
    );
    await tester.enterText(field, 'message 77');
    await settle(tester);
    expect(server.searches, [
      {'query': 'message 77', 'context': 'group', 'conversationId': 'g1'},
    ]);
    await tester.tap(find.byKey(const ValueKey('found-m77')));
    await settle(tester);
    expect(find.byType(MessageSearchScreen), findsNothing);
    expectOnScreen(tester, 77);
    expect(lit(tester, 77), isTrue);
    await tester.tap(find.byKey(const ValueKey('chat_header_back')));
    await settle(tester);
    expect(field, findsNothing);
    expect(find.byTooltip('Chat options'), findsOneWidget);
    expect(find.byType(GroupChatScreen), findsOneWidget);
    await end(tester);
  });

  for (final local in [false, true]) {
    testWidgets('a direct search returns to the right bubble (local $local)', (
      tester,
    ) async {
      if (local) {
        server.directMode = {
          'encryptionRequired': false,
          'encryptionPending': true,
        };
      }
      final page = friendChat();
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => page),
          GoRoute(
            path: '/chat/:conversationId/search',
            builder: (_, state) {
              expect(state.extra, {'conversationContext': 'direct'});
              return MessageSearchScreen(
                conversationId: state.pathParameters['conversationId'],
                conversationContext: 'direct',
              );
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await open(tester, page, router: router);
      await tester.tap(find.byTooltip('Chat options'));
      await settle(tester);
      await tester.tap(find.text('Search messages'));
      await settle(tester);
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('friend-search-field')),
      );
      expect(field.decoration?.focusedBorder, InputBorder.none);
      expect(field.decoration?.enabledBorder, InputBorder.none);
      final id = local ? 213 : 77;
      expect(find.byType(MessageSearchScreen), findsNothing);
      expect(find.byType(ChatMessageList), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('friend-search-field')),
        'message $id',
      );
      await settle(tester);
      expect(server.searches, hasLength(local ? 0 : 1));
      await tester.tap(find.byKey(ValueKey('found-m$id')));
      await settle(tester);
      expect(find.byType(MessageSearchScreen), findsNothing);
      expectOnScreen(tester, id);
      expect(lit(tester, id), isTrue);
      await tester.tap(find.byKey(const ValueKey('chat_header_back')));
      await settle(tester);
      expect(find.byKey(const ValueKey('friend-search-field')), findsNothing);
      expectOnScreen(tester, 230);
      await end(tester);
    });
  }

  testWidgets(
    'inline matches step in both directions and back restores history',
    (tester) async {
      final page = friendChat(at: 'm110');
      final router = GoRouter(
        routes: [GoRoute(path: '/', builder: (_, _) => page)],
      );
      addTearDown(router.dispose);
      await open(tester, page, router: router);
      await settle(tester);
      expectOnScreen(tester, 110);
      final original = tester.getTopLeft(bubble(110)).dy;
      await tester.tap(find.byTooltip('Chat options'));
      await settle(tester);
      await tester.tap(find.text('Search messages'));
      await settle(tester);
      await tester.enterText(
        find.byKey(const ValueKey('friend-search-field')),
        'message 22',
      );
      await settle(tester);
      expect(find.text('1 of 11'), findsOneWidget);
      await tester.tap(find.byTooltip('Next match'));
      await settle(tester);
      expect(find.text('2 of 11'), findsOneWidget);
      expectOnScreen(tester, 228);
      await tester.tap(find.byTooltip('Previous match'));
      await settle(tester);
      expectOnScreen(tester, 229);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expectOnScreen(tester, 110);
      expect(tester.getTopLeft(bubble(110)).dy, closeTo(original, 1));
      await end(tester);
    },
  );
  for (final stacked in [false, true]) {
    testWidgets(
      'a search link opens the result through the friend gate (stacked $stacked)',
      (tester) async {
        const home = Scaffold(body: Text('Home'));
        const link = '/chat/f1/search';
        final router = GoRouter(
          initialLocation: stacked ? '/' : link,
          routes: [
            GoRoute(path: '/', builder: (_, _) => home),
            GoRoute(
              path: '/chat/:conversationId/search',
              builder: (_, state) {
                expect(state.extra, isNull);
                return MessageSearchScreen(
                  conversationId: state.pathParameters['conversationId'],
                );
              },
            ),
          ],
        );
        addTearDown(router.dispose);
        if (stacked) server.directMode['encryptionPending'] = true;
        await open(tester, home, router: router);
        if (stacked) {
          unawaited(router.push<void>(link));
          await settle(tester);
        }
        final context = tester.element(find.byType(MessageSearchScreen));
        expect(Navigator.of(context).canPop(), stacked);
        final container = ProviderScope.containerOf(context, listen: false);
        container.read(friendProvider).friends = [
          {'friendshipId': 'f1', 'friend': server.person, 'blockedByMe': false},
        ];
        final id = stacked ? 213 : 77;
        await tester.enterText(find.byType(TextField), 'message $id');
        await settle(tester);
        expect(server.searches, hasLength(stacked ? 0 : 1));
        await tester.tap(find.byKey(ValueKey('found-m$id')));
        await settle(tester);
        expect(find.byType(FriendChatGate), findsOneWidget);
        final chat = tester.widget<FriendChatScreen>(
          find.byType(FriendChatScreen),
        );
        expect(chat.friendshipId, 'f1');
        expect(chat.friendId, friend);
        expect(chat.messageId, 'm$id');
        expectOnScreen(tester, id);
        expect(lit(tester, id), isTrue);
        await end(tester);
      },
    );
  }

  const directSearch = MessageSearchScreen(conversationId: 'f1');
  final conversation = premiumChatProvider(
    const ChatContextParams(context: ChatContext.friend, contextId: 'f1'),
  );

  Map<String, dynamic> sealedRow(int id) => {
    ...row(id),
    'metadata': {
      'e2ee': {'ct': 'opaque'},
    },
  };

  test('only opened, current matches lead back to an encrypted bubble', () {
    final opened = ChatMessage.fromJson(
      sealedRow(1),
      myUserId: '$me',
    ).copyWith(decryptedText: 'Private words');
    final messages = [
      opened,
      ChatMessage.fromJson(sealedRow(2), myUserId: '$me'),
      opened.copyWith(isDeleted: true),
      opened.copyWith(expiresAt: DateTime(2000)),
      ChatMessage.optimistic(
        localId: 'waiting',
        senderId: '$me',
        text: 'Private draft',
      ),
    ];
    final matches = findLoadedFriendMessages('f1', messages, 'PRIVate');
    expect(matches.single.id, 'm1');
    expect(matches.single.text, ChatMessage.encryptedLabel);
    expect(findLoadedFriendMessages('f1', messages, 'encrypted'), isEmpty);
    expect(findLoadedFriendMessages('f1', messages, 'opaque'), isEmpty);
    expect(findLoadedFriendMessages('f1', messages, 'Message 2'), isEmpty);
  });

  for (final mode in [
    {'encryptionPending': true, 'encryptionRequired': false},
    {'encryptionPending': false, 'encryptionRequired': true},
    {'encryptionRequired': false},
    <String, dynamic>{},
  ]) {
    testWidgets('a direct link searches only loaded rows with $mode', (
      tester,
    ) async {
      server.directMode = mode;
      await open(tester, directSearch);
      expect(find.text('Only messages loaded on this phone'), findsOneWidget);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.decoration!.focusedBorder, InputBorder.none);
      expect(field.enableIMEPersonalizedLearning, isFalse);
      expect(field.enableSuggestions, isFalse);
      expect(field.autocorrect, isFalse);
      await tester.enterText(find.byType(TextField), 'message 230');
      await settle(tester);
      expect(find.byKey(const ValueKey('found-m230')), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'message 77');
      await settle(tester);
      expect(find.text('No match in the loaded messages'), findsOneWidget);
      expect(server.searches, isEmpty);
      await end(tester);
    });
  }

  testWidgets('an envelope retires an ordinary search during debounce', (
    tester,
  ) async {
    await open(tester, directSearch);
    await tester.enterText(find.byType(TextField), 'message 230');
    await tester.pump();
    socket.receive('friend_message', sealedRow(231));
    await settle(tester);
    expect(find.text('Only messages loaded on this phone'), findsOneWidget);
    expect(find.text('message 230'), findsNothing);
    expect(server.searches, isEmpty);
    await end(tester);
  });

  testWidgets('a local query never follows a change to ordinary mode', (
    tester,
  ) async {
    server.directMode = {};
    await open(tester, directSearch);
    await tester.enterText(find.byType(TextField), 'private words');
    await settle(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MessageSearchScreen)),
      listen: false,
    );
    server.directMode = {
      'encryptionPending': false,
      'encryptionRequired': false,
    };
    unawaited(container.read(conversation.notifier).loadMessages());
    await settle(tester);
    expect(find.text('Only messages loaded on this phone'), findsNothing);
    expect(find.text('private words'), findsNothing);
    expect(server.searches, isEmpty);
    await tester.enterText(find.byType(TextField), 'message 77');
    await settle(tester);
    expect(server.searches.single['query'], 'message 77');
    await end(tester);
  });

  testWidgets(
    'a late ordinary result stays hidden after the privacy mode changes',
    (tester) async {
      final held = Completer<void>();
      server.holdSearchResponse = held.future;
      await open(tester, directSearch);
      await tester.enterText(find.byType(TextField), 'message 77');
      await settle(tester);
      expect(server.searches.single['query'], 'message 77');
      socket.receive('friend_message', sealedRow(231));
      await settle(tester);
      held.complete();
      await settle(tester);
      expect(find.text('Only messages loaded on this phone'), findsOneWidget);
      expect(find.byKey(const ValueKey('found-m77')), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.decoration!.focusedBorder, InputBorder.none);
      expect(field.enableIMEPersonalizedLearning, isFalse);
      expect(field.enableSuggestions, isFalse);
      expect(field.autocorrect, isFalse);
      await tester.enterText(find.byType(TextField), 'message 230');
      await settle(tester);
      expect(find.byKey(const ValueKey('found-m230')), findsOneWidget);
      expect(server.searches, hasLength(1));
      await end(tester);
    },
  );

  testWidgets('a replacement account cancels a pending search', (tester) async {
    await open(tester, directSearch);
    await tester.enterText(find.byType(TextField), 'private words');
    await tester.pump();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MessageSearchScreen)),
      listen: false,
    );
    await container.read(chatOutboxProvider).open('99');
    await settle(tester);
    expect(server.searches, isEmpty);
    await end(tester);
  });

  testWidgets('a missing session token cannot send search words', (
    tester,
  ) async {
    await open(tester, directSearch);
    useSecureStorage({});
    await tester.enterText(find.byType(TextField), 'message 230');
    await settle(tester);
    expect(server.searches, isEmpty);
    expect(find.text("Couldn't search this chat"), findsOneWidget);
    await end(tester);
  });

  testWidgets('a lock while the token loads stops the pending POST', (
    tester,
  ) async {
    await open(tester, directSearch);
    final token = Completer<String>();
    var reading = false;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async {
        if (call.method == 'read' &&
            (call.arguments as Map)['key'] == 'auth_token') {
          reading = true;
          return token.future;
        }
        return null;
      },
    );
    await tester.enterText(find.byType(TextField), 'message 230');
    await settle(tester);
    expect(reading, isTrue);
    socket.receive('friend_message', sealedRow(231));
    token.complete('session');
    await settle(tester);
    expect(server.searches, isEmpty);
    await end(tester);
  });

  testWidgets('searching asks once the typing stops, says what failed, and '
      'finds nothing honestly', (tester) async {
    await open(
      tester,
      const MessageSearchScreen(
        conversationId: 'f1',
        conversationContext: 'direct',
      ),
    );
    expect(find.text('Type at least two letters.'), findsOneWidget);
    for (final words in ['me', 'mes', 'mess']) {
      await tester.enterText(find.byType(TextField), words);
      await tester.pump(const Duration(milliseconds: 60));
    }
    await settle(tester);
    expect(server.searches.map((s) => s['query']), ['mess']);
    expect(find.byKey(const ValueKey('found-m230')), findsOneWidget);

    server.offline = true;
    await tester.enterText(find.byType(TextField), 'message 1');
    await settle(tester);
    expect(find.text("Couldn't search this chat"), findsOneWidget);
    server.offline = false;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(find.byKey(const ValueKey('found-m199')), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'zebra');
    await settle(tester);
    expect(find.text('Nothing found for “zebra”'), findsOneWidget);
    await end(tester);
  });
}
