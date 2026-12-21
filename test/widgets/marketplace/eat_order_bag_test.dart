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
}
