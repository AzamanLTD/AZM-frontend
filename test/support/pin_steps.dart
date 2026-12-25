import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/widgets/security/pin_change_steps.dart';

/// The boxes of one step of a PIN change: 'current', 'choose' or 'again'.
Finder pinStep(String step) => find.byKey(ValueKey('pin-change-$step'));

/// Types a PIN at the step that is open, and lets the answer arrive.
Future<void> typePin(WidgetTester tester, String step, String pin) async {
  expect(pinStep(step), findsOneWidget, reason: 'the page asks for "$step"');
  await tester.enterText(pinStep(step), pin);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

/// The new PIN, twice.
Future<void> typeNewPin(WidgetTester tester, String pin) async {
  await typePin(tester, 'choose', pin);
  await typePin(tester, 'again', pin);
}

/// The PIN of today, the word that it is right, and the new PIN twice.
Future<void> changePin(
  WidgetTester tester, {
  String current = '1234',
  String next = '5824',
}) async {
  await typePin(tester, 'current', current);
  await tester.pump(PinChangeSteps.sayRight);
  await tester.pump(const Duration(milliseconds: 350));
  await typeNewPin(tester, next);
}
