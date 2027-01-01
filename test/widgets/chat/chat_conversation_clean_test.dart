// Chat clean-up pass: the conversation screens.
//
//   * the composer is three separate shapes (+ circle, field, mic circle),
//     not one shared pill;
//   * a reply is shown without a coloured side bar, both above the
//     composer and quoted inside the bubble;
//   * the friend and group chats carry Home's two tones: the header on the
//     mode's panel colour, the message area on the lower tone that follows
//     the chosen card.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/screens/group_chat/group_chat_screen.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/premium_chat_input.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';

import '../../support/fixed_tier_support.dart';

ChatMessage _msg({
  required String id,
  required String text,
  required bool me,
  String? replyText,
  String? replySender,
}) => ChatMessage(
  id: id,
  localId: id,
  senderId: me ? '1' : '2',
  senderUsername: me ? 'me' : 'ama',
  isMe: me,
  text: text,
  kind: MessageKind.text,
  timestamp: DateTime(2026, 12, 7, 10),
  status: MessageStatus.read,
  replyToId: replyText == null ? null : 'r$id',
  replyToText: replyText,
  replyToSenderName: replySender,
);

Widget _host(Widget child) => ProviderScope(
  child: MaterialApp(
    home: Scaffold(
      body: Align(alignment: Alignment.bottomCenter, child: child),
    ),
  ),
);

PremiumChatInput _composer({ChatMessage? replyTo}) => PremiumChatInput(
  replyTo: replyTo,
  onClearReply: () {},
  onSendText: (_) {},
  onSendFile: (_) {},
  onTypingChanged: (_) {},
);

/// Every box decoration under [root] — none may draw a one-sided bar.
void _expectNoSideBar(WidgetTester tester, Finder root) {
  final decorations = <Decoration>[
    for (final w in tester.widgetList<Container>(
      find.descendant(of: root, matching: find.byType(Container)),
    ))
      if (w.decoration != null) w.decoration!,
    for (final w in tester.widgetList<DecoratedBox>(
      find.descendant(of: root, matching: find.byType(DecoratedBox)),
    ))
      w.decoration,
  ];
  if (tester.widget(root) case final Container c when c.decoration != null) {
    decorations.add(c.decoration!);
  }
  for (final d in decorations) {
    if (d is! BoxDecoration || d.border == null) continue;
    final b = d.border! as Border;
    expect(
      b.isUniform,
      isTrue,
      reason: 'a reply must not draw a one-sided (side bar) border',
    );
  }
}

class _SeededChat extends PremiumChatNotifier {
  _SeededChat(super.ref, super.params);
  @override
  Future<void> loadMessages({bool loadMore = false}) async {
    state = state.copyWith(
      messages: [_msg(id: 'm1', text: 'Good morning', me: false)],
      isLoading: false,
      hasMore: false,
    );
  }
}

Future<ProviderContainer> _pumpScreen(
  WidgetTester tester, {
  required Widget page,
  required bool dark,
  required BalanceCardVariant variant,
}) async {
  SharedPreferences.setMockInitialValues({
    'azaman_theme': dark ? 1 : 0,
    kBalanceCardVariantPrefKey: variant.storageValue,
  });
  AppConfig.enableDemoMode();
  final container = ProviderContainer(
    overrides: [
      premiumChatProvider.overrideWith((ref, p) => _SeededChat(ref, p)),
      groupDetailProvider.overrideWith(
        (ref, id) async => GroupSummary(
          id: id,
          name: 'Market Mamas',
          status: 'ACTIVE',
          members: const [],
          updatedAt: DateTime(2026, 12, 1),
        ),
      ),
      susuInitiationStatusProvider.overrideWith((ref, id) async => null),
    ],
  );
  container
      .read(authProvider)
      .setUser(
        User(
          id: DemoSeedData.demoUserId,
          username: DemoSeedData.demoUsername,
          email: 'x@demo.azaman.app',
          token: DemoSeedData.demoToken,
          role: 'USER',
          azmBalance: 0,
          availableBalance: 0,
        ),
      );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: page),
    ),
  );
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return container;
}

