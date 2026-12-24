// The line under a message the server has not confirmed, in the real chat.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/safety/blocked_people.dart';
import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/screens/group_chat/group_chat_screen.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/widgets/chat/chat_message_menu.dart';

import '../support/chat_server_fake.dart';
import '../support/safety_fake.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeChatServer server;
  late FakeChatSocket socket;

  setUpAll(() => FakeChatServer.install(() => server));
  setUp(() {
    server = FakeChatServer()..add(1, 3);
    socket = prepareChat()..connected = false;
  });
  tearDown(() => SocketService.instance.rawSocketForTesting = null);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<PremiumChatNotifier> openChat(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => SignedInMember()),
          safetyServiceProvider.overrideWithValue(FakeSafetyService()),
        ],
        child: const MaterialApp(
          home: FriendChatScreen(
            friendshipId: 'f1',
            friendUsername: 'ama',
            friendId: friend,
          ),
        ),
      ),
    );
    await settle(tester);
    return ProviderScope.containerOf(
      tester.element(find.byType(FriendChatScreen)),
    ).read(
      premiumChatProvider(
        const ChatContextParams(context: ChatContext.friend, contextId: 'f1'),
      ).notifier,
    );
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
  }

  testWidgets('a waiting message says so, and leaves when it can', (
    tester,
  ) async {
    final chat = await openChat(tester);
    expect(find.text('Try again'), findsNothing);
    server.offline = true;
    await chat.sendTextMessage('hello');
    await settle(tester);
    expect(find.text('Waiting to send'), findsOneWidget);
    expect(find.bySemanticsLabel('Sent'), findsNothing);

    server.offline = false;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(find.text('Waiting to send'), findsNothing);
    expect(find.text('Try again'), findsNothing);
    expect(server.posts, hasLength(1));
    await close(tester);
  });

  testWidgets('a refused message gives the reason and can be deleted', (
    tester,
  ) async {
    final chat = await openChat(tester);
    server.refusal = {
      'code': 'CANNOT_CONTACT',
      'message': 'You cannot send this to them.',
    };
    await chat.sendTextMessage('hello');
    await settle(tester);
    expect(find.text('You cannot send this to them.'), findsOneWidget);

    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect(find.text('You cannot send this to them.'), findsNothing);
    expect(find.textContaining('hello', findRichText: true), findsNothing);
    expect(server.posts, hasLength(1));
    expect(socket.sent.where((e) => e.$1.startsWith('send_')), isEmpty);
    await close(tester);
  });

  testWidgets('to a blocked person an unsent message can only be deleted', (
    tester,
  ) async {
    final chat = await openChat(tester);
    server.refusal = {
      'code': 'CANNOT_CONTACT',
      'message': 'You cannot send this to them.',
    };
    await chat.sendTextMessage('hello');
    await settle(tester);
    expect(find.text('Try again'), findsOneWidget);

    final blocked = ProviderScope.containerOf(
      tester.element(find.byType(FriendChatScreen)),
    ).read(blockedPeopleProvider.notifier);
    await blocked.block(const SafetyPerson(id: friend, name: 'ama'));
    await settle(tester);
    expect(find.text('You blocked this person'), findsOneWidget);
    expect(find.text('You cannot send this to them.'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    expect(find.text('Delete'), findsOneWidget);

    await blocked.unblock(friend);
    server.refusal = null;
    await settle(tester);
    // Unblocking sends nothing by itself.
    expect(server.posts, hasLength(1));
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(server.posts, hasLength(2));
    expect(find.text('Try again'), findsNothing);
    await close(tester);
  });

  testWidgets('a group offers both: retry or delete mine, report theirs', (
    tester,
  ) async {
    server.refusal = {'message': 'No.'};
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authProvider.overrideWith((ref) => SignedInMember())],
        child: const MaterialApp(home: GroupChatScreen(groupId: 'g1')),
      ),
    );
    await settle(tester);
    final theirs = tester.element(find.text('Message 3'));
    expect(ChatSafetyScope.maybeOf(theirs)?.onBlock, isNotNull);

    final chat = ProviderScope.containerOf(theirs).read(
      premiumChatProvider(
        const ChatContextParams(context: ChatContext.group, contextId: 'g1'),
      ).notifier,
    );
    await chat.sendTextMessage('hello');
    await settle(tester);
    expect(find.text('Not sent'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(server.posts, hasLength(2));
    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect(find.text('Not sent'), findsNothing);
    await close(tester);
  });
}
