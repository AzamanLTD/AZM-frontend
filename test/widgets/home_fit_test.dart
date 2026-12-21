// HOME FIT — the resting Home must fit a common phone without scrolling.
//
// Owner direction (7 Dec 2026, from a 720x1600 Android screenshot, about
// 360x800dp): the gaps between the header icons and the greeting, between
// the greeting and the cards, and between the Balance/Visa pills and the
// curvy lines pushed the reminder deck behind the floating nav. The
// reminder cards must show fully, and the top of Recent should be in view
// without scrolling.
//
// These tests pump the real Home page with a status-bar inset and model the
// floating nav band the shell paints over it (Home itself never mounts the
// nav). The band is the 54dp plus control (taller than the 48dp pill) over
// the system bottom bar plus its 8dp gutter. Two bottom bars are covered: a
// 24dp gesture bar and the 48dp three-button bar the owner's own phone has.

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/susu_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/hologram_provider.dart';
import 'package:azaman/providers/home_summary_provider.dart';
import 'package:azaman/providers/marketplace_resume_provider.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/providers/susu_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/home_screen.dart';
import 'package:azaman/services/home_summary_service.dart';
import 'package:azaman/widgets/home/az_typewriter_heading.dart';
import 'package:azaman/widgets/home/home_reminder_deck.dart';
import 'package:azaman/widgets/home/wallet_card_deck.dart';

import '../support/money_access_test_support.dart';

/// Status bar height on the reference phones.
const double kFitStatusBar = 24;

/// The gesture-bar inset the nav band sits above.
const double kFitGestureInset = 24;

/// The three-button navigation bar inset (the owner's phone).
const double kFitButtonsInset = 48;

/// The nav band's tallest control (the plus launcher; the pill is 48).
const double kFitNavControl = 54;

/// Top of the floating nav band on a screen [height] tall.
double fitNavTop(double height, {double bottomInset = kFitGestureInset}) =>
    height - bottomInset - 8 - kFitNavControl;

bool _fontsLoaded = false;
Future<void> _loadFace(String family, String path) async {
  final bytes = await File(path).readAsBytes();
  final loader = FontLoader(family)
    ..addFont(
      Future<ByteData>.value(ByteData.view(Uint8List.fromList(bytes).buffer)),
    );
  await loader.load();
}

Future<void> loadHomeFitFonts() async {
  if (_fontsLoaded) return;
  await _loadFace('Inter', 'assets/fonts/Inter-Variable.ttf');
  await _loadFace(
    'packages/hugeicons_pro/HugeIconsSolid',
    'test/goldens/fonts/hugeicons-solid.ttf',
  );
  await _loadFace(
    'packages/hugeicons_pro/HugeIconsStroke',
    'test/goldens/fonts/hugeicons-stroke.ttf',
  );
  await _loadFace(
    'MaterialIcons',
    'test/goldens/fonts/MaterialIcons-Regular.otf',
  );
  _fontsLoaded = true;
}

class _FakeSusuListNotifier extends SusuListNotifier {
  _FakeSusuListNotifier(this.groups);
  final List<SusuSummary> groups;
  @override
  Future<List<SusuSummary>> build() async => groups;
}

class _QuietHomeSummaryNotifier extends HomeSummaryNotifier {
  _QuietHomeSummaryNotifier(super.ref, super.service);
  @override
  Future<void> refresh() async {
    state = state.copyWith(loading: false);
  }
}

SusuSummary _activeSusu() => SusuSummary(
  id: 's1',
  name: 'Circle Susu',
  status: SusuStatus.active,
  contributionUsdc: 10,
  frequency: SusuFrequency.weekly,
  totalCycles: 10,
  nextCycle: SusuCycleSummary(
    id: 'c4',
    cycleNumber: 4,
    scheduledRunAt: DateTime(2026, 12, 12),
    payoutUserId: 2,
    isMe: false,
  ),
  myCycleSlot: 4,
  myStatus: SusuMemberStatus.active,
  myRole: 'MEMBER',
);

