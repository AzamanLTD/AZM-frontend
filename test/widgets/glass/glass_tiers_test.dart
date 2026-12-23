// The glass tier contract.
//
//   * the tier rule: solid when Reduce effects is on or high contrast is
//     requested, otherwise the tier the widget asked for;
//   * every lib/widgets/glass/ widget renders NO BackdropFilter at the solid
//     tier (and does blur at full, so the check is not vacuous);
//   * the Reduce effects switch persists through SharedPreferences;
//   * the nav capsule sits under the active item, slides on a short eased
//     animation, and lands instantly with animations disabled.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/reduce_effects_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/az_toggle.dart';
import 'package:azaman/widgets/glass/az_glass.dart';
import 'package:azaman/widgets/premium_glass_container.dart';
import 'package:azaman/widgets/sensory_preferences_section.dart';

class _FixedReduceEffects extends ReduceEffectsNotifier {
  _FixedReduceEffects(this.value);
  final bool value;
  @override
  bool build() => value;
}

/// One entry per public glass widget.
final Map<String, Widget Function()> _glassWidgets = {
  'AzGlassSurface': () =>
      const AzGlassSurface(width: 120, height: 48, child: Text('surface')),
  'AzGlassPill': () => const AzGlassPill(width: 80, height: 32),
  'AzGlassButton': () =>
      AzGlassButton(onTap: () {}, height: 48, child: const Text('button')),
  'AzGlassIconButton': () =>
      const AzGlassIconButton(size: 54, child: Icon(Icons.add)),
  'AzGlassNav': () => const SizedBox(
    width: 300,
    height: 48,
    child: AzGlassNav(itemCount: 3, selectedIndex: 1, child: SizedBox()),
  ),
  'AzGlassScrim': () =>
      const SizedBox(width: 300, height: 300, child: AzGlassScrim(progress: 1)),
  'AzGlassBackdrop': () => const SizedBox(
    width: 120,
    height: 48,
    child: AzGlassBackdrop(sigma: 12, child: Text('backdrop')),
  ),
  'AzGlassBackdrop.builder': () => SizedBox(
    width: 120,
    height: 48,
    child: AzGlassBackdrop.builder(
      sigma: 12,
      builder: (context, tier) => Text('backdrop ${tier.name}'),
    ),
  ),
};

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  bool reduceEffects = false,
  bool highContrast = false,
  bool disableAnimations = false,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        reduceEffectsProvider.overrideWith(
          () => _FixedReduceEffects(reduceEffects),
        ),
      ],
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            highContrast: highContrast,
            disableAnimations: disableAnimations,
          ),
          child: Scaffold(body: Center(child: child)),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('artwork blur', () {
    const art = AzArtworkBlur(sigma: 3, child: Text('Artwork'));

    testWidgets('only filters its child', (tester) async {
      await _pump(tester, art);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(
        tester.widget<ImageFiltered>(find.byType(ImageFiltered)).child,
        art.child,
      );
    });

    testWidgets('keeps the artwork sharp in high contrast', (tester) async {
      await _pump(tester, art, highContrast: true);
      expect(find.byType(ImageFiltered), findsNothing);
      expect(find.text('Artwork'), findsOneWidget);
    });

    testWidgets('keeps the artwork sharp with Reduce effects', (tester) async {
      await _pump(tester, art, reduceEffects: true);
      expect(find.byType(ImageFiltered), findsNothing);
      expect(find.text('Artwork'), findsOneWidget);
    });
  });

  group('the tier rule', () {
    for (final requested in [AzGlassTier.full, AzGlassTier.frosted]) {
      test('$requested stays $requested with no accessibility request', () {
        expect(
          AzGlass.resolve(
            requested: requested,
            reduceEffects: false,
            highContrast: false,
          ),
          requested,
        );
      });
      test('$requested becomes solid with Reduce effects', () {
        expect(
          AzGlass.resolve(
            requested: requested,
            reduceEffects: true,
            highContrast: false,
          ),
          AzGlassTier.solid,
        );
      });
      test('$requested becomes solid with high contrast', () {
        expect(
          AzGlass.resolve(
            requested: requested,
            reduceEffects: false,
            highContrast: true,
          ),
          AzGlassTier.solid,
        );
      });
    }

    test('a solid surface is opaque and has no sheen in both modes', () {
      for (final colors in [
        ThemeProvider.getColors(AzamanTheme.light),
        ThemeProvider.getColors(AzamanTheme.dark),
      ]) {
        final style = AzGlassStyle.resolve(
          colors: colors,
          tier: AzGlassTier.solid,
          highContrast: false,
          opacity: 0.5,
        );
        expect(style.fill.a, 1.0);
        expect(style.sheen, isNull);
      }
    });

    test('only the full tier carries a sheen', () {
      final colors = ThemeProvider.getColors(AzamanTheme.light);
      for (final tier in AzGlassTier.values) {
        final style = AzGlassStyle.resolve(
          colors: colors,
          tier: tier,
          highContrast: false,
        );
        expect(style.sheen != null, tier == AzGlassTier.full);
      }
    });
  });

  group('every glass widget drops the backdrop filter when solid', () {
    for (final entry in _glassWidgets.entries) {
      testWidgets('${entry.key}: full tier blurs', (tester) async {
        await _pump(tester, entry.value());
        expect(find.byType(BackdropFilter), findsWidgets);
      });
      testWidgets('${entry.key}: Reduce effects on -> no BackdropFilter', (
        tester,
      ) async {
        await _pump(tester, entry.value(), reduceEffects: true);
        expect(find.byType(BackdropFilter), findsNothing);
      });
      testWidgets('${entry.key}: high contrast -> no BackdropFilter', (
        tester,
      ) async {
        await _pump(tester, entry.value(), highContrast: true);
        expect(find.byType(BackdropFilter), findsNothing);
      });
    }
  });

  testWidgets('Settings carries a Reduce effects switch that persists', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: SensoryPreferencesSection()),
          ),
        ),
      ),
    );
    await tester.pump();
    final row = find.byKey(const ValueKey('settings-reduce-effects'));
    expect(row, findsOneWidget);
    expect(find.text('Reduce effects'), findsOneWidget);

    final toggle = find.descendant(of: row, matching: find.byType(AzToggle));
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pump(const Duration(milliseconds: 400));

    final container = ProviderScope.containerOf(tester.element(row));
    expect(container.read(reduceEffectsProvider), isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(ReduceEffectsNotifier.kKey), isTrue);
  });

  group('Reduce effects persists', () {
    test('reads the stored value and writes changes back', () async {
      SharedPreferences.setMockInitialValues({
        ReduceEffectsNotifier.kKey: true,
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(reduceEffectsProvider), isFalse); // before load
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(reduceEffectsProvider), isTrue);

      await container.read(reduceEffectsProvider.notifier).set(false);
      expect(container.read(reduceEffectsProvider), isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(ReduceEffectsNotifier.kKey), isFalse);
    });

    test('defaults to off when nothing is stored', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(reduceEffectsProvider), isFalse);
    });
  });

  group('the nav capsule', () {
    Widget nav(int index) => SizedBox(
      width: 300,
      height: 48,
      child: AzGlassNav(
        itemCount: 3,
        selectedIndex: index,
        child: const SizedBox.expand(),
      ),
    );

    Rect capsule(WidgetTester tester) =>
        tester.getRect(find.byKey(const ValueKey('glass-nav-capsule')));

    testWidgets('sits under the active item and slides on a short ease', (
      tester,
    ) async {
      await _pump(tester, nav(0));
      final navLeft = tester.getTopLeft(find.byType(AzGlassNav)).dx;
      expect(capsule(tester).left - navLeft, closeTo(4, 0.01));
      expect(capsule(tester).width, closeTo(100 - 8, 0.01));

      await _pump(tester, nav(2));
      final positioned = tester.widget<AnimatedPositioned>(
        find.byKey(const ValueKey('glass-nav-capsule')),
      );
      expect(positioned.duration, AzGlass.slide);
      expect(AzGlass.slide.inMilliseconds, lessThanOrEqualTo(300));
      // Mid-slide: between the two slots.
      await tester.pump(const Duration(milliseconds: 100));
      final mid = capsule(tester).left - navLeft;
      expect(mid, greaterThan(4));
      expect(mid, lessThan(204));
      await tester.pumpAndSettle();
      expect(capsule(tester).left - navLeft, closeTo(204, 0.01));
    });

    testWidgets('lands instantly with animations disabled', (tester) async {
      await _pump(tester, nav(0), disableAnimations: true);
      await _pump(tester, nav(2), disableAnimations: true);
      final positioned = tester.widget<AnimatedPositioned>(
        find.byKey(const ValueKey('glass-nav-capsule')),
      );
      expect(positioned.duration, Duration.zero);
      final navLeft = tester.getTopLeft(find.byType(AzGlassNav)).dx;
      expect(capsule(tester).left - navLeft, closeTo(204, 0.01));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('hides when there is no active item', (tester) async {
      await _pump(
        tester,
        const SizedBox(
          width: 300,
          height: 48,
          child: AzGlassNav(
            itemCount: 3,
            selectedIndex: null,
            child: SizedBox.expand(),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('glass-nav-capsule')), findsNothing);
    });
  });

  group('AzGlassBackdrop outside a ProviderScope', () {
    Future<void> pumpBare(WidgetTester tester, {required bool highContrast}) {
      return tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(highContrast: highContrast),
            child: const Scaffold(
              body: Center(
                child: AzGlassBackdrop(sigma: 12, child: Text('bare')),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('blurs at the requested tier', (tester) async {
      await pumpBare(tester, highContrast: false);
      expect(tester.takeException(), isNull);
      expect(find.byType(BackdropFilter), findsOneWidget);
    });

    testWidgets('still drops the blur under high contrast', (tester) async {
      await pumpBare(tester, highContrast: true);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.text('bare'), findsOneWidget);
    });
  });

  group('PremiumGlassContainer follows the tier rule', () {
    Widget card() => const SizedBox(
      width: 200,
      child: PremiumGlassContainer(child: Text('legacy')),
    );

    testWidgets('blurs at the full tier', (tester) async {
      await _pump(tester, card());
      expect(find.byType(BackdropFilter), findsOneWidget);
    });

    testWidgets('no blur and an opaque tint with Reduce effects', (
      tester,
    ) async {
      await _pump(tester, card(), reduceEffects: true);
      expect(find.byType(BackdropFilter), findsNothing);
      final fills = tester
          .widgetList<Container>(
            find.descendant(
              of: find.byType(PremiumGlassContainer),
              matching: find.byType(Container),
            ),
          )
          .map((c) => c.decoration)
          .whereType<BoxDecoration>()
          .map((d) => d.color)
          .whereType<Color>();
      expect(fills.any((c) => c.a == 1.0), isTrue);
    });
  });
}
