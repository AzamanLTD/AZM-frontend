import 'dart:async';
import 'dart:convert';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config.dart';
import '../services/api_client.dart';
import '../services/socket_service.dart';
import '../models/story_model.dart';
import '../screens/story_publish.dart';
import '../services/story_outbox.dart';
import 'auth_provider.dart';

/// Stories sent from this phone that the feed does not carry yet. It lives as
/// long as the app, so an upload goes on after its screen has closed.
///
/// It only reads the session and never watches it: signing out clears it from
/// inside [authProvider], which may not depend on itself.
final ChangeNotifierProvider<StoryOutbox> storyOutboxProvider =
    ChangeNotifierProvider(
      (ref) => StoryOutbox(
        account: () => ref.read(authProvider).user?.id ?? '',
        send: (upload, caption) =>
            publishStory(ref.read(apiClientProvider), upload, caption: caption),
        onPosted: () {
          if (ref.exists(storyFeedProvider)) {
            unawaited(ref.read(storyFeedProvider.notifier).load());
          }
        },
      ),
    );

/// What the story rows show: the feed, with the member's own unposted stories
/// in their own ring.
final storyGroupsProvider = Provider.autoDispose<List<StoryGroup>>((ref) {
  final groups = ref.watch(
    storyFeedProvider.select((f) => f.valueOrNull ?? const <StoryGroup>[]),
  );
  final outbox = ref.watch(storyOutboxProvider);
  ref.watch(authProvider.select((auth) => auth.user?.id));
  unawaited(outbox.openForSession());
  final pending = outbox.items;
  if (pending.isEmpty) return groups;
  final me = ref.watch(authProvider.select((auth) => auth.user));
  return storyGroupsWithPending(
    groups,
    pending,
    myId: int.tryParse(me?.id ?? '') ?? 0,
    myUsername: me?.username ?? '',
    myAvatarUrl: me?.profilePictureUrl,
  );
});

/// The ids of stories their authors delete while the app is open.
final storyDeletionsProvider = Provider<Stream<String>>(
  (ref) => ref.watch(socketServiceProvider).storyDeletions,
);

/// Share the same time source between the live rail and a viewer snapshot.
final storyExpiryClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

final storyFeedProvider =
    StateNotifierProvider.autoDispose<
      StoryFeedNotifier,
      AsyncValue<List<StoryGroup>>
    >((ref) {
      // Keep refresh data only within one account. An old viewer can still
      // hold its gateway until the next frame, before Riverpod disposes it.
      final account = ref.watch(authProvider.select((auth) => auth.user?.id));
      final session = ref.read(authProvider);
      final demo = AppConfig.demoMode;
      final feed = StoryFeedNotifier(
        client: ref.watch(apiClientProvider),
        now: ref.watch(storyExpiryClockProvider),
        currentSession: () =>
            session.user?.id == account && AppConfig.demoMode == demo,
        enabled: demo || (account != null && account.isNotEmpty),
      )..load();
      final deletions = ref.watch(storyDeletionsProvider).listen(feed.forget);
      ref.onDispose(deletions.cancel);
      final lifecycle = AppLifecycleListener(onResume: feed._resume);
      ref.onDispose(lifecycle.dispose);
      feed.addListener((state) {
        final groups = state.valueOrNull;
        if (groups == null) return;
        ref.read(storyOutboxProvider).settle([
          for (final group in groups)
            for (final story in group.stories) story.id,
        ]);
      }, fireImmediately: false);
      return feed;
    });

class StoryFeedNotifier extends StateNotifier<AsyncValue<List<StoryGroup>>> {
  StoryFeedNotifier({
    ApiClient? client,
    bool Function()? currentSession,
    DateTime Function()? now,
    bool enabled = true,
  }) : _client = client ?? apiClient,
       _currentSession = currentSession,
       _enabled = enabled,
       _now = now ?? DateTime.now,
       super(
         enabled
             ? const AsyncValue.loading()
             : const AsyncValue.data(<StoryGroup>[]),
       );

  final ApiClient _client;
  final bool Function()? _currentSession;
  final bool _enabled;
  final DateTime Function() _now;
  Timer? _expiry;
  bool get _current => mounted && (_currentSession?.call() ?? true);

  int _loads = 0;

  // Only reconcile acknowledgements that raced the current request. A
  // subsequent feed remains authoritative for visibility and membership.
  Set<String>? _viewsDuringLoad;

  /// Deleted while this feed was open. A feed asked for just before the
  /// deletion may still carry one, and must not bring it back.
  final Set<String> _gone = {};

