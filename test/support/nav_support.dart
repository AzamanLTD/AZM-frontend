import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/widgets/navigation/nav_bubble.dart';

/// The launcher in the middle of the bottom bar.
Finder navLauncher() => find.byKey(const ValueKey('nav-launcher'));

/// Puts a finger on the launcher and keeps it there until the mark is full and
/// the actions (or the unlock page) are asked for. The finger is still down.
Future<TestGesture> pressLauncher(WidgetTester tester) async {
  final finger = await tester.startGesture(tester.getCenter(navLauncher()));
  await tester.pump(kNavHoldStarts);
  await tester.pump(kNavHold - kNavHoldStarts);
  await tester.pump(const Duration(milliseconds: 150));
  await tester.pump(const Duration(milliseconds: 16));
  return finger;
}

/// Holds the launcher until it opens and lets go where it was held.
Future<void> holdLauncher(WidgetTester tester) async {
  final finger = await pressLauncher(tester);
  await finger.up();
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}
