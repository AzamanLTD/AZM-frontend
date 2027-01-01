// The chat list's first load shows the Rive loader, with the original spinner
// as its fallback while the file is not playing.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/screens/friends/friends_hub_screen.dart';
import 'package:azaman/widgets/rive/az_rive_loaders.dart';

class _LoadingFriends extends FriendProvider {
  _LoadingFriends(super.ref) {
    isLoading = true;
    friends = [];
  }

  @override
  List<Map<String, dynamic>> get offlineFriends => saved;
  List<Map<String, dynamic>> saved = const [];

  @override
  Future<void> refreshAll() async {}
  @override
  Future<void> fetchFriends() async {}
  @override
  Future<void> fetchUnreadCount() async {}
}

class _Feed extends StoryFeedNotifier {
  _Feed() {
    state = const AsyncValue.data([]);
  }
  @override
  Future<void> load() async {}
}

class _NeverGroups extends GroupListNotifier {
  @override
  Future<List<GroupSummary>> build() => Completer<List<GroupSummary>>().future;
}

void main() {
  testWidgets('saved groups can open without live members or swipe actions', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          friendProvider.overrideWith((ref) => _LoadingFriends(ref)),
          storyFeedProvider.overrideWith((ref) => _Feed()),
          groupListProvider.overrideWith(() => _NeverGroups()),
          offlineGroupsProvider.overrideWith(
            (ref) async => [
              (
                thread: 'g1',
                membership: 'member',
                name: 'Book club',
                archived: false,
                muted: false,
                updatedAt: DateTime.utc(2026),
              ),
            ],
          ),
        ],
        child: const MaterialApp(home: FriendsHubScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      find.byKey(const ValueKey('inbox_offline_group_g1')),
      findsOneWidget,
    );
    expect(find.text('Book club'), findsOneWidget);
    expect(find.byKey(const ValueKey('inbox_swipe_group_g1')), findsNothing);
    expect(find.byType(AzRiveLoader), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stored texts appear before either network list has loaded', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          friendProvider.overrideWith(
            (ref) => _LoadingFriends(ref)
              ..saved = [
                {'friendshipId': 'f1', 'friendId': 2, 'friendUsername': 'Ama'},
              ],
          ),
          storyFeedProvider.overrideWith((ref) => _Feed()),
          groupListProvider.overrideWith(() => _NeverGroups()),
        ],
        child: const MaterialApp(home: FriendsHubScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      find.byKey(const ValueKey('inbox_offline_friend_f1')),
      findsOneWidget,
    );
    expect(find.byType(AzRiveLoader), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the first load shows the loader and keeps its spinner fallback',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            friendProvider.overrideWith((ref) => _LoadingFriends(ref)),
            storyFeedProvider.overrideWith((ref) => _Feed()),
            groupListProvider.overrideWith(() => _NeverGroups()),
          ],
          child: const MaterialApp(home: FriendsHubScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(AzRiveLoader), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
