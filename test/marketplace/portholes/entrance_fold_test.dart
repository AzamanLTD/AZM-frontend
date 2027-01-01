import 'package:azaman/marketplace/portholes/entrance_fold.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final tier in AzTier.values) {
    testWidgets('A deliberate category drag settles reversibly in $tier', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EntranceFold(
              controller: controller,
              extent: 160,
              tier: tier,
              child: ListView(
                controller: controller,
                children: const [SizedBox(height: 2000)],
              ),
            ),
          ),
        ),
      );
      Future<void> pull(double dy) async {
        final g = await tester.startGesture(const Offset(200, 300));
        await g.moveBy(Offset(0, dy));
        await tester.pump(const Duration(milliseconds: 250));
        await g.up();
        await tester.pumpAndSettle();
      }

      await pull(-90);
      if (tier == AzTier.still) {
        expect(controller.offset, inExclusiveRange(50, 110));
      } else {
        expect(controller.offset, 160);
        await pull(90);
        expect(controller.offset, 0);
        await pull(-35);
        expect(controller.offset, 0);
      }
      controller.jumpTo(64);
      await tester.pumpAndSettle();
      expect(controller.offset, 64);
      await pull(-240);
      expect(controller.offset, greaterThan(160));
    });
  }
}
