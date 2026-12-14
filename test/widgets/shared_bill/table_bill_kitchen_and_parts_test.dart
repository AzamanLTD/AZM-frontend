// The table bill: where each dish is in the kitchen (only what the server
// sends per line, "—" otherwise) and what is in each person's part (the
// server's breakdown, with who paid shown only once the server says paid).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/kitchen_state.dart';
import 'package:azaman/models/shared_bill_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/shared_bill/kitchen_state_pill.dart';
import 'package:azaman/widgets/shared_bill/table_bill_view.dart';

import '../../fixtures/shared_bill_fixtures.dart';

void main() {
  Future<void> pump(
    WidgetTester tester,
    TableBill bill, {
    Map<String, KitchenState?>? kitchen,
  }) async {
    tester.view
      ..physicalSize = const Size(420, 2600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TableBillView(
            bill: bill,
            colors: ThemeProvider().colors,
            kitchenByLine: kitchen,
          ),
        ),
      ),
    );
  }

  group('kitchen stages', () {
    test('every state maps to a stage; unknown stays unknown', () {
      expect(kitchenStageOf(null), KitchenStage.unknown);
      expect(kitchenStageOf(KitchenState.held), KitchenStage.waiting);
      expect(kitchenStageOf(KitchenState.sent), KitchenStage.cooking);
      expect(kitchenStageOf(KitchenState.preparing), KitchenStage.cooking);
      expect(kitchenStageOf(KitchenState.ready), KitchenStage.ready);
      expect(kitchenStageOf(KitchenState.served), KitchenStage.served);
      expect(kitchenStageLabel(KitchenStage.unknown), '—');
      final counts = kitchenStageCounts([
        KitchenState.preparing,
        KitchenState.sent,
        null,
      ]);
      expect(counts[KitchenStage.cooking], 2);
      expect(counts[KitchenStage.unknown], 1);
    });
  });

  group('table bill kitchen status', () {
    testWidgets('each line shows its own state; a line with none shows "—"', (
      tester,
    ) async {
      final t = TableBill.fromJson(tableBillJson(stage: 'open'));
      await pump(tester, t, kitchen: {
        'i1': KitchenState.ready,
        'i2': KitchenState.preparing,
        'i3': null,
      });
      expect(find.byKey(const Key('kitchen-progress-card')), findsOneWidget);
      expect(find.text('Ready'), findsWidgets);
      expect(find.text('Preparing'), findsOneWidget);
      // i3 sent null and i4 was not mentioned at all: both are unknown.
      expect(find.text('—'), findsNWidgets(2));
      expect(find.text('2 —'), findsOneWidget);
      expect(find.byKey(const Key('kitchen-count-ready')), findsOneWidget);
      expect(find.byKey(const Key('kitchen-count-cooking')), findsOneWidget);
      expect(find.byKey(const Key('kitchen-count-unknown')), findsOneWidget);
    });

    testWidgets('an older server that sends no state shows nothing', (
      tester,
    ) async {
      final t = TableBill.fromJson(tableBillJson(stage: 'open'));
      await pump(tester, t, kitchen: {
        'i1': null,
        'i2': null,
        'i3': null,
        'i4': null,
      });
      expect(find.byKey(const Key('kitchen-progress-card')), findsNothing);
      expect(find.byKey(const ValueKey('kitchen-state-i1')), findsNothing);
      await pump(tester, t);
      expect(find.byKey(const Key('kitchen-progress-card')), findsNothing);
    });
  });

  group('table bill parts', () {
    testWidgets('a part opens to what is in it; paid only when the server says', (
      tester,
    ) async {
      final t = TableBill.fromJson(tableBillJson());
      await pump(tester, t);
      expect(find.byKey(const Key('bill-share-parts-s-ama')), findsNothing);
      await tester.tap(find.byKey(const Key('bill-share-toggle-s-ama')));
      await tester.pump();
      final parts = find.byKey(const Key('bill-share-parts-s-ama'));
      expect(parts, findsOneWidget);
      expect(
        find.descendant(
          of: parts,
          matching: find.textContaining('Jollof with grilled chicken'),
        ),
        findsOneWidget,
      );
      // Ama's part is paid by Kofi (server says so); Kofi's is still to pay.
      expect(find.text('Paid by Kofi for you'), findsOneWidget);
      expect(find.text('To pay'), findsOneWidget);
    });

    testWidgets('lines money was paid on say Paid; a shared one says Part paid', (
      tester,
    ) async {
      final t = TableBill.fromJson(tableBillJson());
      await pump(tester, t);
      expect(find.byKey(const Key('bill-line-paid-i1')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('bill-line-paid-i1'))).data,
        'Paid',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('bill-line-paid-i4'))).data,
        'Part paid',
      );
      expect(find.byKey(const Key('bill-line-paid-i2')), findsNothing);
    });

    testWidgets('the toggle and tappable lines are at least 48dp', (
      tester,
    ) async {
      final t = TableBill.fromJson(tableBillJson());
      await pump(tester, t);
      final size = tester.getSize(
        find.byKey(const Key('bill-share-toggle-s-ama')),
      );
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    });

    test('an unknown line total reads "—", never 0.00', () {
      expect(ghsOrDash(null), '—');
      expect(ghsOrDash(''), '—');
      expect(ghsOrDash('85'), 'GH₵ 85.00');
    });
  });
}
