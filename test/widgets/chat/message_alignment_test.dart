import 'package:azaman/models/chat_message.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/group_chat/group_mentions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../support/fixed_tier_support.dart';

void main() {
  testWidgets(
    'group reactions sit inline and leave the face with the message',
    (tester) async {
      Future<void> pump({required bool reacted, bool narrow = false}) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [fixedTier(AzTier.still)],
            child: MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: narrow ? 220 : 390,
                  child: PremiumMessageBubble(
                    message: ChatMessage(
                      id: 'm',
                      localId: 'm',
                      senderId: '2',
                      senderUsername: 'Ama',
                      isMe: false,
                      text: narrow ? 'A longer note to the whole table' : 'Hi',
                      kind: MessageKind.text,
                      timestamp: DateTime.utc(2026),
                      status: MessageStatus.sent,
                      reactions: reacted
                          ? const {
                              'K': [3],
                            }
                          : const {},
                    ),
                    myUserId: 1,
                    showSenderName: true,
                    showAvatar: true,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      final message = find.byKey(const ValueKey('message_bubble_body'));
      final face = find.byType(ChatAvatar);
      final chip = find.byKey(const ValueKey('reaction-K'));
      await pump(reacted: false);
      final before = tester.getSize(find.byType(PremiumMessageBubble)).height;
      await pump(reacted: true);
      expect(tester.getSize(find.byType(PremiumMessageBubble)).height, before);
      expect(tester.getRect(face).bottom, tester.getRect(message).bottom);
      expect(
        tester.getRect(chip).left,
        greaterThanOrEqualTo(tester.getRect(message).right),
      );
      expect(tester.getSize(chip).shortestSide, greaterThanOrEqualTo(48));
      await pump(reacted: true, narrow: true);
      expect(tester.getRect(face).bottom, tester.getRect(message).bottom);
      expect(
        tester.getRect(chip).top,
        greaterThanOrEqualTo(tester.getRect(message).bottom),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a bound group mention opens its profile inside a reactive message',
    (tester) async {
      int? opened;
      var reactions = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [fixedTier(AzTier.still)],
          child: MaterialApp(
            home: Scaffold(
              body: GroupMentions(
                handles: const {},
                bindings: const {'@ama': 3},
                byId: const {3: (name: 'Ama', photo: null)},
                sentAt: DateTime.utc(2026),
                onOpen: (id, _) => opened = id,
                child: PremiumMessageBubble(
                  message: ChatMessage(
                    id: 'm',
                    localId: 'm',
                    senderId: '2',
                    isMe: false,
                    text: 'Hello @ama!',
                    kind: MessageKind.text,
                    timestamp: DateTime.utc(2026),
                    status: MessageStatus.sent,
                  ),
                  myUserId: 1,
                  showAvatar: true,
                  onReact: (_, _) => reactions++,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(MentionPill));
      await tester.pump(const Duration(milliseconds: 400));
      expect(opened, 3);
      expect(reactions, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('one sticker reaction shares the timestamp row', (tester) async {
    Widget row(String id, bool reacted) => PremiumMessageBubble(
      key: ValueKey(id),
      message: ChatMessage(
        id: id,
        localId: id,
        senderId: '1',
        isMe: true,
        text: '',
        stickerAssetPath: 'assets/stickers/packs/BoysClub-01.tgs',
        kind: MessageKind.sticker,
        timestamp: DateTime.utc(2026),
        status: MessageStatus.sent,
        reactions: reacted
            ? const {
                'K': [1],
              }
            : const {},
      ),
      myUserId: 1,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [fixedTier(AzTier.still)],
        child: MaterialApp(
          home: Scaffold(
            body: Column(children: [row('first', true), row('next', false)]),
          ),
        ),
      ),
    );
    final delta =
        tester.getSize(find.byKey(const ValueKey('first'))).height -
        tester.getSize(find.byKey(const ValueKey('next'))).height;
    expect(delta, lessThan(18));
    expect(
      tester.getSize(find.byKey(const ValueKey('reaction-K'))).shortestSide,
      greaterThanOrEqualTo(48),
    );
  });

  for (final mine in [true, false]) {
    testWidgets(
      'Single emoji stays above the time and the reaction stays attached, outgoing $mine',
      (tester) async {
        const heart = '\u2764\uFE0F';
        await tester.pumpWidget(
          ProviderScope(
            overrides: [fixedTier(AzTier.still)],
            child: MaterialApp(
              home: Scaffold(
                body: Center(
                  child: PremiumMessageBubble(
                    message: ChatMessage(
                      id: 'abc',
                      localId: 'abc',
                      senderId: mine ? '1' : '2',
                      isMe: mine,
                      text: heart,
                      kind: MessageKind.text,
                      timestamp: DateTime.utc(2026),
                      status: MessageStatus.sent,
                      reactions: const {
                        'K': [1],
                      },
                    ),
                    myUserId: 1,
                  ),
                ),
              ),
            ),
          ),
        );
        final emoji = tester.getRect(
          find.byWidgetPredicate(
            (w) => w is RichText && w.text.toPlainText() == heart,
          ),
        );
        final time = tester.getRect(find.byKey(const ValueKey('emoji_time')));
        final chip = tester.getRect(
          find.byKey(const ValueKey('reaction_chip_K')),
        );
        expect(time.top, closeTo(emoji.bottom, 1));
        expect(
          mine ? time.right : time.left,
          closeTo(mine ? emoji.right : emoji.left, 1),
        );
        expect(chip.top - time.bottom, inInclusiveRange(0, 3));
        expect(
          tester.getSize(find.byKey(const ValueKey('reaction-K'))).shortestSide,
          greaterThanOrEqualTo(48),
        );
      },
    );
  }
}
