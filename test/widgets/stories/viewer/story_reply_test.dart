// Answering a person's story: the words are sent once, kept until the server
// has them, and shown in the chat with the story they answer.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/story_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/chat_sounds.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';
import 'package:azaman/widgets/stories/viewer/story_viewer_screen.dart';

import '../../../support/chat_server_fake.dart';

http.Response _json(Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  201,
  headers: {'content-type': 'application/json'},
);
final _stored = {
  'success': true,
  'message': {'id': 'm1'},
};

class _Api extends ApiClient {
  final sent = <(String, Map<String, dynamic>)>[];
  FutureOr<http.Response> Function() answer = () => _json(_stored);

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    if (!endpoint.endsWith('/reply')) return _json({'success': true});
    sent.add((endpoint, body));
    return answer();
  }
}

class _Feed extends StoryFeedNotifier {
  _Feed() {
    state = const AsyncValue.data([]);
  }

  @override
  Future<void> load() async {}
}

StoryItem _story(String id, {bool canReply = true}) => StoryItem.fromJson({
  'id': id,
  'mediaUrl': 'https://cdn.example/$id.jpg',
  'caption': 'Caption $id',
  'seen': false,
  'createdAt': '2026-12-24T09:00:00Z',
  if (canReply) 'canReply': true,
});

