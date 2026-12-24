import 'package:azaman/services/after_opening.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const frame = Duration(milliseconds: 16);

  Future<void> run(WidgetTester tester, Duration span) async {
    for (var t = Duration.zero; t < span; t += frame) {
      await tester.pump(frame);
    }
  }

  testWidgets('work waits for the opening movement to end', (tester) async {
    final arrival = AnimationController(
      vsync: tester,
      duration: const Duration(milliseconds: 600),
    );
    addTearDown(arrival.dispose);
    arrival.forward();
    var worked = 0;
    afterOpening(() => worked++);
    await run(tester, const Duration(milliseconds: 400));
    expect(worked, 0);
    await run(tester, const Duration(milliseconds: 400));
    expect(worked, 1);
    await run(tester, const Duration(seconds: 3));
    expect(worked, 1);
  });

  testWidgets('it runs on the next frame when nothing moves', (tester) async {
    var worked = 0;
    afterOpening(() => worked++);
    await tester.pump(frame);
    expect(worked, 1);
  });

  testWidgets('something that never stops moving does not hold it back', (
    tester,
  ) async {
    final endless = AnimationController(
      vsync: tester,
      duration: const Duration(seconds: 1),
    )..repeat();
    var worked = 0;
    afterOpening(() => worked++);
    await run(tester, const Duration(milliseconds: 1900));
    expect(worked, 0);
    await run(tester, const Duration(milliseconds: 200));
    expect(worked, 1);
    endless.dispose();
  });
}
