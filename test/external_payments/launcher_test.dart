import 'package:azaman/widgets/home/home_plus_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets('Phase one sends users only to manual payment records', (
    tester,
  ) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Material(
            child: Column(
              children: [
                for (final action in buildHomePlusActions(
                  context,
                  externalRecords: true,
                  isWaiting: (_) => true,
                ))
                  TextButton(
                    onPressed: action.onTap,
                    child: Text(action.label),
                  ),
              ],
            ),
          ),
        ),
        for (final path in ['/send', '/payment-requests'])
          GoRoute(
            path: path,
            builder: (_, state) => Text(state.uri.toString()),
          ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    expect(find.byType(TextButton), findsNWidgets(3));
    for (final pair in {
      'Send': '/send',
      'Request': '/send?mode=request',
      'Records': '/payment-requests',
    }.entries) {
      await tester.tap(find.text(pair.key));
      await tester.pumpAndSettle();
      expect(find.text(pair.value), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
    }
  });
}
