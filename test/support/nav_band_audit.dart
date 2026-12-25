// =============================================================================
// NAV BAND CLEARANCE AUDIT HARNESS
//
// The floating nav band covers whatever sits at the bottom of a page. This
// harness is the one measuring stick for "does anything tappable end up under
// it": it mounts the app's own router and the app's own [NavBandChrome] (the
// very widget main.dart mounts), opens a screen, scrolls every vertical
// scrollable to its end, then reads the SEMANTICS tree (everything a person
// can tap, type into or press, wherever it is drawn) and checks each one
// against the band's real top edge.
//
// A control fails when any of it sits below the band's top edge, or when a
// hit-test at its centre lands on the band.
// =============================================================================

import 'dart:io';
import 'dart:typed_data' show ByteData, Uint8List;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/experience/launch/azaman_intro.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/main.dart' show MainWrapper;
import 'package:azaman/providers/auth_provider.dart' as auth_pkg;
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/hologram_provider.dart';
import 'package:azaman/providers/marketplace_search_provider.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/router/app_router.dart' show createAppRouter;
import 'package:azaman/router/auth_guard.dart';
import 'package:azaman/router/route_depth.dart';
import 'package:azaman/screens/splash_screen.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/widgets/contextual_nav_band.dart';

import 'money_access_test_support.dart';

/// A phone to audit on: logical size, bottom safe area, text scale and the
/// height of the soft keyboard when it is open.
class AuditDevice {
  const AuditDevice(
    this.name,
    this.size,
    this.safeTop,
    this.safeBottom,
    this.textScale, {
    this.keyboard = 0,
  });

  final String name;
  final Size size;
  final double safeTop;
  final double safeBottom;
  final double textScale;

  /// Soft keyboard height; 0 means closed.
  final double keyboard;

  static const small = AuditDevice('360x640', Size(360, 640), 24, 0, 1.0);
  static const tall = AuditDevice('390x844', Size(390, 844), 47, 34, 1.0);
  static const tallBig = AuditDevice(
    '390x844@1.3',
    Size(390, 844),
    47,
    34,
    1.3,
  );

  /// An old small phone: 320x568, no safe area.
  static const tiny = AuditDevice('320x568', Size(320, 568), 20, 0, 1.0);

  /// Large system text on a small phone.
  static const smallHuge = AuditDevice('360x640@2.0', Size(360, 640), 24, 0, 2);

  /// The soft keyboard open (a typical phone keyboard is ~40% of the height).
  static const smallKeyboard = AuditDevice(
    '360x640+kb',
    Size(360, 640),
    24,
    0,
    1.0,
    keyboard: 260,
  );
  static const tallKeyboard = AuditDevice(
    '390x844+kb',
    Size(390, 844),
    47,
    34,
    1.0,
    keyboard: 336,
  );
  static const tinyKeyboard = AuditDevice(
    '320x568+kb',
    Size(320, 568),
    20,
    0,
    1.0,
    keyboard: 230,
  );

  /// The first pass: three phones, keyboard closed.
  static const all = <AuditDevice>[small, tall, tallBig];

  /// Everything: small phones, huge text and the keyboard open.
  static const deep = <AuditDevice>[
    small,
    tall,
    tallBig,
    tiny,
    smallHuge,
    smallKeyboard,
    tallKeyboard,
    tinyKeyboard,
  ];
}

/// One control that sits under the band.
class BandViolation {
  const BandViolation({
    required this.label,
    required this.rect,
    required this.bandTop,
    required this.centreOnBand,
    this.reason = 'the band',
  });

  final String label;
  final Rect rect;

  /// The lowest edge a control may reach: the band's top, the keyboard's top
  /// or the screen's bottom, whichever is highest.
  final double bandTop;
  final bool centreOnBand;

  /// What the control is under: the band, the keyboard or the screen edge.
  final String reason;

  @override
  String toString() =>
      '"$label" ${rect.left.round()},${rect.top.round()}-${rect.right.round()},${rect.bottom.round()}'
      ' is ${(rect.bottom - bandTop).toStringAsFixed(1)}px under $reason'
      '${centreOnBand ? ' (centre hit lands on the band)' : ''}';
}

/// What auditing one screen on one device found.
class BandAuditOutcome {
  const BandAuditOutcome({
    required this.violations,
    this.skipped,
    this.controlsChecked = 0,
    this.bandShowing = false,
  });

  final List<BandViolation> violations;

