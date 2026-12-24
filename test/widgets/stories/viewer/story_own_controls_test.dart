// My own story in the viewer: delete it, and see who has seen it. The real
// viewer, gateway, feed and service run; only the server is a stand-in.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/models/story_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/story_actions.dart';
import 'package:azaman/widgets/stories/viewer/story_own_controls.dart';
import 'package:azaman/widgets/stories/viewer/story_viewer_screen.dart';

import '../../../support/chat_server_fake.dart';

const _me = 7;
const _friend = 8;

http.Response _json(Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  200,
  headers: {'content-type': 'application/json'},
);

class _Api extends ApiClient {
  /// Made where it is used, so that a widget test's own clock runs it.
  late final Completer<http.Response> deletion = Completer();
  final deleted = <String>[];
  Object viewers = {'success': true, 'total': 0, 'viewers': <Object>[]};

  @override
  Future<http.Response> delete(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) {
    deleted.add(endpoint);
    return deletion.future;
  }

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    final answer = viewers;
    if (answer is ApiException) throw answer;
    return _json(answer);
  }
}

class _Feed extends StoryFeedNotifier {
  _Feed(List<StoryGroup> groups) {
    state = AsyncValue.data(groups);
  }

  @override
  Future<void> load() async {}

  @override
  Future<void> markViewed(String storyId) async {}

  List<String> get ids => [
    for (final g in state.requireValue)
      for (final s in g.stories) s.id,
  ];
}

StoryItem _story(String id, {int? postedBy}) => StoryItem(
  id: id,
  mediaUrl: 'https://cdn.example/$id.jpg',
  mediaType: 'IMAGE',
  durationSeconds: 5,
  boosted: false,
  seen: true,
  createdAt: DateTime(2026, 12, 24),
  postedBy: postedBy,
);

StoryGroup _group(int author, List<StoryItem> stories) => StoryGroup(
  authorId: author,
  authorUsername: 'user$author',
  hasUnseen: false,
  isBoosted: false,
  stories: stories,
);

