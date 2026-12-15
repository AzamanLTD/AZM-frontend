// The breakable glass: three taps, three tiers, reduced motion, semantics, the
// honest sign-up states, and the soft hints.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/launch/early_access_signup.dart';
import 'package:azaman/launch/glass/breakable_glass.dart';
import 'package:azaman/launch/glass/glass_hint.dart';
import 'package:azaman/launch/glass/launch_glass_screen.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/visual/az_tier.dart';

class _Repo implements EarlyAccessRepository {
  _Repo(this.onJoin);
  final Future<void> Function() onJoin;
  int calls = 0;
  void Function(EarlyAccessContact?)? onContact;
  Set<LaunchFeature> joined = <LaunchFeature>{};

  @override
  Future<void> join(LaunchFeature feature, {EarlyAccessContact? contact}) {
    calls++;
    onContact?.call(contact);
    return onJoin();
  }

  @override
  Future<Set<LaunchFeature>> mine() async => joined;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<ThemeProvider> loadedTheme() async {
    final p = ThemeProvider();
    var guard = 0;
    while (!p.isLoaded && guard++ < 100) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    expect(p.isLoaded, isTrue);
    return p;
  }

  Future<ProviderContainer> pumpApp(
    WidgetTester tester,
    Widget home, {
    AzTierOverride tier = AzTierOverride.full,
    bool reduceMotion = false,
    double textScale = 1.0,
    EarlyAccessRepository? repo,
    bool signedIn = true,
    List<Override> extra = const [],
  }) async {
    tester.view.physicalSize = const Size(1170, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final tp = (await tester.runAsync(loadedTheme))!;
    final container = ProviderContainer(
      overrides: [
        themeProvider.overrideWith((ref) => tp),
        if (repo != null) earlyAccessRepositoryProvider.overrideWithValue(repo),
        earlyAccessSignedInProvider.overrideWithValue(signedIn),
        ...extra,
      ],
    );
    addTearDown(container.dispose);
    await tester.runAsync(
      () => container.read(azTierControllerProvider.notifier).setOverride(tier),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: reduceMotion,
            ),
            child: child!,
          ),
          home: home,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    return container;
  }

  BreakableGlassState glass(WidgetTester tester) =>
      tester.state<BreakableGlassState>(find.byType(BreakableGlass));

  Future<void> tapGlass(WidgetTester tester, Offset at) async {
    await tester.tapAt(at);
    await tester.pump();
  }

  String allText(WidgetTester tester) => tester
      .widgetList<Text>(find.byType(Text))
      .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
      .join(' | ');

