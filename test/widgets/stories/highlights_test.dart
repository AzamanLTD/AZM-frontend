// Highlights: a story is kept from its own menu, a new one is made one
// question at a time, and what is kept plays in the story viewer without the
// things a live story has. The real sheets, service and viewer run; only the
// server is a stand-in.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/models/story_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/screens/story_highlights_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/stories/highlights/highlight_tiles.dart';
import 'package:azaman/widgets/stories/viewer/story_viewer_screen.dart';

import '../../support/chat_server_fake.dart';

const _friendId = 8;

/// Keeps highlights the way the server does.
class _Api extends ApiClient {
  final asked = <String>[];
  final posted = <Object?>[];
  ApiException? refusal;

  final kept = <int, Map<String, dynamic>>{
    3: _highlight(3, 'Accra', me, 2),
    4: _highlight(4, 'Plans', me, 0),
  };

  http.Response _json(Object? data, [int status = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode({'success': true, 'data': data})),
    status,
  );

  http.Response _log(String what, http.Response Function() answer) {
    asked.add(what);
    if (refusal != null) throw refusal!;
    return answer();
  }

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    if (!endpoint.contains('/highlights')) {
      throw ApiException(message: 'No route', statusCode: 404);
    }
    final last = endpoint.split('/').last;
    if (int.tryParse(last) case final id?) {
      return _log('GET $id', () => _json(kept[id]));
    }
    return _json([
      for (final h in kept.values)
        {
          ...h,
          'items': (h['items'] as List).take(1).toList(),
          'itemCount': (h['items'] as List).length,
        },
    ]);
  }

  @override
  Future<http.Response> post(
    String endpoint,
    dynamic body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async => _log('POST $endpoint', () {
    posted.add(body);
    return _json({'id': 9, 'userId': me, 'title': 'x', 'items': []}, 201);
  });

  @override
  Future<http.Response> delete(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async => _log('DELETE $endpoint', () => _json(null));
}

Map<String, dynamic> _highlight(int id, String title, int owner, int items) => {
  'id': id,
  'userId': owner,
  'title': title,
  'coverUrl': null,
  'items': [
    for (var n = 1; n <= items; n++)
      {
        'id': id * 10 + n,
        'storyId': null,
        'mediaUrl': 'https://cdn.example/$id-$n.jpg',
        'mediaType': 'IMAGE',
        'caption': 'Kept $n',
        'addedAt': '2026-12-01T10:00:00Z',
      },
  ],
};

class _Feed extends StoryFeedNotifier {
  _Feed(List<StoryItem> mine) {
    state = AsyncValue.data([
      StoryGroup(
        authorId: me,
        authorUsername: 'me',
        hasUnseen: false,
        isBoosted: false,
        stories: mine,
      ),
    ]);
  }

  final viewed = <String>[];

  @override
  Future<void> load() async {}

  @override
  Future<void> markViewed(String storyId) async => viewed.add(storyId);
}

StoryItem _story(String id, {String? shop}) => StoryItem(
  id: id,
  mediaUrl: 'https://cdn.example/$id.jpg',
  mediaType: 'IMAGE',
  durationSeconds: 5,
  boosted: false,
  seen: true,
  linkedBizId: shop,
  createdAt: DateTime(2026, 12, 24),
);

void main() {
  late _Api api;
  late _Feed feed;

  setUp(() {
    prepareChat();
    api = _Api();
    feed = _Feed([_story('11'), _story('12'), _story('13', shop: 'BIZ-1')]);
  });

  Finder key(String name) => find.byKey(ValueKey(name));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> show(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => SignedInMember()),
          apiClientProvider.overrideWithValue(api),
          storyFeedProvider.overrideWith((ref) => feed),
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

  Widget opener(List<StoryItem> stories) => Scaffold(
    body: Consumer(
      builder: (context, ref, _) {
        ref.watch(storyFeedProvider);
        return TextButton(
          onPressed: () => StoryViewerScreen.open(
            context,
            groups: [
              StoryGroup(
                authorId: me,
                authorUsername: 'me',
                hasUnseen: false,
                isBoosted: false,
                stories: stories,
              ),
            ],
          ),
          child: const Text('OPEN'),
        );
      },
    ),
  );

  testWidgets('my story goes into a highlight from its own menu', (
    tester,
  ) async {
    await show(tester, opener([_story('11')]));
    await tester.tap(find.text('OPEN'));
    await settle(tester);
    await tester.tap(key('story-own-more'));
    await settle(tester);
    await tester.tap(key('story-keep'));
    await settle(tester);
    expect(find.text('2 stories'), findsOneWidget);

    api.refusal = ApiException(message: 'Story not found', statusCode: 404);
    await tester.tap(key('keep-in-3'));
    await settle(tester);
    expect(find.text('Story not found'), findsOneWidget);
    expect(key('keep-in-3'), findsOneWidget);

    api.refusal = null;
    await tester.tap(key('keep-in-3'));
    await settle(tester);
    expect(api.posted, [
      {'storyId': 11},
    ]);
    expect(find.text('Added to Accra'), findsOneWidget);
    await end(tester);
  });

  testWidgets("a shop's story is not offered for my profile", (tester) async {
    await show(tester, opener([_story('13', shop: 'BIZ-1')]));
    await tester.tap(find.text('OPEN'));
    await settle(tester);
    await tester.tap(key('story-own-more'));
    await settle(tester);
    expect(key('story-delete'), findsOneWidget);
    expect(key('story-keep'), findsNothing);
    await end(tester);
  });

  testWidgets('a new one asks which stories, then its name', (tester) async {
    await show(tester, const StoryHighlightsScreen());
    await tester.tap(find.bySemanticsLabel('New highlight'));
    await settle(tester);
    expect(key('keep-story-13'), findsNothing);
    await tester.tap(key('keep-next'));
    await settle(tester);
    expect(key('keep-name'), findsNothing, reason: 'nothing is chosen yet');

    await tester.tap(key('keep-story-12'));
    await tester.pump();
    await tester.tap(key('keep-story-11'));
    await tester.pump();
    await tester.tap(key('keep-next'));
    await settle(tester);
    await tester.enterText(key('keep-name'), '  Kumasi ');
    await tester.pump();
    await tester.tap(key('keep-create'));
    await settle(tester);
    expect(api.posted, [
      {
        'title': 'Kumasi',
        'storyIds': [12, 11],
      },
    ]);
    expect(find.text('Kumasi is on your profile'), findsOneWidget);
    await end(tester);
  });

  testWidgets('a kept story plays, is not counted as seen, and can go', (
    tester,
  ) async {
    await show(tester, const StoryHighlightsScreen());
    await tester.tap(key('highlight-3'));
    await settle(tester);
    expect(find.text('Accra · 1 of 2'), findsOneWidget);
    expect(find.text('Kept 1'), findsOneWidget);
    expect(key('story-views'), findsNothing);
    expect(feed.viewed, isEmpty);

    await tester.tap(key('story-own-more'));
    await settle(tester);
    expect(key('story-delete'), findsNothing);
    await tester.tap(key('story-let-go'));
    await settle(tester);
    await tester.tap(find.text('Remove'));
    await settle(tester);
    expect(api.asked.last, 'DELETE /stories/highlights/3/items/31');
    expect(find.text('Story removed'), findsOneWidget);
    await end(tester);
  });

  testWidgets('one with nothing in it says so', (tester) async {
    await show(tester, const StoryHighlightsScreen());
    await tester.tap(key('highlight-4'));
    await settle(tester);
    expect(find.textContaining('Nothing in it yet'), findsOneWidget);
    expect(find.byType(StoryViewerScreen), findsNothing);
    await end(tester);
  });

  testWidgets("a friend's play from their profile; somebody else's never "
      'stand in for them', (tester) async {
    Widget row() => const Scaffold(
      body: FriendHighlights(
        owner: (id: _friendId, name: 'Ama', avatarUrl: null),
        fill: Colors.grey,
        ink: Colors.black,
        softInk: Colors.black54,
      ),
    );
    // An older server answers with the reader's own.
    await show(tester, row());
    expect(key('friend-highlights'), findsNothing);
    await end(tester);

    api.kept
      ..clear()
      ..[5] = _highlight(5, 'Beach', _friendId, 1);
    await show(tester, row());
    await tester.tap(key('highlight-5'));
    await settle(tester);
    expect(find.text('Ama'), findsOneWidget);
    expect(find.text('Beach · 1 of 1'), findsOneWidget);
    expect(key('story-more'), findsOneWidget);
    expect(key('story-own-more'), findsNothing);
    await end(tester);
  });
}