void main() {
  late _Api api;
  late _Feed feed;

  setUp(() => api = _Api());

  Future<void> open(WidgetTester tester, List<StoryGroup> groups) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => SignedInMember()),
          apiClientProvider.overrideWithValue(api),
          storyFeedProvider.overrideWith((ref) => feed = _Feed(groups)),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              ref.watch(storyFeedProvider);
              return Scaffold(
                body: TextButton(
                  onPressed: () =>
                      StoryViewerScreen.open(context, groups: groups),
                  child: const Text('OPEN'),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('OPEN'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Finder key(String name) => find.byKey(ValueKey(name));

  Future<void> chooseDelete(WidgetTester tester) async {
    await tester.tap(key('story-own-more'));
    await settle(tester);
    await tester.tap(key('story-delete'));
    await settle(tester);
  }

  testWidgets('deleting it says so only after the server did, and it leaves '
      'the ring', (tester) async {
    await open(tester, [
      _group(_me, [_story('1'), _story('2')]),
    ]);
    await chooseDelete(tester);
    expect(find.text('Delete this story?'), findsOneWidget);
    expect(api.deleted, isEmpty, reason: 'nothing is asked before a yes');

    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect(api.deleted, ['/stories/1']);
    expect(find.byType(StoryDeletingVeil), findsOneWidget);
    expect(find.text('Story deleted'), findsNothing);
    expect(feed.ids, ['1', '2']);

    api.deletion.complete(_json({'success': true}));
    await settle(tester);
    expect(find.text('Story deleted'), findsOneWidget);
    expect(find.byType(StoryViewerScreen), findsNothing);
    expect(feed.ids, ['2']);
  });

  testWidgets('keeping it asks the server nothing', (tester) async {
    await open(tester, [
      _group(_me, [_story('1')]),
    ]);
    await chooseDelete(tester);
    await tester.tap(find.text('Keep'));
    await settle(tester);
    expect(api.deleted, isEmpty);
    expect(find.byType(StoryViewerScreen), findsOneWidget);
  });

  for (final (what, error, words) in [
    (
      'the server refuses',
      ApiException(
        message: 'You can only do this with your own story.',
        statusCode: 403,
        code: 'NOT_YOUR_STORY',
      ),
      'You can only do this with your own story.',
    ),
    (
      'there is no answer',
      TimeoutException('lost'),
      'We could not confirm that your story was deleted. Check your '
          'connection and try again.',
    ),
  ]) {
    testWidgets('the story stays and says why when $what', (tester) async {
      await open(tester, [
        _group(_me, [_story('1')]),
      ]);
      await chooseDelete(tester);
      await tester.tap(find.text('Delete'));
      await settle(tester);
      api.deletion.completeError(error);
      await settle(tester);
      expect(find.text(words), findsOneWidget);
      expect(find.text('Story deleted'), findsNothing);
      expect(find.byType(StoryDeletingVeil), findsNothing);
      expect(find.byType(StoryViewerScreen), findsOneWidget);
      expect(feed.ids, ['1']);
    });
  }

  testWidgets('only my own story offers it, also among a business\'s stories', (
    tester,
  ) async {
    await open(tester, [
      _group(_friend, [_story('1')]),
    ]);
    expect(key('story-own-more'), findsNothing);
    expect(key('story-views'), findsNothing);
    expect(key('story-more'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    await open(tester, [
      _group(_me, [_story('2', postedBy: _friend)]),
    ]);
    expect(key('story-own-more'), findsNothing);
    expect(key('story-more'), findsOneWidget);
  });

  testWidgets('it shows who has seen it', (tester) async {
    api.viewers = {
      'success': true,
      'total': 3,
      'viewers': [
        {
          'id': 8,
          'username': 'kojo',
          'viewedAt': '2026-12-24T09:00:00Z',
          'reaction': '🔥',
        },
        {'id': 9, 'username': 'esi', 'viewedAt': null},
      ],
    };
    await open(tester, [
      _group(_me, [_story('1')]),
    ]);
    await tester.tap(find.text('Seen by 3'));
    await settle(tester);
    expect(find.text('kojo'), findsOneWidget);
    expect(find.text('🔥'), findsOneWidget);
    expect(find.text('esi'), findsOneWidget);
    expect(find.text('and 1 more'), findsOneWidget);
  });

  testWidgets('a count that failed to load is not shown as nobody', (
    tester,
  ) async {
    api.viewers = ApiException(message: 'x', statusCode: 500);
    await open(tester, [
      _group(_me, [_story('1')]),
    ]);
    await tester.tap(find.text('Seen by —'));
    await settle(tester);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Nobody has seen this story yet.'), findsNothing);
  });

  testWidgets('an older server that cannot say leaves the count out', (
    tester,
  ) async {
    api.viewers = ApiException(message: 'x', statusCode: 404);
    await open(tester, [
      _group(_me, [_story('1')]),
    ]);
    expect(key('story-views'), findsNothing);
    expect(key('story-own-more'), findsOneWidget);
  });

  group('the feed', () {
    test('forgets a deleted story; an emptied ring leaves the row', () {
      final feed = _Feed([
        _group(_me, [_story('1')]),
        _group(_friend, [_story('2'), _story('3')]),
      ]);
      feed.forget('3');
      expect(feed.ids, ['1', '2']);
      feed.forget('1');
      expect(feed.state.requireValue.map((g) => g.authorId), [_friend]);
    });

    test('forgets a story as soon as its author deletes it', () async {
      final deletions = StreamController<String>();
      final container = ProviderContainer(
        overrides: [storyDeletionsProvider.overrideWithValue(deletions.stream)],
      );
      addTearDown(container.dispose);
      addTearDown(deletions.close);
      final held = container.listen(storyFeedProvider, (_, __) {});
      addTearDown(held.close);
      final feed = container.read(storyFeedProvider.notifier);
      feed.state = AsyncValue.data([
        _group(_friend, [_story('2'), _story('3')]),
      ]);
      deletions.add('2');
      await Future<void>.delayed(Duration.zero);
      expect(feed.state.valueOrNull?.single.stories.map((s) => s.id), ['3']);
    });
  });

  test('an answer that is not a clear yes is not a deletion', () async {
    api.deletion.complete(_json({'success': false}));
    await expectLater(
      StoryActions(api).delete('1'),
      throwsA(isA<StoryActionFailure>()),
    );
  });
}
