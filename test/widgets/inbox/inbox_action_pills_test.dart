// The action pills scroll sideways by design: six pills do not fit a 360dp
// phone. A pill cut by the screen edge must read as "more this way", so the
// row fades out at whichever edge still has pills beyond it.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/inbox/inbox_action_pills.dart';
import 'package:azaman/widgets/inbox/inbox_tone.dart';

Future<void> _pump(
  WidgetTester tester, {
  required double width,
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
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('at 360dp the row scrolls on and fades at the right edge', (
    tester,
  ) async {
    await _pump(tester, width: 360);

    expect(find.byKey(const ValueKey('inbox_action_pills_fade_-R')), findsOne);
    // The row really does scroll: it is a design, not an overflow.
    final list = tester.widget<ListView>(find.byType(ListView));
    expect(list.scrollDirection, Axis.horizontal);
    expect(tester.takeException(), isNull);
  });

  testWidgets('scrolling to the end moves the fade to the left edge', (
    tester,
  ) async {
    await _pump(tester, width: 360);

    await tester.drag(find.byType(ListView), const Offset(-2000, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inbox_action_pills_fade_L-')), findsOne);

    await tester.drag(find.byType(ListView), const Offset(-30, 0));
    await tester.drag(find.byType(ListView), const Offset(15, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inbox_action_pills_fade_LR')), findsOne);
  });

  testWidgets('a row that fits shows no fade at all', (tester) async {
    await _pump(
      tester,
      width: 600,
      actions: const [InboxAction.send, InboxAction.request],
    );

    expect(find.byKey(const ValueKey('inbox_action_pills_fade_--')), findsOne);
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