  /// Why nothing was measured (band not showing, page threw, redirected).
  final String? skipped;
  final int controlsChecked;

  /// Whether the contextual band was on screen while measuring.
  final bool bandShowing;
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

/// The store page hands the marketplace search scope back while it is being
/// torn down, which Riverpod forbids (it is mid-build). The audit is about
/// layout, so the hand-back is moved to just after the frame instead of
/// stopping the whole run on a fault that has nothing to do with the band.
class _AfterFrameSearchNotifier extends MarketplaceSearchNotifier {
  _AfterFrameSearchNotifier(super.ref);

  @override
  void setScope(
    MarketplaceSearchScope scope, {
    String? worldWire,
    String? storeBizId,
  }) {
    Future<void>.microtask(() {
      if (mounted) {
        super.setScope(scope, worldWire: worldWire, storeBizId: storeBizId);
      }
    });
  }
}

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

/// The running app for one audit: real router, real band chrome, demo data.
class BandAuditApp {
  BandAuditApp._(this.tester, this.router);

  late final ProviderContainer _container;
  late final RouteDepthTracker _tracker;

  final WidgetTester tester;
  final GoRouter router;

  /// Boots the demo app (real splash waterfall) and lands on the shell.
  static Future<BandAuditApp> boot(
    WidgetTester tester, {
    List<Override> extraOverrides = const [],
  }) async {
    resetLaunchPlayGuard();
    LaunchEdition.active = false;
    AuthGuard.isAuthenticated = false;
    AppConfig.enableDemoMode();
    appShellBus.debugReset();
    final router = createAppRouter();
    final tracker = RouteDepthTracker(router);
    SharedPreferences.setMockInitialValues({
      'has_seen_flippable_card_hint': true,
    });
    await tester.runAsync(_loadFonts);
    tester.view.devicePixelRatio = 1.0;
    final app = BandAuditApp._(tester, router);
    await app.useDevice(AuditDevice.tall);

    final container = ProviderContainer(
      overrides: [
        auth_pkg.authProvider.overrideWith((ref) => auth_pkg.AuthProvider()),
        unreadCountProvider.overrideWith((ref) => 0),
        balanceDataProvider.overrideWith(
          (ref) => const BalanceData(availableBalance: 100),
        ),
        oracleRateProvider.overrideWith((ref) => 1.0),
        businessSearchProvider.overrideWith((ref) => _InertSearchNotifier()),
        marketplaceSearchProvider.overrideWith(
          (ref) => _AfterFrameSearchNotifier(ref),
        ),
        unlockedMoneyAccess(),
        ...extraOverrides,
      ],
    );
    app._container = container;
    app._tracker = tracker;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => RouteDepthTrackerHost(
            tracker: tracker,
            child: NavBandChrome(child: child ?? const SizedBox.shrink()),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(SplashScreen), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2300));
    await tester.pump(AzamanIntro.total);
    await tester.pump(AzamanIntro.exit + const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(MainWrapper), findsOneWidget);
    return app;
  }

  Future<void> useDevice(AuditDevice d) async {
    tester.view.physicalSize = d.size;
    // The engine reports `padding` as the part of the safe area the keyboard
    // has not already covered, and `viewPadding` as the whole safe area.
    tester.view.padding = FakeViewPadding(
      top: d.safeTop,
      bottom: (d.safeBottom - d.keyboard).clamp(0.0, double.infinity),
    );
    tester.view.viewPadding = FakeViewPadding(
      top: d.safeTop,
      bottom: d.safeBottom,
    );
    tester.view.viewInsets = FakeViewPadding(bottom: d.keyboard);
    _keyboard = d.keyboard;
    tester.platformDispatcher.textScaleFactorTestValue = d.textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pump(const Duration(milliseconds: 50));
  }

  /// Frames pass; anything the screen throws while it loads (a demo screen
  /// that overflows or hits a missing service) is recorded, never allowed to
  /// stop the audit, because those faults have their own tests.
  Future<void> settle([int steps = 6]) async {
    for (var i = 0; i < steps; i++) {
      await tester.pump(const Duration(milliseconds: 300));
      if (tester.takeException() != null) framesThatThrew++;
    }
  }

  int framesThatThrew = 0;

  /// The keyboard height of the device in use.
  double _keyboard = 0;
  double get keyboard => _keyboard;

  String get topLocation =>
      router.routerDelegate.currentConfiguration.matches.last.matchedLocation;

