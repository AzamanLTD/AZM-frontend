// Answering a person's story: the words are sent once, kept until the server
// has them, and shown in the chat with the story they answer.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:azaman/screens/friends/friend_chat_gate.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/story_model.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/chat_files.dart';
import 'package:azaman/services/chat_sounds.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/widgets/stories/viewer/story_interaction_bar.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';
import 'package:azaman/widgets/stories/viewer/story_viewer_screen.dart';

import '../../../support/chat_server_fake.dart';

http.Response _json(Object body, {int status = 201}) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json'},
);
final _stored = {
  'success': true,
  'message': {'id': 'm1'},
};

class _Member extends SignedInMember {
  String account = '$me';
  @override
  User? get user => super.user?.copyWith(id: account);
  @override
  bool get isAuthenticated => true;

  void switchTo(String id) {
    account = id;
    notifyListeners();
  }
}

class _Api extends ApiClient {
  final sent = <(String, Map<String, dynamic>)>[];
  FutureOr<http.Response> Function() answer = () => _json(_stored);
  final reads = <String>[];
  final checks = <String>[];
  final proof = <String, dynamic>{
    'storyId': 1,
    'senderId': me,
    'authorId': friend,
    'friendshipId': 'friendship',
    'mode': 'ORDINARY',
  };
  bool supportsContext = false;
  ApiException? contextFailure;
  final profile = <String, dynamic>{
    'success': true,
    'profile': {'id': friend},
    'friendship': {'id': 'friendship', 'status': 'ACCEPTED'},
  };
  final history = <String, dynamic>{
    'success': true,
    'friend': {'id': friend},
    'messages': [],
    'encryptionRequired': false,
    'encryptionPending': false,
  };
  Completer<void>? holdHistory;

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    if (endpoint.endsWith('/reply-context')) {
      checks.add(endpoint);
      if (contextFailure case final failure?) throw failure;
      if (!supportsContext) {
        throw ApiException(
          statusCode: 404,
          code: 'NOT_FOUND',
          message: 'Unknown route',
        );
      }
      return _json({'success': true, 'context': proof}, status: 200);
    }
    reads.add(endpoint);
    if (endpoint == '/friends/profile/$friend') {
      return _json(profile, status: 200);
    }
    if (endpoint == '/friends/chat/friendship/messages?limit=1') {
      final result = _json(history, status: 200);
      await holdHistory?.future;
      return result;
    }
    throw StateError('Unexpected read');
  }

  @override
  Future<http.Response> postWhileCurrent(
    String endpoint,
    Map<String, dynamic> body, {
    required bool Function() stillWanted,
  }) {
    if (!stillWanted()) throw StateError('No longer current');
    return post(endpoint, body);
  }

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
  late _Member member;
  late FakeChatServer history;
  setUpAll(() => FakeChatServer.install(() => history));
  setUp(() {
    history = FakeChatServer()..person = {'id': friend};
    api = _Api();
    member = _Member();
  });
  tearDown(() => SocketService.instance.rawSocketForTesting = null);

  final field = find.byKey(const ValueKey('story-reply-field'));
  final send = find.byKey(const ValueKey('story-reply-send'));
  final problem = find.byKey(const ValueKey('story-reply-problem'));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(
    WidgetTester tester,
    List<StoryItem> stories, {
    ApiClient? client,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => member),
          apiClientProvider.overrideWithValue(client ?? api),
          chatFilesProvider.overrideWithValue(
            ChatFiles(folder: () async => null),
          ),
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

  testWidgets('a reply needs no profile, header avatar or message history', (
    tester,
  ) async {
    api.supportsContext = true;
    api.profile.clear();
    api.history['friend'] = null;
    await open(tester, [_story('1')]);
    await write(tester, 'Good to see you');
    await tester.tap(send);
    await settle(tester);
    expect(api.checks, ['/stories/1/reply-context']);
    expect(api.reads, isEmpty);
    expect(api.sent.single.$2['text'], 'Good to see you');
  });

  for (final invalid in [
    {'senderId': 999},
    {'authorId': 999},
    {'storyId': 999},
    {'mode': 'UNKNOWN'},
    {'mode': 'PRIVATE'},
    {'friendshipId': ''},
  ]) {
    testWidgets('a reply proof with $invalid never releases the draft', (
      tester,
    ) async {
      api.supportsContext = true;
      api.proof.addAll(invalid);
      await open(tester, [_story('1')]);
      await write(tester, 'Not yet');
      await tester.tap(send);
      await settle(tester);
      expect(api.reads, isEmpty);
      expect(api.sent, isEmpty);
      expect(find.text('Not yet'), findsOneWidget);
      if (invalid['mode'] == 'PRIVATE') {
        expect(
          find.byKey(const ValueKey('story-private-chat')),
          findsOneWidget,
        );
      }
    });
  }

  testWidgets('a gone story never falls back to an ordinary chat', (
    tester,
  ) async {
    api.contextFailure = ApiException(
      statusCode: 410,
      code: 'STORY_GONE',
      message: 'Gone',
    );
    await open(tester, [_story('1')]);
    await write(tester, 'Draft');
    await tester.tap(send);
    await settle(tester);
    expect(api.reads, isEmpty);
    expect(api.sent, isEmpty);
    expect(find.text('This story is no longer available.'), findsOneWidget);
  });

  testWidgets('a story that takes no reply has no field', (tester) async {
    await open(tester, [_story('1', canReply: false)]);
    expect(field, findsNothing);
  });

  for (final flag in ['encryptionPending', 'encryptionRequired']) {
    testWidgets('$flag keeps words and quick reactions off the wire', (
      tester,
    ) async {
      final heard = <ChatCue>[];
      ChatSounds.resetForTesting();
      addTearDown(ChatSounds.resetForTesting);
      ChatSounds.debugPlayer = (cue) async => heard.add(cue);
      api.history[flag] = true;
      await open(tester, [_story('1')]);
      await write(tester, 'Private draft');
      await tester.tap(send);
      await settle(tester);
      expect(
        find.text('Open your private conversation to reply.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('story-react-fire')));
      await settle(tester);
      expect(api.reads, [
        for (var i = 0; i < 2; i++) ...[
          '/friends/profile/$friend',
          '/friends/chat/friendship/messages?limit=1',
        ],
      ]);
      expect(api.sent, isEmpty);
      expect(heard, isEmpty);
      expect(find.text('Private draft'), findsOneWidget);
      expect(find.text('Reply sent'), findsNothing);
      expect(find.text('Reaction sent'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('story-private-chat')));
      await settle(tester);
      expect(
        tester.widget<FriendChatGate>(find.byType(FriendChatGate)).friendshipId,
        'friendship',
      );
      expect(api.sent, isEmpty);
      expect(heard, isEmpty);
    });
  }

  testWidgets('a missing, pending or unrelated friendship stops the reply', (
    tester,
  ) async {
    await open(tester, [_story('1')]);
    await write(tester, 'Still here');
    for (final tie in [
      null,
      {'id': 'friendship', 'status': 'PENDING'},
      {'id': '', 'status': 'ACCEPTED'},
    ]) {
      api.profile['friendship'] = tie;
      await tester.tap(send);
      await settle(tester);
      expect(problem, findsOneWidget);
    }
    api.profile['friendship'] = {'id': 'friendship', 'status': 'ACCEPTED'};
    api.profile['profile'] = {'id': 98};
    await tester.tap(send);
    await settle(tester);
    expect(api.reads, everyElement('/friends/profile/$friend'));
    expect(api.sent, isEmpty);
    expect(find.text('Still here'), findsOneWidget);
  });

  testWidgets('old, mismatched or sealed history never releases a draft', (
    tester,
  ) async {
    await open(tester, [_story('1')]);
    await write(tester, 'Private draft');
    final ordinary = {...api.history};
    for (final page in [
      {...ordinary}..remove('encryptionPending'),
      {...ordinary}..remove('encryptionRequired'),
      {...ordinary, 'success': false},
      {
        ...ordinary,
        'friend': {'id': 98},
      },
      {
        ...ordinary,
        'messages': [
          {'friendshipId': 'other'},
        ],
      },
      {
        ...ordinary,
        'messages': [
          {
            'friendshipId': 'friendship',
            'metadata': {'e2ee': null},
          },
        ],
      },
    ]) {
      api.history
        ..clear()
        ..addAll(page);
      await tester.tap(send);
      await settle(tester);
      expect(problem, findsOneWidget);
      expect(api.sent, isEmpty);
      expect(find.text('Private draft'), findsOneWidget);
    }
  });

  testWidgets('a retry checks consent again without resending a lost reply', (
    tester,
  ) async {
    api.answer = () => throw TimeoutException('lost');
    await open(tester, [_story('1')]);
    await write(tester, 'A reply');
    await tester.tap(send);
    await settle(tester);
    expect(api.sent, hasLength(1));
    api.history['encryptionPending'] = true;
    await tester.tap(send);
    await settle(tester);
    expect(api.reads, hasLength(4));
    expect(api.sent, hasLength(1));
    expect(find.text('A reply'), findsOneWidget);
  });

  testWidgets('a loading chat still requires fresh consent for story replies', (
    tester,
  ) async {
    prepareChat();
    final firstPage = Completer<void>();
    history.holdHistoryResponse = firstPage.future;
    await open(tester, [_story('1')]);
    final container = ProviderScope.containerOf(
      tester.element(field),
      listen: false,
    );
    final thread = premiumChatProvider(
      const ChatContextParams(
        context: ChatContext.friend,
        contextId: 'friendship',
      ),
    );
    final keep = container.listen(thread, (_, _) {});
    await settle(tester);
    await write(tester, 'While loading');
    api.history.remove('encryptionPending');
    await tester.tap(send);
    await settle(tester);
    expect(api.sent, isEmpty);
    expect(find.text('While loading'), findsOneWidget);
    api.history['encryptionPending'] = false;
    await tester.tap(send);
    await settle(tester);
    expect(api.reads, hasLength(4));
    expect(api.sent.single.$2['text'], 'While loading');
    firstPage.complete();
    await settle(tester);
    keep.close();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('a story rechecks a disconnected chat without opening it', (
    tester,
  ) async {
    final socket = prepareChat();
    await open(tester, [_story('1')]);
    final container = ProviderScope.containerOf(
      tester.element(field),
      listen: false,
    );
    final thread = premiumChatProvider(
      const ChatContextParams(
        context: ChatContext.friend,
        contextId: 'friendship',
      ),
    );
    final keep = container.listen(thread, (_, _) {});
    await settle(tester);
    final chat = container.read(thread.notifier);
    expect(chat.friendSearch, FriendSearch.server);
    socket.connected = false;
    socket.receive('disconnect');
    expect(chat.friendSearch, FriendSearch.unavailable);
    await write(tester, 'After a dropped connection');
    api.history['encryptionPending'] = true;
    await tester.tap(send);
    await settle(tester);
    expect(api.sent, isEmpty);
    expect(find.text('After a dropped connection'), findsOneWidget);
    expect(
      find.text('Open your private conversation to reply.'),
      findsOneWidget,
    );
    api.history['encryptionPending'] = false;
    await tester.tap(send);
    await settle(tester);
    expect(api.reads, hasLength(4));
    expect(api.sent.single.$2['text'], 'After a dropped connection');
    expect(chat.friendSearch, FriendSearch.unavailable);
    keep.close();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('a live lock overrides an ordinary response still in flight', (
    tester,
  ) async {
    final socket = prepareChat();
    await open(tester, [_story('1')]);
    final container = ProviderScope.containerOf(
      tester.element(field),
      listen: false,
    );
    final thread = premiumChatProvider(
      const ChatContextParams(
        context: ChatContext.friend,
        contextId: 'friendship',
      ),
    );
    final keep = container.listen(thread, (_, _) {});
    await settle(tester);
    expect(container.read(thread.notifier).friendSearch, FriendSearch.server);
    api.holdHistory = Completer<void>();
    await write(tester, 'Local lock');
    await tester.tap(send);
    await settle(tester);
    expect(api.reads, hasLength(2));
    socket.receive('friend_message', {
      ...row(1),
      'friendshipId': 'friendship',
      'metadata': {
        'e2ee': {'ct': 'opaque'},
      },
    });
    expect(container.read(thread.notifier).encryptionRequired, isTrue);
    api.holdHistory!.complete();
    await settle(tester);
    expect(api.sent, isEmpty);
    expect(find.text('Local lock'), findsOneWidget);
    expect(find.byKey(const ValueKey('story-private-chat')), findsOneWidget);
    keep.close();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets(
    'an account change during the final token read cancels delivery',
    (tester) async {
      final token = Completer<String>();
      final seen = <String>[];
      var waiting = false;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (call) async {
          if (call.method != 'read' ||
              (call.arguments as Map)['key'] != 'auth_token') {
            return null;
          }
          if (seen.length < 3) return 'old';
          waiting = true;
          return token.future;
        },
      );
      final client = ApiClient(
        client: MockClient((request) async {
          seen.add('${request.method} ${request.url} ${request.body}');
          if (request.url.path.endsWith('/reply-context')) {
            return _json({'code': 'NOT_FOUND'}, status: 404);
          }
          return _json(
            request.url.path.endsWith('/messages') ? api.history : api.profile,
            status: 200,
          );
        }),
      );
      await open(tester, [_story('1')], client: client);
      await write(tester, 'Private draft');
      await tester.tap(send);
      await settle(tester);
      expect(waiting, isTrue);
      final container = ProviderScope.containerOf(
        tester.element(field),
        listen: false,
      );
      member.switchTo('99');
      token.complete('new');
      await settle(tester);
      expect(seen, hasLength(3));
      expect(seen, everyElement(startsWith('GET ')));
      expect(seen.join(), isNot(contains('Private draft')));
      expect(container.read(storyDraftsProvider), isEmpty);
      expect(find.text('Private draft'), findsNothing);
      expect(find.text('Reply sent'), findsNothing);
      expect(field, findsNothing);
    },
  );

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

  for (final reactionFirst in [false, true]) {
    final first = reactionFirst ? 'reaction' : 'text';
    testWidgets('a lost $first keeps its retry ID across the other send', (
      tester,
    ) async {
      final fire = find.byKey(const ValueKey('story-react-fire'));
      await open(tester, [_story('1')]);
      await write(tester, '🔥');
      api.answer = () => throw TimeoutException('lost');
      await tester.tap(reactionFirst ? fire : send);
      await settle(tester);
      expect(problem, findsOneWidget);
      final original = api.sent.single.$2;
      expect(original, containsPair(first, '🔥'));

      api.answer = () => _json(_stored);
      await tester.tap(reactionFirst ? send : fire);
      await settle(tester);
      expect(api.sent[1].$2['localId'], isNot(original['localId']));
      await tester.tap(field);
      await settle(tester);
      await tester.tap(reactionFirst ? fire : send);
      await settle(tester);
      expect(api.sent[2].$2, original);
      expect(problem, findsNothing);

      // A deliberate repeat after confirmation is a new message.
      await write(tester, '🔥');
      await tester.tap(reactionFirst ? fire : send);
      await settle(tester);
      expect(api.sent[3].$2['localId'], isNot(original['localId']));
    });
  }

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
    'numeric story ID',
    'another story',
    'another friendship',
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
          'friendshipId': scenario == 'another friendship'
              ? 'other'
              : 'friendship',
          'localId': id,
          'content': reaction ? '🔥' : 'Lovely',
          'metadata': {
            'storyReply': {
              'storyId': switch (scenario) {
                'another story' => '2',
                'numeric story ID' => 1,
                _ => '1',
              },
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
        'reaction' || 'numeric story ID' => [ChatCue.reaction],
        _ => <ChatCue>[],
      });
      if (scenario == 'another story' || scenario == 'another friendship') {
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
