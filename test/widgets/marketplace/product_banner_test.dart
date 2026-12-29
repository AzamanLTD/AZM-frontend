import 'package:azaman/widgets/marketplace/product_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/visual/az_tier.dart';
import '../../support/fixed_tier_support.dart';

const _long = 'Slow smoked chicken with pepper sauce, plantain and salad';

/// The banner Shop, Eat and the marketplace items feed all draw.
Future<void> _pump(
  WidgetTester tester, {
  required bool mosaic,
  bool motion = false,
  required double scale,
  required List<String> opened,
}) async {
  tester.view
    ..physicalSize = const Size(320, 1600)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  BannerProduct item(String id, String title, String price, [String? status]) =>
      BannerProduct(
        id,
        title,
        price,
        const ColoredBox(color: Colors.brown),
        () => opened.add(id),
        status: status,
      );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [fixedTier(AzTier.full)],
      child: MaterialApp(
        theme: ThemeData(fontFamily: 'Inter'),
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(320, 1600),
            textScaler: TextScaler.linear(scale),
            disableAnimations: !motion,
          ),
          child: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: ProductBanner(
                store: 'Palm & Pepper',
                mosaic: mosaic,
                fill: Colors.white,
                ink: Colors.black,
                items: [
                  item('short', 'Tee', 'GHS 8'),
                  item('long', _long, 'Price unavailable', 'Sold out'),
                  item('middle', 'Rice bowl', 'GHS 48.00'),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final mosaic in [true, false]) {
    testWidgets(
      'photos track the finger without committing a cancelled swipe ($mosaic)',
      (tester) async {
        final opened = <String>[];
        await _pump(
          tester,
          mosaic: mosaic,
          scale: 1,
          opened: opened,
          motion: true,
        );
        final banner = find.byType(ProductBanner);
        final target = find.byTooltip('Next product');
        final before = tester.getRect(target);
        double pull(int i) => tester
            .widget<Transform>(find.byKey(ValueKey('product-pull-$i')))
            .transform
            .entry(0, 3);
        final gesture = await tester.startGesture(tester.getCenter(banner));
        await gesture.moveBy(const Offset(-23, 0));
        await gesture.moveBy(const Offset(-60, 0));
        await tester.pump();
        expect(pull(0), lessThan(pull(1)));
        expect(pull(1), lessThan(0));
        expect(tester.getRect(target), before);
        expect(find.text('Tee'), findsOneWidget);
        await gesture.cancel();
        await tester.pumpAndSettle();
        expect(pull(0), 0);
        expect(find.text('Tee'), findsOneWidget);
        expect(opened, isEmpty);
        await tester.drag(banner, const Offset(-100, 0));
        await tester.pumpAndSettle();
        expect(find.text(_long), findsOneWidget);
        expect(tester.getRect(target), before);
      },
    );
  }
  testWidgets('Every word is in the font of the app', (tester) async {
    await _pump(tester, mosaic: true, scale: 1, opened: []);
    for (final words in ['Palm & Pepper', 'Tee', 'GHS 8']) {
      final text = tester.widget<RichText>(
        find.descendant(of: find.text(words), matching: find.byType(RichText)),
      );
      expect(text.text.style?.fontFamily, contains('Inter'), reason: words);
    }
  });

  for (final mosaic in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('Buttons keep their place for short and long names '
          '(${mosaic ? 'mosaic' : 'stack'}, text x$scale)', (tester) async {
        final opened = <String>[];
        await _pump(tester, mosaic: mosaic, scale: scale, opened: opened);
        final banner = find.byType(ProductBanner);
        final next = find.byTooltip('Next product');
        final previous = find.byTooltip('Previous product');
        (Rect, Rect, Rect) places() => (
          tester.getRect(banner),
          tester.getRect(previous),
          tester.getRect(next),
        );

        final before = places();
        final shortName = tester.getSize(find.text('Tee')).height;
        expect(find.text(_long), findsNothing);

        await tester.tap(next);
        await tester.pumpAndSettle();
        expect(tester.getSize(find.text(_long)).height, greaterThan(shortName));
        expect(find.text('Tee'), findsNothing);
        expect(places(), before);
        expect(
          tester.getRect(find.text('Sold out')).bottom,
          lessThanOrEqualTo(before.$2.top),
        );
        await tester.tap(find.text(_long));
        expect(opened, ['long']);

        await tester.drag(banner, const Offset(-90, 0));
        await tester.pumpAndSettle();
        expect(find.text('Rice bowl'), findsOneWidget);
        expect(places(), before);

        await tester.tap(next);
        await tester.pumpAndSettle();
        expect(find.text('Tee'), findsOneWidget);
        expect(places(), before);

        await tester.tap(previous);
        await tester.pumpAndSettle();
        expect(find.text('Rice bowl'), findsOneWidget);
        expect(places(), before);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
