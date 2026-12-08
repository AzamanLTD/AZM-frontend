import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/widgets/inbox/inbox_action_pills.dart';
import 'package:azaman/widgets/inbox/inbox_swipe_row.dart';

class _Log {
  int send = 0, mute = 0, archive = 0, tap = 0;
}

Future<_Log> _pump(
  WidgetTester tester, {
  bool canSend = true,
  bool muted = false,
  ValueNotifier<String?>? openRow,
}) async {
  // A phone-wide row: the long-swipe point is a share of the width.
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final log = _Log();
  Widget row(String id) => InboxSwipeRow(
    key: ValueKey('row-$id'),
    rowId: id,
    openRow: openRow,
    muted: muted,
    archived: false,
    onMute: () => log.mute++,
    onArchive: () => log.archive++,
    onSend: canSend ? () => log.send++ : null,
    child: GestureDetector(
      onTap: () => log.tap++,
      child: SizedBox(height: 76, child: Center(child: Text('chat $id'))),
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: Column(children: [row('a'), row('b')])),
    ),
  );
  return log;
}

void main() {
  final rowA = find.byKey(const ValueKey('row-a'));

  testWidgets('a long swipe right sends straight away', (tester) async {
    final log = await _pump(tester);
    await tester.drag(rowA, const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(log.send, 1);
    expect(log.archive, 0);
  });

  testWidgets('a short swipe right leaves Send showing; tapping it sends', (
    tester,
  ) async {
    final log = await _pump(tester);
    await tester.drag(rowA, const Offset(70, 0));
    await tester.pumpAndSettle();
    expect(log.send, 0);
    expect(find.byKey(const ValueKey('inbox_swipe_send')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('inbox_swipe_send')));
    await tester.pumpAndSettle();
    expect(log.send, 1);
  });

  testWidgets('a short swipe left shows Mute and Archive', (tester) async {
    final log = await _pump(tester);
    await tester.drag(rowA, const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inbox_swipe_mute')), findsOneWidget);
    expect(find.byKey(const ValueKey('inbox_swipe_archive')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('inbox_swipe_mute')));
    await tester.pumpAndSettle();
    expect(log.mute, 1);
    expect(find.byKey(const ValueKey('inbox_swipe_mute')), findsNothing);
  });

  testWidgets('a long swipe left archives; nothing deletes', (tester) async {
    final log = await _pump(tester);
    await tester.drag(rowA, const Offset(-320, 0));
    await tester.pumpAndSettle();
    expect(log.archive, 1);
    expect(find.text('Delete'), findsNothing);
  });

  testWidgets('a group row has no right swipe', (tester) async {
    final log = await _pump(tester, canSend: false);
    await tester.drag(rowA, const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(log.send, 0);
    expect(find.byKey(const ValueKey('inbox_swipe_send')), findsNothing);
  });

  testWidgets('an open row closes on tap and when another row opens', (
    tester,
  ) async {
    final open = ValueNotifier<String?>(null);
    final log = await _pump(tester, openRow: open);
    await tester.drag(rowA, const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(open.value, 'a');

    // The first tap on an open row closes it instead of opening the chat.
    await tester.tap(find.byKey(const ValueKey('inbox_swipe_close_a')));
    await tester.pumpAndSettle();
    expect(log.tap, 0);
    expect(open.value, isNull);

    await tester.drag(rowA, const Offset(-120, 0));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const ValueKey('row-b')),
      const Offset(-120, 0),
    );
    await tester.pumpAndSettle();
    expect(open.value, 'b');
    expect(find.byKey(const ValueKey('inbox_swipe_close_a')), findsNothing);
  });

  testWidgets('every swipe action is also a semantics action', (tester) async {
    final handle = tester.ensureSemantics();
    final log = await _pump(tester, muted: true);
    final node = tester.getSemantics(find.text('chat a'));
    final labels = <String>[
      for (final id in node.getSemanticsData().customSemanticsActionIds ?? [])
        CustomSemanticsAction.getAction(id)!.label!,
    ];
    expect(labels, containsAll(['Send money', 'Unmute', 'Archive']));
    expect(log.send, 0);
    handle.dispose();
  });

  test('white icons read on every action colour', () {
    for (final a in InboxAction.values) {
      final l = a.color.computeLuminance();
      final contrast = (1.0 + 0.05) / (l + 0.05);
      expect(contrast, greaterThanOrEqualTo(4.5), reason: a.name);
    }
  });
}
