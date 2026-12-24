import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/api_client.dart';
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

final storyFeedProvider =
    StateNotifierProvider.autoDispose<
      StoryFeedNotifier,
      AsyncValue<List<StoryGroup>>
    >((ref) {
      final feed = StoryFeedNotifier()..load();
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
  StoryFeedNotifier() : super(const AsyncValue.loading());

  int _loads = 0;

  /// Stories already on screen stay there while newer ones are fetched, and
  /// when fetching them fails.
  Future<void> load() async {
    final turn = ++_loads;
    bool current() => mounted && turn == _loads;
    state = const AsyncLoading<List<StoryGroup>>().copyWithPrevious(state);
    try {
      final res = await apiClient.get('/stories/feed');
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final groups = (body['groups'] as List? ?? [])
          .map((g) => StoryGroup.fromJson(g as Map<String, dynamic>))
          .toList();
      if (current()) state = AsyncValue.data(groups);
    } catch (e, st) {
      if (!current()) return;
      state = AsyncError<List<StoryGroup>>(e, st).copyWithPrevious(state);
    }
  }

  Future<void> markViewed(String storyId) async {
    try {
      await apiClient.post('/stories/$storyId/view', {});
    } catch (_) {}
    // Optimistically flip local seen-state so the ring updates immediately.
    state.whenData((groups) {
      state = AsyncValue.data(
        groups
            .map(
              (g) => StoryGroup(
                authorId: g.authorId,
                authorUsername: g.authorUsername,
                authorAvatarUrl: g.authorAvatarUrl,
                isBoosted: g.isBoosted,
                hasUnseen: g.stories.any((s) => s.id != storyId && !s.seen),
                stories: g.stories
                    .map(
                      (s) => s.id == storyId
                          ? StoryItem(
                              id: s.id,
                              mediaUrl: s.mediaUrl,
                              mediaType: s.mediaType,
                              caption: s.caption,
                              linkedBizId: s.linkedBizId,
                              durationSeconds: s.durationSeconds,
                              boosted: s.boosted,
                              seen: true,
                              createdAt: s.createdAt,
                              durationSecondsProvided:
                                  s.durationSecondsProvided,
                            )
                          : s,
                    )
                    .toList(),
              ),
            )
            .toList(),
      );
    });
  }

  Future<void> boost(String storyId, int amount) async {
    await apiClient.post('/stories/$storyId/boost', {'amount': amount});
    await load();
  }
}