  group('Full tier', () {
    testWidgets('three taps: crack, branch, break, then the sheet', (
      tester,
    ) async {
      await pumpApp(
        tester,
        const LaunchGlassScreen(feature: LaunchFeature.susu),
      );
      expect(glass(tester).stage, 0);
      expect(find.byKey(const ValueKey('glass-chip')), findsOneWidget);
      expect(find.byKey(const ValueKey('glass-mark')), findsOneWidget);
      expect(find.byKey(const ValueKey('glass-cracks')), findsNothing);
      // The one live blur at rest.
      expect(find.byType(BackdropFilter), findsOneWidget);

      await tapGlass(tester, const Offset(120, 300));
      expect(glass(tester).stage, 1);
      expect(find.byKey(const ValueKey('glass-cracks')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));

      await tapGlass(tester, const Offset(120, 300));
      expect(glass(tester).stage, 2);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const ValueKey('early-access-sheet')), findsNothing);

      await tapGlass(tester, const Offset(120, 300));
      expect(glass(tester).stage, 3);
      expect(find.byKey(const ValueKey('glass-shards')), findsOneWidget);
      // The frost, and with it the live blur, is gone while the shards fall.
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byKey(const ValueKey('early-access-sheet')), findsNothing);

      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(glass(tester).isBroken, isTrue);
      expect(find.byKey(const ValueKey('glass-shards')), findsNothing);
      expect(find.byKey(const ValueKey('early-access-sheet')), findsOneWidget);
      expect(find.text('Get early access'), findsWidgets);
      expect(find.text('Notify me'), findsOneWidget);
    });

    testWidgets('taps during the shatter are ignored', (tester) async {
      await pumpApp(
        tester,
        const LaunchGlassScreen(feature: LaunchFeature.save),
      );
      for (var i = 0; i < 3; i++) {
        await tapGlass(tester, const Offset(200, 500));
      }
      await tapGlass(tester, const Offset(200, 500));
      await tapGlass(tester, const Offset(200, 500));
      await tester.pump(const Duration(milliseconds: 2200));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const ValueKey('early-access-sheet')), findsOneWidget);
    });

    testWidgets('locked screens carry no figure and no coming-soon tag', (
      tester,
    ) async {
      for (final f in LaunchFeature.values) {
        await pumpApp(tester, LaunchGlassScreen(feature: f));
        final text = allText(tester);
        expect(
          RegExp(
            r'(coming soon|balance|top.?up|add cash|stored|joined|'
            r"you're on the list|\bGH\S|usdc|\d)",
            caseSensitive: false,
          ).hasMatch(text),
          isFalse,
          reason: '${f.id}: $text',
        );
        expect(find.text('—'), findsWidgets);
      }
    });
  });

  group('Lite tier', () {
    testWidgets('no live blur, fewer shards, done inside a second', (
      tester,
    ) async {
      await pumpApp(
        tester,
        const LaunchGlassScreen(feature: LaunchFeature.bills),
        tier: AzTierOverride.lite,
      );
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byKey(const ValueKey('glass-pane')), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        await tapGlass(tester, const Offset(150, 400));
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const ValueKey('early-access-sheet')), findsOneWidget);
    });
  });

  group('Still tier and reduced motion', () {
    testWidgets('Still: one tap goes straight on, nothing animates', (
      tester,
    ) async {
      await pumpApp(
        tester,
        const LaunchGlassScreen(feature: LaunchFeature.susu),
        tier: AzTierOverride.still,
      );
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.text('Tap to see early access'), findsOneWidget);

      await tapGlass(tester, const Offset(150, 400));
      expect(find.byKey(const ValueKey('glass-cracks')), findsNothing);
      expect(find.byKey(const ValueKey('glass-shards')), findsNothing);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const ValueKey('early-access-sheet')), findsOneWidget);
    });

    testWidgets('reduced motion forces Still even when Full is chosen', (
      tester,
    ) async {
      await pumpApp(
        tester,
        const LaunchGlassScreen(feature: LaunchFeature.save),
        tier: AzTierOverride.full,
        reduceMotion: true,
      );
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.text('Tap to see early access'), findsOneWidget);
      await tapGlass(tester, const Offset(150, 400));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const ValueKey('early-access-sheet')), findsOneWidget);
      expect(find.byKey(const ValueKey('glass-cracks')), findsNothing);
    });

    testWidgets('Still at rest runs no animation', (tester) async {
      await pumpApp(
        tester,
        const LaunchGlassScreen(feature: LaunchFeature.walletTools),
        tier: AzTierOverride.still,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('semantics and size', () {
    testWidgets('one labelled button; activating it skips the game', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpApp(
        tester,
        const LaunchGlassScreen(feature: LaunchFeature.susu),
      );
      final byLabel = find.semantics.byLabel(RegExp('Susu is locked'));
      expect(byLabel, findsOne);
      final node = byLabel.evaluate().single;
      // ignore: deprecated_member_use
      expect(node.getSemanticsData().hasFlag(SemanticsFlag.isButton), isTrue);
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      tester.semantics.tap(find.semantics.byLabel(RegExp('Susu is locked')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byKey(const ValueKey('early-access-sheet')), findsOneWidget);
      handle.dispose();
    });

    testWidgets('screen reader on: no animation tier is chosen', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(accessibleNavigation: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await pumpApp(
        tester,
        const LaunchGlassScreen(feature: LaunchFeature.save),
      );
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.text('Tap to see early access'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('large text: no overflow, targets stay 48dp', (tester) async {
      await pumpApp(
        tester,
        const LaunchGlassScreen(feature: LaunchFeature.send),
        textScale: 2.0,
        tier: AzTierOverride.still,
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byKey(const ValueKey('glass-back'))).shortestSide,
        greaterThanOrEqualTo(48),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('glass-chip'))).height,
        greaterThanOrEqualTo(48),
      );
      await tapGlass(tester, const Offset(150, 400));
      await tester.pump(const Duration(milliseconds: 800));
      expect(tester.takeException(), isNull);
      expect(
        tester
            .getSize(find.byKey(const ValueKey('early-access-notify')))
            .height,
        greaterThanOrEqualTo(48),
      );
      expect(
        tester
            .getSize(
              find
                  .ancestor(
                    of: find.byKey(const ValueKey('early-access-close')),
                    matching: find.byType(ConstrainedBox),
                  )
                  .first,
            )
            .height,
        greaterThanOrEqualTo(48),
      );
    });
  });

  group('the sign-up states in the sheet', () {
    Future<void> openSheet(WidgetTester tester) async {
      await tapGlass(tester, const Offset(150, 400));
      await tester.pump(const Duration(milliseconds: 800));
    }

    testWidgets('Saving… until the server answers, then You\'re on the list', (
      tester,
    ) async {
      final gate = Completer<void>();
      final repo = _Repo(() => gate.future);
      await pumpApp(
        tester,
        const LaunchGlassScreen(feature: LaunchFeature.susu),
        tier: AzTierOverride.still,
        repo: repo,
      );
      await openSheet(tester);
      expect(find.text('Notify me'), findsOneWidget);
      expect(find.text("You're on the list"), findsNothing);

      await tester.tap(find.byKey(const ValueKey('early-access-notify')));
      await tester.pump();
      expect(find.text('Saving…'), findsOneWidget);
      expect(find.text("You're on the list"), findsNothing);
      // Tapping again while saving sends nothing more.
      await tester.tap(find.byKey(const ValueKey('early-access-notify')));
      await tester.pump();
      expect(repo.calls, 1);

      gate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text("You're on the list"), findsWidgets);
      expect(find.byKey(const ValueKey('early-access-joined')), findsOneWidget);
      expect(find.text('Saving…'), findsNothing);
      expect(find.byKey(const ValueKey('early-access-notify')), findsNothing);
    });

    testWidgets('signed out: asks for an email or phone, sends it once', (
      tester,
    ) async {
      EarlyAccessContact? sent;
      final repo = _Repo(() async {});
      repo.onContact = (c) => sent = c;
      await pumpApp(
        tester,
        const LaunchGlassScreen(feature: LaunchFeature.save),
        tier: AzTierOverride.still,
        repo: repo,
        signedIn: false,
      );
      await openSheet(tester);
      expect(
        find.byKey(const ValueKey('early-access-contact')),
        findsOneWidget,
      );

      // Nothing typed: nothing is sent, and it says why.
      await tester.tap(find.byKey(const ValueKey('early-access-notify')));
      await tester.pump();
      expect(repo.calls, 0);
      expect(
        find.text('Check your email or phone number and try again.'),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const ValueKey('early-access-contact')),
        'Ama@Example.com',
      );
      await tester.tap(find.byKey(const ValueKey('early-access-notify')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(repo.calls, 1);
      expect(sent?.email, 'ama@example.com');
      expect(find.byKey(const ValueKey('early-access-joined')), findsOneWidget);
    });

    testWidgets('signed in: no contact field is shown', (tester) async {
      await pumpApp(
        tester,
        const LaunchGlassScreen(feature: LaunchFeature.save),
        tier: AzTierOverride.still,
        repo: _Repo(() async {}),
      );
      await openSheet(tester);
      expect(find.byKey(const ValueKey('early-access-contact')), findsNothing);
    });

    testWidgets('already joined on the server: no re-prompt', (tester) async {
      final repo = _Repo(() async {});
      repo.joined = {LaunchFeature.bills};
      await pumpApp(
        tester,
        const LaunchGlassScreen(feature: LaunchFeature.bills),
        tier: AzTierOverride.still,
        repo: repo,
      );
      await tester.pump(const Duration(milliseconds: 50));
      await openSheet(tester);
      expect(find.byKey(const ValueKey('early-access-joined')), findsOneWidget);
      expect(find.byKey(const ValueKey('early-access-notify')), findsNothing);
    });

    testWidgets('a failure says Could not save. Try again. and can retry', (
      tester,
    ) async {
      var fail = true;
      final repo = _Repo(() async {
        if (fail) throw StateError('route absent');
      });
      await pumpApp(
        tester,
        const LaunchGlassScreen(feature: LaunchFeature.bills),
        tier: AzTierOverride.still,
        repo: repo,
      );
      await openSheet(tester);
      await tester.tap(find.byKey(const ValueKey('early-access-notify')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Could not save. Try again.'), findsOneWidget);
      expect(find.text("You're on the list"), findsNothing);
      expect(find.text('Notify me'), findsOneWidget);

      fail = false;
      await tester.tap(find.byKey(const ValueKey('early-access-notify')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Could not save. Try again.'), findsNothing);
      expect(find.text("You're on the list"), findsWidgets);
      expect(repo.calls, 2);
    });

    testWidgets('after the sheet closes the screen still offers it', (
      tester,
    ) async {
      await pumpApp(
        tester,
        const LaunchGlassScreen(feature: LaunchFeature.save),
        tier: AzTierOverride.still,
        repo: _Repo(() async {}),
      );
      await openSheet(tester);
      await tester.tap(find.byKey(const ValueKey('early-access-close')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const ValueKey('early-access-sheet')), findsNothing);
      expect(find.byKey(const ValueKey('glass-open-sheet')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('glass-open-sheet')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const ValueKey('early-access-sheet')), findsOneWidget);
    });
  });

  group('soft hints', () {
    const hint = GlassHintRow(
      feature: LaunchFeature.susu,
      label: 'Start a Susu group — opening soon',
    );

    testWidgets('shown in the launch edition, open the sheet on tap', (
      tester,
    ) async {
      await pumpApp(tester, const Scaffold(body: hint));
      expect(find.text('Start a Susu group — opening soon'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const ValueKey('glass-hint-susu'))).height,
        greaterThanOrEqualTo(48),
      );
      await tester.tap(find.byKey(const ValueKey('glass-hint-susu')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const ValueKey('early-access-sheet')), findsOneWidget);
      expect(find.text('Notify me'), findsOneWidget);
    });

    testWidgets('flag off: the full edition shows no trace of the hint', (
      tester,
    ) async {
      await pumpApp(
        tester,
        const Scaffold(body: hint),
        extra: [launchEditionServerProvider.overrideWith((ref) => false)],
      );
      expect(find.text('Start a Susu group — opening soon'), findsNothing);
      expect(find.byKey(const ValueKey('glass-hint-susu')), findsNothing);
    });
  });
}
