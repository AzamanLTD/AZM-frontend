// =============================================================================
// AZAMAN — RECEIVE → REQUEST HAND-OFF
//
// Receive shows the member's code. Asking for a set amount is the Pay screen's
// Request mode, so Receive carries one "Request an amount" action that opens
// it. The composer itself (single person, split, link with QR) is covered by
// test/send/pay_modes_test.dart; the contact picker states live in the
// recipient sheet's own suites.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/screens/receive_screen.dart';

void _phoneSize(WidgetTester tester, {Size size = const Size(420, 920)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({'azaman_theme': 1}));

  testWidgets('the Request action opens the Pay screen in Request mode', (
    tester,
  ) async {
    _phoneSize(tester);
    String? opened;
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, __) => const ReceiveScreen()),
        GoRoute(
          path: '/send',
          builder: (_, state) {
            opened = state.uri.toString();
            return const Scaffold(body: Text('pay'));
          },
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(child: MaterialApp.router(routerConfig: router)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.byKey(const ValueKey('receive-request-toggle')));
    await tester.pumpAndSettle();
    expect(opened, contains('mode=request'));
  });

  testWidgets('receive details and the Request action clear the home '
      'indicator inset on a 430x932 viewport', (tester) async {
    _phoneSize(tester, size: const Size(430, 932));
    tester.view.padding = const FakeViewPadding(bottom: 34);
    addTearDown(tester.view.resetPadding);

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: ReceiveScreen())),
    );
    await tester.pump();

    final button = tester.renderObject(
      find.byKey(const ValueKey('receive-request-toggle')),
    ) as RenderBox;
    expect(
      button.localToGlobal(Offset.zero).dy + button.size.height,
      lessThan(932 - 34),
      reason: 'the Request action must sit above the inset',
    );

    final finder = find.textContaining('For a set amount');
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find
          .descendant(
            of: find.byType(SingleChildScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    final box = tester.renderObject(finder) as RenderBox;
    expect(
      box.localToGlobal(Offset.zero).dy + box.size.height,
      lessThan(932 - 34 - button.size.height),
      reason: 'the last receive-details content must clear the action',
    );
  });
}
