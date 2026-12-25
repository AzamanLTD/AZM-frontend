// POST-MERGE CORRECTIVE PASS — canonical routing.
//
// * Activity Details, the trade fallback, and View Deposit dispatch
//   through the CANONICAL GoRouter locations (AzRoutes), never bare
//   MaterialPageRoutes — proven behaviorally by landing on sentinel
//   screens registered at the real registry paths.
// (What the launcher announces and how its mark fills: nav_bubble_test.dart.)
import '../support/money_access_test_support.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/transaction_history_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/widgets/home/activity_actions.dart';

TransactionRecord _record(
  String rawType, {
  double amountUsdc = -1,
  Map<String, dynamic> metadata = const {},
  String? providerRef,
}) {
  return TransactionRecord(
    id: 'txn-$rawType',
    rawType: rawType,
    amountUsdc: amountUsdc,
    status: 'COMPLETED',
    createdAt: DateTime(2026, 10, 1, 12),
    metadata: metadata,
    providerRef: providerRef,
  );
}

/// Sentinel screen standing in for the real destinations: what matters is
/// WHICH canonical location the router lands on, not the screen itself.
class _Sentinel extends StatelessWidget {
  const _Sentinel(this.tag);
  final String tag;

  /// Renders the tag — for these tests the route builder passes the
  /// STATE'S OWN location, so the visible text proves which canonical
  /// location the router actually landed on.
  @override
  Widget build(BuildContext context) =>
      Scaffold(body: Center(child: Text(tag)));
}

class _DispatchHost extends StatelessWidget {
  const _DispatchHost(this.record);

  final TransactionRecord record;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: ElevatedButton(
        onPressed: () => ActivityActionResolver.dispatch(context, record),
        child: const Text('dispatch'),
      ),
    ),
  );
}

Future<void> _pumpDispatchHost(
  WidgetTester tester,
  TransactionRecord record,
) async {
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(path: '/', builder: (c, s) => _DispatchHost(record)),
      GoRoute(
        path: AzRoutes.accountActivity,
        builder: (c, s) => _Sentinel(s.uri.toString()),
      ),
      GoRoute(
        path: '/deposit',
        name: AzRouteNames.deposit,
        builder: (c, s) => _Sentinel(s.uri.toString()),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [unlockedMoneyAccess()],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
}

void main() {
  // Tapping the Plus trigger runs the unlock flow, which hydrates the member's
  // saved method from SharedPreferences before it reads it. Without a mock
  // store the platform channel never answers here, so the flow's bounded wait
  // would still be pending when the test ends. A real, empty store keeps these
  // contracts measuring the launcher rather than a timeout.
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('activity actions dispatch through the canonical router', () {
    testWidgets('Details lands on /account/activity — not a '
        'MaterialPageRoute', (tester) async {
      // An unmappable raw type resolves to the Details fallback.
      await _pumpDispatchHost(
        tester,
        _record('SYSTEM_MAINTENANCE', amountUsdc: 0),
      );

      await tester.tap(find.text('dispatch'));
      await tester.pumpAndSettle();

      expect(
        find.text(AzRoutes.accountActivity),
        findsOneWidget,
        reason:
            'the sentinel reached via the canonical location '
            'renders it — Details went through the router, not a '
            'MaterialPageRoute',
      );
    });

    testWidgets('View Deposit lands on /deposit (the fiat-default '
        'canonical route)', (tester) async {
      await _pumpDispatchHost(tester, _record('DEPOSIT_FIAT', amountUsdc: 5));

      await tester.tap(find.text('dispatch'));
      await tester.pumpAndSettle();

      // AzRoutes.deposit() with no parameters — the query string stays
      // empty, so the route's own fiat-default builder behavior is
      // preserved exactly.
      expect(
        find.text(AzRoutes.deposit()),
        findsOneWidget,
        reason:
            'View Deposit landed on the canonical /deposit '
            'location with no query parameters — the fiat-default '
            'behavior',
      );
    });

    testWidgets('an old trade record with a reference lands on '
        '/account/activity (no trade route exists)', (tester) async {
      await _pumpDispatchHost(
        tester,
        _record('TRADE', metadata: {'tradeId': 'tx-9'}, providerRef: null),
      );

      await tester.tap(find.text('dispatch'));
      await tester.pumpAndSettle();

      expect(
        find.text(AzRoutes.accountActivity),
        findsOneWidget,
        reason: 'the trade screens are gone, so a trade opens its details',
      );
    });

    testWidgets('trade fallback without a reference lands on '
        '/account/activity, canonically', (tester) async {
      await _pumpDispatchHost(
        tester,
        _record('P2P', amountUsdc: 3, providerRef: null),
      );

      await tester.tap(find.text('dispatch'));
      await tester.pumpAndSettle();

      expect(
        find.text(AzRoutes.accountActivity),
        findsOneWidget,
        reason:
            'the no-reference trade fallback is the canonical '
            'activity screen, reached through the router',
      );
    });
  });

  group('source contracts — no canonical-bypass regressions', () {
    test('the + launcher Add Cash action pushes the canonical '
        'deposit route', () {
      // (2026-10-21, Workstream G) the launcher wire set moved out of
      // main.dart into lib/widgets/home/home_plus_actions.dart — an
      // extracted, testable IA builder. The canonical-route contract is
      // unchanged; the pin now reads the extracted module AND keeps a
      // main.dart guard so the wire can never silently drift back into
      // the bootstrap file.
      final source = File(
        'lib/widgets/home/home_plus_actions.dart',
      ).readAsStringSync();
      expect(
        source,
        contains('context.push(AzRoutes.deposit())'),
        reason: 'Add Cash goes through the route registry',
      );
      expect(
        source,
        isNot(
          contains(
            "pushWithVerticalTransition(\n                        context,\n                        const DepositScreen",
          ),
        ),
        reason: 'the old imperative deposit helper is gone',
      );
      final bootstrap = File('lib/main.dart').readAsStringSync();
      expect(
        bootstrap,
        isNot(contains('const DepositScreen')),
        reason: 'main.dart must not construct deposit screen imperatively',
      );
    });

    test('activity_actions.dart: Details and Deposit navigate through '
        'AzRoutes; the migrated screens are no longer constructed here', () {
      final source = File(
        'lib/widgets/home/activity_actions.dart',
      ).readAsStringSync();
      expect(source, contains('AzRoutes.accountActivity'));
      expect(source, contains('AzRoutes.deposit()'));
      expect(
        source,
        isNot(contains('const AccountActivityScreen(')),
        reason:
            'the details screen is reached by location, not by '
            'constructing it over the router',
      );
      expect(
        source,
        isNot(contains('const DepositScreen(')),
        reason: 'the deposit screen is reached by location too',
      );
      // WORKSTREAMS B + C (integrated) — Send and Withdraw are both
      // canonical rise locations now (/send, /withdraw): the activity
      // row routes by location for both, never by constructing either
      // screen over the router.
      expect(source, contains('AzRoutes.send('));
      expect(source, contains('AzRoutes.withdraw()'));
      expect(
        source,
        isNot(contains('SendMoneyScreen')),
        reason:
            'the send surface is reached through AzRoutes.send(), '
            'never constructed imperatively',
      );
      expect(
        source,
        isNot(contains('WithdrawalScreen')),
        reason:
            'the withdrawal surface is reached through AzRoutes.withdraw(), '
            'never constructed imperatively',
      );
    });
  });
}
