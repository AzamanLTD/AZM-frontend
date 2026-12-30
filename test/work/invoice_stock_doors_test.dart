// The ways to the invoices and to the stock in Work: there for whoever may see
// them, the stock in a shop only.

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/work/work_tabs.dart';
import 'package:azaman/work/team_chat.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/secure_storage_stub.dart';

Future<List<String>> _work(
  WidgetTester tester, {
  required String kind,
  required Set<String> rights,
  bool team = false,
  String accessId = 'b1',
}) async {
  stubSecureStorage(token: 'signed-in');
  SharedPreferences.setMockInitialValues({});
  // Tall, so the whole list is built.
  tester.view.physicalSize = const Size(400, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final opened = <String>[];
  const shop = Workplace(
    id: 'b1',
    businessName: 'Osu Mart',
    vertical: 'Shop',
    roleLabel: 'Manager',
  );
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          body: team
              ? WorkTeamTab(
                  workplace: shop,
                  tone: WorkTone.of(null),
                  bottomInset: 0,
                )
              : WorkToolsTab(
                  workplace: shop,
                  tone: WorkTone.of(null),
                  bottomInset: 0,
                ),
        ),
      ),
      for (final page in [
        '/business-invoices',
        '/business-stock',
        '/business-delivery',
        '/business-money',
        '/business-fuel',
      ])
        GoRoute(
          path: page,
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
        colleaguesProvider.overrideWith((ref, id) async => const <Colleague>[]),
        staffAccessProvider.overrideWith(
          (ref) async => StaffAccess(
            business: BusinessProfile.fromJson({
              'id': accessId,
              'businessName': 'Osu Mart',
              'category': kind,
            }),
            permissions: rights,
          ),
        ),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return opened;
}

Future<void> _tap(WidgetTester tester, Finder tile) async {
  await tester.ensureVisible(tile);
  await tester.pump();
  await tester.tap(tile);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  final invoices = find.byKey(const ValueKey('work-invoices'));
  final stock = find.byKey(const ValueKey('work-stock'));

  testWidgets('storefront managers open delivery for this shop', (
    tester,
  ) async {
    final opened = await _work(
      tester,
      kind: 'RETAIL',
      rights: {'storefront.manage'},
    );
    await _tap(tester, find.byKey(const ValueKey('work-delivery')));
    expect(opened.first, '/business-delivery?business=b1');
  });

  testWidgets('restaurant managers can reach service settings for this venue', (
    tester,
  ) async {
    final opened = await _work(
      tester,
      kind: 'FOOD_BEVERAGE',
      rights: {'storefront.manage'},
    );
    expect(find.text('Choose how customers can order ahead'), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('work-delivery')));
    expect(opened.first, '/business-delivery?business=b1');
  });

  testWidgets('a previous venue cannot offer its settings on a new shift', (
    tester,
  ) async {
    await _work(
      tester,
      kind: 'FOOD_BEVERAGE',
      rights: {'storefront.manage'},
      accessId: 'other-venue',
    );
    expect(find.byKey(const ValueKey('work-delivery')), findsNothing);
  });

  testWidgets('order readers cannot change delivery options', (tester) async {
    await _work(tester, kind: 'RETAIL', rights: {'orders.view'});
    expect(find.byKey(const ValueKey('work-delivery')), findsNothing);
  });

  testWidgets('the finance reader opens the selected workplace ledger', (
    tester,
  ) async {
    final opened = await _work(
      tester,
      kind: 'RETAIL',
      rights: {'finance.view'},
      team: true,
    );
    expect(find.text('View the monthly breakdown'), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('work-money')));
    expect(opened.first, '/business-money?business=b1');
  });
  testWidgets('invoice access alone cannot open the ledger', (tester) async {
    await _work(tester, kind: 'RETAIL', rights: {'invoices.view'}, team: true);
    expect(find.byKey(const ValueKey('work-money')), findsNothing);
  });
  testWidgets('price management is only available at an authorised station', (
    tester,
  ) async {
    final opened = await _work(
      tester,
      kind: 'FUEL',
      rights: {'fuel.board.manage'},
    );
    await _tap(tester, find.byKey(const ValueKey('work-fuel-board')));
    expect(opened.first, '/business-fuel?business=b1');
  });
  testWidgets('a shared cashier role cannot open station prices in a shop', (
    tester,
  ) async {
    await _work(tester, kind: 'RETAIL', rights: {'fuel.board.manage'});
    expect(find.byKey(const ValueKey('work-fuel-board')), findsNothing);
  });
  for (final right in ['invoices.view', 'invoices.manage']) {
    testWidgets('$right opens the invoices, in any business', (tester) async {
      final opened = await _work(
        tester,
        kind: 'HOSPITALITY',
        rights: {right},
        team: true,
      );
      await _tap(tester, invoices);
      expect(opened.first, '/business-invoices?business=b1');
    });
  }

  testWidgets('who runs the shop opens the stock', (tester) async {
    final opened = await _work(
      tester,
      kind: 'RETAIL',
      rights: const {'retail.manage'},
    );
    await _tap(tester, stock);
    expect(opened.first, '/business-stock?business=b1');
  });

  testWidgets('without the right there is no way to the invoices', (
    tester,
  ) async {
    await _work(tester, kind: 'RETAIL', rights: const {}, team: true);
    expect(invoices, findsNothing);
  });

  testWidgets('a hotel has no shop stock', (tester) async {
    await _work(tester, kind: 'HOSPITALITY', rights: const {'retail.manage'});
    expect(stock, findsNothing);
  });
}
