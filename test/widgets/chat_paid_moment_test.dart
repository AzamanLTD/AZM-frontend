// Getting paid in chat lands like a checkout: once, only when fresh, only
// once the money has actually landed, and never under reduced motion.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/widgets/az_paid_drop.dart';
import 'package:azaman/widgets/chat/chat_paid_moment.dart';

void main() {
  final moving = find.byKey(const ValueKey('az-paid-drop-moving'));
  final now = DateTime(2026, 12, 9, 12);

  Widget host({
    required String id,
    bool landed = true,
    DateTime? at,
    bool reduced = false,
  }) => MediaQuery(
    data: MediaQueryData(disableAnimations: reduced),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: ChatPaidMoment(
          momentKey: id,
          at: at ?? now.subtract(const Duration(minutes: 2)),
          landed: landed,
          now: now,
          child: const SizedBox(key: Key('card'), width: 120, height: 60),
        ),
      ),
    ),
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    PaidMomentLedger.instance.resetForTest();
    await PaidMomentLedger.instance.ready();
  });

  testWidgets('a fresh payment drops in once, never again', (tester) async {
    await tester.pumpWidget(host(id: 'transfer:1'));
    expect(moving, findsOneWidget);
    await tester.pumpAndSettle();
    expect(moving, findsNothing);
    expect(find.byKey(const Key('card')), findsOneWidget);

    // Leave the chat and come back: no replay.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(host(id: 'transfer:1'));
    expect(find.byType(AzPaidDrop), findsNothing);
    expect(moving, findsNothing);
  });

  testWidgets('old money stays still', (tester) async {
    await tester.pumpWidget(
      host(id: 'transfer:old', at: now.subtract(const Duration(days: 5))),
    );
    expect(find.byType(AzPaidDrop), findsNothing);
    expect(moving, findsNothing);
  });

  testWidgets('not landed yet: still; drops the moment it lands', (
    tester,
  ) async {
    await tester.pumpWidget(host(id: 'bill-pay:7', landed: false));
    expect(find.byType(AzPaidDrop), findsNothing);

    await tester.pumpWidget(host(id: 'bill-pay:7'));
    expect(moving, findsOneWidget);
    await tester.pumpAndSettle();
    expect(moving, findsNothing);
  });

  testWidgets('reduced motion: shown still', (tester) async {
    await tester.pumpWidget(host(id: 'transfer:2', reduced: true));
    await tester.pumpAndSettle();
    expect(moving, findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('first card after launch waits for the ledger, then drops', (
    tester,
  ) async {
    PaidMomentLedger.instance.resetForTest();
    await tester.pumpWidget(host(id: 'transfer:3'));
    // Held in place, invisible, until the ledger answers.
    expect(find.byKey(const Key('card')), findsOneWidget);
    await tester.pump();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byType(AzPaidDrop), findsOneWidget);
    expect(moving, findsNothing);
  });
}
