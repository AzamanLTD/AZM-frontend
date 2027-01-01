import 'dart:async';
import 'dart:convert';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _Account extends AuthProvider {
  @override
  User? user;

  void switchTo(String? id) {
    user = id == null
        ? null
        : User.fromJson({
            'id': id,
            'username': 'person$id',
            'token': 'test',
            'role': 'USER',
          });
    notifyListeners();
  }
}

class _FeedApi extends ApiClient {
  final reads = <Completer<http.Response>>[];
  final writes = <String, Completer<http.Response>>{};

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) {
    expect(endpoint, '/stories/feed');
    final response = Completer<http.Response>();
    reads.add(response);
    return response.future;
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) {
    final response = Completer<http.Response>();
    writes[endpoint] = response;
    return response.future;
  }

  Future<void> answer(String id) async {
    reads.last.complete(
      http.Response(
        jsonEncode({
          'groups': [
            {
              'authorId': 34,
              'hasUnseen': true,
              'stories': [
                {'id': id, 'mediaUrl': 'photo.jpg'},
              ],
            },
          ],
        }),
        200,
      ),
    );
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Account account;
  late _FeedApi api;
  late ProviderContainer container;
  late StreamController<String> deleted;
  late DateTime wallTime;

  StoryFeedNotifier feed() => container.read(storyFeedProvider.notifier);
  String visible() =>
      container.read(storyFeedProvider).requireValue.single.stories.single.id;

  setUp(() {
    wallTime = DateTime.utc(2027, 1, 1);
    account = _Account()..switchTo('1');
    api = _FeedApi();
    deleted = StreamController<String>.broadcast(sync: true);
    container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) => account),
        apiClientProvider.overrideWithValue(api),
        storyDeletionsProvider.overrideWithValue(deleted.stream),
        storyExpiryClockProvider.overrideWithValue(() => wallTime),
      ],
    );
    final held = container.listen(storyFeedProvider, (_, _) {});
    addTearDown(deleted.close);
    addTearDown(container.dispose);
    addTearDown(held.close);
  });

  test('resume prunes the story rail without fetching again', () async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    api.reads.single.complete(
      http.Response(
        jsonEncode({
          'groups': [
            {
              'authorId': 34,
              'stories': [
                {
                  'id': 'first',
                  'expiresAt': wallTime
                      .add(const Duration(hours: 1))
                      .toIso8601String(),
                },
                {
                  'id': 'second',
                  'expiresAt': wallTime
                      .add(const Duration(hours: 3))
                      .toIso8601String(),
                },
              ],
            },
          ],
        }),
        200,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(
      container.read(storyFeedProvider).requireValue.single.stories,
      hasLength(2),
    );
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    wallTime = wallTime.add(const Duration(hours: 2));
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(visible(), 'second');
    expect(api.reads, hasLength(1));
  });

  testWidgets('deadlines survive slow refreshes and offline failures', (
    tester,
  ) async {
    final client = _FeedApi();
    final clock = tester.binding.clock;
    final now = clock.now().toUtc();
    final notifier = StoryFeedNotifier(client: client, now: clock.now);
    addTearDown(notifier.dispose);
    String end(int seconds) =>
        now.add(Duration(seconds: seconds)).toIso8601String();
    final snapshot = http.Response(
      jsonEncode({
        'groups': [
          {
            'authorId': 34,
            'isBoosted': true,
            'muted': true,
            'hasUnseen': true,
            'stories': [
              {'id': 'expired', 'expiresAt': end(0)},
              {'id': 'normal', 'expiresAt': end(1), 'seen': true},
              {'id': 'promoted', 'expiresAt': end(2), 'boosted': true},
              {
                'id': 'concert',
                'eventEndsAt': end(3),
                'createdAt': end(-90000),
                'seen': true,
              },
            ],
          },
        ],
      }),
      200,
    );
    List<String> ids() => [
      for (final group in notifier.state.valueOrNull!)
        for (final story in group.stories) story.id,
    ];
    final initial = notifier.load();
    client.reads.last.complete(snapshot);
    await initial;
    expect(ids(), ['normal', 'promoted', 'concert']);
    final slow = notifier.load();
    await tester.pump(const Duration(seconds: 1));
    expect(notifier.state.isLoading, isTrue);
    expect(ids(), ['promoted', 'concert']);
    client.reads.last.complete(snapshot);
    await slow;
    expect(ids(), ['promoted', 'concert']);

    final offline = notifier.load();
    client.reads.last.completeError(
      ApiException(message: 'offline', statusCode: 503),
    );
    await offline;
    await tester.pump(const Duration(seconds: 1));
    expect(ids(), ['concert']);
    final group = notifier.state.valueOrNull!.single;
    expect(group.isBoosted, isFalse);
    expect(group.hasUnseen, isFalse);
    expect(group.muted, isTrue);
    await tester.pump(const Duration(seconds: 1));
    expect(ids(), isEmpty);
    expect(notifier.state.hasError, isTrue);
    expect(client.reads, hasLength(3));
  });

  testWidgets('marking seen keeps the deadline and legacy posts survive', (
    tester,
  ) async {
    final client = _FeedApi();
    final clock = tester.binding.clock;
    final notifier = StoryFeedNotifier(client: client, now: clock.now);
    final end = clock.now().toUtc().add(const Duration(seconds: 1));
    final initial = notifier.load();
    client.reads.last.complete(
      http.Response(
        jsonEncode({
          'groups': [
            {
              'authorId': 35,
              'stories': [
                {'id': 'viewed', 'expiresAt': end.toIso8601String()},
                {'id': 'old', 'createdAt': '2000-01-01T00:00:00Z'},
                {'id': 'unknown', 'expiresAt': 'invalid'},
                {'id': 'ambiguous', 'expiresAt': '2001-01-01'},
                {'id': 'promo', 'boosted': true},
              ],
            },
          ],
        }),
        200,
      ),
    );
    await initial;
    final viewed = notifier.markViewed('viewed');
    client.writes.values.single.complete(
      http.Response('{"success":true}', 200),
    );
    await viewed;
    expect(notifier.state.requireValue.single.stories.first.seen, isTrue);
    await tester.pump(const Duration(seconds: 1));
    expect(notifier.state.requireValue.single.stories.map((s) => s.id), [
      'old',
      'unknown',
      'ambiguous',
      'promo',
    ]);
    notifier.dispose();
  });

  test('a stale refresh cannot publish a previous account’s stories', () async {
    await api.answer('old');
    final previous = feed();
    final refreshing = previous.load();
    final stale = api.reads.last;
    expect(visible(), 'old');
    account.switchTo('1');
    expect(feed(), same(previous));
    account.switchTo('2');
    expect(feed(), isNot(same(previous)));
    expect(container.read(storyFeedProvider).valueOrNull, isNull);
    await api.answer('new');
    stale.complete(http.Response('{"groups":[]}', 200));
    await refreshing;
    expect(visible(), 'new');
  });

  test(
    'logout empties the feed and stale actions cannot use the next session',
    () async {
      await api.answer('old');
      final previous = feed();
      account.switchTo(null);
      expect(container.read(storyFeedProvider).requireValue, isEmpty);
      await feed().load();
      expect(api.reads, hasLength(1));
      account.switchTo('2');
      expect(feed(), isNot(same(previous)));
      await api.answer('new');
      await previous.load();
      await previous.markViewed('old');
      await expectLater(previous.boost('old', 1), throwsStateError);
      expect(api.reads, hasLength(2));
      expect(api.writes, isEmpty);
      expect(visible(), 'new');
    },
  );

  test(
    'delayed views and boosts never update or reread the new feed',
    () async {
      await api.answer('shared');
      final viewing = feed().markViewed('shared');
      final boosting = feed().boost('shared', 3);
      account.switchTo('2');
      expect(container.read(storyFeedProvider).isLoading, isTrue);
      await api.answer('shared');
      final refused = expectLater(boosting, throwsStateError);
      for (final reply in api.writes.values) {
        reply.complete(http.Response('{"success":true}', 200));
      }
      await viewing;
      await refused;
      expect(api.reads, hasLength(2));
      expect(
        container.read(storyFeedProvider).requireValue.single.hasUnseen,
        isTrue,
      );
    },
  );

  test(
    'deletion memory is local to an account but live deletes still arrive',
    () async {
      await api.answer('shared');
      final previous = feed();
      deleted.add('shared');
      expect(container.read(storyFeedProvider).requireValue, isEmpty);
      account.switchTo('2');
      expect(feed(), isNot(same(previous)));
      await api.answer('shared');
      previous.forget('shared');
      previous.settleMuted(34, muted: true);
      expect(visible(), 'shared');
      expect(
        container.read(storyFeedProvider).requireValue.single.muted,
        isNot(true),
      );
      deleted.add('shared');
      expect(container.read(storyFeedProvider).requireValue, isEmpty);
    },
  );

  test('an acknowledgement is required before the ring becomes seen', () async {
    await api.answer('shared');
    for (final ok in [false, true]) {
      final viewing = feed().markViewed('shared');
      api.writes['/stories/shared/view']!.complete(
        http.Response(jsonEncode({'success': ok}), 200),
      );
      await viewing;
      expect(
        container.read(storyFeedProvider).requireValue.single.hasUnseen,
        !ok,
      );
    }
  });

  test(
    'a late feed keeps confirmed views without restoring removed stories',
    () async {
      await api.answer('shared');
      for (final id in ['shared', 'replacement']) {
        final refreshing = feed().load();
        final viewing = feed().markViewed('shared');
        api.writes['/stories/shared/view']!.complete(
          http.Response(jsonEncode({'success': true}), 200),
        );
        await viewing;
        await api.answer(id);
        await refreshing;
        final group = container.read(storyFeedProvider).requireValue.single;
        expect(group.stories.single.id, id);
        expect(group.hasUnseen, id != 'shared');
        expect(group.stories.single.seen, id == 'shared');
      }
    },
  );

  test('a refusal withdraws the feed even through a later outage', () async {
    await api.answer('sensitive');
    for (final code in [503, 403, 503]) {
      final loading = feed().load();
      api.reads.last.completeError(
        ApiException(message: 'unavailable', statusCode: code),
      );
      await loading;
      final result = container.read(storyFeedProvider);
      expect(result.hasError, isTrue);
      if (code == 403 || api.reads.length > 3) {
        expect(result.valueOrNull, isNull);
      } else {
        expect(result.valueOrNull?.single.stories.single.id, 'sensitive');
      }
    }
  });
}