Future<void> _teardown(WidgetTester tester, ProviderContainer c) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
  c.dispose();
}

void main() {
  for (final me in [false, true]) {
    testWidgets(
      'reply drag for me=$me cancels and settles without a duplicate',
      (t) async {
        final message = _msg(id: 'reply', text: 'Swipe here', me: me);
        var replies = 0;
        await t.pumpWidget(
          _host(
            PremiumMessageBubble(
              message: message,
              myUserId: 1,
              onReply: (_) => replies++,
            ),
          ),
        );
        final words = find.text('Swipe here');
        final start = t.getCenter(words);
        final direction = me ? -1.0 : 1.0;
        for (final cancel in [true, false]) {
          final drag = await t.startGesture(start);
          await drag.moveBy(Offset(24 * direction, 0));
          await drag.moveBy(Offset(55 * direction, 0));
          await t.pump();
          expect(
            (t.getCenter(words).dx - start.dx) * direction,
            greaterThan(38),
          );
          if (cancel) {
            await drag.cancel();
          } else {
            await drag.up();
          }
          await t.pumpAndSettle();
          expect(t.getCenter(words), start);
          expect(replies, cancel ? 0 : 1);
        }
      },
    );
  }

  testWidgets('reply resistance is consistent and reverses with the finger', (
    t,
  ) async {
    var replies = 0;
    await t.pumpWidget(
      _host(
        PremiumMessageBubble(
          message: _msg(id: 'one', text: 'Pull', me: false),
          myUserId: 1,
          onReply: (_) => replies++,
        ),
      ),
    );
    final words = find.text('Pull');
    final start = t.getCenter(words);
    Future<double> sample(int steps) async {
      final drag = await t.startGesture(start);
      await drag.moveBy(const Offset(24, 0));
      for (var i = 0; i < steps; i++) {
        await drag.moveBy(Offset(90 / steps, 0));
      }
      await t.pump();
      final travel = t.getCenter(words).dx - start.dx;
      await drag.moveBy(const Offset(-55, 0));
      await t.pump();
      expect(t.getCenter(words).dx - start.dx, closeTo(35, .01));
      await drag.up();
      await t.pumpAndSettle();
      return travel;
    }

    final fast = await sample(1);
    expect(fast, inExclusiveRange(38, 64));
    expect(await sample(9), closeTo(fast, .01));
    expect(replies, 0);
  });

  testWidgets(
    'a recycled row cannot inherit the armed reply of its previous message',
    (t) async {
      final replies = <String>[];
      Widget row(String id) => _host(
        PremiumMessageBubble(
          message: _msg(id: id, text: 'Pull', me: false),
          myUserId: 1,
          onReply: (m) => replies.add(m.id),
        ),
      );
      await t.pumpWidget(row('one'));
      final words = find.text('Pull');
      final start = t.getCenter(words);
      final drag = await t.startGesture(start);
      await drag.moveBy(const Offset(24, 0));
      await drag.moveBy(const Offset(64, 0));
      await t.pump();
      expect(t.getCenter(words).dx, greaterThan(start.dx + 38));
      await t.pumpWidget(row('two'));
      expect(t.getCenter(words), start);
      await drag.moveBy(const Offset(64, 0));
      await drag.up();
      await t.pumpAndSettle();
      expect(replies, isEmpty);
      final next = await t.startGesture(start);
      await next.moveBy(const Offset(24, 0));
      await next.moveBy(const Offset(42, 0));
      await next.up();
      await t.pumpAndSettle();
      expect(replies, ['two']);
    },
  );

  testWidgets('one threshold cue per gesture respects the haptics switch', (
    t,
  ) async {
    final platform = t.binding.defaultBinaryMessenger;
    final before = AzSensory.hapticsEnabled;
    var ticks = 0;
    platform.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate' &&
          call.arguments == 'HapticFeedbackType.mediumImpact') {
        ticks++;
      }
      return null;
    });
    addTearDown(() {
      platform.setMockMethodCallHandler(SystemChannels.platform, null);
      AzSensory.hapticsEnabled = before;
    });
    await t.pumpWidget(
      _host(
        PremiumMessageBubble(
          message: _msg(id: 'one', text: 'Pull', me: false),
          myUserId: 1,
          onReply: (_) {},
        ),
      ),
    );
    for (final enabled in [true, false]) {
      AzSensory.hapticsEnabled = enabled;
      final drag = await t.startGesture(t.getCenter(find.text('Pull')));
      for (final dx in [24, 38, -10, 25]) {
        await drag.moveBy(Offset(dx.toDouble(), 0));
      }
      await drag.up();
      await t.pumpAndSettle();
      expect(ticks, 1);
    }
  });

  for (final tier in [AzTier.full, AzTier.lite, AzTier.still]) {
    testWidgets('a short second swipe cannot repeat a reply in $tier', (
      t,
    ) async {
      var replies = 0;
      await t.pumpWidget(
        ProviderScope(
          overrides: [fixedTier(tier)],
          child: MaterialApp(
            home: Scaffold(
              body: PremiumMessageBubble(
                message: _msg(id: 'one', text: 'Pull', me: false),
                myUserId: 1,
                onReply: (_) => replies++,
              ),
            ),
          ),
        ),
      );
      final words = find.text('Pull');
      final start = t.getCenter(words);
      final drag = await t.startGesture(start);
      await drag.moveBy(const Offset(24, 0));
      await drag.moveBy(const Offset(72, 0));
      await t.pump();
      await drag.up();
      await t.pump();
      final atRelease = t.getCenter(words);
      if (tier == AzTier.still) {
        expect(atRelease, start);
      } else {
        expect(atRelease.dx, greaterThan(start.dx + 38));
      }
      final next = await t.startGesture(atRelease);
      await next.moveBy(const Offset(24, 0));
      await next.moveBy(const Offset(-10, 0));
      await t.pump();
      if (tier != AzTier.still) {
        expect(t.getCenter(words).dx, closeTo(atRelease.dx - 10, .01));
      }
      await next.moveBy(const Offset(5, 0));
      await next.up();
      await t.pumpAndSettle();
      expect(replies, 1);
      expect(t.getCenter(words), start);
    });
  }

  testWidgets('the composer is three separate shapes, not one pill', (
    tester,
  ) async {
    await tester.pumpWidget(_host(_composer()));
    await tester.pump(const Duration(milliseconds: 300));

    final plus = tester.getRect(
      find.byKey(const ValueKey('chat_composer_plus')),
    );
    final field = tester.getRect(
      find.byKey(const ValueKey('chat_composer_field')),
    );
    final mic = tester.getRect(find.byKey(const ValueKey('chat_composer_mic')));

    // Left to right, with real gaps between them.
    expect(plus.right, lessThan(field.left));
    expect(field.right, lessThan(mic.left));
    expect(plus.overlaps(field), isFalse);
    expect(field.overlaps(mic), isFalse);

    // The + and the mic are circles of the same size.
    expect(plus.width, closeTo(plus.height, 0.5));
    expect(mic.width, closeTo(mic.height, 0.5));
    expect(mic.height, closeTo(plus.height, 0.5));

    // Nothing paints one shared pill behind all three.
    final all = plus.expandToInclude(mic);
    for (final el
        in find
            .descendant(
              of: find.byType(PremiumChatInput),
              matching: find.byType(Container),
            )
            .evaluate()) {
      final c = el.widget as Container;
      if (c.decoration == null) continue;
      final r = tester.getRect(find.byWidget(c));
      expect(
        r.contains(all.topLeft) &&
            r.contains(all.bottomRight - const Offset(1, 1)),
        isFalse,
        reason: 'a decorated box wraps the whole composer row',
      );
    }
  });

  testWidgets(
    'the composer never copies disappearing text and a reply keeps its jump target',
    (tester) async {
      final original = _msg(
        id: 'timed',
        text: 'Temporary gate code',
        me: false,
      ).copyWith(disappearAfterSeconds: 60);
      expect(original.replySnippet, isNull);
      await tester.pumpWidget(_host(_composer(replyTo: original)));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Temporary gate code'), findsNothing);
      expect(find.text('Disappearing message'), findsOneWidget);
      String? jumped;
      await tester.pumpWidget(
        _host(
          PremiumMessageBubble(
            message: _msg(
              id: 'reply',
              text: 'Got it',
              me: true,
            ).copyWith(replyToId: original.id, replyToSenderName: 'ama'),
            myUserId: 1,
            onQuoteTap: (id) => jumped = id,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Temporary gate code'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('bubble_reply_quote')));
      await tester.pump();
      expect(jumped, original.id);
    },
  );

  testWidgets(
    'long replies expand in place, scroll, collapse and reset on a new target',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final message = _msg(
        id: 'q1',
        text: 'Meet here \u2764\n' * 60,
        me: false,
      );
      Widget host(ChatMessage source) => _host(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            viewInsets: EdgeInsets.only(bottom: 300),
            disableAnimations: true,
          ),
          child: _composer(replyTo: source),
        ),
      );
      await tester.pumpWidget(host(message));
      await tester.pump();
      final toggle = find.byKey(const ValueKey('reply-preview-toggle'));
      final body = find.byKey(const ValueKey('reply-preview-words'));
      Text words() => tester.widget<Text>(body);
      expect(words().textSpan!.toPlainText(), contains('\u2764\ufe0f'));
      expect(words().maxLines, 1);
      final initial = tester.getSize(toggle).height;
      await tester.tap(toggle);
      await tester.pump();
      expect(words().maxLines, isNull);
      expect(tester.getSize(toggle).height, greaterThan(initial));
      expect(tester.getSize(toggle).height, lessThan(160));
      final scroll = find.byKey(const ValueKey(('reply-scroll', 'q1')));
      final before = tester.getTopLeft(body);
      await tester.drag(scroll, const Offset(0, -60));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.getTopLeft(body).dy, lessThan(before.dy));
      await tester.tapAt(tester.getTopLeft(toggle) + const Offset(12, 12));
      await tester.pump();
      expect(words().maxLines, 1);
      await tester.tap(toggle);
      await tester.pump();
      await tester.pumpWidget(host(message.copyWith(id: 'q2')));
      await tester.pump();
      expect(words().maxLines, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'removed and timed messages cannot be opened from the reply preview',
    (tester) async {
      final message = _msg(id: 'q1', text: 'Never show this', me: false);
      for (final source in [
        message.copyWith(isDeleted: true),
        message.copyWith(disappearAfterSeconds: 60),
        message.copyWith(expiresAt: DateTime.utc(2000)),
      ]) {
        await tester.pumpWidget(_host(_composer(replyTo: source)));
        await tester.pump();
        final toggle = find.byKey(const ValueKey('reply-preview-toggle'));
        expect(tester.widget<GestureDetector>(toggle).onTap, isNull);
        expect(find.text('Never show this'), findsNothing);
        expect(
          find.text(
            source.isDeleted || source.isExpired
                ? 'Message unavailable'
                : 'Disappearing message',
          ),
          findsOneWidget,
        );
      }
    },
  );

  testWidgets('the reply preview above the composer has no side bar', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        _composer(
          replyTo: _msg(
            id: 'q1',
            text: 'Can we meet at 4 by the main gate?',
            me: false,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    final preview = find.byKey(const ValueKey('chat_reply_preview'));
    expect(preview, findsOneWidget);
    expect(
      find.descendant(of: preview, matching: find.text('Replying to ama')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: preview,
        matching: find.text('Can we meet at 4 by the main gate?'),
      ),
      findsOneWidget,
    );
    _expectNoSideBar(tester, preview);
    // The preview sits above the composer row, clear of the shapes.
    expect(
      tester.getRect(preview).bottom,
      lessThanOrEqualTo(
        tester.getRect(find.byKey(const ValueKey('chat_composer_field'))).top,
      ),
    );
  });

  testWidgets('the quote inside a reply bubble has no side bar', (
    tester,
  ) async {
    for (final me in [true, false]) {
      await tester.pumpWidget(
        _host(
          PremiumMessageBubble(
            message: _msg(
              id: 'b$me',
              text: 'Perfect, see you then',
              me: me,
              replyText: 'Can we meet at 4?',
              replySender: 'ama',
            ),
            myUserId: 1,
          ),
        ),
      );
      await tester.pump();
      final quote = find.byKey(const ValueKey('bubble_reply_quote'));
      expect(quote, findsOneWidget);
      final box = tester.widget<Container>(quote).decoration! as BoxDecoration;
      expect(box.border, isNull);
      expect(box.borderRadius, isNotNull);
      _expectNoSideBar(tester, quote);

      // The bubble itself is fully rounded: no tail corner.
      final body = tester.widget<AnimatedContainer>(
        find.byKey(const ValueKey('message_bubble_body')),
      );
      final r =
          (body.decoration! as BoxDecoration).borderRadius! as BorderRadius;
      expect(r.bottomLeft, r.topLeft);
      expect(r.bottomRight, r.topRight);
      expect((body.decoration! as BoxDecoration).boxShadow, isNull);
    }
  });

  testWidgets('with no presence data the header hides the status line', (
    tester,
  ) async {
    final c = await _pumpScreen(
      tester,
      dark: false,
      variant: BalanceCardVariant.blue,
      page: const FriendChatScreen(
        friendshipId: 'demo-friendship-2',
        friendUsername: 'Bella',
        friendId: 2,
      ),
    );
    final header = find.byKey(const ValueKey('chat_header_tone'));
    // Never a dash or a placeholder under the name.
    expect(find.descendant(of: header, matching: find.text('—')), findsNothing);
    expect(
      find.descendant(of: header, matching: find.textContaining('Loading')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('chat_header_status')), findsNothing);
    // The name sits vertically centred with the back button.
    final name = tester.getCenter(
      find.descendant(of: header, matching: find.text('Bella')),
    );
    final back = tester.getCenter(
      find.byKey(const ValueKey('chat_header_back')),
    );
    expect(name.dy, closeTo(back.dy, 1));
    await _teardown(tester, c);
  });

  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';
    testWidgets('$mode: friend chat header follows the mode, messages the '
        'card', (tester) async {
      final c = await _pumpScreen(
        tester,
        dark: dark,
        variant: BalanceCardVariant.red,
        page: const FriendChatScreen(
          friendshipId: 'demo-friendship-2',
          friendUsername: 'Bella',
          friendId: 2,
        ),
      );
      final header = tester.widget<ColoredBox>(
        find.byKey(const ValueKey('chat_header_tone')),
      );
      expect(header.color, homePanelFill(dark));
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
      expect(
        scaffold.backgroundColor,
        homeLowerFill(dark, BalanceCardVariant.red),
      );

      // A new card re-tones the message area.
      await c.read(themeProvider).setCardVariant(BalanceCardVariant.green);
      await tester.pump();
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
        homeLowerFill(dark, BalanceCardVariant.green),
      );
      await _teardown(tester, c);
    });

    testWidgets('$mode: group chat header follows the mode, messages the '
        'card', (tester) async {
      final c = await _pumpScreen(
        tester,
        dark: dark,
        variant: BalanceCardVariant.plum,
        page: const GroupChatScreen(groupId: 'g1'),
      );
      expect(
        tester
            .widget<ColoredBox>(find.byKey(const ValueKey('chat_header_tone')))
            .color,
        homePanelFill(dark),
      );
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
        homeLowerFill(dark, BalanceCardVariant.plum),
      );
      // The group chat uses the same separate composer shapes.
      expect(find.byKey(const ValueKey('chat_composer_plus')), findsOneWidget);
      expect(find.byKey(const ValueKey('chat_composer_field')), findsOneWidget);
      expect(find.byKey(const ValueKey('chat_composer_mic')), findsOneWidget);
      await _teardown(tester, c);
    });
  }
}
