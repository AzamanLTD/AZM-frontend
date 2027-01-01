import 'dart:async';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/chat/chat_finder.dart';
import 'package:azaman/widgets/chat/chat_message_list.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/chat_date_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final pill = find.byKey(const ValueKey('chat_day_jump'));
  final today = DateUtils.dateOnly(DateTime.now());

  ChatMessage message(int n, int daysAgo) => ChatMessage(
    id: 'm$n',
    localId: 'm$n',
    senderId: '2',
    isMe: false,
    text: 'Message $n',
    kind: MessageKind.text,
    timestamp: DateTime(today.year, today.month, today.day - daysAgo, 0, n),
    status: MessageStatus.sent,
  );

  late ValueNotifier<List<ChatMessage>> rows;
  late ScrollController controller;
  late bool more;
  late bool failed;

  Future<void> open(
    WidgetTester tester,
    List<ChatMessage> initial, {
    Future<void> Function()? load,
    bool Function()? searching,
    ChatFinder Function()? finder,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final theme = ThemeProvider();
    addTearDown(theme.dispose);
    controller = ScrollController();
    addTearDown(controller.dispose);
    rows = ValueNotifier(initial);
    addTearDown(rows.dispose);
    more = load != null;
    failed = false;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<List<ChatMessage>>(
              valueListenable: rows,
              builder: (_, messages, _) => ChatMessageList(
                controller: controller,
                messages: messages,
                searching: searching?.call() ?? false,
                finder: finder?.call(),
                hasMore: more,
                historyFailed: failed,
                onLoadDayPage: load ?? () async {},
                padding: const EdgeInsets.fromLTRB(4, 52, 4, 8),
                tone: ChatTone.of(theme),
                itemBuilder: (_, i) => SizedBox(
                  height: i % 3 == 0 ? 120 : 60,
                  child: Text(messages[i].text),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  test(
    'relative labels use calendar days and older messages show the year',
    () {
      final now = DateTime(2027, 1, 1, 0, 1);
      expect(chatDayLabel(now.toUtc(), now: now), 'Today');
      expect(
        chatDayLabel(DateTime(2026, 12, 31, 23, 59), now: now),
        'Yesterday',
      );
      expect(chatDayLabel(DateTime(2026, 12, 30), now: now), '30 Dec 2026');
    },
  );

  testWidgets(
    'the date follows the viewport and jumps to the first bubble below it',
    (tester) async {
      await open(tester, [
        for (int i = 60; i > 40; i--) message(i, 0),
        for (int i = 40; i > 20; i--) message(i, 1),
        for (int i = 20; i > 0; i--) message(i, 2),
      ]);
      expect(
        find.descendant(of: pill, matching: find.text('Today')),
        findsOneWidget,
      );
      expect(tester.getSize(pill).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(pill).width, lessThan(260));
      controller.jumpTo(1600);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: pill, matching: find.text('Yesterday')),
        findsOneWidget,
      );
      await tester.tap(pill);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Message 21')).dy, closeTo(52, 1));
      expect(find.text('Yesterday').hitTestable(), findsOneWidget);
      final down = find.byKey(const ValueKey('chat_to_newest'));
      expect(
        find.descendant(of: down, matching: find.byType(Text)),
        findsNothing,
      );
      rows.value = [message(61, 0), ...rows.value];
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: down, matching: find.text('1')),
        findsOneWidget,
      );
      await tester.tap(down);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: pill, matching: find.text('Today')),
        findsOneWidget,
      );
    },
  );

  testWidgets('the day may span pages, including an overlapping page', (
    tester,
  ) async {
    var calls = 0;
    await open(
      tester,
      [for (int i = 200; i > 180; i--) message(i, 0)],
      load: () async {
        calls++;
        if (calls == 1) return;
        more = calls == 2;
        rows.value = [
          ...rows.value,
          if (calls == 2)
            for (int i = 180; i > 10; i--) message(i, 0)
          else ...[message(10, 0), message(9, 1)],
        ];
      },
    );
    await tester.tap(pill);
    await tester.pumpAndSettle();
    expect(calls, 3);
    expect(tester.getTopLeft(find.text('Message 10')).dy, closeTo(52, 1));
  });

  testWidgets('a failed page is not treated as the beginning of history', (
    tester,
  ) async {
    var calls = 0;
    await open(
      tester,
      [for (int i = 30; i > 1; i--) message(i, 0)],
      load: () async {
        failed = ++calls == 1;
        more = false;
        rows.value = [...rows.value, if (!failed) message(1, 0)];
      },
    );
    await tester.tap(pill);
    await tester.pumpAndSettle();
    expect(controller.offset, 0);
    expect(find.textContaining('Could not reach the start'), findsOneWidget);
    await tester.tap(pill);
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(tester.getTopLeft(find.text('Message 1')).dy, closeTo(52, 1));
  });

  testWidgets(
    'a replacement finder can jump to its first result even with the same request count',
    (tester) async {
      final first = ChatFinder();
      final next = ChatFinder();
      addTearDown(first.dispose);
      addTearDown(next.dispose);
      var finder = first;
      await open(tester, [
        for (int i = 60; i > 0; i--) message(i, 0),
      ], finder: () => finder);
      first.show('m45');
      await tester.pumpAndSettle();
      expect(find.text('Message 45'), findsOneWidget);
      next.show('m4');
      finder = next;
      rows.value = [...rows.value];
      await tester.pumpAndSettle();
      expect(find.text('Message 4'), findsOneWidget);
      expect(find.text('Message 45'), findsNothing);
      first.show('m55');
      await tester.pumpAndSettle();
      expect(find.text('Message 4'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    },
  );

  for (final interruption in ['inline search', 'app switch']) {
    testWidgets(
      'a late history page cannot move the reader after $interruption',
      (tester) async {
        final pending = Completer<void>();
        var searching = false;
        await open(
          tester,
          [for (int i = 30; i > 1; i--) message(i, 0)],
          searching: () => searching,
          load: () async {
            await pending.future;
            more = false;
            rows.value = [...rows.value, message(1, 0)];
          },
        );
        await tester.tap(pill);
        await tester.pump();
        if (interruption == 'inline search') {
          searching = true;
          rows.value = [...rows.value];
        } else {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
        }
        await tester.pump();
        pending.complete();
        await tester.pumpAndSettle();
        expect(rows.value.last.id, 'm1');
        expect(find.text('Message 1'), findsNothing);
        expect(find.text('Message 30'), findsOneWidget);
      },
    );
  }

  testWidgets('a user drag supersedes an in-flight search for the day', (
    tester,
  ) async {
    final pending = Completer<void>();
    var calls = 0;
    await open(
      tester,
      [for (int i = 30; i > 1; i--) message(i, 0)],
      load: () async {
        calls++;
        await pending.future;
        more = false;
        rows.value = [...rows.value, message(1, 0)];
      },
    );
    await tester.tap(pill);
    await tester.pump();
    await tester.tap(pill);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 200));
    await tester.pump();
    pending.complete();
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('Message 1'), findsNothing);
    expect(controller.offset, greaterThan(0));
  });
}
