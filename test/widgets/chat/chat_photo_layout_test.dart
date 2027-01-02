// Photos in chat sit at their own shape (owner, 23 Dec 2026): up to a
// phone's shape whole, shorter ones at their own ratio, taller ones cropped
// to the phone shape; a photo with no caption has no frame and carries its
// time on the picture.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/chat_photo_layout.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';

import '../../support/fixed_tier_support.dart';

ChatMessage _photo({
  bool video = false,
  bool isMe = true,
  String text = '',
  Map<String, dynamic>? metadata,
  String? replyToId,
  String? forwardedFromUser,
}) => ChatMessage(
  id: 'p1',
  localId: 'p1',
  senderId: isMe ? '1' : '2',
  isMe: isMe,
  text: text,
  kind: video ? MessageKind.video : MessageKind.image,
  timestamp: DateTime(2026, 12, 23, 9, 41),
  status: MessageStatus.sent,
  mediaUrl: 'https://res.cloudinary.com/demo/image/upload/p.jpg',
  mediaType: video ? 'video' : 'image',
  mediaDuration: video ? 77 : null,
  metadata: metadata,
  forwardedFromUser: forwardedFromUser,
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

  group('chatPreviewBox', () {
    test('shared caps leave room around photos and videos', () {
      for (final video in [true, false]) {
        final tall = chatPreviewBox(
          screen: const Size(320, 568),
          width: 900,
          height: 12000,
          video: video,
        );
        expect(tall.height, closeTo(568 * 0.46, 0.001));
        expect(tall.width / tall.height, closeTo(9 / 16, 0.001));
        final wide = chatPreviewBox(
          screen: const Size(360, 800),
          width: 1600,
          height: 900,
          video: video,
        );
        expect(wide.width, closeTo(360 * 0.64, 0.001));
        expect(wide.height / wide.width, closeTo(9 / 16, 0.001));
      }
    });

    test('unmeasured videos respect narrow containers and tablets', () {
      const screen = Size(1024, 1366);
      expect(
        chatPreviewBox(screen: screen, video: true, maxWidth: 160),
        const Size(160, 90),
      );
      expect(chatPreviewBox(screen: screen, video: true).width, 248);
    });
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
    setUp(() => SharedPreferences.setMockInitialValues({}));

    for (final group in [false, true]) {
      testWidgets(
        'a reaction stays beside the photo without moving the next row, group $group',
        (t) async {
          await t.binding.setSurfaceSize(const Size(360, 780));
          addTearDown(() => t.binding.setSurfaceSize(null));
          Future<void> show(bool reacted) => t.pumpWidget(
            _host(
              PremiumMessageBubble(
                myUserId: 1,
                showAvatar: group,
                message: _photo(isMe: false).copyWith(
                  reactions: reacted
                      ? const {
                          'K': [1],
                        }
                      : const {},
                ),
              ),
            ),
          );
          final bubble = find.byType(PremiumMessageBubble);
          final photo = find.byKey(const ValueKey('message_bubble_body'));
          await show(false);
          final height = t.getSize(bubble).height;
          final before = t.getRect(photo);
          await show(true);
          await t.pump(const Duration(milliseconds: 350));
          expect(t.getSize(bubble).height, height);
          expect(t.getRect(photo), before);
          final hit = t.getRect(find.byKey(const ValueKey('reaction-K')));
          expect(hit.left, greaterThanOrEqualTo(before.right));
          expect(hit.shortestSide, greaterThanOrEqualTo(48));
          expect(t.takeException(), isNull);
        },
      );
    }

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

    testWidgets(
      'incoming video has no frame and separates duration from time',
      (t) async {
        await t.pumpWidget(
          _host(
            PremiumMessageBubble(
              message: _photo(video: true, isMe: false),
              myUserId: 1,
            ),
          ),
        );
        await t.pump(const Duration(milliseconds: 300));
        final body = t.widget<AnimatedContainer>(
          find.byKey(const ValueKey('message_bubble_body')),
        );
        final decoration = body.decoration as BoxDecoration;
        expect(decoration.color, Colors.transparent);
        expect(decoration.border, isNull);
        expect(decoration.boxShadow, hasLength(1));
        final frame = t.getRect(find.byKey(const ValueKey('chat_video')));
        final duration = t.getRect(find.text('1:17'));
        final time = t.getRect(find.byKey(const ValueKey('chat_photo_time')));
        expect(frame.contains(duration.center), isTrue);
        expect(frame.contains(time.center), isTrue);
        expect(duration.bottom, lessThan(time.top));
      },
    );

    testWidgets(
      'a forwarded photo carries its label on the picture without a frame',
      (t) async {
        await t.pumpWidget(
          _host(
            PremiumMessageBubble(
              message: _photo(forwardedFromUser: 'Ama'),
              myUserId: 1,
            ),
          ),
        );
        await t.pump(const Duration(milliseconds: 300));
        final photo = t.getRect(find.byKey(const ValueKey('chat_photo')));
        expect(photo.contains(t.getCenter(find.text('Forwarded'))), isTrue);
        final body = t.widget<AnimatedContainer>(
          find.byKey(const ValueKey('message_bubble_body')),
        );
        expect((body.decoration as BoxDecoration).color, Colors.transparent);
        expect(
          t.getRect(find.byKey(const ValueKey('message_bubble_body'))),
          photo,
        );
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
