import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/chat/chat_message_list.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ChatMessage _message(int n) => ChatMessage(
  id: 'm$n',
  localId: 'm$n',
  senderId: '2',
  isMe: false,
  text: 'Message $n',
  kind: MessageKind.text,
  timestamp: DateTime.utc(2026, 12, 1, 0, n),
  status: MessageStatus.sent,
);

void main() {
  late ScrollController controller;
  late ValueNotifier<List<ChatMessage>> rows;
  final newest = find.byKey(const ValueKey('chat_to_newest'));

  Future<void> open(WidgetTester tester, double gap) async {
    SharedPreferences.setMockInitialValues({});
    final theme = ThemeProvider();
    addTearDown(theme.dispose);
    controller = ScrollController();
    addTearDown(controller.dispose);
    rows = ValueNotifier([for (int n = 30; n > 0; n--) _message(n)]);
    addTearDown(rows.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<List<ChatMessage>>(
            valueListenable: rows,
            builder: (context, messages, _) => ChatMessageList(
              controller: controller,
              messages: messages,
              hasMore: false,
              padding: EdgeInsets.only(bottom: gap),
              tone: ChatTone.of(theme),
              itemBuilder: (context, i) => SizedBox(
                height: messages[i].id == 'm31' ? 156 : 54,
                child: Text(messages[i].text),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  for (final gap in [8.0, 32.0]) {
    testWidgets('arrival during a short history drag keeps the row under '
        'the finger with a $gap bottom gap', (tester) async {
      await open(tester, gap);
      final reading = find.text('Message 26');
      final drag = await tester.startGesture(tester.getCenter(reading));
      await drag.moveBy(const Offset(0, 20));
      await drag.moveBy(const Offset(0, 24));
      await tester.pump();
      expect(controller.offset, inExclusiveRange(0, 50));
      final place = tester.getTopLeft(reading);

      rows.value = [_message(31), ...rows.value];
      await tester.pump();
      expect(tester.getTopLeft(reading), place);
      expect(newest, findsOneWidget);

      // An older page and another incoming message arrive together.
      rows.value = [_message(32), ...rows.value, _message(0)];
      await tester.pump();
      expect(tester.getTopLeft(reading), place);
      await drag.cancel();
      await tester.pumpAndSettle();
      await tester.tap(newest);
      await tester.pumpAndSettle();
      expect(controller.offset, 0);
      expect(newest, findsNothing);
      expect(find.text('Message 32').hitTestable(), findsOneWidget);
    });
  }

  testWidgets('idle near the end still follows new messages', (tester) async {
    await open(tester, 8);
    controller.jumpTo(5);
    await tester.pumpAndSettle();
    rows.value = [_message(31), ...rows.value];
    await tester.pumpAndSettle();
    expect(newest, findsNothing);
    expect(find.text('Message 31').hitTestable(), findsOneWidget);
  });
}
