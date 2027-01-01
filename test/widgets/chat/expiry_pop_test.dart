import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/chat/expiry_pop.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final tier in AzTier.values) {
    testWidgets('expiry does not depend on the next list sweep in $tier', (
      tester,
    ) async {
      final until = tester.binding.clock.now().add(const Duration(seconds: 2));
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: ExpiryPop(
              deadline: until,
              now: tester.binding.clock.now,
              tier: tier,
              child: const Text('Visible'),
            ),
          ),
        ),
      );
      final row = find.byType(ExpiryPop);
      final original = tester.getSize(row);
      await tester.pump(const Duration(milliseconds: 1810));
      await tester.pump(const Duration(milliseconds: 90));
      expect(find.text('Visible'), findsOneWidget);
      if (tier == AzTier.full) {
        expect(tester.getSize(row).height, lessThan(original.height));
      } else {
        expect(tester.getSize(row).height, original.height);
      }
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Visible'), findsNothing);
    });
  }
  testWidgets(
    'a paused ticker never extends expiry and stale rows stay hidden',
    (tester) async {
      Widget view(DateTime deadline) => MaterialApp(
        home: TickerMode(
          enabled: false,
          child: ExpiryPop(
            deadline: deadline,
            now: tester.binding.clock.now,
            tier: AzTier.full,
            child: const Text('Visible'),
          ),
        ),
      );
      await tester.pumpWidget(
        view(tester.binding.clock.now().add(const Duration(milliseconds: 300))),
      );
      expect(find.text('Visible'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Visible'), findsNothing);
      await tester.pumpWidget(view(DateTime.utc(2000)));
      expect(find.text('Visible'), findsNothing);
    },
  );
}
