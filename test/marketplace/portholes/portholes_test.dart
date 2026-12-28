import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/portholes/fuel_entrance_screen.dart';
import 'package:azaman/marketplace/portholes/porthole_dive_route.dart';
import 'package:azaman/marketplace/portholes/porthole_navigation.dart';
import 'package:azaman/marketplace/portholes/porthole_order.dart';
import 'package:azaman/marketplace/portholes/porthole_row.dart';
import 'package:azaman/marketplace/portholes/porthole_scene.dart';
import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/visual/az_tier.dart';

Future<ProviderContainer> _pumpRow(
  WidgetTester tester, {
  AzTier? tier,
  bool disableAnimations = false,
  void Function(PortholeVertical, Rect)? onOpen,
}) async {
  SharedPreferences.setMockInitialValues({});
  final container = ProviderContainer();
  addTearDown(container.dispose);
  tester.view
    ..physicalSize = const Size(360, 640)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(360, 640),
            disableAnimations: disableAnimations,
          ),
          child: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: PortholeRow(
                tierOverride: tier,
                ink: Colors.black,
                mutedInk: Colors.black54,
                accent: Colors.blue,
                isDark: false,
                onOpen: onOpen ?? (_, _) {},
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  return container;
}

int _animatedScenes(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .where((c) => c.painter is PortholeScenePainter)
    .where((c) => (c.painter! as PortholeScenePainter).animated)
    .length;

List<String> _labels(WidgetTester tester) => [
  for (final v in PortholeVertical.values)
    if (find.text(v.label).evaluate().isNotEmpty) v.label,
];

void main() {
  testWidgets(
    'all five destinations fit a narrow phone without clipping Fuel',
    (tester) async {
      await _pumpRow(tester, tier: AzTier.still);
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpAndSettle();
      for (final v in PortholeVertical.values) {
        final rect = tester.getRect(
          find.byKey(ValueKey('porthole-hit-${v.name}')),
        );
        expect(rect.left, greaterThanOrEqualTo(8));
        expect(rect.right, lessThanOrEqualTo(312));
      }
    },
  );
  group('order', () {
    test('default is Eat, Shop, Stay, Ride, Fuel', () {
      expect(PortholeVertical.defaultOrder.map((v) => v.name).toList(), [
        'eat',
        'shop',
        'stay',
        'ride',
        'fuel',
      ]);
    });

    test('parse accepts a full permutation only', () {
      expect(
        PortholeOrder.parse([
          'fuel',
          'ride',
          'stay',
          'shop',
          'eat',
        ]).map((v) => v.name),
        ['fuel', 'ride', 'stay', 'shop', 'eat'],
      );
      for (final bad in <List<String>?>[
        null,
        [],
        ['eat', 'shop'],
        ['eat', 'eat', 'stay', 'ride', 'fuel'],
        ['eat', 'shop', 'stay', 'ride', 'realestate'],
      ]) {
        expect(PortholeOrder.parse(bad), PortholeVertical.defaultOrder);
      }
    });

    test('move and serialise', () {
      final moved = PortholeOrder.move(PortholeVertical.defaultOrder, 0, 3);
      expect(moved.map((v) => v.name), ['shop', 'stay', 'ride', 'eat', 'fuel']);
      expect(PortholeOrder.serialise(moved).first, 'shop');
      expect(PortholeOrder.move(moved, 9, 1), moved);
      expect(PortholeOrder.move(moved, 0, -1), moved);
    });

    test('there are exactly five verticals and no Real Estate', () {
      expect(PortholeVertical.values.length, 5);
      expect(
        PortholeVertical.values.map((v) => v.wire),
        isNot(contains('REAL_ESTATE')),
      );
      expect(PortholeVertical.fuel.wire, isNull);
    });

    test('colours are the approved ones', () {
      expect(PortholeVertical.eat.color, const Color(0xFFE4572E));
      expect(PortholeVertical.shop.color, const Color(0xFF7B5CD6));
      expect(PortholeVertical.stay.color, const Color(0xFF0E9AA7));
      expect(PortholeVertical.ride.color, const Color(0xFF2F9E5B));
      expect(PortholeVertical.fuel.color, const Color(0xFFE0A100));
    });
  });

  group('tiers', () {
    testWidgets('Still: no scene animates and nothing keeps a frame running', (
      tester,
    ) async {
      await _pumpRow(tester, tier: AzTier.still);
      expect(_animatedScenes(tester), 0);
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpAndSettle();
    });

    testWidgets('Full: every scene animates', (tester) async {
      await _pumpRow(tester, tier: AzTier.full);
      expect(_animatedScenes(tester), 5);
      expect(tester.hasRunningAnimations, isTrue);
      // The burst ends, so the row settles (nothing runs for ever).
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
    });

    testWidgets('Lite: at most two scenes animate at once', (tester) async {
      await _pumpRow(tester, tier: AzTier.lite);
      final n = _animatedScenes(tester);
      expect(n, inInclusiveRange(1, 2));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
    });

    testWidgets('reduced motion forces Still even when Full is chosen', (
      tester,
    ) async {
      await _pumpRow(tester, tier: null, disableAnimations: true);
      await tester.pump();
      expect(_animatedScenes(tester), 0);
      expect(
        resolveAzTier(
          override: AzTierOverride.full,
          benchmark: AzTier.full,
          reducedMotion: true,
          lowPower: false,
        ),
        AzTier.still,
      );
    });

    testWidgets('dive duration shrinks from Full to Still', (tester) async {
      expect(
        portholeDiveDuration(AzTier.full) > portholeDiveDuration(AzTier.lite),
        isTrue,
      );
      expect(
        portholeDiveDuration(AzTier.lite) > portholeDiveDuration(AzTier.still),
        isTrue,
      );
      expect(portholeDiveDuration(AzTier.still).inMilliseconds, 160);
    });
  });

  group('row', () {
    testWidgets('shows the five labels in order', (tester) async {
      await _pumpRow(tester, tier: AzTier.still);
      expect(_labels(tester), ['Eat', 'Shop', 'Stay', 'Ride', 'Fuel']);
      final xs = [
        for (final v in PortholeVertical.values)
          tester.getCenter(find.byKey(ValueKey('porthole-${v.name}'))).dx,
      ];
      expect(xs, orderedEquals([...xs]..sort()));
    });

    testWidgets('every touch target is at least 48 dp', (tester) async {
      await _pumpRow(tester, tier: AzTier.still);
      for (final v in PortholeVertical.values) {
        final s = tester.getSize(
          find.byKey(ValueKey('porthole-hit-${v.name}')),
        );
        expect(s.width, greaterThanOrEqualTo(48));
        expect(s.height, greaterThanOrEqualTo(48));
      }
    });

    testWidgets('a tap reports the vertical and its rectangle', (tester) async {
      PortholeVertical? opened;
      Rect? rect;
      await _pumpRow(
        tester,
        tier: AzTier.still,
        onOpen: (v, r) {
          opened = v;
          rect = r;
        },
      );
      await tester.tap(find.byKey(const ValueKey('porthole-ride')));
      await tester.pump();
      expect(opened, PortholeVertical.ride);
      expect(rect!.width, 56);
      expect(rect!.isEmpty, isFalse);
    });

    testWidgets('press and hold reorders and Done saves the order', (
      tester,
    ) async {
      final container = await _pumpRow(tester, tier: AzTier.still);
      final eat = find.byKey(const ValueKey('porthole-eat'));
      final start = tester.getCenter(eat);
      final g = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.byKey(const ValueKey('porthole-reorder-done')),
        findsOneWidget,
      );
      // Drag Eat to the third slot (two pitches of 68 dp).
      await g.moveBy(const Offset(70, 0));
      await tester.pump();
      await g.moveBy(const Offset(70, 0));
      await tester.pump();
      await g.up();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('porthole-reorder-done')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        container.read(portholeOrderProvider).map((v) => v.name).toList(),
        ['shop', 'stay', 'eat', 'ride', 'fuel'],
      );
      expect(find.byKey(const ValueKey('porthole-reorder-done')), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(kPortholeOrderKey), [
        'shop',
        'stay',
        'eat',
        'ride',
        'fuel',
      ]);
    });

    testWidgets('a quick tap does not start reordering', (tester) async {
      await _pumpRow(tester, tier: AzTier.still);
      await tester.tap(find.byKey(const ValueKey('porthole-eat')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const ValueKey('porthole-reorder-done')), findsNothing);
    });

    testWidgets('the saved order is restored', (tester) async {
      SharedPreferences.setMockInitialValues({
        kPortholeOrderKey: ['fuel', 'ride', 'stay', 'shop', 'eat'],
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: PortholeRow(
                tierOverride: AzTier.still,
                ink: Colors.black,
                mutedInk: Colors.black54,
                accent: Colors.blue,
                isDark: false,
                onOpen: (_, _) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(
        container.read(portholeOrderProvider).first,
        PortholeVertical.fuel,
      );
    });
  });

  group('semantics', () {
    testWidgets('each porthole is a labelled button with move actions', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final container = await _pumpRow(tester, tier: AzTier.still);
      expect(find.bySemanticsLabel('Eat, 1 of 5'), findsOneWidget);
      expect(find.bySemanticsLabel('Fuel, 5 of 5'), findsOneWidget);

      SemanticsNode node(String label) =>
          tester.getSemantics(find.bySemanticsLabel(label));
      final first = node('Eat, 1 of 5').getSemanticsData();
      final middle = node('Stay, 3 of 5').getSemanticsData();
      final last = node('Fuel, 5 of 5').getSemanticsData();
      expect(first.flagsCollection.isButton, isTrue);
      expect(first.customSemanticsActionIds!.length, 1);
      expect(middle.customSemanticsActionIds!.length, 2);
      expect(last.customSemanticsActionIds!.length, 1);

      // Move Stay earlier through its custom action.
      tester.semantics.customAction(
        find.semantics.byLabel('Stay, 3 of 5'),
        const CustomSemanticsAction(label: 'Move earlier'),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        container.read(portholeOrderProvider).map((v) => v.name).toList(),
        ['eat', 'stay', 'shop', 'ride', 'fuel'],
      );
      handle.dispose();
    });

    testWidgets('the scenes are hidden from screen readers', (tester) async {
      final handle = tester.ensureSemantics();
      await _pumpRow(tester, tier: AzTier.still);
      expect(find.bySemanticsLabel(RegExp('Steam|jollof|scene')), findsNothing);
      handle.dispose();
    });
  });

  group('navigation', () {
    testWidgets('Fuel dives into its honest entrance and back', (tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              ctx = c;
              return const Scaffold(body: Text('marketplace'));
            },
          ),
        ),
      );
      final done = openPortholeVertical(
        ctx,
        vertical: PortholeVertical.fuel,
        origin: const Rect.fromLTWH(300, 200, 56, 56),
        tier: AzTier.full,
        isDark: false,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      // Mid-dive: the entrance is already being revealed through the circle.
      expect(find.byKey(const ValueKey('fuel-entrance')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(FuelEntranceScreen), findsOneWidget);
      expect(find.textContaining('not open yet'), findsOneWidget);
      expect(find.text('Each station says its own prices.'), findsOneWidget);
      // Back leaves the way it came.
      await tester.tap(find.bySemanticsLabel('Back to the marketplace'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      await done;
      expect(find.byType(FuelEntranceScreen), findsNothing);
      expect(find.text('marketplace'), findsOneWidget);
    });

    testWidgets('Still dives with a plain cross-fade', (tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              ctx = c;
              return const Scaffold(body: Text('marketplace'));
            },
          ),
        ),
      );
      openPortholeVertical(
        ctx,
        vertical: PortholeVertical.fuel,
        origin: const Rect.fromLTWH(300, 200, 56, 56),
        tier: AzTier.still,
        isDark: true,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(FuelEntranceScreen), findsOneWidget);
      expect(find.byType(ClipPath), findsNothing);
    });

    test('every vertical but Fuel opens the existing marketplace wire', () {
      expect(PortholeVertical.eat.wire, 'FOOD_BEVERAGE');
      expect(PortholeVertical.shop.wire, 'RETAIL');
      expect(PortholeVertical.stay.wire, 'HOSPITALITY');
      expect(PortholeVertical.ride.wire, 'LOGISTICS');
    });
  });
}
