// Wallet materials: the pouch changes, nothing else does; the default is the
// original carbon pouch; the selector commits card and material together.
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/theme/wallet_material.dart';
import 'package:azaman/widgets/home/balance_card_selector.dart';
import 'package:azaman/widgets/home/wallet_pocket_surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ThemeProvider> _loaded(WidgetTester tester) async {
  final p = ThemeProvider();
  await tester.runAsync(() async {
    for (var i = 0; i < 20 && !p.isLoaded; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  });
  return p;
}

void main() {
  test('every material has a spec and a unique storage value', () {
    final keys = WalletMaterial.values.map((m) => m.storageValue).toSet();
    expect(keys.length, WalletMaterial.values.length);
    for (final m in WalletMaterial.values) {
      expect(kWalletMaterialSpecs[m], isNotNull, reason: m.name);
    }
    expect(WalletMaterial.values.length, greaterThanOrEqualTo(6));
  });

  test('missing or unknown storage falls back to the original pouch', () {
    expect(walletMaterialFromStorage(null), WalletMaterial.carbonLeather);
    expect(walletMaterialFromStorage('nope'), WalletMaterial.carbonLeather);
    expect(walletMaterialFromStorage('denim'), WalletMaterial.denim);
  });

  test('metal is riveted, not stitched', () {
    expect(WalletMaterial.brushedMetal.spec.stitched, isFalse);
    expect(WalletMaterial.tanLeather.spec.stitched, isTrue);
  });

  testWidgets('an existing install keeps its card and gets carbon leather', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      kBalanceCardVariantPrefKey: BalanceCardVariant.green.storageValue,
    });
    final p = await _loaded(tester);
    expect(p.cardVariant, BalanceCardVariant.green);
    expect(p.walletMaterial, WalletMaterial.carbonLeather);
  });

  testWidgets('applyWalletLook persists both and notifies once', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final p = await _loaded(tester);
    var notified = 0;
    p.addListener(() => notified++);
    await tester.runAsync(
      () => p.applyWalletLook(
        card: BalanceCardVariant.red,
        material: WalletMaterial.tanLeather,
      ),
    );
    expect(notified, 1);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(kWalletMaterialPrefKey), 'tan_leather');
    expect(
      prefs.getString(kBalanceCardVariantPrefKey),
      BalanceCardVariant.red.storageValue,
    );
    // The material never touches the accent: it follows the card alone.
    expect(
      p.brandAccent.accent,
      brandAccentFor(
        BalanceCardVariant.red,
        p.currentTheme == AzamanTheme.dark,
      ).accent,
    );
  });

  for (final dark in [true, false]) {
    testWidgets('every material paints without error (dark: $dark)', (
      tester,
    ) async {
      for (final m in WalletMaterial.values) {
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 360,
              height: 160,
              child: WalletPocketSurface(mouthY: 8, dark: dark, material: m),
            ),
          ),
        );
        expect(tester.takeException(), isNull, reason: m.name);
      }
    });
  }

  for (final size in const [Size(360, 640), Size(390, 844)]) {
    testWidgets('selector fits ${size.width.toInt()}x${size.height.toInt()} '
        'and commits card and wallet together', (tester) async {
      SharedPreferences.setMockInitialValues({
        kBalanceCardVariantPrefKey: BalanceCardVariant.blue.storageValue,
      });
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final p = await _loaded(tester);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [themeProvider.overrideWith((ref) => p)],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showBalanceCardSelector(
                      context,
                      current: BalanceCardVariant.blue,
                      originRect: const Rect.fromLTWH(16, 120, 328, 180),
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('wallet-material-pager')), findsOne);
      expect(find.text('Apply card'), findsOneWidget);

      await tester.tap(find.text('Themes'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('theme-choice-tide')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Halftone Tide'), findsOneWidget);
      expect(p.cardVariant, BalanceCardVariant.blue);
      await tester.tap(find.text('Themes'));
      await tester.pumpAndSettle();
      final blue = find.byKey(const ValueKey('theme-choice-blue'));
      await tester.scrollUntilVisible(
        blue,
        100,
        scrollable: find
            .descendant(
              of: find.byType(GridView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(blue);
      await tester.pumpAndSettle();

      // Swipe the wallet row to the next material.
      await tester.drag(
        find.byKey(const ValueKey('wallet-material-pager')),
        const Offset(-260, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('Apply wallet'), findsOneWidget);
      expect(
        p.walletMaterial,
        WalletMaterial.carbonLeather,
        reason: 'a preview never leaks into the live app',
      );

      // The material row and the actions never overlap.
      final row = tester.getRect(
        find.byKey(const ValueKey('wallet-material-pager')),
      );
      final apply = tester.getRect(
        find.byKey(const ValueKey('balance-card-apply')),
      );
      expect(row.bottom, lessThanOrEqualTo(apply.top));

      await tester.tap(find.byKey(const ValueKey('balance-card-apply')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();
      expect(p.walletMaterial, WalletMaterial.tanLeather);
      expect(p.cardVariant, BalanceCardVariant.blue);
    });
  }

  for (final reduced in const [false, true]) {
    testWidgets('card skins flip in the crate and save only on Apply '
        '(reduced motion: $reduced)', (tester) async {
      SharedPreferences.setMockInitialValues({
        kBalanceCardVariantPrefKey: BalanceCardVariant.blue.storageValue,
      });
      tester.view.physicalSize = const Size(390, 844) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      if (reduced) {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
      }
      final p = await _loaded(tester);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [themeProvider.overrideWith((ref) => p)],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showBalanceCardSelector(
                      context,
                      current: BalanceCardVariant.blue,
                      originRect: const Rect.fromLTWH(16, 120, 358, 180),
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final crate = find.byKey(const ValueKey('balance-card-selector-pager'));
      expect(crate, findsOneWidget);

      // Side cards lean only when motion is allowed.
      final leaning = find.descendant(
        of: crate,
        matching: find.byKey(const ValueKey('az-crate-lean')),
      );
      expect(leaning.evaluate().isEmpty, reduced);

      await tester.drag(crate, const Offset(-240, 0));
      if (reduced) {
        await tester.pump();
        await tester.pump();
        // Landed on the next card at once, with no travel.
        expect(
          tester
              .getCenter(
                find.byKey(const ValueKey('balance-card-selector-card-green')),
              )
              .dx,
          closeTo(195, 0.5),
        );
      }
      await tester.pumpAndSettle();
      expect(
        p.cardVariant,
        BalanceCardVariant.blue,
        reason: 'a preview never leaks into the live app',
      );

      await tester.tap(find.byKey(const ValueKey('balance-card-apply')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();
      expect(p.cardVariant, BalanceCardVariant.green);
    });
  }
}
