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
import 'package:azaman/services/chat_sounds.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/widgets/azaman_send_button.dart';
import 'package:azaman/widgets/chat/chat_message_menu.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';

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

  for (final connected in [true, false]) {
    testWidgets(
      'Send from a visible conversation plays the preview clip once on confirmation (socket: $connected)',
      (tester) async {
        final heard = <ChatCue>[];
        ChatSounds.resetForTesting();
        addTearDown(ChatSounds.resetForTesting);
        ChatSounds.debugPlayer = (cue) async => heard.add(cue);
        socket.connected = connected;
        await openChat(tester);
        final preview = ChatSounds.checkSentSound();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 550));
        expect(await preview, SoundCheck.requested);
        expect(heard, [ChatCue.sent]);
        heard.clear();
        await tester.enterText(
          find.byType(TextField),
          'Hello from the composer',
        );
        await settle(tester);
        await tester.tap(find.byType(AzamanSendButton));
        await settle(tester);
        if (connected) {
          expect(heard, isEmpty);
          final send = socket.sent
              .firstWhere((e) => e.$1 == 'send_friend_message_v2')
              .$2;
          final ack = {
            'localId': send['localId'],
            'id': 'server-1',
            'status': 'sent',
          };
          socket.receive('message_ack', ack);
          await settle(tester);
          socket.receive('message_ack', ack);
        }
        await settle(tester);
        expect(heard, [ChatCue.sent]);
        await close(tester);
      },
    );
  }

  final editor = find.byKey(const ValueKey('chat_inline_edit'));

  Future<void> editOwnMessage(WidgetTester tester) async {
    server.add(4, 4, sender: me);
    socket.connected = true;
    await openChat(tester);
    await tester.enterText(find.byType(TextField), 'My unfinished draft');
    await tester.pump();
    final bubble = tester.widget<PremiumMessageBubble>(
      find.byKey(const ValueKey('l4')),
    );
    bubble.onEdit!(bubble.message);
    await settle(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(
      tester.widget<TextField>(editor).textCapitalization,
      TextCapitalization.sentences,
    );
    expect(tester.widget<TextField>(editor).controller!.text, 'Message 4');
    expect(find.byKey(const ValueKey('chat_composer_plus')), findsNothing);
  }

  testWidgets('a direct edit waits for confirmation and restores the draft', (
    tester,
  ) async {
    await editOwnMessage(tester);
    await tester.enterText(editor, '  Corrected  ');
    await tester.pump();
    await tester.tap(find.byTooltip('Save edit'));
    await tester.pump();
    expect(tester.widget<TextField>(editor).readOnly, isTrue);
    final sent = socket.sent.singleWhere((e) => e.$1 == 'edit_message');
    expect(sent.$2['messageId'], 'm4');
    expect(sent.$2['newContent'], 'Corrected');
    expect(
      find.textContaining('Message 4', findRichText: true),
      findsOneWidget,
    );
    socket.acks['edit_message']!({'ok': true});
    await settle(tester);
    expect(editor, findsNothing);
    expect(
      find.textContaining('Corrected', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('My unfinished draft'), findsOneWidget);
    expect(server.posts, isEmpty);
    await close(tester);
  });

  testWidgets('a refused correction is kept and back returns to the draft', (
    tester,
  ) async {
    await editOwnMessage(tester);
    await tester.enterText(editor, 'Keep this correction');
    await tester.pump();
    await tester.tap(find.byTooltip('Save edit'));
    await tester.pump();
    socket.acks['edit_message']!({'ok': false, 'reason': 'too_old'});
    await settle(tester);
    expect(tester.widget<TextField>(editor).readOnly, isFalse);
    expect(find.text('Keep this correction'), findsOneWidget);
    expect(
      find.textContaining('Message 4', findRichText: true),
      findsOneWidget,
    );
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(editor, findsNothing);
    expect(find.text('My unfinished draft'), findsOneWidget);
    expect(server.posts, isEmpty);
    await close(tester);
  });

  testWidgets('the room can confirm an edit before a late refusal arrives', (
    tester,
  ) async {
    await editOwnMessage(tester);
    await tester.enterText(editor, 'New text');
    await tester.pump();
    await tester.tap(find.byTooltip('Save edit'));
    await tester.pump();
    socket.receive('message_edited', {
      'messageId': 'm4',
      'newContent': 'New text',
    });
    await settle(tester);
    expect(editor, findsNothing);
    socket.acks['edit_message']!({'ok': false, 'reason': 'too_old'});
    await settle(tester);
    expect(find.textContaining('New text', findRichText: true), findsOneWidget);
    expect(
      find.text('You can only edit a message for 15 minutes.'),
      findsNothing,
    );
    await close(tester);
  });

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
