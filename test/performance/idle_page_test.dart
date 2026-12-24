// A page nobody is touching must not keep the phone drawing. Every frame
// draws the whole visible page again, however small the thing that moved, so
// one endless animation costs as much as scrolling without stopping.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/screens/friends/friends_hub_screen.dart';
import 'package:azaman/screens/home_screen.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/home/az_typewriter_heading.dart';
import 'package:azaman/widgets/seat_selector/transit_hold_ring.dart';

const _frame = Duration(microseconds: 16667);

/// Opens [page] in demo mode and lets its opening motion finish.
Future<ProviderContainer> _settle(WidgetTester tester, Widget page) async {
  SharedPreferences.setMockInitialValues({});
  AppConfig.enableDemoMode();
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer();
  container
      .read(authProvider)
      .setUser(
        User(
          id: DemoSeedData.demoUserId,
          username: DemoSeedData.demoUsername,
          email: 'demo@example.com',
          token: DemoSeedData.demoToken,
          role: 'USER',
          azmBalance: 1,
          availableBalance: 1,
        ),
      );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: container.read(themeProvider).themeData,
        home: page,
      ),
    ),
  );
  for (var i = 0; i < 150; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return container;
}

/// Takes the page away and lets what it left behind run out.
Future<void> _leave(WidgetTester tester, ProviderContainer container) async {
  tester.takeException();
  await tester.pumpWidget(const SizedBox());
  container.dispose();
  await tester.pump(const Duration(seconds: 30));
}

/// How many frames of the next [span] were asked for, or drew anything.
/// [expected] may excuse one: it is asked after each such frame.
Future<int> _framesIn(
  WidgetTester tester,
  Duration span, {
  bool Function()? expected,
}) async {
  var drawn = 0;
  var paints = 0;
  debugOnProfilePaint = (_) => paints++;
  try {
    for (var t = Duration.zero; t < span; t += _frame) {
      paints = 0;
      final asked = tester.binding.hasScheduledFrame;
      await tester.pump(_frame);
      final excused = expected?.call() ?? false;
      if ((asked || paints > 0) && !excused) drawn++;
    }
  } finally {
    debugOnProfilePaint = null;
  }
  return drawn;
}

void main() {
  testWidgets('Home draws nothing between the letters of its heading', (
    tester,
  ) async {
    final container = await _settle(
      tester,
      const Scaffold(body: AzamanHomePage()),
    );
    String heading() => tester
        .widgetList<RichText>(
          find.descendant(
            of: find.byType(AzTypewriterHeading),
            matching: find.byType(RichText),
          ),
        )
        .map((t) => '${t.text.toPlainText()} ${t.text.style?.fontSize}')
        .join('|');
    var shown = heading();
    var letters = 0;
    final frames = await _framesIn(
      tester,
      const Duration(seconds: 30),
      expected: () {
        final now = heading();
        if (now == shown) return false;
        shown = now;
        letters++;
        return true;
      },
    );
    expect(frames, 0);
    // The heading types a few short lines in that time, one frame a letter.
    expect(letters, lessThan(200));
    await _leave(tester, container);
  });

  final quiet = <String, Widget>{
    'Marketplace': const Scaffold(
      body: MarketplaceHomeScreen(categoriesInNavigation: true),
    ),
    'The chat list': const FriendsHubScreen(),
    'An open chat': const FriendChatScreen(
      friendshipId: 'demo-friendship-2',
      friendUsername: 'Bella',
      friendId: 2,
    ),
    'A person who is online': const Scaffold(
      body: ChatAvatar(
        name: 'Bella',
        size: 40,
        showOnlineDot: true,
        isOnline: true,
      ),
    ),
  };
  quiet.forEach((name, page) {
    testWidgets('$name draws nothing while nobody touches it', (tester) async {
      final container = await _settle(tester, page);
      expect(await _framesIn(tester, const Duration(seconds: 10)), 0);
      await _leave(tester, container);
    });
  });

  testWidgets('The online dot still breathes when somebody appears', (
    tester,
  ) async {
    Widget dot({required bool online}) => MaterialApp(
      home: ChatAvatar(
        name: 'Bella',
        size: 40,
        showOnlineDot: true,
        isOnline: online,
      ),
    );
    await tester.pumpWidget(dot(online: false));
    await tester.pump(_frame);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(dot(online: true));
    await tester.pump(_frame);
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('A countdown asks for one frame a second, and none when its '
      'page is covered', (tester) async {
    final start = DateTime(2026, 12, 24, 12);
    var now = start;
    Widget page({required bool shown}) => MaterialApp(
      home: TickerMode(
        enabled: shown,
        child: TransitHoldRing(
          expiresAt: start.add(const Duration(minutes: 10)),
          clock: () => now,
          accentColor: Colors.green,
          warningColor: Colors.orange,
          dangerColor: Colors.red,
          trackColor: Colors.grey,
        ),
      ),
    );
    Future<int> tenSeconds() => _framesIn(
      tester,
      const Duration(seconds: 10),
      expected: () {
        now = now.add(_frame);
        return false;
      },
    );
    await tester.pumpWidget(page(shown: true));
    await tester.pump(const Duration(seconds: 1));
    expect(await tenSeconds(), inInclusiveRange(9, 11));
    await tester.pumpWidget(page(shown: false));
    await tester.pump(_frame);
    expect(await tenSeconds(), 0);
  });
}
