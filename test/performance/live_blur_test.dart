// A live blur reads back everything drawn behind it, blurs it and draws it
// again, on every frame. A page affords one, and none on anything that
// scrolls: that one would move, so it could never be reused.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/main.dart' show MainWrapper;
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/widgets/contextual_nav_band.dart';

/// Every blur being drawn now. Hidden tabs are kept but not drawn, so this
/// walks what paints, not every element.
List<RenderBackdropFilter> _liveBlurs(WidgetTester tester) {
  final found = <RenderBackdropFilter>[];
  void visit(RenderObject node) {
    if (node is RenderBackdropFilter) found.add(node);
    node.visitChildrenForSemantics(visit);
  }

  visit(tester.binding.rootElement!.findRenderObject()!);
  return found;
}

/// Panes that share a key share one blur; a pane without one has its own.
int _cost(List<RenderBackdropFilter> blurs) =>
    {for (final blur in blurs) blur.backdropKey ?? blur}.length;

bool _scrolls(RenderObject blur) {
  for (RenderObject? up = blur.parent; up != null; up = up.parent) {
    if (up is RenderAbstractViewport) return true;
  }
  return false;
}

Future<ProviderContainer> _open(WidgetTester tester, Widget page) async {
  SharedPreferences.setMockInitialValues({
    'has_seen_flippable_card_hint': true,
  });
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
  await _rest(tester);
  return container;
}

Future<void> _rest(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _leave(WidgetTester tester, ProviderContainer container) async {
  tester.takeException();
  await tester.pumpWidget(const SizedBox());
  container.dispose();
  await tester.pump(const Duration(seconds: 30));
}

void _check(WidgetTester tester, String page) {
  final blurs = _liveBlurs(tester);
  expect(_cost(blurs), 1, reason: '$page: ${blurs.length} panes');
  expect(blurs.where(_scrolls), isEmpty, reason: '$page scrolls a blur');
}

void main() {
  testWidgets('each main page has one live blur, and none that scrolls', (
    tester,
  ) async {
    final container = await _open(tester, const MainWrapper());
    _check(tester, 'Home');
    appShellBus.requestTab(1);
    await _rest(tester);
    _check(tester, 'Chat');
    appShellBus.requestTab(2);
    await _rest(tester);
    _check(tester, 'Marketplace');
    await _leave(tester, container);
  });

  testWidgets('an open chat has one live blur, and none that scrolls', (
    tester,
  ) async {
    final container = await _open(
      tester,
      const FriendChatScreen(
        friendshipId: 'demo-friendship-2',
        friendUsername: 'Bella',
        friendId: 2,
      ),
    );
    _check(tester, 'Chat');
    await _leave(tester, container);
  });
}
