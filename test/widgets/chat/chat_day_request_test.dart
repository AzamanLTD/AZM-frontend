import 'dart:async';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/chat/chat_day_navigator.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/chat_date_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('a late page cannot lock another date or finish its jump', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final theme = ThemeProvider();
    addTearDown(theme.dispose);
    final first = DateTime(2025, 12, 31, 23, 59);
    final second = DateTime(2026, 1, 1);
    final visible = ValueNotifier(first);
    addTearDown(visible.dispose);
    final pages = [Completer<void>(), Completer<void>()];
    final requests = <DateTime>[];
    final pill = find.byKey(const ValueKey('chat_day_jump'));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<DateTime>(
            valueListenable: visible,
            builder: (_, date, _) => ChatDayPill(
              day: date,
              tone: ChatTone.of(theme),
              onNewDay: () {},
              onJump: (day) {
                requests.add(day);
                return pages[requests.length - 1].future;
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(pill);
    await tester.pump();
    visible.value = DateUtils.dateOnly(first);
    await tester.pump();
    await tester.tap(pill);
    expect(requests, [first]);

    visible.value = second;
    await tester.pump();
    expect(find.text(chatDayLabel(second)), findsOneWidget);
    await tester.tap(pill);
    await tester.pump();
    expect(requests, [first, second]);
    pages.first.complete();
    await tester.pump();
    await tester.tap(pill);
    expect(requests, [first, second]);
    expect(find.text('Finding...'), findsOneWidget);
    pages.last.complete();
    await tester.pumpAndSettle();
    expect(find.text(chatDayLabel(second)), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