/// The key the capture helper rasterises.
const homeFitRootKey = ValueKey('home-fit-root');

/// Pumps the real Home at [viewport] with a status-bar inset and lets the
/// entrance and the doorway measurement settle.
Future<void> pumpHomeFit(
  WidgetTester tester, {
  required Size viewport,
  required bool dark,
  double bottomInset = kFitGestureInset,
}) async {
  SharedPreferences.setMockInitialValues({
    'has_seen_flippable_card_hint': true,
    'azaman_theme': dark ? 1 : 0,
  });
  await tester.runAsync(loadHomeFitFonts);
  await tester.binding.setSurfaceSize(viewport);
  final container = ProviderContainer(
    overrides: [
      homeExternalRecordsProvider.overrideWithValue(false),
      authProvider.overrideWith((ref) => AuthProvider()),
      unlockedMoneyAccess(),
      unreadCountProvider.overrideWith((ref) => 0),
      balanceDataProvider.overrideWith(
        (ref) => const BalanceData(availableBalance: 100),
      ),
      oracleRateProvider.overrideWith((ref) => 1.0),
      homeSummaryProvider.overrideWith(
        (ref) => _QuietHomeSummaryNotifier(ref, HomeSummaryService()),
      ),
      susuListProvider.overrideWith(
        () => _FakeSusuListNotifier([_activeSusu()]),
      ),
      marketplaceResumeProvider.overrideWithValue(null),
    ],
  );
  addTearDown(container.dispose);
  final data = MediaQueryData(
    size: viewport,
    // Under the shell (extendBody) the body's padding.bottom is the nav
    // band; the view padding keeps the system bars.
    padding: EdgeInsets.only(
      top: kFitStatusBar,
      bottom:
          viewport.height -
          fitNavTop(viewport.height, bottomInset: bottomInset),
    ),
    viewPadding: EdgeInsets.only(top: kFitStatusBar, bottom: bottomInset),
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: RepaintBoundary(
        key: homeFitRootKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeProvider.getThemeData(
            dark ? AzamanTheme.dark : AzamanTheme.light,
          ),
          builder: (context, child) => MediaQuery(data: data, child: child!),
          home: Scaffold(body: AzamanHomePage(onOpenSettings: () {})),
        ),
      ),
    ),
  );
  for (var t = 0; t < 1600; t += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// The resting geometry the owner's screenshot is about.
class HomeFitGeometry {
  HomeFitGeometry(WidgetTester tester)
    : header = tester.getRect(
        find.byKey(const ValueKey('home-persistent-header')),
      ),
      greeting = tester.getRect(find.byType(AzTypewriterHeading)),
      deckWindow = tester.getRect(
        find.byKey(const ValueKey('wallet-deck-window')),
      ),
      selector = tester.getRect(
        find.byKey(const ValueKey('wallet-select-balance')),
      ),
      visa = tester.getRect(find.byKey(const ValueKey('wallet-select-visa'))),
      lines = tester.getRect(
        find.byKey(const ValueKey('wallet-modules-bracket')),
      ),
      pills = tester.getRect(find.byKey(const ValueKey('wallet-module-save'))),
      reminders = tester.getRect(find.byType(HomeReminderDeck)),
      recent = tester.getRect(
        find.byKey(const ValueKey('recent_activity_doorway')),
      );

  final Rect header;
  final Rect greeting;
  final Rect deckWindow;
  final Rect selector;
  final Rect visa;

  /// The middle of the gap between the Balance and Visa pills.
  double get selectorGapCentre => (selector.right + visa.left) / 2;
  final Rect lines;
  final Rect pills;
  final Rect reminders;
  final Rect recent;

  /// Header band bottom to the greeting line.
  double get headerToGreeting => greeting.top - header.bottom;

  /// Greeting line to the top of the Visa card's exposed header.
  double get greetingToCards =>
      deckWindow.top + WalletCardDeckState.visaHeaderTop - greeting.bottom;

  /// Balance/Visa pills to the top of the curvy lines.
  double get selectorToLines => lines.top - selector.bottom;

  String describe(Size viewport, {double bottomInset = kFitGestureInset}) {
    final navTop = fitNavTop(viewport.height, bottomInset: bottomInset);
    String n(double v) => v.toStringAsFixed(1);
    return '${viewport.width.toInt()}x${viewport.height.toInt()}'
        '+${bottomInset.toInt()}: '
        'header->greeting ${n(headerToGreeting)}, '
        'greeting->cards ${n(greetingToCards)}, '
        'pills->lines ${n(selectorToLines)}, '
        'lines ${n(lines.height)}, '
        'reminders ${n(reminders.top)}..${n(reminders.bottom)}, '
        'recent ${n(recent.top)}..${n(recent.bottom)}, '
        'nav top ${n(navTop)}, '
        'pill gap centre ${n(selectorGapCentre)}';
  }
}

void main() {
  testWidgets('360x800: the reminder deck ends above the nav and Recent '
      'starts in view', (tester) async {
    const viewport = Size(360, 800);
    await pumpHomeFit(tester, viewport: viewport, dark: true);
    final g = HomeFitGeometry(tester);
    // ignore: avoid_print
    print('HOME FIT ${g.describe(viewport)}');
    final navTop = fitNavTop(viewport.height);
    expect(
      g.reminders.bottom,
      lessThanOrEqualTo(navTop),
      reason: 'the reminder deck must show fully above the floating nav',
    );
    expect(
      g.recent.top,
      lessThan(navTop),
      reason: 'the top of Recent is visible without scrolling',
    );
    // The circled gaps stay tight on a compact phone.
    expect(g.headerToGreeting, lessThanOrEqualTo(4));
    expect(g.selectorToLines, lessThanOrEqualTo(6));
    // The order of the composition is unchanged: reminders below the
    // modules, Recent below the reminders.
    expect(g.reminders.top, greaterThan(g.pills.bottom));
    expect(g.recent.top, greaterThan(g.reminders.bottom));
  });

  for (final viewport in const [Size(390, 844), Size(412, 915)]) {
    testWidgets('${viewport.width.toInt()}x${viewport.height.toInt()}: '
        'deck and Recent above the nav', (tester) async {
      await pumpHomeFit(tester, viewport: viewport, dark: false);
      final g = HomeFitGeometry(tester);
      // ignore: avoid_print
      print('HOME FIT ${g.describe(viewport)}');
      final navTop = fitNavTop(viewport.height);
      expect(g.reminders.bottom, lessThanOrEqualTo(navTop));
      expect(g.recent.top, lessThan(navTop));
    });
  }

  testWidgets('tall phones keep their air: 412x915 keeps the roomy rhythm', (
    tester,
  ) async {
    const viewport = Size(412, 915);
    await pumpHomeFit(tester, viewport: viewport, dark: true);
    final g = HomeFitGeometry(tester);
    // The compact values only apply to compact phones: a tall phone keeps
    // the 12dp header rhythm, the 28dp air under the Balance/Visa row and
    // the 30dp band of curvy lines.
    expect(g.headerToGreeting, closeTo(12, 0.5));
    expect(g.selectorToLines, closeTo(28, 0.5));
    expect(g.lines.height, closeTo(30, 0.5));
  });

  testWidgets('360x640: reported, the page scrolls to the rest', (
    tester,
  ) async {
    const viewport = Size(360, 640);
    await pumpHomeFit(tester, viewport: viewport, dark: true);
    final g = HomeFitGeometry(tester);
    // ignore: avoid_print
    print('HOME FIT ${g.describe(viewport)}');
    // A short phone cannot hold everything; the composition keeps its
    // order and the rest is a scroll away.
    expect(g.reminders.top, greaterThan(g.pills.bottom));
    expect(g.recent.top, greaterThan(g.reminders.bottom));
    // The greeting stays on one line at its own size: nothing about the
    // short screen clips it.
    expect(g.greeting.left, greaterThanOrEqualTo(0));
    expect(g.greeting.right, lessThanOrEqualTo(viewport.width));
  });

  testWidgets('360x640: the reminders are not lost, one scroll brings the '
      'whole deck above the nav', (tester) async {
    const viewport = Size(360, 640);
    await pumpHomeFit(tester, viewport: viewport, dark: true);
    final navTop = fitNavTop(viewport.height);
    final before = HomeFitGeometry(tester);
    // At rest the deck starts below the point where the floating Recent pill
    // parks, so it is out of sight rather than half hidden behind the pill.
    expect(before.reminders.bottom, greaterThan(navTop));

    // One short thumb scroll (the deck sits about 110dp below the nav).
    await tester.drag(
      find.byType(AzamanHomePage),
      const Offset(0, -150),
      warnIfMissed: false,
    );
    await tester.pump(const Duration(milliseconds: 600));
    final after = HomeFitGeometry(tester);
    // ignore: avoid_print
    print('HOME FIT scrolled ${after.describe(viewport)}');
    expect(
      after.reminders.bottom,
      lessThanOrEqualTo(navTop),
      reason: 'scrolled, the whole reminder deck shows above the floating nav',
    );
    expect(after.reminders.top, greaterThan(after.header.bottom));
  });

  for (final viewport in const [Size(360, 800), Size(390, 844)]) {
    testWidgets('${viewport.width.toInt()}x${viewport.height.toInt()} with '
        'three-button navigation: the deck still ends above the nav', (
      tester,
    ) async {
      await pumpHomeFit(
        tester,
        viewport: viewport,
        dark: true,
        bottomInset: kFitButtonsInset,
      );
      final g = HomeFitGeometry(tester);
      // ignore: avoid_print
      print('HOME FIT ${g.describe(viewport, bottomInset: kFitButtonsInset)}');
      final navTop = fitNavTop(viewport.height, bottomInset: kFitButtonsInset);
      expect(
        g.reminders.bottom,
        lessThanOrEqualTo(navTop),
        reason: 'the reminder deck must show fully above the floating nav',
      );
      expect(g.recent.top, lessThan(navTop));
      expect(g.reminders.top, greaterThan(g.pills.bottom));
      expect(g.recent.top, greaterThan(g.reminders.bottom));
    });
  }

  for (final viewport in const [Size(360, 800), Size(390, 844)]) {
    testWidgets('${viewport.width.toInt()}: the Balance/Visa gap sits on the '
        'screen centre line, where the curvy lines leave', (tester) async {
      await pumpHomeFit(tester, viewport: viewport, dark: false);
      final g = HomeFitGeometry(tester);
      final centre = viewport.width / 2;
      expect(g.selectorGapCentre, closeTo(centre, 0.5));
      // Balance stays left of the line, Visa right of it.
      expect(g.selector.right, lessThan(centre));
      expect(g.visa.left, greaterThan(centre));
      // The lines' node (the band's horizontal centre) is on the same line.
      expect(g.lines.center.dx, closeTo(centre, 0.5));
    });
  }

  testWidgets('360x640: the floating Recent pill sits on a lower-tone strip '
      'that stays out of the hit test', (tester) async {
    await pumpHomeFit(tester, viewport: const Size(360, 640), dark: false);
    final pill = find.byKey(const ValueKey('recent_floating_cue'));
    final strip = find.byKey(const ValueKey('recent_floating_cue_strip'));
    expect(pill, findsOneWidget);
    expect(strip, findsOneWidget);
    // The strip is wide as the screen and reaches above the pill, so the
    // reminder card fades out beneath the pill instead of running through it.
    final stripRect = tester.getRect(strip);
    final pillRect = tester.getRect(pill);
    expect(stripRect.width, closeTo(360, 0.5));
    expect(stripRect.top, lessThan(pillRect.top));
    expect(stripRect.bottom, greaterThanOrEqualTo(pillRect.bottom));
    // The strip never swallows a touch meant for the page behind it.
    expect(
      find.ancestor(of: strip, matching: find.byType(IgnorePointer)),
      findsWidgets,
    );
  });
}
