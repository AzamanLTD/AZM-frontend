// Saving a bill leads to paying it. A bill that was just looked up and saved,
// and that can be paid in the app, opens its pay screen in place of the add
// screen; one that cannot be paid here goes back to where the member was.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/screens/bills/bills_add_account_screen.dart';
import 'package:azaman/services/bills/bills_gateway.dart';

class _Gateway extends UnavailableBillsGateway {
  _Gateway({required this.canPay});

  final bool canPay;

  @override
  bool get isDemo => false;

  @override
  Future<List<Biller>> billers({String? categoryId}) async => const [
    Biller(
      id: 'b1',
      categoryId: 'electricity',
      name: 'Test Power',
      identifierLabel: 'Meter number',
      canLookup: true,
      identifierHint: 'Try 1234',
    ),
  ];

  @override
  Future<BillLookup> lookup({
    required String billerId,
    required String identifier,
  }) async => const BillLookup(
    billerId: 'b1',
    billerName: 'Test Power',
    identifierMasked: '•••• 5678',
    holderName: 'AMA MENSAH',
  );

  @override
  Future<SavedBillAccount> saveAccount({
    required String billerId,
    required String identifier,
    String? alias,
    int? reminderDayOfMonth,
  }) async => SavedBillAccount(
    id: 'a1',
    billerId: billerId,
    billerName: 'Test Power',
    categoryId: 'electricity',
    identifierMasked: '•••• 5678',
    holderName: 'AMA MENSAH',
    verificationStatus: 'VERIFIED',
    alias: alias,
    canQuote: canPay,
    canPay: canPay,
  );
}

Future<void> _save(WidgetTester tester, {required bool canPay}) async {
  await tester.binding.setSurfaceSize(const Size(420, 2000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => TextButton(
                onPressed: () => context.push('/bills/add'),
                child: const Text('open add'),
              ),
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/bills/add',
        builder: (_, _) => const BillsAddAccountScreen(),
      ),
      GoRoute(
        path: '/bills/pay/:accountId',
        builder: (_, state) =>
            Scaffold(body: Text('pay ${state.pathParameters['accountId']}')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        billsGatewayProvider.overrideWithValue(_Gateway(canPay: canPay)),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.tap(find.text('open add'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Test Power'));
  await tester.pump();
  await tester.enterText(find.byType(TextField).first, '12345678');
  await tester.tap(find.text('Look it up'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.text('Save this bill'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a saved bill that can be paid opens its pay screen', (
    tester,
  ) async {
    await _save(tester, canPay: true);
    expect(find.text('pay a1'), findsOneWidget);
    expect(find.text('Add a bill'), findsNothing);
  });

  testWidgets('a saved bill that cannot be paid here goes back', (
    tester,
  ) async {
    await _save(tester, canPay: false);
    expect(find.text('pay a1'), findsNothing);
    expect(find.text('open add'), findsOneWidget);
  });
}
