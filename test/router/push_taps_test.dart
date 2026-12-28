// A tapped push opens its place, whenever it is tapped: before the splash has
// finished, from the background, while the app is open, and after a second
// sign-in. Runs on the app's own router, splash and shell.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/experience/launch/azaman_intro.dart';
import 'package:azaman/main.dart' show MainWrapper;
import 'package:azaman/providers/hologram_provider.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/router/app_router.dart';
import 'package:azaman/router/auth_guard.dart';
import 'package:azaman/router/push_taps.dart';
import 'package:azaman/router/route_depth.dart';
import 'package:azaman/screens/friends/friend_chat_gate.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/screens/friends/friends_hub_screen.dart';
import 'package:azaman/screens/group_chat/group_chat_screen.dart';
import 'package:azaman/screens/notification_hub_screen.dart';
import 'package:azaman/screens/splash_screen.dart';
import 'package:azaman/widgets/chat/people_sheet.dart';
import 'package:azaman/widgets/contextual_nav_band.dart';
import 'package:azaman/widgets/in_app_push_banner.dart';

import '../support/money_access_test_support.dart';

Future<void> _pumpApp(WidgetTester tester) async {
  AuthGuard.isAuthenticated = false;
  AppConfig.enableDemoMode();
  SharedPreferences.setMockInitialValues({
    'has_seen_flippable_card_hint': true,
  });
  await tester.binding.setSurfaceSize(const Size(400, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  // A fresh scope each time: the shell is rebuilt, as after a new sign-in.
  await tester.pumpWidget(const SizedBox());
  appRouter.go('/');
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        unreadCountProvider.overrideWith((ref) => 0),
        balanceDataProvider.overrideWith(
          (ref) => const BalanceData(availableBalance: 100),
        ),
        oracleRateProvider.overrideWith((ref) => 1.0),
        unlockedMoneyAccess(),
      ],
      child: MaterialApp.router(
        routerConfig: appRouter,
        builder: (_, child) => RouteDepthTrackerHost(
          tracker: routeDepthTracker,
          child: NavBandChrome(child: child!),
        ),
      ),
    ),
  );
  await tester.pump();
  expect(find.byType(SplashScreen), findsOneWidget);
}

Future<void> _finishSplash(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 2300));
  await tester.pump(AzamanIntro.total);
  await tester.pump(AzamanIntro.exit + const Duration(milliseconds: 20));
  await tester.pump(const Duration(milliseconds: 600));
  expect(find.byType(MainWrapper, skipOffstage: false), findsOneWidget);
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

Future<void> _back(WidgetTester tester) async {
  rootNavigatorKey.currentState!.pop();
  await _settle(tester);
}

const _friendPush = {
  'type': 'FRIEND_CHAT',
  'friendshipId': '101',
  'route': '/friends/chat/101',
};
const _groupPush = {
  'type': 'GROUP_CHAT',
  'groupId': 'group-1',
  'route': '/group/group-1',
};

void main() {
  setUp(resetLaunchPlayGuard);
  setUp(PushTaps.clearForTest);

  testWidgets(
    'owner activity taps go to one inbox after startup and in the foreground',
    (tester) async {
      await _pumpApp(tester);
      PushTaps.tapped(const {'type': 'OWNER_SIGNUP'});
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(NotificationHubScreen), findsNothing);
      await _finishSplash(tester);
      expect(find.byType(NotificationHubScreen), findsOneWidget);
      PushTaps.tapped(const {'type': 'OWNER_PURCHASE'});
      await _settle(tester);
      expect(
        find.byType(NotificationHubScreen, skipOffstage: false),
        findsOneWidget,
      );
    },
  );

  testWidgets('a tap that starts the app waits for the shell, then opens', (
    tester,
  ) async {
    await _pumpApp(tester);
    PushTaps.tapped(_groupPush);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(GroupChatScreen), findsNothing);
    expect(find.byType(SplashScreen), findsOneWidget);

    await _finishSplash(tester);
    expect(find.byType(GroupChatScreen), findsOneWidget);
    // Back lands on the app, not on a second chat or the splash.
    await _back(tester);
    expect(find.byType(GroupChatScreen), findsNothing);
    expect(find.byType(MainWrapper), findsOneWidget);
    expect(find.byType(SplashScreen), findsNothing);
  });

  testWidgets('with the app open, each push opens its own place, once', (
    tester,
  ) async {
    await _pumpApp(tester);
    await _finishSplash(tester);

    // A direct chat opens under the friend's real name.
    PushTaps.tapped(_friendPush);
    await _settle(tester);
    final chat = tester.widget<FriendChatScreen>(find.byType(FriendChatScreen));
    expect(chat.friendshipId, '101');
    expect(chat.friendUsername, isNot('Friend'));
    expect(chat.friendUsername, isNot('Unknown'));

    // The same chat is already in front: a second tap opens nothing more.
    PushTaps.tapped(_friendPush);
    await _settle(tester);
    expect(find.byType(FriendChatScreen, skipOffstage: false), findsOneWidget);

    // Another chat opens over it.
    PushTaps.tapped(_groupPush);
    await _settle(tester);
    expect(find.byType(GroupChatScreen), findsOneWidget);
    await _back(tester);
    await _back(tester);

    // An unknown push opens the notifications, once.
    PushTaps.tapped({'type': 'SOMETHING_NEW', 'route': '/admin/payouts'});
    await _settle(tester);
    expect(find.byType(NotificationHubScreen), findsOneWidget);
    PushTaps.tapped(const {});
    await _settle(tester);
    expect(
      find.byType(NotificationHubScreen, skipOffstage: false),
      findsOneWidget,
    );
    await _back(tester);

    // A friend request opens the people, with who is asking on top.
    PushTaps.tapped({
      'action': 'OPEN_FRIEND_REQUEST',
      'route': '/friends/requests',
      'friendshipId': '9',
    });
    await _settle(tester);
    expect(
      tester
          .widget<FriendsHubScreen>(find.byType(FriendsHubScreen).last)
          .showRequests,
      isTrue,
    );
    expect(find.byType(PeopleSheet), findsOneWidget);
    expect(find.text('Asking to connect'), findsOneWidget);
  });

  testWidgets('taps still open after the shell is rebuilt by a new sign-in', (
    tester,
  ) async {
    await _pumpApp(tester);
    await _finishSplash(tester);
    resetLaunchPlayGuard();
    await _pumpApp(tester);
    await _finishSplash(tester);
    PushTaps.tapped(_groupPush);
    await _settle(tester);
    expect(find.byType(GroupChatScreen), findsOneWidget);
  });

  testWidgets('a chat that is not in the list says so and can be tried again', (
    tester,
  ) async {
    await _pumpApp(tester);
    await _finishSplash(tester);
    PushTaps.tapped({'type': 'FRIEND_CHAT', 'friendshipId': 'gone'});
    await _settle(tester);
    expect(find.byType(FriendChatGate), findsOneWidget);
    expect(find.byType(FriendChatScreen), findsNothing);
    expect(find.textContaining('could not be opened'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('a banner shown from the root navigator can be tapped', (
    tester,
  ) async {
    await _pumpApp(tester);
    await _finishSplash(tester);
    InAppPushBanner.show(
      rootNavigatorKey.currentContext!,
      title: 'New group message',
      body: 'You have a new group message.',
      onTap: () => PushTaps.tapped(_groupPush),
    );
    await _settle(tester);
    await tester.tap(find.text('New group message'));
    await _settle(tester);
    expect(find.byType(GroupChatScreen), findsOneWidget);
  });
}