  /// Opens [location] on top of the shell, the way the app's own controls do.
  Future<void> open(String location, {Object? extra}) async {
    router.push(location, extra: extra);
    await settle();
  }

  /// Opens a screen the app pushes with `Navigator.push` (no address), on the
  /// app's root navigator, the way the screens that open it do.
  Future<void> openPushed(WidgetBuilder builder) async {
    final nav = router.routerDelegate.navigatorKey.currentState!;
    nav.push(MaterialPageRoute<void>(builder: builder));
    await settle();
  }

  /// Opens a bottom sheet (or any modal route) the way showModalBottomSheet
  /// does from a page, on the root navigator.
  Future<void> openSheet(WidgetBuilder builder) async {
    final ctx = router.routerDelegate.navigatorKey.currentContext!;
    // ignore: unawaited_futures
    showModalBottomSheet<void>(
      context: ctx,
      isScrollControlled: true,
      builder: builder,
    );
    await settle();
  }

  /// Opens a dialog on the root navigator.
  Future<void> openDialog(WidgetBuilder builder) async {
    final ctx = router.routerDelegate.navigatorKey.currentContext!;
    // ignore: unawaited_futures
    showDialog<void>(context: ctx, builder: builder);
    await settle();
  }

  /// Takes the app down and lets every timer a screen started run out, so the
  /// test ends clean. Call last.
  Future<void> shutDown() async {
    await tester.pumpWidget(const SizedBox.shrink());
    tester.takeException();
    // The providers own timers (the sun light ticks every minute), so they go
    // before the clock is run out.
    _container.dispose();
    _tracker.dispose();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(seconds: 30));
      tester.takeException();
    }
    tester.takeException();
  }

  /// Back to the resting shell.
  Future<void> closeAll() async {
    final nav = router.routerDelegate.navigatorKey.currentState;
    // Pushed screens, sheets and dialogs first (anything that is not a page
    // the router owns), then the router back to Home.
    nav?.popUntil((r) => r.settings is Page || r.isFirst);
    await tester.pump(const Duration(milliseconds: 400));
    router.go('/home');
    await settle(3);
    tester.takeException();
  }
}

