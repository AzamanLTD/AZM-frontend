import 'dart:async';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/screens/marketplace/my_orders_screen.dart';
import 'package:azaman/services/business_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Orders extends Fake implements BusinessService {
  final requests = <Completer<OrderPage>>[];
  final cursors = <String?>[];
  @override
  Future<OrderPage> getMyOrders({int limit = 20, String? cursor}) {
    cursors.add(cursor);
    final request = Completer<OrderPage>();
    requests.add(request);
    return request.future;
  }
}

OrderPage _page(String id, {String? next, bool active = false}) => (
  orders: [
    BusinessOrder(
      id: id,
      businessProfileId: 'shop',
      orderRef: id,
      title: 'Order $id',
      customerId: 1,
      status: active ? BusinessOrderStatus.paid : BusinessOrderStatus.completed,
      amountUsdc: 1,
      amountGhs: '10',
      createdAt: DateTime.utc(2026),
    ),
  ],
  hasMore: next != null,
  nextCursor: next,
);

void main() {
  late _Orders api;
  late MyOrdersNotifier notifier;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    api = _Orders();
    notifier = MyOrdersNotifier(api);
  });
  test('a delivery refresh invalidates an older outstanding page', () async {
    final first = notifier.load();
    api.requests.first.complete(_page('one', next: 'two'));
    await first;
    final old = notifier.loadMore();
    final fresh = notifier.load();
    api.requests.last.complete(_page('new'));
    await fresh;
    api.requests[1].complete(_page('old'));
    await old;
    expect(notifier.state.orders.single.id, 'new');
  });
  test('overlapping orders and repeated cursors stop pagination', () async {
    final first = notifier.load();
    api.requests.first.complete(_page('one', next: 'two'));
    await first;
    final next = notifier.loadMore();
    api.requests.last.complete(_page('one', next: 'two', active: true));
    await next;
    expect(notifier.state.orders.single.status, BusinessOrderStatus.paid);
    await notifier.loadMore();
    expect(api.requests, hasLength(2));
    expect(notifier.state.error, isNotNull);
  });
  testWidgets('retry and find older active orders without leaving the filter', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [myOrdersProvider.overrideWith((ref) => notifier)],
        child: const MaterialApp(home: MyOrdersScreen()),
      ),
    );
    api.requests.single.completeError(Exception('offline'));
    await tester.pumpAndSettle();
    expect(find.text('No orders here'), findsNothing);
    await tester.tap(find.text('Retry'));
    api.requests.last.complete(_page('finished', next: 'older'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Active'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load older orders'));
    api.requests.last.completeError(Exception('offline'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry'));
    api.requests.last.complete(_page('current', active: true));
    await tester.pumpAndSettle();
    expect(api.cursors, [null, null, 'older', 'older']);
    expect(find.text('Order current'), findsOneWidget);
    expect(find.text('Order finished'), findsNothing);
  });
}
