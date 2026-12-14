// The Coming soon page: calm, no figures, honest about what the action does,
// large-text safe, and still under reduced motion.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/launch/early_access_interest.dart';
import 'package:azaman/launch/launch_coming_soon_screen.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/theme_provider.dart';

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

  Future<ProviderContainer> open(
    WidgetTester tester,
    LaunchFeature feature, {
    double textScale = 1.0,
    bool reduceMotion = false,
  }) async {
    tester.view.physicalSize = const Size(1170, 3000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final tp = (await tester.runAsync(loadedTheme))!;
    final container = ProviderContainer(
      overrides: [themeProvider.overrideWith((ref) => tp)],
    );
    addTearDown(container.dispose);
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
          home: LaunchComingSoonScreen(feature: feature),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    return container;
  }

  final banned = RegExp(
    r'(balance|top.?up|add cash|deposit|stored|joined|you are on the list|'
    r"you're on the list|\bGH\S|usdc|\d)",
    caseSensitive: false,
  );

  String allText(WidgetTester tester) => tester
      .widgetList<Text>(find.byType(Text))
      .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
      .join(' | ');

  for (final feature in LaunchFeature.values) {
    testWidgets('${feature.id}: says Coming soon, with no figure or '
        'stored-money wording', (tester) async {
      await open(tester, feature);
      expect(
        find.byKey(const ValueKey('coming-soon-headline')),
        findsOneWidget,
      );
      expect(find.text('Coming soon'), findsOneWidget);
      expect(find.byKey(const ValueKey('coming-soon-icon')), findsOneWidget);
      final text = allText(tester);
      expect(banned.hasMatch(text), isFalse, reason: text);
    });
  }

  testWidgets('Tell me keeps the interest on the phone and says only that', (
    tester,
  ) async {
    final c = await open(tester, LaunchFeature.save);
    expect(find.byKey(const ValueKey('coming-soon-saved')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('coming-soon-tell-me')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const ValueKey('coming-soon-saved')), findsOneWidget);
    expect(find.text('Noted on this phone'), findsOneWidget);
    expect(find.textContaining('not been sent to Azaman'), findsOneWidget);
    expect(find.byKey(const ValueKey('coming-soon-tell-me')), findsNothing);
    final text = allText(tester);
    expect(RegExp('joined', caseSensitive: false).hasMatch(text), isFalse);
    expect(
      c.read(earlyAccessInterestProvider).isSavedOnPhone(LaunchFeature.save),
      isTrue,
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(kEarlyAccessInterestKey), '["save"]');
  });

  testWidgets('an interest saved earlier is shown as saved, per feature', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      kEarlyAccessInterestKey: '["susu","bogus"]',
    });
    await open(tester, LaunchFeature.susu);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(find.byKey(const ValueKey('coming-soon-saved')), findsOneWidget);
  });

  testWidgets('another feature is not marked as saved', (tester) async {
    SharedPreferences.setMockInitialValues({
      kEarlyAccessInterestKey: '["susu"]',
    });
    await open(tester, LaunchFeature.bills);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(find.byKey(const ValueKey('coming-soon-saved')), findsNothing);
    expect(find.byKey(const ValueKey('coming-soon-tell-me')), findsOneWidget);
  });

  testWidgets('large text: no overflow and the buttons stay 48dp tall', (
    tester,
  ) async {
    await open(tester, LaunchFeature.send, textScale: 2.0);
    expect(tester.takeException(), isNull);
    final tellMe = tester.getSize(
      find.byKey(const ValueKey('coming-soon-tell-me')),
    );
    expect(tellMe.height, greaterThanOrEqualTo(48));
    final home = tester.getSize(
      find
          .ancestor(
            of: find.byKey(const ValueKey('coming-soon-home')),
            matching: find.byType(ConstrainedBox),
          )
          .first,
    );
    expect(home.height, greaterThanOrEqualTo(48));
  });

  testWidgets('reduced motion: shown at rest straight away', (tester) async {
    tester.view.physicalSize = const Size(1170, 3000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final tp = (await tester.runAsync(loadedTheme))!;
    final container = ProviderContainer(
      overrides: [themeProvider.overrideWith((ref) => tp)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: const LaunchComingSoonScreen(feature: LaunchFeature.save),
        ),
      ),
    );
    await tester.pump();
    final opacity = tester
        .widgetList<Opacity>(
          find.ancestor(
            of: find.byKey(const ValueKey('coming-soon-headline')),
            matching: find.byType(Opacity),
          ),
        )
        .where((o) => o.opacity < 1);
    expect(opacity, isEmpty);
  });
}
