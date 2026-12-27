// The chat list carries Home's two tones: the upper section (title, search,
// story row) on the mode's panel colour, the rows on the lower tone that
// follows the member's card colour. Changing the card changes the list.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/business_chats/business_unread.dart';
import 'package:azaman/providers/chat_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/friends/friends_hub_screen.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/notification_overlay.dart';

class _FakeFriends extends FriendProvider {
  _FakeFriends(super.ref) {
    isLoading = false;
    friends = [
      for (var i = 0; i < 3; i++)
        {
          'friendshipId': 'f$i',
          'unreadCount': i,
          'friend': {'id': 100 + i, 'username': 'friend$i'},
          'latestMessage': {
            'content': 'message $i',
            'createdAt': DateTime(2026, 10, 1, 9, i).toIso8601String(),
          },
        },
    ];
  }

  @override
  Future<void> refreshAll() async {}
  @override
  Future<void> fetchFriends() async {}
  @override
  Future<void> fetchUnreadCount() async {}
}

class _FakeFeed extends StoryFeedNotifier {
  _FakeFeed() {
    state = const AsyncValue.data([]);
  }
  @override
  Future<void> load() async {}
}

class _FakeGroups extends GroupListNotifier {
  @override
  Future<List<GroupSummary>> build() async => const [];
}

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  required AzamanTheme theme,
  required BalanceCardVariant variant,
}) async {
  SharedPreferences.setMockInitialValues({
    'azaman_theme': theme == AzamanTheme.dark ? 1 : 0,
    kBalanceCardVariantPrefKey: variant.storageValue,
  });
  final container = ProviderContainer(
    overrides: [
      friendProvider.overrideWith((ref) => _FakeFriends(ref)),
      storyFeedProvider.overrideWith((ref) => _FakeFeed()),
      groupListProvider.overrideWith(() => _FakeGroups()),
      businessUnreadProvider.overrideWith((ref) async => 4),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MediaQuery(
        data: MediaQueryData(size: Size(390, 844)),
        child: MaterialApp(home: FriendsHubScreen()),
      ),
    ),
  );
  // The theme loads its saved mode and card from storage.
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 500));
  return container;
}

/// The list's ground: painted behind the scroll view (with the chat
/// doodles), so the rows sit straight on it.
Color _lowerTone(WidgetTester tester) => tester
    .widget<ColoredBox>(find.byKey(const ValueKey('inbox_lower_ground')))
    .color;

Color _upperTone(WidgetTester tester) => tester
    .widget<ColoredBox>(find.byKey(const ValueKey('inbox_upper_tone')))
    .color;

void main() {
  for (final theme in [AzamanTheme.light, AzamanTheme.dark]) {
    final dark = theme == AzamanTheme.dark;
    testWidgets('${theme.name}: the list follows the card, the top the mode', (
      tester,
    ) async {
      final container = await _pump(
        tester,
        theme: theme,
        variant: BalanceCardVariant.blue,
      );
      expect(container.read(themeProvider).colors.isDark, dark);
      expect(_upperTone(tester), homePanelFill(dark));
      expect(_lowerTone(tester), homeLowerFill(dark, BalanceCardVariant.blue));

      // Choosing another card re-tones the list, not the top.
      await container
          .read(themeProvider)
          .setCardVariant(BalanceCardVariant.red);
      await tester.pump();
      expect(_lowerTone(tester), homeLowerFill(dark, BalanceCardVariant.red));
      expect(_upperTone(tester), homePanelFill(dark));
      expect(
        homeLowerFill(dark, BalanceCardVariant.red),
        isNot(homeLowerFill(dark, BalanceCardVariant.blue)),
      );

      // The rows use the ink Home uses on the lower tone.
      final name = tester.widget<Text>(find.text('friend0'));
      expect(
        name.style!.color,
        dark ? container.read(themeProvider).colors.textPrimary : kHomeLowerInk,
      );

      // No divider rules between rows.
      expect(find.byType(Divider), findsNothing);
    });
  }

  testWidgets('sliding down on the top draws the notification centre', (
    tester,
  ) async {
    await _pump(
      tester,
      theme: AzamanTheme.light,
      variant: BalanceCardVariant.blue,
    );
    final finger = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('inbox_title'))),
    );
    // The first move only says that it is a slide.
    await finger.moveBy(const Offset(0, 30));
    await finger.moveBy(const Offset(0, 20));
    await tester.pump();
    expect(find.byType(NotificationOverlay), findsOneWidget);
    // Let go after a short way: nothing stays behind.
    await finger.moveBy(const Offset(0, 10));
    await tester.pump(const Duration(milliseconds: 300));
    await finger.up();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byType(NotificationOverlay), findsNothing);
  });

  testWidgets('a tap on an empty part of the top opens nothing', (
    tester,
  ) async {
    await _pump(
      tester,
      theme: AzamanTheme.light,
      variant: BalanceCardVariant.blue,
    );
    await tester.tap(find.byKey(const ValueKey('inbox_title')));
    await tester.pump();
    expect(find.byType(NotificationOverlay), findsNothing);
  });

  testWidgets('answers of businesses are on their tab and in the total', (
    tester,
  ) async {
    final container = await _pump(
      tester,
      theme: AzamanTheme.light,
      variant: BalanceCardVariant.blue,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('channel-2')),
        matching: find.text('4'),
      ),
      findsOneWidget,
    );
    // 0 + 1 + 2 from people, 4 from businesses.
    final total = container.listen(totalUnreadChatCountProvider, (_, _) {});
    await tester.pump();
    await tester.pump();
    expect(total.read().value, 7);
    // A chat that was read leaves the total at once.
    container.read(friendProvider).chatRead('f2');
    await tester.pump();
    await tester.pump();
    expect(total.read().value, 5);
  });

  test('a muted or put away chat is not in the total', () {
    expect(
      unreadAmong([
        {'unreadCount': 2},
        {'unreadCount': '3'},
        {'unreadCount': 5, 'muted': true},
        {'unreadCount': 7, 'archived': true},
        {'unreadCount': null},
      ]),
      5,
    );
  });
}
