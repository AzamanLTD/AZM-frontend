import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/screens/group_chat/group_chat_screen.dart';
import 'package:azaman/services/chat_drafts.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/widgets/premium_chat_input.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/chat_server_fake.dart';

class _Member extends SignedInMember {
  @override
  bool get isAuthenticated => active;
  bool active = true;

  void signedIn(bool value) {
    active = value;
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeChatServer server;
  late FakeChatSocket socket;
  late ProviderContainer container;
  late _Member member;
  final nav = GlobalKey<NavigatorState>();
  const personal = (room: 'f1', friend: friend);
  const group = (room: 'g1', friend: null);
  setUpAll(() => FakeChatServer.install(() => server));
  setUp(() {
    member = _Member();
    server = FakeChatServer()..person = {'id': friend, 'username': 'ama'};
    socket = prepareChat();
  });
  tearDown(() => SocketService.instance.rawSocketForTesting = null);

  ProviderContainer session() {
    return ProviderContainer(
      overrides: [
        authProvider.overrideWith((_) => member),
        groupDetailProvider.overrideWith(
          (ref, id) async => GroupSummary(
            id: id,
            name: 'Market Mamas',
            status: 'ACTIVE',
            members: [
              GroupMember(
                id: 'm1',
                userId: me,
                role: 'MEMBER',
                joinedAt: DateTime(2026),
              ),
            ],
            updatedAt: DateTime(2026),
          ),
        ),
        susuInitiationStatusProvider.overrideWith((ref, id) async => null),
      ],
    );
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(WidgetTester tester, {bool room = false}) async {
    nav.currentState!.push(
      PageRouteBuilder<void>(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => room
            ? const GroupChatScreen(groupId: 'g1')
            : const FriendChatScreen(
                friendshipId: 'f1',
                friendUsername: 'ama',
                friendId: friend,
              ),
      ),
    );
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    nav.currentState!.pop();
    await settle(tester);
  }

  void chat(String title, Future<void> Function(WidgetTester) run) {
    testWidgets(title, (tester) async {
      container = session();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(navigatorKey: nav, home: const Scaffold()),
        ),
      );
      try {
        await run(tester);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        // Stop the chat's periodic sweep before Flutter checks for live timers.
        container.dispose();
        await tester.pump(const Duration(seconds: 30));
      }
    });
  }

  final field = find.byType(EditableText);
  TextEditingController input(WidgetTester t) =>
      t.widget<EditableText>(field).controller;

  chat(
    'friend and group drafts restore independently without announcing typing',
    (t) async {
      await open(t);
      await t.enterText(field, 'At the gate');
      input(t).selection = const TextSelection.collapsed(offset: 4);
      await close(t);
      await open(t, room: true);
      expect(input(t).text, isEmpty);
      await t.enterText(field, 'On my way');
      await close(t);
      socket.sent.clear();
      await open(t);
      expect(input(t).text, 'At the gate');
      expect(input(t).selection.extentOffset, 4);
      expect(socket.sent.where((e) => e.$1 == 'typing'), isEmpty);
      await t.enterText(field, '');
      await close(t);
      await open(t);
      expect(input(t).text, isEmpty);
      await close(t);
      await open(t, room: true);
      expect(input(t).text, 'On my way');
      socket.receive('group_changed', {'groupId': 'g1', 'member': false});
      await settle(t);
      expect(container.read(chatDraftsProvider).read(group), isNull);
      expect(find.byType(PremiumChatInput), findsNothing);
      socket.receive('group_changed', {'groupId': 'g1', 'member': true});
      await settle(t);
      expect(input(t).text, isEmpty);
    },
  );

