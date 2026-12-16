// The workplace switcher: absent with one job, a picker with several, and a
// pick moves the whole hub to that job.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/widgets/worker/workplace_switcher.dart';

const _eat = Workplace(
  id: 'eat',
  businessName: "Chef Abby's",
  vertical: 'Eat',
  roleLabel: 'General manager',
);
const _stay = Workplace(
  id: 'stay',
  businessName: 'Labadi Beach Suites',
  vertical: 'Stay',
  roleLabel: 'General manager',
);

Widget _host(List<Workplace> jobs, ProviderContainer container) =>
    UncontrolledProviderScope(
      container: container,
      child: Consumer(
        builder: (context, ref, _) {
          final colors = ref.watch(themeProvider).colors;
          return MaterialApp(
            home: Scaffold(body: WorkplaceSwitcher(colors: colors)),
          );
        },
      ),
    );

ProviderContainer _container(List<Workplace> jobs) => ProviderContainer(
  overrides: [
    myWorkplacesProvider.overrideWith((ref) async => jobs),
    myEmployeeProvider.overrideWith((ref) async => null),
    workerDashboardProvider.overrideWith((ref) async => null),
    staffAccessProvider.overrideWith((ref) async => null),
  ],
);

void main() {
  testWidgets('one job: there is nothing to switch', (tester) async {
    final c = _container([_eat]);
    addTearDown(c.dispose);
    await tester.pumpWidget(_host([_eat], c));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('workplace-switcher')), findsNothing);
  });

  testWidgets('several jobs: shows the first, and a pick moves the hub', (
    tester,
  ) async {
    final c = _container([_eat, _stay]);
    addTearDown(c.dispose);
    await tester.pumpWidget(_host([_eat, _stay], c));
    await tester.pumpAndSettle();
    expect(find.text("Chef Abby's"), findsOneWidget);
    expect(find.text('Eat · General manager'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('workplace-switcher')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('workplace-stay')));
    await tester.pumpAndSettle();

    expect(c.read(activeWorkplaceProvider), 'stay');
    expect(find.text('Labadi Beach Suites'), findsOneWidget);
    expect(find.text('Stay · General manager'), findsOneWidget);
  });
}