/// Audits whatever is on top of the shell right now.
///
/// A control fails when any part of it is below the lowest edge it may reach:
/// the contextual band's top while the band is showing, the keyboard's top
/// while the keyboard is open ([keyboard]), or the bottom of the screen. The
/// same measurement serves screens the router owns (band showing) and screens
/// the app pushes (band hidden: nothing may be under the keyboard or off the
/// screen).
///
/// [band] is the bar to measure against: the contextual band by default, or the
/// shell's Home / Chat / Market pill when auditing a tab.
Future<BandAuditOutcome> auditTopPage(
  WidgetTester tester, {
  Finder? band,
  double keyboard = 0,
}) async {
  // The soft keyboard only opens where there is a text field to type in. A
  // page with a custom keypad (amount screens) never sees it, so measuring it
  // "with the keyboard open" would be measuring something nobody can do.
  if (keyboard > 0 &&
      !find
          .byWidgetPredicate((w) => w is EditableText && !w.readOnly)
          .evaluate()
          .isNotEmpty) {
    return const BandAuditOutcome(
      violations: [],
      skipped: 'no text field here, so the keyboard cannot open',
    );
  }
  final bandFinder = band ?? find.byKey(const Key('contextual-nav-bar'));
  final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
  Rect? bandRect;
  RenderObject? bandRender;
  if (bandFinder.evaluate().isNotEmpty) {
    final r = tester.getRect(bandFinder);
    // A hidden band is slid off the bottom of the screen.
    if (r.top < screen.height - 1) {
      bandRect = r;
      bandRender = tester.renderObject(bandFinder);
    }
  }
  final bandShowing = bandRect != null;
  // The bar, and the launcher that is part of it and stands a little out of
  // its top. The bar changes height as a page scrolls, so it is measured on
  // both sides of the scroll.
  final parts = <Rect>[];
  void measureBar() {
    if (bandRect == null) return;
    parts.add(tester.getRect(bandFinder));
    final launcher = find.descendant(
      of: bandFinder,
      matching: find.byKey(const ValueKey('nav-launcher')),
    );
    if (launcher.evaluate().isNotEmpty) parts.add(tester.getRect(launcher));
  }

  measureBar();
  await _scrollEverythingToItsEnd(tester);
  measureBar();

  final keyboardTop = screen.height - keyboard;
  final limit = [
    screen.height,
    keyboardTop,
    for (final part in parts) part.top,
  ].reduce((a, b) => a < b ? a : b);
  final reason = bandRect != null && bandRect.top <= keyboardTop
      ? 'the band'
      : (keyboard > 0 ? 'the keyboard' : 'the screen edge');

  final root =
      tester.binding.renderViews.first.owner?.semanticsOwner?.rootSemanticsNode;
  if (root == null) {
    return BandAuditOutcome(
      violations: const [],
      skipped: 'semantics are off (testWidgets turns them on by default)',
      bandShowing: bandShowing,
    );
  }

  // The band's own controls are the band, not content under it.
  final bandNodeIds = <int>{};
  if (bandRect != null) {
    void collectBand(SemanticsNode node, Matrix4 parent, bool inBand) {
      final t = parent.clone();
      if (node.transform != null) t.multiply(node.transform!);
      final r = MatrixUtils.transformRect(t, node.rect);
      final inside =
          inBand ||
          (!r.isEmpty &&
              parts.any(
                (part) =>
                    part.inflate(1).contains(r.center) && r.top >= part.top - 1,
              ));
      if (inside) bandNodeIds.add(node.id);
      node.visitChildren((c) {
        collectBand(c, t, inside);
        return true;
      });
    }

    collectBand(root, Matrix4.identity(), false);
  }

  final violations = <BandViolation>[];
  var checked = 0;
  void visit(SemanticsNode node, Matrix4 parent) {
    final t = parent.clone();
    if (node.transform != null) t.multiply(node.transform!);
    final rect = MatrixUtils.transformRect(t, node.rect);
    final data = node.getSemanticsData();
    final tappable =
        !node.isMergedIntoParent &&
        (data.hasAction(SemanticsAction.tap) ||
            data.flagsCollection.isTextField ||
            data.flagsCollection.isButton);
    final hidden = data.flagsCollection.isHidden;
    if (tappable &&
        !hidden &&
        !rect.isEmpty &&
        !bandNodeIds.contains(node.id) &&
        // A full-page tap catcher is the page, not a control.
        rect.height < screen.height * 0.6 &&
        rect.bottom > 0) {
      checked++;
      if (rect.bottom > limit + 0.5) {
        final centre = rect.center;
        var onBand = false;
        if (bandRender != null && centre.dy >= 0 && centre.dy < screen.height) {
          final hit = HitTestResult();
          tester.binding.hitTestInView(hit, centre, tester.view.viewId);
          for (final entry in hit.path) {
            final target = entry.target;
            if (target is RenderObject) {
              RenderObject? cursor = target;
              while (cursor != null) {
                if (identical(cursor, bandRender)) {
                  onBand = true;
                  break;
                }
                cursor = cursor.parent;
              }
            }
            if (onBand) break;
          }
        }
        final label = data.label.isNotEmpty
            ? data.label
            : (data.value.isNotEmpty
                  ? data.value
                  : (data.hint.isNotEmpty ? data.hint : '(unlabelled)'));
        violations.add(
          BandViolation(
            label: label.replaceAll('\n', ' '),
            rect: rect,
            bandTop: limit,
            centreOnBand: onBand,
            reason: rect.top >= screen.height
                ? 'the screen (entirely below it)'
                : reason,
          ),
        );
      }
    }
    node.visitChildren((c) {
      visit(c, t);
      return true;
    });
  }

  visit(root, Matrix4.identity());
  return BandAuditOutcome(
    violations: violations,
    controlsChecked: checked,
    bandShowing: bandShowing,
  );
}

/// Scrolls every on-screen vertical scrollable to its far end, a few passes so
/// lists that build more rows as they go, and scrollables nested in others,
/// all reach their real end.
Future<void> _scrollEverythingToItsEnd(WidgetTester tester) async {
  for (var pass = 0; pass < 4; pass++) {
    var moved = false;
    for (final element in find.byType(Scrollable).evaluate().toList()) {
      final state = (element as StatefulElement).state as ScrollableState;
      if (axisDirectionToAxis(state.axisDirection) != Axis.vertical) continue;
      final p = state.position;
      if (!p.hasContentDimensions) continue;
      if (p.pixels < p.maxScrollExtent - 0.5) {
        p.jumpTo(p.maxScrollExtent);
        moved = true;
      }
    }
    await tester.pump(const Duration(milliseconds: 50));
    if (!moved) break;
  }
}
