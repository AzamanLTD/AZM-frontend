import 'package:azaman/widgets/marketplace/eat_order_bag.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final tier in AzTier.values) {
    testWidgets('The takeaway bag reacts only to additions in ${tier.name}', (
      tester,
    ) async {
      Future<void> show(int count, {bool reduced = false}) => tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: EatOrderBag(
                tier: tier,
                count: count,
                accent: Colors.green,
                dish: const Text('rice'),
              ),
            ),
          ),
        ),
      );
      await show(0);
      expect(find.text('rice'), findsNothing);
      await show(1);
      expect(find.text('rice'), findsOneWidget);
      expect(tester.binding.hasScheduledFrame, tier != AzTier.still);
      await tester.pumpAndSettle();
      await show(1);
      expect(tester.binding.hasScheduledFrame, isFalse);
      await show(0);
      expect(tester.binding.hasScheduledFrame, isFalse);
      await show(2, reduced: true);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }

  for (final tier in AzTier.values) {
    testWidgets(
      'retail paper opens around the product and settles in ${tier.name}',
      (tester) async {
        const productKey = ValueKey('product');
        final product = find.byKey(productKey);
        Future<void> show(
          int count, {
          bool reduced = false,
          bool retail = true,
        }) => tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Center(
                child: EatOrderBag(
                  tier: tier,
                  count: count,
                  retail: retail,
                  accent: Colors.indigo,
                  dish: const ColoredBox(key: productKey, color: Colors.teal),
                ),
              ),
            ),
          ),
        );
        CustomPaint bag() => tester.widget<CustomPaint>(
          find.descendant(
            of: find.byType(EatOrderBag),
            matching: find.byType(CustomPaint),
          ),
        );
        await show(0, retail: false);
        final takeaway = bag().foregroundPainter!;
        await show(0);
        final resting = bag();
        expect(
          resting.foregroundPainter.runtimeType,
          isNot(takeaway.runtimeType),
        );
        expect(product, findsNothing);
        await show(1);
        final start = tester.getCenter(product).dy;
        await tester.pump(const Duration(milliseconds: 100));
        final open = bag();
        final animated = tier != AzTier.still;
        expect(open.painter!.shouldRepaint(resting.painter!), animated);
        expect(
          open.foregroundPainter!.shouldRepaint(resting.foregroundPainter!),
          animated,
        );
        await tester.pumpAndSettle();
        final landed = tester.getCenter(product).dy;
        if (animated) {
          expect(landed, greaterThan(start));
        } else {
          expect(landed, start);
        }
        expect(
          bag().foregroundPainter!.shouldRepaint(resting.foregroundPainter!),
          isFalse,
        );
        await show(2);
        await tester.pump(const Duration(milliseconds: 60));
        await show(2, reduced: true);
        expect(tester.getCenter(product).dy, landed);
        expect(
          bag().foregroundPainter!.shouldRepaint(resting.foregroundPainter!),
          isFalse,
        );
        await show(3, reduced: true);
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(tester.getCenter(product).dy, landed);
        await show(1);
        expect(tester.binding.hasScheduledFrame, isFalse);
      },
    );
  }
}
