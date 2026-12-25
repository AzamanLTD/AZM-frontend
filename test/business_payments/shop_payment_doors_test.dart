// The ways to "Payments to check": shown to those the server lets answer, with
// its own count, and to nobody else.

import 'package:azaman/business_payments/shop_payment.dart';
import 'package:azaman/business_payments/shop_payments_api.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/work/work_session.dart';
import 'package:azaman/work/work_tabs.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/secure_storage_stub.dart';
import '../support/shop_payments_server.dart';

Future<List<String>> _work(
  WidgetTester tester, {
  required ShopPaymentCounts? counts,
}) async {
  stubSecureStorage(token: 'signed-in');
  SharedPreferences.setMockInitialValues({});
  final opened = <String>[];
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          body: WorkToolsTab(
            workplace: const Workplace(
              id: 'shop',
              businessName: 'Madina Mart',
              vertical: 'Other',
              roleLabel: 'Cashier',
            ),
            tone: WorkTone.of(null),
            bottomInset: 0,
          ),
        ),
      ),
      GoRoute(
        path: '/payments-to-check',
        builder: (_, state) {
          opened.add('${state.uri}');
          return const SizedBox();
        },
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        staffAccessProvider.overrideWith(
          (ref) async => StaffAccess(
            business: BusinessProfile.fromJson(const {
              'id': 'b1',
              'businessName': 'Madina Mart',
              'category': 'OTHER',
            }),
            permissions: const {},
          ),
        ),
        shopPaymentCountsProvider.overrideWith((ref, shop) async {
          expect(shop, 'b1');
          return counts;
        }),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return opened;
}

void main() {
  const tile = ValueKey('work-payments-to-check');

  testWidgets('staff who may answer see the count and open the list', (
    tester,
  ) async {
    final opened = await _work(
      tester,
      counts: const ShopPaymentCounts(waiting: 2, refundsOwed: 0),
    );
    expect(find.text('2 payments to check'), findsOneWidget);
    await tester.tap(find.byKey(tile));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(opened.first, '/payments-to-check?business=b1');
  });

  testWidgets('the way stays with nothing to check', (tester) async {
    await _work(
      tester,
      counts: const ShopPaymentCounts(waiting: 0, refundsOwed: 0),
    );
    expect(find.text('Payments to check'), findsOneWidget);
  });

  testWidgets('staff the server refuses see nothing of it', (tester) async {
    await _work(tester, counts: null);
    expect(find.byKey(tile), findsNothing);
  });

  test('a refusal is no count, never a zero', () async {
    stubSecureStorage(token: 'signed-in');
    final server = ShopPaymentsServer([paymentJson()])
      ..before = (_) async =>
          ShopPaymentsServer.refuse(403, 'FORBIDDEN', 'Not yours');
    final scope = ProviderContainer(
      overrides: [
        shopPaymentsApiProvider.overrideWithValue(
          ShopPaymentsApi(client: server.client),
        ),
      ],
    );
    addTearDown(scope.dispose);
    final provider = shopPaymentCountsProvider('biz-1');
    scope.listen(provider, (_, _) {});
    expect(await scope.read(provider.future), isNull);
    server.before = null;
    scope.invalidate(provider);
    expect((await scope.read(provider.future))!.waiting, 1);
  });
}
