// The action pills scroll sideways by design: six pills do not fit a 360dp
// phone, so there the row runs round without an end. A pill cut by the screen
// edge must read as "more this way", so the row fades out at whichever edge
// still has pills beyond it. Assistive navigation gets the row with an end.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/inbox/inbox_action_pills.dart';
import 'package:azaman/widgets/inbox/inbox_tone.dart';

Future<void> _pump(
  WidgetTester tester, {
  required double width,
  bool inHeader = false,
  List<InboxAction> actions = InboxAction.values,
}) async {
  tester.view.physicalSize = Size(width, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: InboxActionPills(
          tone: InboxTone.of(ThemeProvider()),
          onAction: (_) {},
          actions: actions,
          inHeader: inHeader,
        ),
      ),
    ),
  );
  await tester.pump();
}

(bool, bool) _fades(WidgetTester tester) {
  final fade = tester.widget<InboxPillsFade>(find.byType(InboxPillsFade));
  return (fade.left, fade.right);
}

void _assistiveNavigation(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(accessibleNavigation: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

void main() {
  testWidgets('one money trigger dispatches the chosen action exactly once', (
    tester,
  ) async {
    final picked = <InboxAction>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: InboxActionPills.money(
              tone: InboxTone.of(ThemeProvider()),
              onAction: picked.add,
            ),
          ),
        ),
      ),
    );
    for (final action in [InboxAction.send, InboxAction.request]) {
      await tester.tap(find.byKey(const ValueKey('inbox_money_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action.label));
      await tester.pumpAndSettle();
      expect(find.text(action.label), findsNothing);
    }
    expect(picked, [InboxAction.send, InboxAction.request]);
  });

  testWidgets('Send and Request fit the narrowest chat header', (t) async {
    await _pump(t, width: 110, inHeader: true);
    for (final action in ['send', 'request']) {
      final rect = t.getRect(find.byKey(ValueKey('inbox_action_$action')));
      expect(rect.width, greaterThanOrEqualTo(48));
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(110));
    }
  });
  testWidgets('a row that does not fit runs on in both directions', (
    tester,
  ) async {
    await _pump(tester, width: 360);
    final row = find.byType(Scrollable);
    final state = tester.state<ScrollableState>(row);
    expect(state.position.axis, Axis.horizontal);
    expect(state.position.maxScrollExtent, double.infinity);
    expect(state.position.minScrollExtent, double.negativeInfinity);
    expect(_fades(tester), (true, true));

    // The first pill starts whole, clear of the fade.
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('inbox_action_send'))).dx,
      InboxActionPills.fadeWidth,
    );

    for (final (drag, past) in [(-3000.0, 2500.0), (6000.0, -2500.0)]) {
      await tester.drag(row, Offset(drag, 0));
      await tester.pumpAndSettle();
      expect(state.position.pixels * past.sign, greaterThan(past.abs()));
      expect(
        find
            .byWidgetPredicate(
              (w) => switch (w.key) {
                ValueKey(value: final String k) =>
                  k.startsWith('inbox_action_') && !k.contains('pills'),
                _ => false,
              },
            )
            .hitTestable(),
        findsWidgets,
        reason: 'pills keep coming',
      );
      expect(_fades(tester), (true, true));
      expect(
        tester.state(row),
        same(state),
        reason: 'scrolling never rebuilds the row from scratch',
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a pill that has come round again does the same action', (
    tester,
  ) async {
    final taps = <InboxAction>[];
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InboxActionPills(
            tone: InboxTone.of(ThemeProvider()),
            onAction: taps.add,
          ),
        ),
      ),
    );
    for (final (key, step) in [
      ('inbox_action_send@1', -60.0),
      ('inbox_action_susu@-1', 60.0),
    ]) {
      final pill = find.byKey(ValueKey(key)).hitTestable();
      for (var i = 0; i < 60 && pill.evaluate().isEmpty; i++) {
        await tester.drag(find.byType(Scrollable), Offset(step, 0));
        await tester.pumpAndSettle();
      }
      await tester.tap(pill);
      await tester.pumpAndSettle();
    }
    expect(taps, [InboxAction.send, InboxAction.susu]);
  });

  testWidgets('assistive navigation: each action once, fading at the right', (
    tester,
  ) async {
    _assistiveNavigation(tester);
    await _pump(tester, width: 360);

    expect(_fades(tester), (false, true));
    // The row really does scroll: it is a design, not an overflow.
    final list = tester.widget<ListView>(find.byType(ListView));
    expect(list.scrollDirection, Axis.horizontal);
    expect(tester.takeException(), isNull);
  });

  testWidgets('scrolling to the end moves the fade to the left edge', (
    tester,
  ) async {
    _assistiveNavigation(tester);
    await _pump(tester, width: 360);
    final row = tester.state(find.byType(Scrollable));

    await tester.drag(find.byType(ListView), const Offset(-2000, 0));
    await tester.pumpAndSettle();
    expect(_fades(tester), (true, false));

    await tester.drag(find.byType(ListView), const Offset(-30, 0));
    // Move past the touch threshold before checking the interior fade.
    await tester.drag(find.byType(ListView), const Offset(48, 0));
    await tester.pumpAndSettle();
    expect(_fades(tester), (true, true));
    expect(
      tester.state(find.byType(Scrollable)),
      same(row),
      reason: 'a change of fade never rebuilds the row from scratch',
    );
  });

  testWidgets('a row that fits shows no fade at all', (tester) async {
    await _pump(
      tester,
      width: 600,
      actions: const [InboxAction.send, InboxAction.request],
    );

    expect(_fades(tester), (false, false));
  });

  testWidgets('the pills still tap through the fade', (tester) async {
    InboxAction? tapped;
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InboxActionPills(
            tone: InboxTone.of(ThemeProvider()),
            onAction: (a) => tapped = a,
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('inbox_action_send')));
    expect(tapped, InboxAction.send);
  });
}
