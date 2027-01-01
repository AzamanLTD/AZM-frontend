// The small physical touches of a conversation: a bubble settling, corners
// that tighten inside a run, ticks that only follow the status they are given,
// and a typing indicator that respects Full, Lite and Still.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/chat/chat_motion.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';
import 'package:azaman/widgets/typing_indicator_bubble.dart';

import '../../support/fixed_tier_support.dart';
import 'package:hugeicons_pro/hugeicons.dart';

ChatMessage _msg({
  String id = 'm1',
  bool me = true,
  DateTime? at,
  MessageStatus status = MessageStatus.sent,
  MessageKind kind = MessageKind.text,
}) => ChatMessage(
  id: id,
  localId: id,
  senderId: me ? '1' : '2',
  isMe: me,
  text: 'Hello',
  kind: kind,
  timestamp: at ?? DateTime.now(),
  status: status,
);

Widget _host(AzTier tier, Widget child, {bool reduceMotion = false}) =>
    ProviderScope(
      overrides: [fixedTier(tier)],
      child: MaterialApp(
        builder: (context, c) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: reduceMotion),
          child: c!,
        ),
        home: Scaffold(body: Center(child: child)),
      ),
    );

void main() {
  group('ChatRun', () {
    final t = DateTime(2026, 12, 15, 10);

    test('same sender, close in time: one run', () {
      expect(
        ChatRun.joins(
          _msg(at: t),
          _msg(id: 'm2', at: t.add(const Duration(minutes: 1))),
        ),
        isTrue,
      );
    });

    test('different sender, long gap or another day: not a run', () {
      expect(
        ChatRun.joins(_msg(at: t), _msg(id: 'm2', me: false, at: t)),
        isFalse,
      );
      expect(
        ChatRun.joins(
          _msg(at: t),
          _msg(id: 'm2', at: t.add(const Duration(minutes: 9))),
        ),
        isFalse,
      );
      expect(
        ChatRun.joins(
          _msg(at: t),
          _msg(id: 'm2', at: t.add(const Duration(days: 1))),
        ),
        isFalse,
      );
    });

    test('cards, deleted messages and missing neighbours never join', () {
      expect(ChatRun.joins(_msg(at: t), null), isFalse);
      expect(
        ChatRun.joins(
          _msg(at: t),
          _msg(id: 'm2', at: t, kind: MessageKind.billPayRequest),
        ),
        isFalse,
      );
      final gone = _msg(id: 'm3', at: t)..isDeleted = true;
      expect(ChatRun.joins(_msg(at: t), gone), isFalse);
    });

    test('tight corners sit on the sender side', () {
      final mine = ChatRun.radius(
        isMe: true,
        joinsOlder: true,
        joinsNewer: false,
        full: 20,
      );
      expect(mine.topRight.x, kChatRunCorner);
      expect(mine.bottomRight.x, 20);
      expect(mine.topLeft.x, 20);
      final theirs = ChatRun.radius(
        isMe: false,
        joinsOlder: false,
        joinsNewer: true,
        full: 20,
      );
      expect(theirs.bottomLeft.x, kChatRunCorner);
      expect(theirs.topLeft.x, 20);
      expect(theirs.topRight.x, 20);
    });
  });

  group('freshness', () {
    test('only a message from the last few seconds is fresh', () {
      final now = DateTime(2026, 12, 15, 10);
      expect(chatMessageIsFresh(_msg(at: now), now: now), isTrue);
      expect(
        chatMessageIsFresh(
          _msg(at: now.subtract(const Duration(hours: 2))),
          now: now,
        ),
        isFalse,
      );
      expect(
        chatMessageIsFresh(
          _msg(at: now, status: MessageStatus.failed),
          now: now,
        ),
        isFalse,
      );
    });
  });

  testWidgets(
    'a nearby outgoing bubble starts at the send tip and settles once',
    (tester) async {
      final button = GlobalKey();
      final bubble = GlobalKey();
      var sent = false;
      await tester.pumpWidget(
        _host(
          AzTier.full,
          StatefulBuilder(
            builder: (context, update) => Stack(
              children: [
                if (sent)
                  Positioned(
                    bottom: 68,
                    right: 16,
                    child: ChatBubbleSettle(
                      animate: true,
                      isMe: true,
                      child: SizedBox(key: bubble, width: 100, height: 36),
                    ),
                  ),
                Positioned(
                  bottom: 8,
                  right: 12,
                  child: GestureDetector(
                    key: button,
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      ChatLaunch.fromButton(button.currentContext!);
                      update(() => sent = true);
                    },
                    child: const SizedBox.square(dimension: 48),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      final tip = tester.getCenter(find.byKey(button)) + const Offset(7, -7);
      await tester.tap(find.byKey(button));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final first = tester.getBottomRight(find.byKey(bubble));
      expect((tip - first).distance, lessThan(10));
      expect(ChatLaunch.take(button.currentContext!), isNull);
      await tester.pumpAndSettle();
      expect(
        tester.getBottomRight(find.byKey(bubble)).dy,
        lessThan(first.dy - 18),
      );
    },
  );

  group('ChatBubbleSettle', () {
    Future<void> pumpSettle(
      WidgetTester tester,
      AzTier tier, {
      required bool animate,
      bool reduceMotion = false,
    }) => tester.pumpWidget(
      _host(
        tier,
        const ChatBubbleSettle(
          animate: true,
          isMe: true,
          child: SizedBox(key: ValueKey('body'), width: 80, height: 30),
        ),
        reduceMotion: reduceMotion,
      ),
    );

    testWidgets('Full: starts lifted and small, then settles in place', (
      tester,
    ) async {
      await pumpSettle(tester, AzTier.full, animate: true);
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.byType(Transform), findsWidgets);
      final early = tester.widget<Opacity>(find.byType(Opacity).first).opacity;
      expect(early, lessThan(1));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(Opacity), findsNothing);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('Lite: a fade only, no movement', (tester) async {
      await pumpSettle(tester, AzTier.lite, animate: true);
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.byType(Opacity), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ChatBubbleSettle),
          matching: find.byType(Transform),
        ),
        findsNothing,
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(Opacity), findsNothing);
    });

    testWidgets('Still: the bubble is simply there', (tester) async {
      await pumpSettle(tester, AzTier.still, animate: true);
      expect(find.byType(Opacity), findsNothing);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('reduced motion beats an explicit Full', (tester) async {
      await pumpSettle(tester, AzTier.full, animate: true, reduceMotion: true);
      expect(find.byType(Opacity), findsNothing);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('not fresh: no wrapper at all', (tester) async {
      await tester.pumpWidget(
        _host(
          AzTier.full,
          const ChatBubbleSettle(
            animate: false,
            isMe: false,
            child: SizedBox(width: 80, height: 30),
          ),
        ),
      );
      expect(find.byType(Opacity), findsNothing);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('ChatTicks', () {
    Widget ticks(MessageStatus s, AzTier tier) => Consumer(
      builder: (context, ref, _) {
        final theme = ref.watch(themeProvider);
        return ChatTicks(
          status: s,
          tone: ChatTone.of(theme),
          danger: Colors.red,
        );
      },
    );

    testWidgets('each state has its own spoken label', (tester) async {
      final handle = tester.ensureSemantics();
      for (final s in MessageStatus.values) {
        await tester.pumpWidget(_host(AzTier.still, ticks(s, AzTier.still)));
        await tester.pump();
        expect(find.bySemanticsLabel(chatStatusLabel(s)), findsOneWidget);
      }
      handle.dispose();
    });

    testWidgets('it only follows the status it is given', (tester) async {
      await tester.pumpWidget(
        _host(AzTier.full, ticks(MessageStatus.sending, AzTier.full)),
      );
      await tester.pump(const Duration(seconds: 3));
      // Nothing moves on its own: a sending bubble stays on the clock.
      expect(find.byIcon(HugeIconsStroke.clock01), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse);

      await tester.pumpWidget(
        _host(AzTier.full, ticks(MessageStatus.sent, AzTier.full)),
      );
      await tester.pump(const Duration(milliseconds: 60));
      // The pop is under way, then it is over.
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byIcon(HugeIconsStroke.clock01), findsNothing);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('Still switches state instantly', (tester) async {
      await tester.pumpWidget(
        _host(AzTier.still, ticks(MessageStatus.sending, AzTier.still)),
      );
      await tester.pumpWidget(
        _host(AzTier.still, ticks(MessageStatus.read, AzTier.still)),
      );
      await tester.pump();
      expect(find.byIcon(HugeIconsStroke.clock01), findsNothing);
    });
  });

  group('PremiumMessageBubble', () {
    Future<BorderRadius> radiusOf(
      WidgetTester tester, {
      bool older = false,
      bool newer = false,
    }) async {
      await tester.pumpWidget(
        _host(
          AzTier.still,
          PremiumMessageBubble(
            message: _msg(at: DateTime(2026, 12, 1)),
            myUserId: 1,
            joinsOlder: older,
            joinsNewer: newer,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      final body = tester.widget<AnimatedContainer>(
        find.byKey(const ValueKey('message_bubble_body')),
      );
      return (body.decoration! as BoxDecoration).borderRadius! as BorderRadius;
    }

    testWidgets('a lone bubble stays fully rounded', (tester) async {
      final r = await radiusOf(tester);
      expect(r.topRight, r.topLeft);
      expect(r.bottomRight, r.bottomLeft);
    });

    testWidgets('inside a run the corners next to its neighbours tighten', (
      tester,
    ) async {
      final r = await radiusOf(tester, older: true, newer: true);
      expect(r.topRight.x, kChatRunCorner);
      expect(r.bottomRight.x, kChatRunCorner);
      expect(r.topLeft.x, greaterThan(kChatRunCorner));
    });

    testWidgets('history does not animate in', (tester) async {
      await tester.pumpWidget(
        _host(
          AzTier.full,
          PremiumMessageBubble(
            message: _msg(at: DateTime(2026, 12, 1)),
            myUserId: 1,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.byType(ChatBubbleSettle), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ChatBubbleSettle),
          matching: find.byType(Opacity),
        ),
        findsNothing,
      );
    });
  });

  group('TypingBubble', () {
    Widget typing() => Consumer(
      builder: (context, ref, _) =>
          TypingBubble(colors: ref.watch(themeProvider).colors),
    );

    testWidgets('Full bounces, with a ticker running', (tester) async {
      await tester.pumpWidget(_host(AzTier.full, typing()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isTrue);
    });

    testWidgets('Lite breathes, with a ticker running', (tester) async {
      await tester.pumpWidget(_host(AzTier.lite, typing()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isTrue);
    });

    testWidgets('Still and reduced motion: three still dots, no ticker', (
      tester,
    ) async {
      await tester.pumpWidget(_host(AzTier.still, typing()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpWidget(_host(AzTier.full, typing(), reduceMotion: true));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isFalse);
    });
  });
}
