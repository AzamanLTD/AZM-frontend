// =============================================================================
// Shell tab switch: the tapped tab is on screen at once, and Home never
// paints in between.
//
// Owner report: "there is a bit of a delay when navigating, and it sort of
// displays the home screen a bit before it switches to the tab you actually
// want to go to."
//
// Cause: the shell faded EVERY mounted page that was not selected out from
// full opacity on every switch, and faded the tapped page in from nothing
// over 350ms. Home is mounted from launch, so it painted through every switch
// (Chat → Marketplace included) while the tapped page was still invisible.
//
// These tests pump the real MainWrapper frame by frame through a switch and
// check what is actually painted on each frame.
// =============================================================================

import 'dart:io';
import 'package:azaman/config.dart';
import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'dart:typed_data' show ByteData, Uint8List;

import 'package:flutter/material.dart';
import 'package:azaman/widgets/settings/az_reveal_drawer.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/main.dart' show MainWrapper;
import 'package:azaman/providers/auth_provider.dart' as auth_pkg;
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/hologram_provider.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/screens/friends/friends_hub_screen.dart';
import 'package:azaman/screens/home_screen.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/widgets/premium_bottom_nav.dart';

import '../support/money_access_test_support.dart';

bool _fontsLoaded = false;

Future<void> _loadFonts() async {
  if (_fontsLoaded) return;
  final bytes = await File('assets/fonts/Inter-Variable.ttf').readAsBytes();
  final loader = FontLoader('Inter')
    ..addFont(
      Future<ByteData>.value(ByteData.view(Uint8List.fromList(bytes).buffer)),
    );
  await loader.load();
  _fontsLoaded = true;
}

class _InertSearchNotifier extends BusinessSearchNotifier {
  _InertSearchNotifier() : super(BusinessService());

  @override
  Future<void> search(
    String query, {
    String? category,
    bool? verified,
    String? subcategory,
  }) async {}
}

