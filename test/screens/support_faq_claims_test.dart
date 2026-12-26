// =============================================================================
// SUPPORT / FAQ — claim-integrity tests (PR #155 review §6).
//
// Every FAQ answer must document behaviour that EXISTS in the frontend and
// backend, checked against real code on 2026-10-16:
//   • MoMo deposits are STK-push (services/moolreCollectionService.js —
//     "Send a PIN-push USSD prompt to the payer's phone")
//   • withdrawals arrive at a saved payout destination the user verifies
//     (controllers/withdrawalController.js — savedAccount.isVerified gate),
//     saved as MoMo or crypto wallet (Accounts screen hosts both)
//   • KYC is identity verification via Dojah — the withdrawal path gates on
//     VERIFIED PAYOUT ACCOUNTS, not KYC, and no KYC-linked transaction
//     limits exist, so no "raise limits / unlock withdrawals" promise
//   • AZM ID is AZM-\d{9} (services/identity/identity.service.js); lookup
//     returns exactly { azamanId, displayName, avatar } — never balances
//   • (the P2P escrow answer was removed with the buy-and-sell board, 17 Dec
//     2026)
// This test pins the corrected wording so unsupported promises cannot
// silently return.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/launch/launch_edition.dart'
    show launchEditionServerProvider;
import 'package:azaman/screens/support_screen.dart';

Future<void> _pump(WidgetTester tester, {bool launch = false}) async {
  // Tall surface, so every question can be tapped where it is.
  tester.view.physicalSize = const Size(420, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [launchEditionServerProvider.overrideWith((ref) => launch)],
      child: const MaterialApp(home: SupportScreen()),
    ),
  );
  await tester.pump();
}

const _everyday = [
  'Something is wrong with my order',
  'I cannot sign in',
  'I lost my phone',
  'My identity check failed',
  'Someone is bothering me',
];

/// About features that wait at launch.
const _waiting = [
  'How do deposits work?',
  'Where do withdrawals arrive?',
  'What is my AZM ID?',
  'How do I protect my account?',
];

Future<void> _expandAll(WidgetTester tester) async {
  for (final q in [..._everyday, ..._waiting]) {
    await tester.tap(find.text(q));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('every FAQ item renders its question', (tester) async {
    await _pump(tester);
    await _expandAll(tester);
    for (final q in [..._everyday, ..._waiting]) {
      expect(find.text(q), findsOneWidget, reason: 'lost FAQ: $q');
    }
  });

  testWidgets('FAQ answers carry only VERIFIED claims', (tester) async {
    await _pump(tester);
    await _expandAll(tester);

    // The supported claims stay.
    expect(find.textContaining('STK push'), findsOneWidget);
    expect(find.textContaining('saved payout destination'), findsOneWidget);
    expect(find.textContaining('confirms your identity'), findsOneWidget);
    expect(find.textContaining('never reveals your balance'), findsOneWidget);
    // The buy-and-sell board is gone, so its escrow and dispute answer is too.
    expect(find.textContaining('held in escrow'), findsNothing);
    expect(find.textContaining('open a dispute'), findsNothing);
    expect(find.textContaining('biometric lock'), findsOneWidget);

    // The UNSUPPORTED promises must never render:
    // KYC does NOT raise transaction limits or unlock withdrawals — the
    // withdrawal gate is a verified payout account, not KYC.
    expect(find.textContaining('raises your transaction limits'), findsNothing);
    expect(find.textContaining('enables withdrawals'), findsNothing);
    // Escrow locks at trade acceptance — NOT "the moment you pay".
    expect(find.textContaining('locked the moment you pay'), findsNothing);
  });

  testWidgets('from the sign-in page, only what helps somebody get in', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: SupportScreen(signedOut: true)),
      ),
    );
    await tester.pump();
    expect(find.text('I cannot sign in'), findsOneWidget);
    expect(find.text('I lost my phone'), findsOneWidget);
    expect(find.text('Write to us'), findsOneWidget);
    expect(find.text('Something is wrong with my order'), findsNothing);
    expect(find.text('Early features'), findsNothing);
    expect(find.text('How do deposits work?'), findsNothing);
  });

  testWidgets('at launch only what works at launch is answered', (
    tester,
  ) async {
    await _pump(tester, launch: true);
    for (final q in _everyday) {
      expect(find.text(q), findsOneWidget);
    }
    for (final q in _waiting) {
      expect(find.text(q), findsNothing, reason: q);
    }
    expect(find.textContaining('withdraw'), findsNothing);
    expect(find.textContaining('KYC'), findsNothing);
    expect(find.textContaining('Dojah'), findsNothing);
  });
}
