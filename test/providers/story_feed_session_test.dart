import 'dart:async';
import 'dart:convert';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/services/api_client.dart';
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

  StoryFeedNotifier feed() => container.read(storyFeedProvider.notifier);
  String visible() =>
      container.read(storyFeedProvider).requireValue.single.stories.single.id;

  setUp(() {
    account = _Account()..switchTo('1');
    api = _FeedApi();
    deleted = StreamController<String>.broadcast(sync: true);
    container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) => account),
        apiClientProvider.overrideWithValue(api),
        storyDeletionsProvider.overrideWithValue(deleted.stream),
      ],
    );
    final held = container.listen(storyFeedProvider, (_, _) {});
    addTearDown(deleted.close);
    addTearDown(container.dispose);
    addTearDown(held.close);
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
