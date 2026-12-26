// Finding one message: search inside a chat, a tap on a quoted message and a
// chat opened at a message all go to it, however old it is.
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/screens/chat/message_search_screen.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/screens/group_chat/group_chat_screen.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/widgets/chat/chat_message_list.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/chat_server_fake.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeChatServer server;

  setUpAll(() => FakeChatServer.install(() => server));
  setUp(() {
    server = FakeChatServer()
      ..add(1, 230)
      ..person = {'id': friend, 'username': 'ama'};
    prepareChat();
  });
  tearDown(() => SocketService.instance.rawSocketForTesting = null);

  Future<void> settle(WidgetTester tester, [int steps = 16]) async {
    for (var i = 0; i < steps; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> open(WidgetTester tester, Widget page) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => SignedInMember()),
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
        child: MaterialApp(home: page),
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

  testWidgets('a group goes to a found message too', (tester) async {
    await open(tester, const GroupChatScreen(groupId: 'g1'));
    await tester.tap(find.byTooltip('Search messages'));
    await settle(tester);
    expect(find.byType(MessageSearchScreen), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'message 77');
    await settle(tester);
    expect(server.searches, [
      {'query': 'message 77', 'context': 'group', 'conversationId': 'g1'},
    ]);
    await tester.tap(find.byKey(const ValueKey('found-m77')));
    await settle(tester);
    expect(find.byType(MessageSearchScreen), findsNothing);
    expectOnScreen(tester, 77);
    expect(lit(tester, 77), isTrue);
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
