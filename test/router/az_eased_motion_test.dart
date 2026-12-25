// A page's movement is eased by one pair of curves for as long as it is there.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/router/back_aware_route.dart';

void main() {
  testWidgets('the same curves are used on every frame, they follow a new '
      'animation, and nothing keeps listening once the page is gone', (
    tester,
  ) async {
    final first = AnimationController(
      vsync: tester,
      duration: const Duration(milliseconds: 200),
    );
    final other = AnimationController(vsync: tester, value: 1);
    final below = AnimationController(vsync: tester);
    addTearDown(() {
      first.dispose();
      other.dispose();
      below.dispose();
    });
    final seen = <Animation<double>>{};
    late Animation<double> eased;
    Widget page(Animation<double> animation) => ListenableBuilder(
      listenable: first,
      builder: (_, __) => AzEasedMotion(
        animation: animation,
        secondaryAnimation: below,
        curve: Curves.easeOutCubic,
        builder: (_, a, __) {
          seen.add(eased = a);
          return const SizedBox();
        },
      ),
    );

    await tester.pumpWidget(page(first));
    first.forward();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(seen, hasLength(1));
    expect(eased.value, Curves.easeOutCubic.transform(first.value));

    await tester.pumpWidget(page(other));
    expect(eased.value, 1);

    final last = eased as CurvedAnimation;
    await tester.pumpWidget(const SizedBox());
    expect(last.isDisposed, isTrue);
    first.stop();
  });
}
