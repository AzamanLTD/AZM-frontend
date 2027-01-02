// The long-press menu: the bubble stays put, reactions float above it, the
// actions sit below. Plus the reaction chip landing under a bubble.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/services/open_conversations.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/chat/chat_message_menu.dart';
import 'package:azaman/widgets/chat/chat_link_text.dart';
import 'package:azaman/widgets/inline_link_preview.dart';
import 'package:azaman/widgets/chat/chat_motion.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';

import '../../support/fixed_tier_support.dart';

ChatMessage _msg({
  bool me = true,
  String text = 'See you at six',
  Map<String, List<int>> reactions = const {},
  MessageKind kind = MessageKind.text,
  bool deleted = false,
  String id = 'm1',
  String? mediaUrl,
  String? stickerAssetPath,
  DateTime? expiresAt,
}) => ChatMessage(
  id: id,
  localId: 'm1',
  senderId: me ? '1' : '2',
  isMe: me,
  text: text,
  kind: kind,
  timestamp: DateTime(2026, 12, 1, 10),
  status: MessageStatus.read,
  reactions: reactions,
  isDeleted: deleted,
  mediaUrl: mediaUrl,
  stickerAssetPath: stickerAssetPath,
  expiresAt: expiresAt,
);

class _Calls {
  final reacts = <String>[];
  final replies = <String>[];
  final forwards = <String>[];
  final edits = <String>[];
  final deletes = <String>[];
}

Widget _host(
  ChatMessage m,
  _Calls calls, {
  AzTier tier = AzTier.still,
  int member = 1,
}) => ProviderScope(
  overrides: [fixedTier(tier)],
  child: MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.bottomRight,
        child: PremiumMessageBubble(
          message: m,
          myUserId: member,
          onReact: (id, e) => calls.reacts.add('$id$e'),
          onReply: (x) => calls.replies.add(x.id),
          onEdit: (x) => calls.edits.add(x.id),
          onDelete: calls.deletes.add,
        ),
      ),
    ),
  ),
);

/// The same bubble in a chat that offers forwarding.
Widget _forwardHost(ChatMessage m, _Calls calls) => ChatForwardScope(
  onForward: (x) => calls.forwards.add(x.id),
  child: _host(m, calls),
);