Future<void> _pumpShell(
  WidgetTester tester, {
  bool reduceMotion = false,
  ValueNotifier<bool>? motionSetting,
}) async {
  SharedPreferences.setMockInitialValues({
    'has_seen_flippable_card_hint': true,
  });
  await tester.runAsync(_loadFonts);
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  final container = ProviderContainer(
    overrides: [
      auth_pkg.authProvider.overrideWith((ref) => auth_pkg.AuthProvider()),
      unlockedMoneyAccess(),
      unreadCountProvider.overrideWith((ref) => 0),
      balanceDataProvider.overrideWith(
        (ref) => const BalanceData(availableBalance: 100),
      ),
      oracleRateProvider.overrideWith((ref) => 1.0),
      businessSearchProvider.overrideWith((ref) => _InertSearchNotifier()),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: ValueListenableBuilder<bool>(
          valueListenable:
              motionSetting ?? AlwaysStoppedAnimation(reduceMotion),
          builder: (_, reduced, child) => MediaQuery(
            data: MediaQueryData(
              size: const Size(390, 844),
              disableAnimations: reduced,
            ),
            child: ToneTideHost(enabled: !reduced, child: child!),
          ),
          child: const MainWrapper(),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 600));
}

void _select(WidgetTester tester, int index) {
  tester
      .widget<PremiumBottomNav>(find.byType(PremiumBottomNav))
      .onItemSelected
      .call(index);
}

/// How much of the page [type] reaches the screen this frame: 0 when it is
/// offstage or under a fully transparent layer, otherwise the product of the
/// opacities above it (1 = fully painted). Unmounted counts as 0.
double _paintedOpacity(WidgetTester tester, Type type) {
  final finder = find.byType(type, skipOffstage: false);
  if (finder.evaluate().isEmpty) return 0;
  RenderObject? node = tester.renderObject(finder);
  var opacity = 1.0;
  while (node != null) {
    if (node is RenderOffstage && node.offstage) return 0;
    if (node is RenderOpacity) opacity *= node.opacity;
    if (node is RenderAnimatedOpacity) opacity *= node.opacity.value;
    node = node.parent;
  }
  return opacity;
}

/// Pumps a switch to [index] one 16ms frame at a time for [frames] frames
/// and records Home's painted opacity on every frame, plus the target's
/// painted opacity on the FIRST frame.
Future<({List<double> home, double targetFirst})> _switchFrameByFrame(
  WidgetTester tester,
  int index,
  Type target, {
  int frames = 30,
}) async {
  _select(tester, index);
  final home = <double>[];
  double? targetFirst;
  for (var f = 0; f < frames; f++) {
    await tester.pump(const Duration(milliseconds: 16));
    home.add(_paintedOpacity(tester, AzamanHomePage));
    targetFirst ??= _paintedOpacity(tester, target);
  }
  return (home: home, targetFirst: targetFirst!);
}

void main() {
  testWidgets(
    'opening empty Chat keeps Find Friends above the navigation band',
    (tester) async {
      await _pumpShell(tester);
      _select(tester, 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1100));
      final button = find.byKey(const ValueKey('inbox-find-friends'));
      expect(button, findsOneWidget);
      final rect = tester.getRect(button);
      expect(rect.height, greaterThanOrEqualTo(48));
      expect(
        rect.bottom,
        lessThanOrEqualTo(tester.getTopLeft(find.byType(PremiumBottomNav)).dy),
      );
      expect(find.text('Find Friends').hitTestable(), findsOneWidget);
    },
  );

  testWidgets('Marketplace menu opens Shop from the shell', (tester) async {
    AppConfig.enableDemoMode();
    addTearDown(AppConfig.clearDemoModeOverrideForTest);
    await _pumpShell(tester);
    _select(tester, 2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.tap(find.byKey(const ValueKey('marketplace-nav-pill')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Shop').last);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    expect(find.bySemanticsLabel('My sizes'), findsOneWidget);
    expect(find.byKey(const ValueKey('marketplace-mix-entry')), findsNothing);
    Navigator.of(tester.element(find.bySemanticsLabel('My sizes'))).pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Return to Shop'), findsOneWidget);
    await tester.tap(find.byTooltip('Forget last category'));
    await tester.pump();
    expect(find.text('Return to Shop'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('Home avatar opens the same drawer as the right-edge swipe', (
    tester,
  ) async {
    await _pumpShell(tester);
    final controller = tester
        .widget<AzRevealDrawer>(find.byType(AzRevealDrawer))
        .controller;
    expect(controller.isOpen, isFalse);
    await tester.tap(
      find.byWidgetPredicate((w) => w is Hero && w.tag == 'profile-avatar'),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 650));
    expect(controller.isOpen, isTrue);
    controller.close();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 650));
    expect(controller.isOpen, isFalse);
  });

  testWidgets('Home → Chat: Chat is fully painted on the first frame and Home '
      'never paints again', (tester) async {
    await _pumpShell(tester);
    expect(_paintedOpacity(tester, AzamanHomePage), 1.0);

    final r = await _switchFrameByFrame(tester, 1, FriendsHubScreen);
    expect(r.targetFirst, 1.0, reason: 'the tapped tab appears immediately');
    expect(r.home, everyElement(0.0), reason: 'no Home frame during a switch');
    expect(
      find.byType(AzamanHomePage, skipOffstage: false),
      findsOneWidget,
      reason: 'Home stays mounted: its state is preserved',
    );
  });

  testWidgets(
    'Chat → Marketplace: Home, mounted underneath, is never painted',
    (tester) async {
      await _pumpShell(tester);
      _select(tester, 1);
      await tester.pump(const Duration(milliseconds: 600));
      expect(_paintedOpacity(tester, AzamanHomePage), 0.0);

      final r = await _switchFrameByFrame(tester, 2, MarketplaceHomeScreen);
      expect(r.targetFirst, 1.0);
      expect(r.home, everyElement(0.0));
      // And the tab being left is gone on the same frame too.
      expect(_paintedOpacity(tester, FriendsHubScreen), 0.0);
    },
  );

  testWidgets('Marketplace → Chat, then a fast tap on Marketplace mid-glide: '
      'Home never paints', (tester) async {
    await _pumpShell(tester);
    _select(tester, 2);
    await tester.pump(const Duration(milliseconds: 600));

    _select(tester, 1);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(_paintedOpacity(tester, AzamanHomePage), 0.0);
    final r = await _switchFrameByFrame(tester, 2, MarketplaceHomeScreen);
    expect(r.targetFirst, 1.0);
    expect(r.home, everyElement(0.0));
  });

  testWidgets('the arriving page glides only a few pixels and lands exactly', (
    tester,
  ) async {
    await _pumpShell(tester);
    _select(tester, 1);
    await tester.pump(const Duration(milliseconds: 16));
    final mid = tester.getTopLeft(find.byType(FriendsHubScreen)).dx;
    expect(mid, lessThan(0), reason: 'Chat is to the left of Home');
    expect(
      mid.abs(),
      lessThanOrEqualTo(390 * 0.04),
      reason: 'a glide, not a slide',
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getTopLeft(find.byType(FriendsHubScreen)).dx, 0.0);
  });

  for (final index in [1, 2]) {
    testWidgets('tab $index grows from the band and settles without a fade', (
      tester,
    ) async {
      await _pumpShell(tester);
      _select(tester, index);
      await tester.pump();
      final arrival = find.byKey(ValueKey('shell-arrival-$index'));
      double scale() => tester.widget<ScaleTransition>(arrival).scale.value;
      final first = scale();
      expect(first, lessThan(1));
      await tester.pump(const Duration(milliseconds: 90));
      expect(scale(), greaterThan(first));
      expect(scale(), lessThan(1));
      await tester.pump(const Duration(milliseconds: 310));
      expect(scale(), 1);
    });
  }

  testWidgets(
    'the left edge of Chat approaches its resting place every frame',
    (tester) async {
      await _pumpShell(tester);
      _select(tester, 1);
      await tester.pump();
      final chat = find.byType(FriendsHubScreen);
      var previous = tester.getTopLeft(chat).dx;
      expect(previous, lessThan(0));
      for (var frame = 0; frame < 14; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        final x = tester.getTopLeft(chat).dx;
        expect(x, inInclusiveRange(previous - .001, .001));
        previous = x;
      }
      expect(previous, 0);
      await tester.pump(const Duration(milliseconds: 600));
    },
  );

  testWidgets('reducing motion mid-glide settles both transforms immediately', (
    tester,
  ) async {
    final setting = ValueNotifier(false);
    addTearDown(setting.dispose);
    await _pumpShell(tester, motionSetting: setting);
    _select(tester, 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    final chat = find.byType(FriendsHubScreen);
    final state = tester.state(chat);
    final arrival = find.byKey(const ValueKey('shell-arrival-1'));
    double scale() => tester.widget<ScaleTransition>(arrival).scale.value;
    expect(scale(), lessThan(1));
    expect(tester.getTopLeft(chat).dx, lessThan(0));
    setting.value = true;
    await tester.pump();
    expect(tester.getTopLeft(chat).dx, 0);
    expect(scale(), 1);
    expect(tester.state(chat), same(state));
    setting.value = false;
    await tester.pump();
    expect(tester.getTopLeft(chat).dx, 0);
    expect(scale(), 1);
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('reduced motion: the tapped page is simply there, no glide', (
    tester,
  ) async {
    await _pumpShell(tester, reduceMotion: true);
    _select(tester, 1);
    await tester.pump();
    expect(_paintedOpacity(tester, FriendsHubScreen), 1.0);
    expect(tester.getTopLeft(find.byType(FriendsHubScreen)).dx, 0.0);
    expect(_paintedOpacity(tester, AzamanHomePage), 0.0);
    // Let the Chat page's own first-mount timers run out.
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('page state survives a round trip (no remount)', (tester) async {
    await _pumpShell(tester);
    final homeState = tester.state(
      find.byType(AzamanHomePage, skipOffstage: false),
    );
    _select(tester, 2);
    await tester.pump(const Duration(milliseconds: 600));
    _select(tester, 1);
    await tester.pump(const Duration(milliseconds: 600));
    _select(tester, 0);
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      identical(tester.state(find.byType(AzamanHomePage)), homeState),
      isTrue,
    );
  });
}
