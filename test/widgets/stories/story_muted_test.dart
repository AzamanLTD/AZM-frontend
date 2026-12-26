// Muting one friend's stories: quiet in the row, opened alone, and changed only
// when the server keeps it.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:azaman/models/story_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/stories/story_audience.dart';
import 'package:azaman/widgets/stories/story_rail_compact.dart';
import 'package:azaman/widgets/stories/story_rail_strip.dart';
import 'package:azaman/widgets/stories/viewer/story_viewer_screen.dart';
import 'package:azaman/widgets/story_ring.dart';

import '../../support/chat_server_fake.dart';

StoryGroup _group(int id, {bool? muted, String? audience}) =>
    StoryGroup.fromJson({
      'authorId': id,
      'author': {'displayName': 'Person $id'},
      'hasUnseen': true,
      'muted': ?muted,
      'stories': [
        {
          'id': 's$id',
          'mediaUrl': 'https://cdn.example/$id.jpg',
          'mediaType': 'IMAGE',
          'seen': false,
          'createdAt': '2026-12-26T08:00:00Z',
          'audience': ?audience,
        },
      ],
    });

class _Feed extends StoryFeedNotifier {
  _Feed(List<StoryGroup> groups) {
    state = AsyncValue.data(groups);
  }
  @override
  Future<void> load() async {}
  @override
  Future<void> markViewed(String storyId) async {}
  List<(int, bool?)> get row => [
    for (final g in state.requireValue) (g.authorId, g.muted),
  ];
}

void main() {
  setUp(() => useSecureStorage({}));

  test('a muted author is never news and never counted', () {
    final groups = [_group(1, muted: false), _group(2, muted: true)];
    expect(storyStackCaption(groups), '1 new');
    expect(StoryRingCounts.fromGroup(groups[1]).hasUnviewed, isFalse);
    expect(StoryRingCounts.fromGroup(groups[0]).hasUnviewed, isTrue);
    expect(_group(3).muted, isNull);
  });

  test('watching the others never runs on into a muted one', () {
    final groups = [
      _group(1, muted: false),
      _group(2, muted: false),
      _group(3, muted: true),
    ];
    final second = storyGroupsToOpen(groups, 1);
    expect(second.groups, groups.sublist(0, 2));
    expect(second.index, 1);
    final quiet = storyGroupsToOpen(groups, 2);
    expect(quiet.groups, [groups[2]]);
    expect(quiet.index, 0);
  });

  testWidgets('the row says muted and shows who a story is for', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => SignedInMember()),
          storyFeedProvider.overrideWith(
            (ref) => _Feed([
              _group(1, muted: false, audience: 'CLOSE_FRIENDS'),
              _group(2, muted: true),
            ]),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: StoryRailStrip(onOpenGroup: (_, __) {}, onCreate: () {}),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.bySemanticsLabel(RegExp('Person 1, for close friends, story')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp('Person 2, muted, story')),
      findsOneWidget,
    );
    expect(find.byType(StoryCloseMark), findsOneWidget);
    handle.dispose();
  });

  group('in the viewer', () {
    late _Feed feed;
    late List<String> asked;
    var refuses = false;

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> open(WidgetTester tester, List<StoryGroup> groups) async {
      asked = [];
      final api = ApiClient(
        client: MockClient((request) async {
          if (request.method != 'PUT') return http.Response('{}', 404);
          asked.add('${request.url.path.split('/api').last} ${request.body}');
          if (refuses) return http.Response('{"message":"No"}', 500);
          return http.Response(
            jsonEncode({
              'success': true,
              'muted': (jsonDecode(request.body) as Map)['muted'],
            }),
            200,
          );
        }),
      );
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
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('story-more')));
      await settle(tester);
    }

    testWidgets('muting moves the author to the end once it is kept', (
      tester,
    ) async {
      refuses = false;
      await open(tester, [
        _group(1, muted: false, audience: 'CLOSE_FRIENDS'),
        _group(2, muted: false),
      ]);
      expect(find.byKey(const ValueKey('story-close-words')), findsWidgets);
      await tester.tap(find.text("Mute Person 1's stories"));
      await settle(tester);
      expect(asked, ['/stories/from/1/mute {"muted":true}']);
      expect(feed.row, [(2, false), (1, true)]);
      expect(find.byType(StoryViewerScreen), findsNothing);
      expect(find.textContaining('are muted'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('a change that was not kept changes nothing', (tester) async {
      refuses = true;
      await open(tester, [_group(1, muted: true)]);
      await tester.tap(find.text("Unmute Person 1's stories"));
      await settle(tester);
      expect(feed.row, [(1, true)]);
      expect(find.byType(StoryViewerScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('a server that does not say offers no muting', (tester) async {
      await open(tester, [_group(1)]);
      expect(find.textContaining('Mute '), findsNothing);
      expect(find.byKey(const ValueKey('safety_report')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });
  });
}
