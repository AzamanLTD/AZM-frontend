import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/friend_service.dart';

/// The people a member keeps some stories for.
@immutable
class CloseFriends {
  const CloseFriends({required this.ids, this.forStories = false});

  final Set<int> ids;

  /// The server keeps a single story for them when asked to. An older one
  /// would show such a story to every friend, so the choice is not offered.
  final bool forStories;
}

final closeFriendsProvider =
    StateNotifierProvider.autoDispose<
      CloseFriendsNotifier,
      AsyncValue<CloseFriends>
    >((ref) => CloseFriendsNotifier(ref.watch(apiClientProvider))..load());

class CloseFriendsNotifier extends StateNotifier<AsyncValue<CloseFriends>> {
  CloseFriendsNotifier(this._api) : super(const AsyncValue.loading());

  final ApiClient _api;

  Future<void> load() async {
    state = const AsyncLoading<CloseFriends>().copyWithPrevious(state);
    try {
      final body = jsonDecode((await _api.get('/stories/close-friends')).body);
      final list = CloseFriends(
        ids: {
          for (final person in body['data'] as List)
            if (person case {'id': final num id}) id.toInt(),
        },
        forStories: body['forStories'] == true,
      );
      if (mounted) state = AsyncValue.data(list);
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
    }
  }

  /// Puts somebody on the list, or takes them off. The list changes only when
  /// the server confirmed; false when it did not.
  Future<bool> change(int friendId, {required bool on}) async {
    try {
      final res = on
          ? await _api.post('/stories/close-friends', {'friendId': friendId})
          : await _api.delete('/stories/close-friends/$friendId');
      final body = jsonDecode(res.body);
      if (body is! Map || body['success'] != true) return false;
    } catch (_) {
      return false;
    }
    final now = mounted ? state.valueOrNull : null;
    if (now != null) {
      state = AsyncValue.data(
        CloseFriends(
          ids: on
              ? {...now.ids, friendId}
              : now.ids.where((id) => id != friendId).toSet(),
          forStories: now.forStories,
        ),
      );
    }
    return true;
  }
}

/// A story can be kept for close friends here.
final storyAudienceOfferedProvider = Provider.autoDispose<bool>(
  (ref) => ref.watch(
    closeFriendsProvider.select((c) => c.valueOrNull?.forStories ?? false),
  ),
);

/// Everybody the member could choose from: all friends, by the server's order.
final friendsToChooseProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
      ref.watch(apiClientProvider);
      return [
        for (final row in await FriendService().getFriends(''))
          if (row case {
            'friend': final Map<String, dynamic> friend,
          } when friend['id'] is num)
            friend,
      ];
    });