  chat('after a send the outbox alone owns the text even on refusal', (
    t,
  ) async {
    socket.connected = false;
    server.refusal = {'success': false, 'message': 'Not allowed'};
    await open(t);
    await t.enterText(field, 'Only once');
    await settle(t);
    expect(
      container.read(chatDraftsProvider).read(personal)?.text,
      'Only once',
    );
    await t.tap(find.byKey(const ValueKey('chat_composer_send')));
    await settle(t);
    expect(input(t).text, isEmpty);
    expect(container.read(chatDraftsProvider).read(personal), isNull);
    await close(t);
    await open(t);
    expect(input(t).text, isEmpty);
    expect(server.posts, hasLength(1));
  });

  for (final room in [false, true]) {
    chat(
      'timer text cannot become a saved draft after timer reset (group $room)',
      (t) async {
        await open(t, room: room);
        final key = room ? group : personal;
        final params = ChatContextParams(
          context: room ? ChatContext.group : ChatContext.friend,
          contextId: key.room,
        );
        final chat = container.read(premiumChatProvider(params).notifier);
        final drafts = container.read(chatDraftsProvider);
        await t.enterText(field, 'Before timer');
        expect(drafts.read(key)?.text, 'Before timer');
        chat.setDisappearTimer(60);
        await settle(t);
        expect(drafts.read(key), isNull);
        await t.enterText(field, 'Only here');
        chat.setDisappearTimer(null);
        await settle(t);
        expect(input(t).text, 'Only here');
        input(t).selection = const TextSelection.collapsed(offset: 2);
        await t.enterText(field, 'Only here!');
        expect(drafts.read(key), isNull);
        await close(t);
        await open(t, room: room);
        expect(input(t).text, isEmpty);
        final reopened = container.read(premiumChatProvider(params).notifier);
        reopened.setDisappearTimer(60);
        await settle(t);
        await t.enterText(field, 'Clear me');
        reopened.setDisappearTimer(null);
        await settle(t);
        await t.enterText(field, '');
        await t.enterText(field, 'Ordinary again');
        expect(drafts.read(key)?.text, 'Ordinary again');
      },
    );
  }

  chat('a block while away cannot leave a draft behind', (t) async {
    await open(t);
    await t.enterText(field, 'Private thought');
    await close(t);
    final drafts = container.read(chatDraftsProvider);
    expect(drafts.read(personal)?.text, 'Private thought');
    container.read(friendProvider).markBlocked(friend, true);
    expect(drafts.read(personal), isNull);
  });

  chat('a stale or protected conversation cannot restore ordinary text', (
    t,
  ) async {
    await open(t);
    await t.enterText(field, 'Old words');
    await close(t);
    server.offline = true;
    await open(t);
    expect(input(t).text, isEmpty);
    await close(t);
    server.offline = false;
    server.directMode = {
      'encryptionRequired': true,
      'encryptionPending': false,
    };
    await open(t);
    expect(find.text('Old words'), findsNothing);
    expect(container.read(chatDraftsProvider).read(personal), isNull);
  });

  chat('signing out retires unsent text even for the same returning account', (
    t,
  ) async {
    await open(t);
    await t.enterText(field, 'Goodbye');
    final first = container.read(chatDraftsProvider);
    expect(first.read(personal)?.text, 'Goodbye');
    await close(t);
    member.signedIn(false);
    await settle(t);
    member.signedIn(true);
    await open(t);
    expect(input(t).text, isEmpty);
    expect(first.read(personal), isNull);
  });

  test('only bounded plain drafts and their selection remain in memory', () {
    final drafts = ChatDrafts('7');
    for (var i = 0; i < 21; i++) {
      drafts.save(
        (room: 'g$i', friend: null),
        const TextEditingValue(
          text: 'Hi',
          composing: TextRange(start: 0, end: 1),
        ),
      );
    }
    expect(drafts.read((room: 'g0', friend: null)), isNull);
    expect(drafts.read(group)?.composing, TextRange.empty);
    drafts.save(group, TextEditingValue(text: 'x' * 8193));
    expect(drafts.read(group), isNull);
    drafts.close();
    drafts.save(group, const TextEditingValue(text: 'Late'));
    expect(drafts.read(group), isNull);
  });
}
