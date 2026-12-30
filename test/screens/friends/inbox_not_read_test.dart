// A chat list that could not be read says so, and mute and archive are said
// only once the server has taken them.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/screens/friends/friends_hub_screen.dart';

class _Friends extends FriendProvider {
  _Friends(super.ref, {required bool failed}) {
    friendsFailed = failed;
  }
  int asked = 0;

  @override
  Future<void> refreshAll() async => asked++;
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

class _Groups extends GroupListNotifier {
  @override
  Future<List<GroupSummary>> build() async => const [];
}

void main() {
  late _Friends friends;
  Future<void> open(WidgetTester tester, {required bool failed}) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          friendProvider.overrideWith(
            (ref) => friends = _Friends(ref, failed: failed),
          ),
          storyFeedProvider.overrideWith((ref) => _Feed()),
          groupListProvider.overrideWith(_Groups.new),
        ],
        child: const MaterialApp(home: FriendsHubScreen()),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('a failed read is not an empty inbox, and can be tried again', (
    tester,
  ) async {
    await open(tester, failed: true);
    expect(find.text('Your chats could not be read'), findsOneWidget);
    expect(find.text('Your inbox is empty'), findsNothing);
    final before = friends.asked;
    await tester.ensureVisible(find.text('Try again'));
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(friends.asked, before + 1);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('an inbox notice cannot cover the next conversation', (
    tester,
  ) async {
    await open(tester, failed: false);
    final inbox = tester.element(find.byType(Scaffold).first);
    ScaffoldMessenger.of(inbox).showSnackBar(
      SnackBar(
        content: const Text('Chat archived'),
        action: SnackBarAction(label: 'Undo', onPressed: () {}),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Undo'), findsOneWidget);
    Navigator.of(inbox).push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Open chat')),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.text('Open chat'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('nobody yet says so', (tester) async {
    await open(tester, failed: false);
    expect(find.text('Your inbox is empty'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