void main() {
  late _Api api;
  setUp(() => api = _Api());

  final field = find.byKey(const ValueKey('story-reply-field'));
  final send = find.byKey(const ValueKey('story-reply-send'));
  final problem = find.byKey(const ValueKey('story-reply-problem'));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(WidgetTester tester, List<StoryItem> stories) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => SignedInMember()),
          apiClientProvider.overrideWithValue(api),
          storyFeedProvider.overrideWith((ref) => _Feed()),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => StoryViewerScreen.open(
                  context,
                  groups: [
                    StoryGroup(
                      authorId: friend,
                      authorUsername: 'ama',
                      hasUnseen: true,
                      isBoosted: false,
                      stories: stories,
                    ),
                  ],
                ),
                child: const Text('OPEN'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('OPEN'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> write(WidgetTester tester, String words) async {
    await tester.tap(field);
    await settle(tester);
    await tester.enterText(field, words);
    await tester.pump();
  }

  testWidgets('a story that takes no reply has no field', (tester) async {
    await open(tester, [_story('1', canReply: false)]);
    expect(field, findsNothing);
  });

  testWidgets('the story waits while the field is open, and "sent" is said '
      'only after the server has it', (tester) async {
    final answer = Completer<http.Response>();
    api.answer = () => answer.future;
    await open(tester, [_story('1'), _story('2')]);
    await write(tester, '  Lovely  ');
    await tester.pump(const Duration(seconds: 20));
    expect(find.text('1 of 2'), findsOneWidget);

    await tester.tap(send);
    await settle(tester);
    expect(api.sent.single.$1, '/stories/1/reply');
    expect(api.sent.single.$2, containsPair('text', 'Lovely'));
    expect(api.sent.single.$2['localId'], isNotEmpty);
    expect(find.text('Reply sent'), findsNothing);
    expect(find.text('  Lovely  '), findsOneWidget);

    answer.complete(_json(_stored));
    await settle(tester);
    expect(find.text('Reply sent'), findsOneWidget);
    expect(find.text('  Lovely  '), findsNothing);
    // The field closed, so the story goes on.
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('2 of 2'), findsOneWidget);
  });

  testWidgets('a send with no answer keeps the words, and trying again is the '
      'same message', (tester) async {
    api.answer = () => throw TimeoutException('lost');
    await open(tester, [_story('1')]);
    await write(tester, 'Lovely');
    await tester.tap(send);
    await settle(tester);
    expect(problem, findsOneWidget);
    expect(find.text('Lovely'), findsOneWidget);
    expect(find.text('Reply sent'), findsNothing);

    await tester.tap(send);
    await settle(tester);
    expect(api.sent[1].$2['localId'], api.sent[0].$2['localId']);

    api.answer = () => _json(_stored);
    await tester.enterText(field, 'Lovely indeed');
    await tester.tap(send);
    await settle(tester);
    expect(
      api.sent[2].$2['localId'],
      isNot(api.sent[0].$2['localId']),
      reason: 'other words are another message',
    );
    expect(problem, findsNothing);
    expect(find.text('Reply sent'), findsOneWidget);
  });

  testWidgets('a refusal is said in the server\'s words and keeps the draft', (
    tester,
  ) async {
    api.answer = () => throw ApiException(
      message: 'This story is no longer available.',
      statusCode: 410,
      code: 'STORY_GONE',
    );
    await open(tester, [_story('1')]);
    await write(tester, 'Lovely');
    await tester.tap(send);
    await settle(tester);
    expect(find.text('This story is no longer available.'), findsOneWidget);
    expect(find.text('Lovely'), findsOneWidget);
  });

  testWidgets('an answer without the stored message is not "sent"', (
    tester,
  ) async {
    api.answer = () => _json({'success': true});
    await open(tester, [_story('1')]);
    await write(tester, 'Lovely');
    await tester.tap(send);
    await settle(tester);
    expect(find.text('Reply sent'), findsNothing);
    expect(problem, findsOneWidget);
  });

  testWidgets('a tap beside the open field closes it; each story keeps its '
      'own words', (tester) async {
    await open(tester, [_story('1'), _story('2')]);
    await write(tester, 'For the first');
    await tester.tapAt(const Offset(700, 250));
    await settle(tester);
    expect(find.text('1 of 2'), findsOneWidget);
    expect(find.text('For the first'), findsOneWidget);

    await tester.tapAt(const Offset(700, 250));
    await settle(tester);
    expect(find.text('2 of 2'), findsOneWidget);
    expect(find.text('For the first'), findsNothing);

    await tester.tapAt(const Offset(100, 250));
    await settle(tester);
    expect(find.text('For the first'), findsOneWidget);
  });

  for (final scenario in [
    'reaction',
    'text',
    'another story',
    'background',
    'retry',
  ]) {
    testWidgets('story confirmation sound for $scenario', (tester) async {
      final reaction = scenario != 'text';
      final heard = <ChatCue>[];
      ChatSounds.resetForTesting();
      addTearDown(ChatSounds.resetForTesting);
      ChatSounds.debugPlayer = (cue) async => heard.add(cue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final pending = Completer<http.Response>();
      api.answer = () => pending.future;
      await open(tester, [_story('1')]);
      if (reaction) {
        await tester.tap(field);
        await settle(tester);
      } else {
        await write(tester, 'Lovely');
      }
      final button = reaction
          ? find.byKey(const ValueKey('story-react-fire'))
          : send;
      await tester.tap(button);
      await settle(tester);
      expect(heard, isEmpty);
      final id = api.sent.single.$2['localId'];
      final receipt = _json({
        'success': true,
        'message': {
          'id': 'saved',
          'senderId': me,
          'receiverId': friend,
          'friendshipId': 'friendship',
          'localId': id,
          'content': reaction ? '🔥' : 'Lovely',
          'metadata': {
            'storyReply': {
              'storyId': scenario == 'another story' ? '2' : '1',
              'reaction': reaction,
            },
          },
        },
      });
      if (scenario == 'background') {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
      }
      if (scenario == 'retry') {
        pending.completeError(TimeoutException('No answer'));
        await settle(tester);
        expect(heard, isEmpty);
        api.answer = () => receipt;
        await tester.tap(button);
      } else {
        pending.complete(receipt);
      }
      await settle(tester);
      expect(heard, switch (scenario) {
        'text' => [ChatCue.sent],
        'reaction' => [ChatCue.reaction],
        _ => <ChatCue>[],
      });
      if (scenario == 'another story') {
        expect(problem, findsOneWidget);
        expect(find.text('Reaction sent'), findsNothing);
      }
      if (scenario == 'retry') {
        expect(api.sent.last.$2['localId'], id);
        expect(find.text('Reaction sent'), findsOneWidget);
      }
    });
  }

  testWidgets('a quick reaction is one tap', (tester) async {
    await open(tester, [_story('1')]);
    expect(find.text('🔥'), findsNothing);
    await tester.tap(field);
    await settle(tester);
    final fire = find.byKey(const ValueKey('story-react-fire'));
    expect(tester.getSize(fire).shortestSide, greaterThanOrEqualTo(44));
    await tester.tap(fire);
    await settle(tester);
    expect(api.sent.single.$2, containsPair('reaction', '🔥'));
    expect(api.sent.single.$2, isNot(contains('text')));
    expect(find.text('Reaction sent'), findsOneWidget);
  });

  testWidgets('it fits a narrow phone with large text and the keyboard open', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    api.answer = () => throw TimeoutException('lost');
    await open(tester, [_story('1')]);
    await write(tester, 'Words that run over more than one line of the field');
    await tester.tap(send);
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(tester.getRect(send).bottom, lessThanOrEqualTo(360));
  });

  group('in the chat', () {
    ChatMessage message({
      int from = friend,
      bool reaction = false,
      Map<String, dynamic>? picture,
    }) => ChatMessage.fromJson({
      'id': 'm1',
      'senderId': from,
      'content': 'Lovely',
      'messageType': 'TEXT',
      'createdAt': '2026-12-24T09:00:00Z',
      'metadata': {
        'storyReply': {
          'storyId': 1,
          'ownerId': me,
          'reaction': reaction,
          'picture': picture,
        },
      },
    }, myUserId: '$me');
    Map<String, dynamic> picture(String until) => {
      'mediaUrl': 'https://cdn.example/1.jpg',
      'mediaType': 'IMAGE',
      'expiresAt': until,
    };

    test('the picture is there only while the story is up', () {
      final live = message(picture: picture('2099-01-01T00:00:00Z'));
      expect(live.storyReply?.picture, 'https://cdn.example/1.jpg');
      final over = message(picture: picture('2026-01-01T00:00:00Z'));
      expect(
        (over.storyReply, over.text),
        ((reaction: false, picture: null, video: false), 'Lovely'),
      );
      expect(message().storyReply?.picture, isNull);
    });

    for (final (from, reaction, words) in [
      (friend, false, 'Replied to your story'),
      (friend, true, 'Reacted to your story'),
      (me, false, 'You replied to their story'),
      (me, true, 'You reacted to their story'),
    ]) {
      testWidgets('it says "$words"', (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: PremiumMessageBubble(
                  message: message(from: from, reaction: reaction),
                  myUserId: me,
                ),
              ),
            ),
          ),
        );
        await settle(tester);
        expect(find.text(words), findsOneWidget);
        expect(find.textContaining('Lovely'), findsOneWidget);
      });
    }
  });
}
