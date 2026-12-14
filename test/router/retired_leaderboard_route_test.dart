// The people leaderboard was taken off (owner decision, 14 Dec 2026: no
// ranking of people for now). An old `/leaderboard` link or push must open
// Home, never a crash or a dead page.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/router/app_router.dart' show createAppRouter;

class _AnyState implements GoRouterState {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('/leaderboard is a redirect to Home, with no screen behind it', (
    tester,
  ) async {
    final router = createAppRouter();
    addTearDown(router.dispose);

    final matches = router.configuration.routes
        .whereType<GoRoute>()
        .where((r) => r.path == '/leaderboard')
        .toList();
    expect(matches, hasLength(1));
    final route = matches.single;
    expect(route.builder, isNull);
    expect(route.pageBuilder, isNull);
    expect(route.redirect, isNotNull);

    late BuildContext context;
    await tester.pumpWidget(
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    );
    expect(await route.redirect!(context, _AnyState()), '/home');
  });
}
