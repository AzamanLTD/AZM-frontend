import 'package:azaman/services/api_client.dart';
import 'dart:async';
import 'package:azaman/assistant/stock_notebook.dart';
import 'package:azaman/assistant/stock_request.dart';
import 'package:azaman/work/shop/shop_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const milk = StockItem(
  id: 'm',
  name: 'Milk',
  stock: 24,
  threshold: 20,
  sku: 'M',
);
const rice = StockItem(id: 'r', name: 'Rice', stock: 5, threshold: 5);

class _Till implements TillService {
  final answer = Completer<StockItem>();
  int writes = 0;
  int reads = 0;
  @override
  Future<List<StockItem>> lowStock() async {
    reads++;
    return [milk, rice];
  }

  @override
  Future<StockItem> setCount(
    String id,
    int count, {
    required int? expectedStockQty,
  }) {
    expect(id, 'm');
    expect(count, 18);
    expect(expectedStockQty, 24);
    writes++;
    return answer.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('no assumed pack size or contradictory arithmetic', () {
    final request = parseStockRequest(
      'Milk is down by one, three cartons left',
    )!;
    expect(
      StockReview.prepare(parseStockRequest('milk down by one')!, milk),
      isNull,
    );
    for (final size in [null, 0, -1, 4, 99999999]) {
      expect(StockReview.prepare(request, milk, units: size), isNull);
    }
    expect(StockReview.prepare(request, milk, units: 6)!.after, 18);
    expect(StockReview.prepare(request, rice, units: 6), isNull);
    expect(
      StockReview.prepare(parseStockRequest('Milk down by 25')!, milk),
      isNull,
    );
    expect(StockReview.prepare(parseStockRequest('Rice 0')!, rice)!.after, 0);
    expect(StockReview.prepare(parseStockRequest('Rice 5')!, rice), isNull);
    expect(
      StockReview.prepare(
        request,
        const StockItem(id: 'm', name: 'Milk'),
        units: 6,
      ),
      isNull,
    );
    expect(
      StockReview.matches(request, const StockItem(id: 'x', name: 'Milkshake')),
      isFalse,
    );
  });

  late _Till till;
  late bool allowed;
  late int refreshed;
  Future<void> tap(WidgetTester t, String label) async {
    final target = find.text(label);
    await t.ensureVisible(target);
    await t.tap(target);
    await t.pump();
  }

  Future<void> stageMilk(WidgetTester t) async {
    allowed = true;
    refreshed = 0;
    till = _Till();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StockNotebook(
              store: 'Main shop',
              service: till,
              authorized: () => allowed,
              refresh: () => refreshed++,
            ),
          ),
        ),
      ),
    );
    await t.enterText(
      find.byType(TextField),
      'Milk down by one, three cartons left',
    );
    await tap(t, 'Check stock');
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, '6');
    await tap(t, 'Milk');
    await t.pumpAndSettle();
    expect(find.textContaining('24 → 18'), findsOneWidget);
    expect(find.textContaining('Low stock ·'), findsOneWidget);
    expect(till.writes, 0);
  }

  testWidgets(
    'two drafts, one confirmation, no early success or double write',
    (t) async {
      await stageMilk(t);
      await t.enterText(find.byType(TextField), 'Rice 2');
      await tap(t, 'Check stock');
      await t.pumpAndSettle();
      await tap(t, 'Rice');
      await t.pumpAndSettle();
      expect(find.textContaining('5 → 2'), findsOneWidget);
      await tap(t, 'Confirm 18 units');
      await tap(t, 'Confirm 18 units');
      expect(till.writes, 1);
      await Navigator.maybePop(t.element(find.byType(StockNotebook)));
      await t.pump();
      expect(find.byType(StockNotebook), findsOneWidget);
      expect(find.textContaining('18 saved'), findsNothing);
      till.answer.complete(const StockItem(id: 'm', name: 'Milk', stock: 18));
      await t.pumpAndSettle();
      expect(find.textContaining('18 saved'), findsOneWidget);
      expect(refreshed, 1);
      await tap(t, 'Remove');
      expect(find.text('Review counts'), findsNothing);
    },
  );
  testWidgets('changed workplace or rights prevent submit', (t) async {
    await stageMilk(t);
    allowed = false;
    await tap(t, 'Confirm 18 units');
    expect(till.writes, 0);
  });
  testWidgets(
    'lost reply removes the pending write and asks for verification',
    (t) async {
      await stageMilk(t);
      await tap(t, 'Confirm 18 units');
      till.answer.completeError(TimeoutException('lost'));
      await t.pumpAndSettle();
      expect(find.textContaining('Count unconfirmed'), findsOneWidget);
      expect(find.text('Confirm 18 units'), findsNothing);
      expect(refreshed, 1);
    },
  );

  testWidgets('stale review requires a fresh count', (t) async {
    await stageMilk(t);
    await tap(t, 'Confirm 18 units');
    till.answer.completeError(
      ApiException(statusCode: 409, message: 'changed'),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('Stock changed'), findsOneWidget);
    expect(find.text('Confirm 18 units'), findsNothing);
    expect(till.writes, 1);
    expect(refreshed, 1);
  });

  testWidgets('a repeat cannot silently replace a draft', (t) async {
    await stageMilk(t);
    await t.enterText(find.byType(TextField), 'Milk 12');
    await tap(t, 'Check stock');
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Milk').first);
    await t.tap(find.text('Milk').first);
    await t.pumpAndSettle();
    expect(find.textContaining('Already listed'), findsOneWidget);
    expect(find.text('Confirm 12 units'), findsNothing);
    expect(find.text('Confirm 18 units'), findsOneWidget);
    expect(till.writes, 0);
  });

  testWidgets('a change without a remaining count never reads or writes', (
    t,
  ) async {
    await stageMilk(t);
    await t.enterText(find.byType(TextField), 'Rice down by one');
    await tap(t, 'Check stock');
    await t.pumpAndSettle();
    expect(find.textContaining('How many are left?'), findsOneWidget);
    expect(till.reads, 1);
    expect(till.writes, 0);
  });
}
