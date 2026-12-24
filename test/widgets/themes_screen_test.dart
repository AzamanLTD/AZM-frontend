// =============================================================================
// THEMES SCREEN TESTS — card-identity edition.
//
// The page used to host an eight-swatch INDEPENDENT accent picker. That
// control is retired (P2): the applied balance card owns the app accent, and
// it can only be changed by applying a card. What this file now pins:
//   • the appearance cards (Light / Dark) with the live selected state;
//   • the marked appearance and the named card following a change at once;
//   • the card colours naming the applied card, with NO independent accent
//     swatches left anywhere in the tree;
//   • a card change reaching the page without the page being rebuilt by hand;
//   • a reopened provider restoring the saved theme AND card.
// =============================================================================
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/appearance_screen.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/theme/balance_card_brand.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  Future<ThemeProvider> loadedProvider() async {
    final p = ThemeProvider();
    int guard = 0;
    while (!p.isLoaded && guard++ < 100) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    expect(p.isLoaded, isTrue);
    return p;
  }

  /// A TALL viewport: the page is a lazy ListView, so a phone-sized window
  /// never builds the lower sections (the context preview). Giving the test a
  /// tall surface builds the whole page instead of scrolling by guesswork.
  void tallView(WidgetTester tester) {
    tester.view.physicalSize = const Size(1200, 4800);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  /// The marked appearance and the named card, as a person sees them.
  void expectNow(String mode, String card) {
    final chosen = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.checked == true,
    );
    expect(
      find.descendant(of: chosen, matching: find.text(mode)),
      findsOneWidget,
    );
    expect(find.text(card), findsOneWidget);
  }

  Future<void> tapVisible(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
  }

  Widget harness(ThemeProvider tp) => UncontrolledProviderScope(
    container: ProviderContainer(
      overrides: [themeProvider.overrideWith((ref) => tp)],
    ),
    child: const MaterialApp(home: AppearanceScreen()),
  );

  group('appearance', () {
    testWidgets('renders both appearance cards with Light active by default', (
      tester,
    ) async {
      tallView(tester);
      final p = (await tester.runAsync(loadedProvider))!;
      await tester.pumpWidget(harness(p));
      await tester.pump(const Duration(milliseconds: 700));

      expect(p.currentTheme, AzamanTheme.light);
      expect(find.text('Light'), findsOneWidget);
      expect(find.text('Dark'), findsWidgets);
      expect(p.currentTheme, AzamanTheme.light);
    });

    testWidgets('tapping Light switches the theme and persists it', (
      tester,
    ) async {
      tallView(tester);
      final p = (await tester.runAsync(loadedProvider))!;
      await p.setTheme(AzamanTheme.dark);
      await tester.pumpWidget(harness(p));
      await tester.pump(const Duration(milliseconds: 700));

      await tapVisible(tester, find.text('Light').first);
      await tester.pumpAndSettle();
      expect(p.currentTheme, AzamanTheme.light);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('azaman_theme'), AzamanTheme.light.index);
    });
  });

  group('card identity', () {
    testWidgets('the identity block names the applied card', (tester) async {
      tallView(tester);
      final p = (await tester.runAsync(loadedProvider))!;
      await tester.pumpWidget(harness(p));
      await tester.pump(const Duration(milliseconds: 700));

      expectNow('Light', 'Night');
      await p.setCardVariant(BalanceCardVariant.blue);
      await tester.pumpAndSettle();
      expectNow('Light', 'Blue');
    });

    testWidgets('NO independent accent swatch survives', (tester) async {
      tallView(tester);
      final p = (await tester.runAsync(loadedProvider))!;
      await tester.pumpWidget(harness(p));
      await tester.pump(const Duration(milliseconds: 700));

      for (final name in [
        'gold',
        'teal',
        'indigo',
        'rose',
        'blue',
        'violet',
        'emerald',
        'coral',
      ]) {
        expect(
          find.byKey(ValueKey('accent_swatch_$name')),
          findsNothing,
          reason: 'the retired $name swatch must not be reachable',
        );
      }
    });

    testWidgets('a card change reaches the page live', (tester) async {
      tallView(tester);
      final p = (await tester.runAsync(loadedProvider))!;
      await tester.pumpWidget(harness(p));
      await tester.pump(const Duration(milliseconds: 700));

      await tester.runAsync(() => p.setCardVariant(BalanceCardVariant.green));
      await tester.pumpAndSettle();

      expectNow('Light', 'Green');
    });

    testWidgets('the marked appearance still tracks the theme', (tester) async {
      tallView(tester);
      final p = (await tester.runAsync(loadedProvider))!;
      await p.setTheme(AzamanTheme.dark);
      await tester.pumpWidget(harness(p));
      await tester.pump(const Duration(milliseconds: 700));

      expectNow('Dark', 'Night');

      await tapVisible(tester, find.text('Light').first);
      await tester.pumpAndSettle();
      expectNow('Light', 'Night');
    });

    testWidgets('the context preview is still rendered', (tester) async {
      tallView(tester);
      final p = (await tester.runAsync(loadedProvider))!;
      await tester.pumpWidget(harness(p));
      await tester.pump(const Duration(milliseconds: 700));
      // Light, dark, and both halves of Match phone, each a page in small.
      expect(
        find.descendant(
          of: find.byWidgetPredicate(
            (w) =>
                w.key is ValueKey &&
                '${(w.key! as ValueKey).value}'.startsWith('appearance-') &&
                w is! SettingsSwitchRow,
          ),
          matching: find.byWidgetPredicate(
            (w) =>
                w is CustomPaint &&
                '${w.painter.runtimeType}' == '_PreviewPainter',
          ),
        ),
        findsNWidgets(4),
      );
    });
  });

  group('persistence', () {
    testWidgets('a reopened provider restores theme and card', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'azaman_theme': AzamanTheme.light.index,
        kBalanceCardVariantPrefKey: 'azadark',
      });
      final q = (await tester.runAsync(loadedProvider))!;
      expect(q.isLoaded, isTrue);
      expect(q.currentTheme, AzamanTheme.light);
      expect(q.cardVariant, BalanceCardVariant.dark);

      await tester.pumpWidget(harness(q));
      await tester.pump(const Duration(milliseconds: 700));
      expect(q.cardVariant.label, 'Dark');
      // The appearance and the card share the word.
      expect(find.text('Dark'), findsNWidgets(2));
    });
  });
}
