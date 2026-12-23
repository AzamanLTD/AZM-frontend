// Photos in chat sit at their own shape (owner, 23 Dec 2026): up to a
// phone's shape whole, shorter ones at their own ratio, taller ones cropped
// to the phone shape; a photo with no caption has no frame and carries its
// time on the picture.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/chat_photo_layout.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';

import '../../support/fixed_tier_support.dart';

ChatMessage _photo({
  String text = '',
  Map<String, dynamic>? metadata,
  String? replyToId,
}) => ChatMessage(
  id: 'p1',
  localId: 'p1',
  senderId: '1',
  isMe: true,
  text: text,
  kind: MessageKind.image,
  timestamp: DateTime(2026, 12, 23, 9, 41),
  status: MessageStatus.sent,
  mediaUrl: 'https://res.cloudinary.com/demo/image/upload/p.jpg',
  mediaType: 'image',
  metadata: metadata,
  replyToId: replyToId,
  replyToText: replyToId == null ? null : 'Earlier',
);

Widget _host(Widget child) => ProviderScope(
  overrides: [fixedTier(AzTier.still)],
  child: MaterialApp(
    home: Scaffold(body: Center(child: child)),
  ),
);

void main() {
  group('chatPhotoBox', () {
    Size box(int? w, int? h, {double maxH = 1000}) =>
        chatPhotoBox(maxWidth: 280, maxHeight: maxH, width: w, height: h);

    test('a phone-shaped portrait shows whole', () {
      expect(box(1080, 1920), const Size(280, 280 * 16 / 9));
    });

    test('a shorter photo keeps its own ratio', () {
      expect(box(1600, 1200), const Size(280, 210));
      expect(box(1000, 1000), const Size(280, 280));
    });

    test('a photo taller than a phone is cut to the phone shape', () {
      expect(box(1080, 10000), const Size(280, 280 * 16 / 9));
    });

    test('a panorama is held at 2:1', () {
      expect(box(8000, 1000), const Size(280, 140));
    });

    test('unknown size holds a 4:5 box while the picture loads', () {
      expect(box(null, null), const Size(280, 350));
      expect(box(0, 100), const Size(280, 350));
    });

    test(
      'never wider than the cap, and a short screen shrinks the whole box',
      () {
        expect(
          chatPhotoBox(maxWidth: 900, maxHeight: 2000, width: 1, height: 1),
          const Size(kChatPhotoMaxWidth, kChatPhotoMaxWidth),
        );
        final s = box(1080, 1920, maxH: 300);
        expect(s.height, 300);
        expect(s.width, closeTo(300 * 9 / 16, 0.001));
      },
    );
  });

  group('ChatMessage.mediaDimensions', () {
    test('reads the stored metadata.media size', () {
      final m = ChatMessage.fromJson({
        'id': 'a',
        'messageType': 'IMAGE',
        'mediaUrl': 'https://x/p.jpg',
        'metadata': {
          'media': {'width': 1080, 'height': 1920},
        },
      }, myUserId: '1');
      expect(m.mediaDimensions, (width: 1080, height: 1920));
    });

    test('reads a live echo\'s top-level size and keeps other metadata', () {
      final m = ChatMessage.fromJson({
        'id': 'a',
        'messageType': 'IMAGE',
        'mediaUrl': 'https://x/p.jpg',
        'mediaWidth': 800,
        'mediaHeight': 600,
        'metadata': {'forwardedFromUser': 'ama'},
      }, myUserId: '1');
      expect(m.mediaDimensions, (width: 800, height: 600));
      expect(m.metadata?['forwardedFromUser'], 'ama');
    });

    test('no size, or a nonsense one, is null', () {
      for (final media in [
        null,
        {'width': 0, 'height': 5},
        {'width': 'x'},
      ]) {
        final m = ChatMessage.fromJson({
          'id': 'a',
          'messageType': 'IMAGE',
          'mediaUrl': 'https://x/p.jpg',
          if (media != null) 'metadata': {'media': media},
        }, myUserId: '1');
        expect(m.mediaDimensions, isNull);
      }
    });
  });

  group('the bubble', () {
    testWidgets(
      'a photo with no caption has no fill and its time on the picture',
      (t) async {
        await t.pumpWidget(
          _host(
            PremiumMessageBubble(
              message: _photo(
                metadata: {
                  'media': {'width': 1080, 'height': 1920},
                },
              ),
              myUserId: 1,
            ),
          ),
        );
        await t.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const ValueKey('chat_photo_time')), findsOneWidget);
        final body = t.widget<AnimatedContainer>(
          find.byKey(const ValueKey('message_bubble_body')),
        );
        expect((body.decoration as BoxDecoration).color, Colors.transparent);
        final photo = t.getSize(find.byKey(const ValueKey('chat_photo')));
        expect(photo.height / photo.width, closeTo(16 / 9, 0.01));
      },
    );

    testWidgets('a captioned photo keeps its bubble and shows the caption', (
      t,
    ) async {
      await t.pumpWidget(
        _host(
          PremiumMessageBubble(
            message: _photo(text: 'Menu for tonight'),
            myUserId: 1,
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('chat_photo_time')), findsNothing);
      expect(find.text('Menu for tonight'), findsOneWidget);
      final body = t.widget<AnimatedContainer>(
        find.byKey(const ValueKey('message_bubble_body')),
      );
      expect(
        (body.decoration as BoxDecoration).color,
        isNot(Colors.transparent),
      );
    });

    testWidgets('a reply with a photo keeps its frame for the quote', (
      t,
    ) async {
      await t.pumpWidget(
        _host(
          PremiumMessageBubble(message: _photo(replyToId: 'm0'), myUserId: 1),
        ),
      );
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('chat_photo_time')), findsNothing);
      expect(find.byKey(const ValueKey('bubble_reply_quote')), findsOneWidget);
    });
  });
}
