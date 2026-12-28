import 'package:azaman/models/chat_message.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fixed_tier_support.dart';

void main() {
  const heart = '\u2764\ufe0f';
  final chip = find.byKey(const ValueKey('reaction-$heart'));
  final details = find.byKey(const ValueKey('reaction_participants'));
  late List<String> sent;
  setUp(() => sent = []);
  Widget host({
    int viewer = 1,
    String id = 'm1',
    Map<int, String> names = const {2: 'Ama', 3: 'member_12345678abcd'},
    List<int> ids = const [1, 2, 3, 45678],
  }) => ProviderScope(
    overrides: [fixedTier(AzTier.still)],
    child: MaterialApp(
      home: Scaffold(
        body: Center(
          child: PremiumMessageBubble(
            message: ChatMessage(
              id: id,
              localId: id,
              senderId: '2',
              isMe: false,
              text: 'Hello',
              kind: MessageKind.text,
              timestamp: DateTime.utc(2025),
              status: MessageStatus.sent,
              reactions: {heart: ids},
            ),
            myUserId: viewer,
            reactionNames: names,
            onReact: (id, emoji) => sent.add(emoji),
          ),
        ),
      ),
    ),
  );
  testWidgets('hold names participants without reacting and tap still reacts', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    expect(tester.getSize(chip).shortestSide, greaterThanOrEqualTo(48));
    expect(details, findsNothing);
    await tester.longPress(chip);
    await tester.pump();
    expect(sent, isEmpty);
    expect(
      tester.widget<Text>(details).data,
      'You \u00b7 Ama \u00b7 \u2014 \u00b7 \u2014',
    );
    await tester.longPress(chip);
    await tester.pump();
    expect(details, findsNothing);
    await tester.tap(chip);
    await tester.pump(const Duration(milliseconds: 400));
    expect(sent, [heart]);
  });
  testWidgets(
    'live removal, changed account and recycled rows cannot retain names',
    (tester) async {
      await tester.pumpWidget(host());
      await tester.longPress(chip);
      await tester.pump();
      await tester.pumpWidget(host(names: const {}, ids: const [2]));
      expect(tester.widget<Text>(details).data, '\u2014');
      await tester.pumpWidget(host(viewer: 9));
      expect(details, findsNothing);
      await tester.longPress(chip);
      await tester.pump();
      expect(details, findsOneWidget);
      await tester.pumpWidget(host(viewer: 9, id: 'm2'));
      expect(details, findsNothing);
    },
  );
}
