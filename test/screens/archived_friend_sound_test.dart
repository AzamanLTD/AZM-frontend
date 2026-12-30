// Opening an archived chat is a deliberate visit. Its own confirmed actions
// should sound as usual unless the member separately muted the conversation.
import 'package:audioplayers/audioplayers.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/services/chat_sounds.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/chat_server_fake.dart';
import '../support/safety_fake.dart';

// Keep the real sound selection and playback policy. Replace the last device
// call so that a missing asset selection or a suppressed cue fails this test.
class _Speaker extends Fake implements AudioPlayer {
  final clips = <String>[];

  @override
  PlayerState get state => PlayerState.stopped;

  @override
  Future<void> play(
    Source source, {
    double? volume,
    double? balance,
    AudioContext? ctx,
    Duration? position,
    PlayerMode? mode,
  }) async {
    clips.add((source as AssetSource).path);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final server = FakeChatServer()..add(1, 3);
  setUpAll(() => FakeChatServer.install(() => server));

  testWidgets('an open archived friend chat sounds on send and reaction', (
    tester,
  ) async {
    final socket = prepareChat()..connected = true;
    addTearDown(() => SocketService.instance.rawSocketForTesting = null);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);
    final sent = _Speaker();
    final reaction = _Speaker();
    ChatSounds.resetForTesting();
    addTearDown(ChatSounds.resetForTesting);
    ChatSounds.setPlayerForTesting(ChatCue.sent, sent);
    ChatSounds.setPlayerForTesting(ChatCue.reaction, reaction);

    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => SignedInMember()),
          safetyServiceProvider.overrideWithValue(FakeSafetyService()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => pushWithVerticalTransition(
                  context,
                  const FriendChatScreen(
                    friendshipId: 'f1',
                    friendUsername: 'ama',
                    friendId: friend,
                  ),
                ),
                child: const Text('Open archived conversation'),
              ),
            ),
          ),
        ),
      ),
    );
    final open = find.text('Open archived conversation');
    final scope = ProviderScope.containerOf(tester.element(open));
    scope.read(friendProvider).friends.add({
      'friendshipId': 'f1',
      'friend': {'id': friend, 'username': 'ama'},
      'archived': true,
      'muted': false,
      'blockedByMe': false,
    });
    await tester.tap(open);
    await settle();
    expect(scope.read(friendProvider).friends.single['archived'], isTrue);
    await tester.enterText(find.byType(TextField), 'See you there');
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await settle();
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.tap(find.byKey(const ValueKey('chat_composer_send')));
    await settle();
    final outgoing = socket.sent
        .singleWhere((event) => event.$1 == 'send_friend_message_v2')
        .$2;
    expect(sent.clips, isEmpty);
    final stored = server.store(outgoing);
    socket.receive('message_ack', {
      'localId': outgoing['localId'],
      'id': stored['id'],
      'status': 'sent',
      'createdAt': stored['createdAt'],
    });
    await tester.pump();
    expect(sent.clips, ['audio/sent.wav']);
    socket.receive('new_friend_message', stored);
    await settle();
    expect(sent.clips, ['audio/sent.wav']);

    await tester.longPress(find.text('Message 3', findRichText: true).last);
    await settle();
    await tester.tap(find.byKey(const ValueKey('chat_menu_react_👍')));
    expect(reaction.clips, isEmpty);
    final act = socket.sent.singleWhere((e) => e.$1 == 'react_to_message');
    expect(act.$2['messageId'], 'm3');
    expect(act.$2['emoji'], '👍');
    socket.acks['react_to_message']!({'ok': true});
    await tester.pump();
    expect(reaction.clips, ['audio/reaction.wav']);
    socket.receive('reaction_updated', {
      'context': 'friend',
      'messageId': 'm3',
      'reactions': {
        '👍': [me],
      },
    });
    await settle();
    expect(reaction.clips, ['audio/reaction.wav']);
    expect(scope.read(friendProvider).friends.single['archived'], isTrue);
    expect(scope.read(friendProvider).friends.single['muted'], isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
  });
}
