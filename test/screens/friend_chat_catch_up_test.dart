// The friend chat on screen after a break: missed messages appear, the member
// keeps their place, and "read" is only said of what was really seen.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/services/chat_notice_store.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/widgets/chat/chat_conversation_header.dart';
import 'package:azaman/widgets/team_badge.dart';

import '../support/chat_server_fake.dart';

class _PreviewMember extends SignedInMember {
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
      ..add(1, 40)
      ..person = {'id': friend, 'username': 'ama', 'teamBadge': 'ADMIN'};
    socket = prepareChat();
  });
  tearDown(() => SocketService.instance.rawSocketForTesting = null);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  void lifecycle(WidgetTester tester, List<AppLifecycleState> states) {
    for (final state in states) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  void leaveApp(WidgetTester tester) => lifecycle(tester, [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]);
  void returnToApp(WidgetTester tester) => lifecycle(tester, [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]);

  void chatTest(
    String name,
    Future<void> Function(WidgetTester) body, {
    bool foreground = true,
    String? preview,
  }) {
    testWidgets(name, (tester) async {
      tester.binding.handleAppLifecycleStateChanged(
        foreground ? AppLifecycleState.resumed : AppLifecycleState.inactive,
      );
      if (preview != null) {
        useSecureStorage({});
        expect(
          await ChatNoticeStore.save('7', [
            for (final key in ['friend:f1', 'friend:f2'])
              ChatNoticeStore.entry(
                owner: '7',
                thread: key,
                message: preview,
                created: timeOf(41),
              )!,
          ]),
          isTrue,
        );
      }
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              (ref) => preview == null ? SignedInMember() : _PreviewMember(),
            ),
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
      await body(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 30));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
  }

  ScrollPosition position(WidgetTester tester) => tester
      .widget<CustomScrollView>(find.byType(CustomScrollView))
      .controller!
      .position;

  /// Bubbles print their text as rich text.
  Finder text(String value) => find.textContaining(value, findRichText: true);

  void arrive(int n) {
    server.add(n, n);
    socket.receive('friend_message', row(n));
  }

  chatTest('the header marks someone from the Azaman team', (tester) async {
    expect(
      find.descendant(
        of: find.byType(ChatConversationHeader),
        matching: find.byType(TeamBadgePill),
      ),
      findsOneWidget,
    );
  });

  chatTest('opening the chat reports it read once', (tester) async {
    expect(server.readMarks, 1);
    position(tester).jumpTo(5);
    await settle(tester);
    expect(server.readMarks, 1);

    arrive(41);
    await settle(tester);
    expect(server.readMarks, 2);
  });

  chatTest(
    'an older frame and background arrival keep the exact alert until seen',
    (tester) async {
      expect(await ChatNoticeStore.load('7'), hasLength(2));
      leaveApp(tester);
      arrive(41);
      await settle(tester);
      expect(await ChatNoticeStore.load('7'), hasLength(2));
      returnToApp(tester);
      await settle(tester);
      final other = (await ChatNoticeStore.load('7')).single;
      expect(ChatNoticeStore.threadOf(other), 'friend:f2');
      expect(
        server.requests.where((r) => r.contains('/notifications')),
        isEmpty,
      );
    },
    preview: 'm41',
  );

  chatTest('a chat behind another app or page is not reported read', (
    tester,
  ) async {
    leaveApp(tester);
    arrive(41);
    await settle(tester);
    expect(server.readMarks, 1);
    returnToApp(tester);
    await settle(tester);
    expect(server.readMarks, 2);

    final navigator = Navigator.of(
      tester.element(find.byType(FriendChatScreen)),
    );
    navigator.push(
      MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Up'))),
    );
    await settle(tester);
    arrive(42);
    await settle(tester);
    expect(server.readMarks, 2);
    navigator.pop();
    await settle(tester);
    expect(server.readMarks, 3);
  });

  chatTest('a chat opened behind the lock screen waits to be seen', (
    tester,
  ) async {
    expect(server.readMarks, 0);
    lifecycle(tester, [AppLifecycleState.resumed]);
    await settle(tester);
    expect(server.readMarks, 1);
  }, foreground: false);

  chatTest('a read mark that failed is sent when the connection returns', (
    tester,
  ) async {
    server.offline = true;
    socket.receive('friend_message', row(41));
    await settle(tester);
    server
      ..offline = false
      ..add(41, 41)
      ..requests.clear();
    socket.receive('connect');
    await settle(tester);
    expect(server.readMarks, 1);
  });

  chatTest('back from the background, missed messages are there', (
    tester,
  ) async {
    leaveApp(tester);
    server.add(41, 42);
    returnToApp(tester);
    await settle(tester);
    expect(text('Message 42'), findsOneWidget);
    expect(text('Message 41'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat_to_newest')), findsNothing);
  });

  chatTest('a member reading older messages keeps their place', (tester) async {
    position(tester).jumpTo(700);
    await settle(tester);
    final reading = text('Message 2');
    final place = tester.getTopLeft(reading.first);
    final marks = server.readMarks;

    socket.receive('disconnect');
    server.add(41, 75);
    socket.receive('connect');
    // No frame may show the messages moved.
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(tester.getTopLeft(reading.first), place);
    }
    arrive(76);
    await settle(tester);
    expect(tester.getTopLeft(reading.first), place);
    expect(server.readMarks, marks);

    // The button says how many wait below, and goes there.
    final toNewest = find.byKey(const ValueKey('chat_to_newest'));
    expect(
      find.descendant(of: toNewest, matching: find.text('36')),
      findsOneWidget,
    );
    await tester.tap(toNewest);
    await settle(tester);
    expect(text('Message 76'), findsOneWidget);
    expect(toNewest, findsNothing);
    expect(position(tester).pixels, 0);
    expect(server.readMarks, marks + 1);
  });

  chatTest('sending from further up goes to the message sent', (tester) async {
    position(tester).jumpTo(400);
    await settle(tester);
    ProviderScope.containerOf(tester.element(find.byType(FriendChatScreen)))
        .read(
          premiumChatProvider(
            const ChatContextParams(
              context: ChatContext.friend,
              contextId: 'f1',
            ),
          ).notifier,
        )
        .sendTextMessage('On my way');
    await settle(tester);
    expect(text('On my way'), findsOneWidget);
    expect(position(tester).pixels, 0);
  });

  chatTest('scrolling down to the new messages does not jump', (tester) async {
    position(tester).jumpTo(400);
    await settle(tester);
    arrive(41);
    arrive(42);
    await settle(tester);
    final marks = server.readMarks;

    position(tester).jumpTo(position(tester).minScrollExtent);
    final before = position(tester).pixels;
    await tester.pump();
    final place = tester.getTopLeft(text('Message 42'));
    await settle(tester);
    expect(before, lessThan(0));
    expect(position(tester).pixels, 0);
    expect(tester.getTopLeft(text('Message 42')), place);
    expect(server.readMarks, marks + 1);

    // From here on new messages push up again.
    arrive(43);
    await settle(tester);
    expect(text('Message 43'), findsOneWidget);
    expect(position(tester).pixels, 0);
  });

  testWidgets('the chat list and the groups catch up without loading', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [authProvider.overrideWith((ref) => SignedInMember())],
    );
    final friends = container.read(friendProvider);
    container.listen(groupListProvider, (_, __) {});
    await tester.pump(const Duration(milliseconds: 50));
    int reads(String path) =>
        server.requests.where((r) => r.endsWith(path)).length;

    // Before the list was ever read there is nothing to bring up to date.
    socket.receive('connect');
    await tester.pump(const Duration(milliseconds: 50));
    expect(reads('/friends/chat/unread-count'), 0);

    await friends.fetchFriends();
    server.requests.clear();
    final loading = <bool>[];
    friends.addListener(() => loading.add(friends.isLoading));
    container.listen(
      groupListProvider,
      (_, next) => loading.add(next.isLoading),
    );
    socket.receive('connect');
    socket.receive('connect');
    await tester.pump(const Duration(milliseconds: 50));
    expect(reads('/friends/chat/unread-count'), 2);
    expect(reads('/group-chats'), greaterThanOrEqualTo(1));
    expect(loading, isNotEmpty);
    expect(loading, isNot(contains(true)));

    // A failed read leaves what is shown.
    server.offline = true;
    socket.receive('connect');
    await tester.pump(const Duration(milliseconds: 50));
    expect(container.read(groupListProvider).hasError, isFalse);

    container.dispose();
    await tester.pump(const Duration(seconds: 5));
  });
}
