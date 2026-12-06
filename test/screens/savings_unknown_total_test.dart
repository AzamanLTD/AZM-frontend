// The savings screen never turns "unknown" into 0, never measures a goal
// against an invented target, and never shows a figure while money is locked.
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/savings_overview_provider.dart';
import 'package:azaman/screens/savings_screen.dart';
import 'package:azaman/widgets/home/money_privacy.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/money_access_test_support.dart';

class _Static extends SavingsOverviewNotifier {
  _Static(this.data);
  final Map<String, dynamic> data;
  @override
  Future<SavingsOverview> build() async => SavingsOverview(data);
}

class _Failing extends SavingsOverviewNotifier {
  @override
  Future<SavingsOverview> build() async => throw Exception('offline');
}

Future<void> _pump(
  WidgetTester tester, {
  required SavingsOverviewNotifier Function() overview,
  bool unlocked = true,
}) async {
  SharedPreferences.setMockInitialValues({'azaman_theme': 0});
  final container = ProviderContainer(
    overrides: [
      authProvider.overrideWith((ref) => AuthProvider()),
      savingsOverviewProvider.overrideWith(overview),
      if (unlocked) unlockedMoneyAccess(),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: SavingsScreen()),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

void main() {
  testWidgets('a missing total is a dash, not 0.00', (tester) async {
    await _pump(tester, overview: () => _Static({'goals': const []}));
    expect(find.text('—'), findsOneWidget);
    expect(find.text('0.00'), findsNothing);
  });

  testWidgets('a failed load says so instead of showing 0 and no goals', (
    tester,
  ) async {
    await _pump(tester, overview: _Failing.new);
    expect(find.text('—'), findsOneWidget);
    expect(find.text('0.00'), findsNothing);
    expect(find.byKey(const ValueKey('savings-load-failed')), findsOneWidget);
    expect(find.byKey(const ValueKey('savings-goals-failed')), findsOneWidget);
    expect(find.text('Add'), findsNothing);
  });

  testWidgets('a known total and goal progress show when unlocked', (
    tester,
  ) async {
    await _pump(
      tester,
      overview: () => _Static({
        'totalSavedGhs': 3200.0,
        'goals': const [
          {'name': 'Rent', 'currentAmountGhs': 510, 'targetAmountGhs': 1000},
          {'name': 'Trip', 'currentAmountGhs': 40},
        ],
      }),
    );
    expect(find.text('3,200.00'), findsOneWidget);
    expect(find.text('51%'), findsOneWidget);
    // The goal without a target gets no percent, not "4000%" or "0%".
    expect(find.textContaining('%'), findsOneWidget);
  });

  testWidgets('locked: the total is masked and no goal percent is drawn', (
    tester,
  ) async {
    await _pump(
      tester,
      unlocked: false,
      overview: () => _Static({
        'totalSavedGhs': 3200.0,
        'goals': const [
          {'name': 'Rent', 'currentAmountGhs': 510, 'targetAmountGhs': 1000},
        ],
      }),
    );
    expect(find.text(kRedactedMoney), findsOneWidget);
    expect(find.text('3,200.00'), findsNothing);
    expect(find.textContaining('%'), findsNothing);
  });
}