Future<void> _longPress(WidgetTester tester) async {
  await tester.longPress(find.text('See you at six'));
  // No image capture or wall-clock wait should be needed.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('actions stay above a keyboard that remains visible', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_forwardHost(_msg(), _Calls()));
    await tester.pumpAndSettle();
    await _longPress(tester);
    for (final part in ['actions', 'pill']) {
      final rect = tester.getRect(find.byKey(ValueKey('chat_menu_$part')));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(248));
    }
  });
  testWidgets('a tall keyboard still leaves one complete action row', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 404);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_forwardHost(_msg(), _Calls()));
    await tester.pumpAndSettle();
    await _longPress(tester);
    final actions = tester.getRect(
      find.byKey(const ValueKey('chat_menu_actions')),
    );
    final strip = tester.getRect(find.byKey(const ValueKey('chat_menu_pill')));
    expect(actions.height, greaterThanOrEqualTo(60));
    expect(actions.bottom, lessThanOrEqualTo(164));
    expect(actions.overlaps(strip), isFalse);
    expect(strip.top, greaterThanOrEqualTo(0));
  });
  testWidgets('decrypted text stays in a plain non-selectable bubble', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const secret = 'https://example.org/private';
    final calls = _Calls();
    final encrypted = _msg().copyWith(
      metadata: {
        'e2ee': {'example': true},
      },
    );
    await tester.pumpWidget(_forwardHost(encrypted, calls));
    await tester.pumpAndSettle();
    expect(find.text('Encrypted message'), findsOneWidget);
    final opened = encrypted.copyWith(decryptedText: secret);
    await tester.pumpWidget(_forwardHost(opened, calls));
    await tester.pumpAndSettle();
    expect(find.text(secret), findsOneWidget);
    expect(find.byType(ChatLinkText), findsNothing);
    expect(find.byType(InlineLinkPreview), findsNothing);
    expect(chatMessageCanForward(opened), isFalse);
    final menu = ChatMenuActions.of(opened, isMe: true);
    expect([
      menu.edit,
      menu.forward,
      menu.star,
      menu.reply,
      menu.copy,
    ], everyElement(isFalse));
    expect(menu.delete, isTrue);
    await tester.drag(find.text(secret), const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(calls.replies, isEmpty);
    await tester.longPress(find.text(secret));
    await tester.pumpAndSettle();
    expect(find.text('Delete for everyone'), findsOneWidget);
    for (final action in ['Reply', 'Edit', 'Forward', 'Copy']) {
      expect(find.text(action), findsNothing);
    }
  });

  testWidgets('pulled aside it answers, and springs back to its place', (
    tester,
  ) async {
    final calls = _Calls();
    await tester.pumpWidget(_host(_msg(), calls, tier: AzTier.full));
    await tester.pumpAndSettle();
    final words = find.text('See you at six');
    final rest = tester.getCenter(words).dx;
    // Too short a pull does nothing.
    await tester.drag(words, const Offset(-40, 0));
    await tester.pumpAndSettle();
    expect(calls.replies, isEmpty);
    final finger = await tester.startGesture(tester.getCenter(words));
    await finger.moveBy(const Offset(-20, 0));
    await finger.moveBy(const Offset(-60, 0));
    await tester.pump();
    final pulled = tester.getCenter(words).dx;
    expect(pulled, lessThan(rest - 38));
    expect(find.text('💬'), findsOneWidget);
    await finger.up();
    expect(calls.replies, hasLength(1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    // On its way, not there at once.
    expect(tester.getCenter(words).dx, inExclusiveRange(pulled, rest - 1));
    await tester.pumpAndSettle();
    expect(tester.getCenter(words).dx, rest);
  });

  group('ChatMenuActions', () {
    test('my text: reply, copy, edit, delete', () {
      final a = ChatMenuActions.of(_msg(), isMe: true);
      expect([a.reply, a.copy, a.edit, a.delete], [true, true, true, true]);
    });

    test('their message: reply and copy only', () {
      final a = ChatMenuActions.of(_msg(me: false), isMe: false);
      expect([a.reply, a.copy, a.edit, a.delete], [true, true, false, false]);
    });

    test('a photo of mine cannot be edited and has nothing to copy', () {
      final a = ChatMenuActions.of(
        _msg(kind: MessageKind.image, text: ''),
        isMe: true,
      );
      expect([a.copy, a.edit, a.delete], [false, false, true]);
    });

    test('a deleted message offers nothing', () {
      final a = ChatMenuActions.of(_msg(deleted: true), isMe: true);
      expect([a.reply, a.edit, a.delete], [false, false, false]);
    });
  });

  group('chatMessageCanForward', () {
    test('what a person wrote or attached can be forwarded', () {
      expect(chatMessageCanForward(_msg()), isTrue);
      expect(chatMessageCanForward(_msg(me: false)), isTrue);
      expect(
        chatMessageCanForward(
          _msg(kind: MessageKind.link, text: 'https://azaman.me'),
        ),
        isTrue,
      );
      for (final kind in [
        MessageKind.image,
        MessageKind.video,
        MessageKind.audio,
        MessageKind.document,
      ]) {
        expect(
          chatMessageCanForward(
            _msg(kind: kind, text: '', mediaUrl: 'https://media.example/a'),
          ),
          isTrue,
          reason: kind.name,
        );
      }
      expect(
        chatMessageCanForward(
          _msg(
            kind: MessageKind.sticker,
            text: '',
            stickerAssetPath: 'assets/stickers/wave.png',
          ),
        ),
        isTrue,
      );
    });

    test('money, tickets, Susu and system events never can', () {
      const ordinary = {
        MessageKind.text,
        MessageKind.link,
        MessageKind.image,
        MessageKind.video,
        MessageKind.audio,
        MessageKind.document,
        MessageKind.sticker,
      };
      for (final kind in MessageKind.values) {
        if (ordinary.contains(kind)) continue;
        expect(
          chatMessageCanForward(
            _msg(kind: kind, mediaUrl: 'https://media.example/a'),
          ),
          isFalse,
          reason: kind.name,
        );
      }
      expect(
        chatMessageCanForward(
          _msg(text: '{"type":"TIME_EXTENSION_REQUEST","minutes":15}'),
        ),
        isFalse,
      );
    });

    test('nothing the server would refuse: gone, unsent or empty', () {
      expect(chatMessageCanForward(_msg(deleted: true)), isFalse);
      expect(chatMessageCanForward(_msg(id: '')), isFalse);
      expect(chatMessageCanForward(_msg(expiresAt: DateTime(2000))), isFalse);
      expect(chatMessageCanForward(_msg(text: '  ')), isFalse);
      expect(chatMessageCanForward(_msg(kind: MessageKind.image)), isFalse);
      expect(chatMessageCanForward(_msg(kind: MessageKind.sticker)), isFalse);
    });
  });

  group('ChatMenuLayout', () {
    const safe = EdgeInsets.only(top: 44, bottom: 34);

    test('a bubble in the middle stays where it is', () {
      final l = ChatMenuLayout.compute(
        bubble: const Rect.fromLTWH(100, 400, 200, 44),
        screenHeight: 844,
        safe: safe,
        cardHeight: 150,
      );
      expect(l.bubbleTop, 400);
      expect(l.pillTop, 400 - ChatMenuLayout.gap - ChatMenuLayout.pillHeight);
      expect(l.cardTop, 400 + 44 + ChatMenuLayout.gap);
    });

    test('a bubble at the bottom lifts so the actions fit under it', () {
      final l = ChatMenuLayout.compute(
        bubble: const Rect.fromLTWH(100, 780, 200, 44),
        screenHeight: 844,
        safe: safe,
        cardHeight: 150,
      );
      expect(l.cardTop + 150, lessThanOrEqualTo(844 - 34));
      expect(l.bubbleTop, lessThan(780));
    });

    test('a bubble at the top drops so the pill fits above it', () {
      final l = ChatMenuLayout.compute(
        bubble: const Rect.fromLTWH(100, 50, 200, 44),
        screenHeight: 844,
        safe: safe,
        cardHeight: 150,
      );
      expect(l.pillTop, greaterThanOrEqualTo(44));
    });

    test('a bubble taller than the room shows its lower part', () {
      final l = ChatMenuLayout.compute(
        bubble: const Rect.fromLTWH(20, 60, 300, 900),
        screenHeight: 844,
        safe: safe,
        cardHeight: 150,
      );
      expect(l.bubbleHeight, lessThan(900));
      expect(l.cardTop + 150, lessThanOrEqualTo(844 - 34 + 0.001));
    });
  });

  group('double tap', () {
    Future<void> twice(WidgetTester tester) async {
      final words = find.text('See you at six');
      await tester.tap(words);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(words);
      await tester.pumpAndSettle();
    }

    testWidgets('a double tap asks once and waits for the server chip', (
      tester,
    ) async {
      final calls = _Calls();
      await tester.pumpWidget(_host(_msg(me: false), calls));
      await tester.pumpAndSettle();
      await twice(tester);
      expect(calls.reacts, ['m1❤️']);
      expect(find.byType(ChatReactionPop), findsNothing);
    });
    testWidgets('pending and disabled messages cannot quick react', (
      tester,
    ) async {
      final calls = _Calls();
      await tester.pumpWidget(_host(_msg(id: ''), calls));
      await twice(tester);
      SharedPreferences.setMockInitialValues({'chat.doubleTap.1': ''});
      await tester.pumpWidget(_host(_msg(), calls));
      await twice(tester);
      expect(calls.reacts, isEmpty);
      expect(await quickReactionFor(0), isNull);
    });
    testWidgets(
      'choosing a shortcut is private to this member and does not react',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final calls = _Calls();
        await tester.pumpWidget(_host(_msg(), calls));
        await _longPress(tester);
        final settings = find.byTooltip('Double-tap reaction');
        expect(tester.getSize(settings).shortestSide, greaterThanOrEqualTo(48));
        await tester.tap(settings);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Use 😂'));
        await tester.pumpAndSettle();
        expect(calls.reacts, isEmpty);
        expect(await quickReactionFor(1), '😂');
        expect(await quickReactionFor(2), '❤️');
        await tester.tapAt(const Offset(6, 6));
        await tester.pumpAndSettle();
        await twice(tester);
        expect(calls.reacts, ['m1😂']);
      },
    );
  });

  group('menu', () {
    testWidgets('opens over the bubble with the pill and the actions', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      final calls = _Calls();
      await tester.pumpWidget(_host(_msg(), calls));
      await _longPress(tester);
      expect(find.byKey(const ValueKey('chat_menu_pill')), findsOneWidget);
      expect(find.byKey(const ValueKey('chat_menu_actions')), findsOneWidget);
      expect(find.byKey(const ValueKey('chat_menu_reply')), findsOneWidget);
      expect(find.byKey(const ValueKey('chat_menu_delete')), findsOneWidget);
    });

    testWidgets(
      'the Full pop keeps only the reacting chat eligible for fast confirmation',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final calls = _Calls();
        await tester.pumpWidget(_host(_msg(), calls, tier: AzTier.full));
        final route = ModalRoute.of(
          tester.element(find.byType(PremiumMessageBubble)),
        )!;
        const key = 'friend:origin';
        OpenConversations.entered(key, route);
        addTearDown(() => OpenConversations.left(key, route));
        await _longPress(tester);
        expect(OpenConversations.isInFront(key), isFalse);
        expect(OpenConversations.hasReactionMenu(key), isFalse);
        await tester.tap(find.byKey(const ValueKey('chat_menu_react_❤️')));
        await tester.pump(const Duration(milliseconds: 60));
        expect(calls.reacts, ['m1❤️']);
        expect(OpenConversations.isInFront(key), isFalse);
        expect(OpenConversations.hasReactionMenu(key), isTrue);
        expect(OpenConversations.hasReactionMenu('friend:other'), isFalse);
        await tester.pump(const Duration(milliseconds: 220));
        await tester.pump(const Duration(milliseconds: 400));
        expect(OpenConversations.isInFront(key), isTrue);
        expect(OpenConversations.hasReactionMenu(key), isFalse);
      },
    );

    testWidgets('tapping an emoji asks for that reaction and closes', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      final calls = _Calls();
      await tester.pumpWidget(_host(_msg(), calls));
      await _longPress(tester);
      await tester.tap(find.byKey(const ValueKey('chat_menu_react_❤️')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(calls.reacts, ['m1❤️']);
      expect(find.byKey(const ValueKey('chat_menu_pill')), findsNothing);
      // Nothing is drawn under the bubble until the server's update arrives.
      expect(find.byType(ChatReactionPop), findsNothing);
    });

    for (final action in ['reply', 'delete']) {
      testWidgets('an open menu cannot $action after switching members', (
        tester,
      ) async {
        final first = _Calls();
        final second = _Calls();
        final msg = _msg();
        await tester.pumpWidget(_host(msg, first));
        await _longPress(tester);
        await tester.pumpWidget(_host(msg, second, member: 2));
        await tester.pump();
        await tester.tap(find.byKey(ValueKey('chat_menu_$action')));
        await tester.pumpAndSettle();
        for (final calls in [first, second]) {
          expect(calls.replies, isEmpty);
          expect(calls.deletes, isEmpty);
        }
      });
    }

    for (final change in ['member', 'local message', 'deleted']) {
      testWidgets('an open reaction menu cannot follow a changed $change', (
        tester,
      ) async {
        final original = _Calls();
        final replacement = _Calls();
        final msg = _msg();
        await tester.pumpWidget(_host(msg, original));
        await _longPress(tester);
        await tester.pumpWidget(
          _host(
            switch (change) {
              'local message' => msg.copyWith(localId: 'another'),
              'deleted' => _msg(deleted: true),
              _ => msg,
            },
            replacement,
            member: change == 'member' ? 2 : 1,
          ),
        );
        await tester.pump();
        await tester.tap(
          find.byKey(ValueKey('chat_menu_react_${kChatQuickReactions.first}')),
        );
        await tester.pumpAndSettle();
        expect(original.reacts, isEmpty);
        expect(replacement.reacts, isEmpty);
        expect(find.byKey(const ValueKey('chat_menu_pill')), findsNothing);
      });
    }

    testWidgets('the ring follows the reactions the server holds', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _host(
          _msg(
            reactions: {
              '👍': [1],
            },
          ),
          _Calls(),
        ),
      );
      await _longPress(tester);
      expect(find.bySemanticsLabel('Remove 👍'), findsOneWidget);
      expect(find.bySemanticsLabel('React 🔥'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('actions call back and close', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      final calls = _Calls();
      await tester.pumpWidget(_host(_msg(), calls));
      await _longPress(tester);
      await tester.tap(find.byKey(const ValueKey('chat_menu_reply')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(calls.replies, ['m1']);
      expect(find.byKey(const ValueKey('chat_menu_actions')), findsNothing);

      await _longPress(tester);
      await tester.tap(find.byKey(const ValueKey('chat_menu_delete')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(calls.deletes, ['m1']);
    });

    testWidgets('Forward shows only where the chat offers it', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      final calls = _Calls();
      final forward = find.byKey(const ValueKey('chat_menu_forward'));
      await tester.pumpWidget(_host(_msg(), calls));
      await _longPress(tester);
      expect(forward, findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(_forwardHost(_msg(), calls));
      await _longPress(tester);
      await tester.tap(forward);
      await tester.pump(const Duration(milliseconds: 100));
      expect(calls.forwards, ['m1']);
      expect(find.byKey(const ValueKey('chat_menu_actions')), findsNothing);
    });

    testWidgets('a system line has no Forward even there', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpWidget(
        _forwardHost(_msg(kind: MessageKind.system), _Calls()),
      );
      await _longPress(tester);
      expect(find.byKey(const ValueKey('chat_menu_reply')), findsOneWidget);
      expect(find.byKey(const ValueKey('chat_menu_forward')), findsNothing);
    });

    testWidgets('their message has no edit or delete', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpWidget(_host(_msg(me: false), _Calls()));
      await _longPress(tester);
      expect(find.byKey(const ValueKey('chat_menu_edit')), findsNothing);
      expect(find.byKey(const ValueKey('chat_menu_delete')), findsNothing);
      expect(find.byKey(const ValueKey('chat_menu_copy')), findsOneWidget);
    });

    testWidgets('tapping outside closes it', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpWidget(_host(_msg(), _Calls()));
      await _longPress(tester);
      await tester.tapAt(const Offset(10, 10));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('chat_menu_pill')), findsNothing);
    });

    testWidgets('Full keeps the live thread sharp and in place on long press', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpWidget(_host(_msg(), _Calls(), tier: AzTier.full));
      final before = tester.getRect(find.text('See you at six'));
      await _longPress(tester);
      expect(find.byKey(const ValueKey('chat_menu_actions')), findsOneWidget);
      expect(tester.getRect(find.text('See you at six')), before);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(RawImage), findsNothing);
    });

    testWidgets(
      'only holding opens actions next to the text without moving the thread',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        final calls = _Calls();
        await tester.pumpWidget(_host(_msg(me: false), calls));
        await tester.pumpAndSettle();
        final text = find.text('See you at six');
        final position = tester.getCenter(text);
        await tester.tap(text);
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byKey(const ValueKey('chat_menu_actions')), findsNothing);
        expect(tester.getCenter(text), position);
        await tester.longPress(text);
        await tester.pumpAndSettle();
        final card = tester.getRect(
          find.byKey(const ValueKey('chat_menu_actions')),
        );
        expect(card.left, lessThanOrEqualTo(position.dx));
        expect(card.right, greaterThanOrEqualTo(position.dx));
        expect(card.contains(position), isFalse);
        expect(tester.getCenter(text), position);
        await tester.tap(find.byKey(const ValueKey('chat_menu_reply')));
        await tester.pumpAndSettle();
        expect(calls.replies, hasLength(1));
        expect(calls.reacts, isEmpty);
      },
    );

    testWidgets('Still has no blur and nothing moves', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpWidget(_host(_msg(), _Calls()));
      await _longPress(tester);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('a bubble without an anchor falls back to the sheet', (
      tester,
    ) async {
      late BuildContext ctx;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              ctx = c;
              return const SizedBox();
            },
          ),
        ),
      );
      final opened = await tester.runAsync(
        () => showChatMessageMenu(
          ctx,
          bubbleKey: GlobalKey(),
          message: _msg(),
          isMe: true,
          tone: ChatTone.of(ThemeProvider()),
          colors: ThemeProvider.getColors(AzamanTheme.light),
          tier: AzTier.still,
          myUserId: 1,
        ),
      );
      expect(opened, isFalse);
    });
  });

  group('reaction chip', () {
    Finder pop() => find.descendant(
      of: find.byType(ChatReactionPop),
      matching: find.byType(Transform),
    );

    testWidgets(
      'one that arrives while the bubble is on screen pops in, one from history does not',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        await tester.pumpWidget(
          _host(
            _msg(
              reactions: {
                '👍': [2],
              },
            ),
            _Calls(),
            tier: AzTier.full,
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byType(ChatReactionPop), findsOneWidget);
        expect(pop(), findsNothing);

        await tester.pumpWidget(
          _host(
            _msg(
              reactions: {
                '👍': [2],
                '🔥': [3],
              },
            ),
            _Calls(),
            tier: AzTier.full,
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        // Only the new chip is scaling.
        expect(pop(), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        expect(pop(), findsOneWidget); // finished at full size
      },
    );

    testWidgets('Still: it is simply there', (tester) async {
      await tester.pumpWidget(_host(_msg(), _Calls()));
      await tester.pumpWidget(
        _host(
          _msg(
            reactions: {
              '🔥': [3],
            },
          ),
          _Calls(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 20));
      expect(pop(), findsNothing);
      expect(find.text('🔥'), findsOneWidget);
    });
  });
}
