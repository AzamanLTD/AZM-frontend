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