  /// Stories already on screen stay there while newer ones are fetched, and
  /// when fetching them fails.
  Future<void> load() async {
    if (!_current || !_enabled) return;
    final turn = ++_loads;
    final views = _viewsDuringLoad = <String>{};
    bool current() => _current && turn == _loads;
    state = const AsyncLoading<List<StoryGroup>>().copyWithPrevious(state);
    try {
      final res = await _client.get('/stories/feed');
      if (!current()) return;
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final groups = (body['groups'] as List? ?? [])
          .map((g) => StoryGroup.fromJson(g as Map<String, dynamic>))
          .toList();
      if (current()) {
        state = AsyncValue.data(
          _visible([
            for (final group in groups)
              if (group.stories.any((s) => views.contains(s.id)))
                _regrouped(group, [
                  for (final s in group.stories)
                    views.contains(s.id) ? s.asSeen() : s,
                ])
              else
                group,
          ]),
        );
      }
    } catch (e, st) {
      if (!current()) return;
      final failure = AsyncError<List<StoryGroup>>(e, st);
      final refused =
          e is ApiException &&
          e is! SessionUnconfirmedException &&
          const {401, 403, 404, 410}.contains(e.statusCode);
      if (refused) _expiry?.cancel();
      state = refused ? failure : failure.copyWithPrevious(state);
    } finally {
      if (turn == _loads) _viewsDuringLoad = null;
    }
  }

  /// The server said this story is deleted: it leaves its ring, and a ring
  /// with nothing left leaves the row.
  void forget(String storyId) {
    if (!_current || !_gone.add(storyId)) return;
    _prune();
  }

  List<StoryGroup> _visible(List<StoryGroup> groups) {
    _expiry?.cancel();
    final now = _now();
    final remaining = [
      for (final group in groups) ?group.visibleAt(now, deleted: _gone),
    ];
    final delay = untilStoryExpiry(remaining, now);
    if (delay != null) _expiry = Timer(delay, _prune);
    return remaining;
  }

  void _resume() {
    // Check local deadlines even when the app resumes without a connection.
    if (_expiry != null) _prune();
  }

  void _prune() {
    if (!_current) return;
    final previous = state;
    final groups = previous.valueOrNull;
    if (groups == null) return;
    AsyncValue<List<StoryGroup>> visible = AsyncData(_visible(groups));
    if (previous.hasError) {
      visible = AsyncError<List<StoryGroup>>(
        previous.error!,
        previous.stackTrace!,
      ).copyWithPrevious(visible);
    }
    if (previous.isLoading) {
      visible = const AsyncLoading<List<StoryGroup>>().copyWithPrevious(
        visible,
      );
    }
    state = visible;
  }

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  static StoryGroup _regrouped(StoryGroup g, List<StoryItem> stories) =>
      g.copyWith(hasUnseen: stories.any((s) => !s.seen), stories: stories);

  /// The server keeps this author muted, or no longer: a muted one goes to the
  /// end of the row at once.
  void settleMuted(int authorId, {required bool muted}) {
    final groups = _current ? state.valueOrNull : null;
    final at = groups?.indexWhere((g) => g.authorId == authorId) ?? -1;
    if (at < 0) return;
    final changed = groups![at].copyWith(muted: muted);
    final others = [...groups]..removeAt(at);
    final quiet = others.indexWhere((g) => g.muted == true);
    others.insert(muted || quiet < 0 ? others.length : quiet, changed);
    state = AsyncValue.data(others);
  }

  Future<void> markViewed(String storyId) async {
    if (!_current || !_enabled) return;
    try {
      final response = await _client.post('/stories/$storyId/view', {});
      if (!_current || jsonDecode(response.body)['success'] != true) return;
    } catch (_) {
      // Keep the ring unseen when the view was not acknowledged.
      return;
    }
    _viewsDuringLoad?.add(storyId);
    state.whenData((groups) {
      state = AsyncValue.data(
        groups
            .map(
              (g) => _regrouped(g, [
                for (final s in g.stories) s.id == storyId ? s.asSeen() : s,
              ]),
            )
            .toList(),
      );
    });
  }

  Future<void> boost(String storyId, int amount) async {
    if (!_current || !_enabled) throw StateError('Story session ended.');
    final response = await _client.post('/stories/$storyId/boost', {
      'amount': amount,
    });
    if (!_current) throw StateError('Story session ended.');
    if (jsonDecode(response.body)['success'] != true) {
      throw StateError('The story boost was not confirmed.');
    }
    await load();
    if (!_current) throw StateError('Story session ended.');
  }
}
