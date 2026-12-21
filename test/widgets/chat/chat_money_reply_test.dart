// Replying to money in a chat.
//
//   * a money card can be answered by swiping it, by pressing and holding it,
//     and from a screen reader; sliding back cancels, and the card's own
//     buttons are never triggered by a reply;
//   * what is SENT with the reply names the event only ("Money request"): no
//     amount and no status, which would escape the money lock and go stale;
//   * what is SHOWN follows the original message: masked while money is locked
//     and with the status the server last reported;
//   * the card says only what the server said.
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/launch/launch_edition.dart'
    show launchEditionServerProvider;
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/widgets/chat_money_card.dart';
import 'package:azaman/widgets/premium_chat_input.dart';

import '../../support/money_access_test_support.dart';

ChatMessage _money({
  String id = 'req',
  MessageKind kind = MessageKind.transferRequest,
  bool me = false,
  String text = '',
  double? amount = 150,
  String currency = 'GHS',
  String? status = 'PENDING',
  String? transferId = 't1',
  int minute = 0,
}) => ChatMessage(
  id: id,
  localId: id,
  senderId: me ? '1' : '2',
  senderUsername: me ? 'kwesi' : 'Bella',
  isMe: me,
  text: text,
  kind: kind,
  timestamp: DateTime(2026, 12, 1, 10, minute),
  status: MessageStatus.read,
  amount: amount,
  currency: currency,
  metadata: {
    if (status != null) 'status': status,
    if (transferId != null) 'transferId': transferId,
  },
);

ChatMessage _text({
  String id = 'txt',
  String? serverId,
  String text = 'Will do',
  String? replyToId,
  String? replyToText,
  int minute = 5,
}) => ChatMessage(
  id: serverId ?? id,
  localId: id,
  senderId: '1',
  senderUsername: 'kwesi',
  isMe: true,
  text: text,
  kind: MessageKind.text,
  timestamp: DateTime(2026, 12, 1, 10, minute),
  status: MessageStatus.read,
  replyToId: replyToId,
  replyToText: replyToText,
  replyToSenderName: replyToId == null ? null : 'Bella',
);

class _Sent {
  String? text;
  String? replyToId;
  String? replyToText;
  String? replyToSenderName;
}

class _SeededChat extends PremiumChatNotifier {
  _SeededChat(super.ref, super.params, this.seed, this.sent);
  final List<ChatMessage> seed;
  final _Sent sent;

  @override
  Future<void> loadMessages({bool loadMore = false}) async {
    state = state.copyWith(messages: seed, isLoading: false, hasMore: false);
  }

  @override
  Future<void> sendTextMessage(
    String text, {
    String? replyToId,
    String? replyToText,
    String? replyToSenderName,
  }) async {
    sent
      ..text = text
      ..replyToId = replyToId
      ..replyToText = replyToText
      ..replyToSenderName = replyToSenderName;
  }
}

/// Opens the friend chat on [messages] (newest first), runs [body], then takes
/// the screen down before the pending-timer check.
Future<void> _withChat(
  WidgetTester tester,
  List<ChatMessage> messages,
  Future<void> Function(_Sent sent) body, {
  bool unlocked = true,
  bool launchEdition = false,
}) async {
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  SharedPreferences.setMockInitialValues({'azaman_theme': 0});
  AppConfig.enableDemoMode();
  final sent = _Sent();
  final container = ProviderContainer(
    overrides: [
      premiumChatProvider.overrideWith(
        (ref, p) => _SeededChat(ref, p, messages, sent),
      ),
      launchEditionServerProvider.overrideWith((ref) => launchEdition),
      if (unlocked) unlockedMoneyAccess(),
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
      child: const MaterialApp(
        home: FriendChatScreen(
          friendshipId: 'demo-friendship-2',
          friendUsername: 'Bella',
          friendId: 2,
        ),
      ),
    ),
  );
  await _settle(tester);
  await body(sent);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 5));
  container.dispose();
}

/// Bounded: the chat has animations that never settle.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Finder _inPreview(String text) => find.descendant(
  of: find.byKey(const ValueKey('chat_reply_preview')),
  matching: find.textContaining(text),
);

Finder _inQuote(String text) => find.descendant(
  of: find.byKey(const ValueKey('bubble_reply_quote')),
  matching: find.textContaining(text),
);

class _Calls {
  int replies = 0;
  int accepted = 0;
  int declined = 0;
}

Future<_Calls> _pumpReply(
  WidgetTester tester, {
  bool me = false,
  bool still = false,
}) async {
  final calls = _Calls();
  await tester.binding.setSurfaceSize(const Size(390, 700));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [unlockedMoneyAccess()],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: child!,
        ),
        home: Scaffold(
          body: Center(
            child: ChatMoneyReply(
              isMe: me,
              label: 'Money request from Bella, Pending',
              onReply: () => calls.replies++,
              child: ChatMoneyCard(
                amount: 150,
                currency: 'GHS',
                isMe: me,
                contactName: 'Bella',
                status: 'pending',
                isRequest: true,
                timestamp: DateTime(2026, 12, 1),
                onAccept: () => calls.accepted++,
                onDecline: () => calls.declined++,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 500));
  return calls;
}

Future<void> _pumpCard(
  WidgetTester tester, {
  required String status,
  double? amount = 150,
  bool me = false,
  bool request = false,
  String? memo,
  VoidCallback? onAccept,
  VoidCallback? onDecline,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [unlockedMoneyAccess()],
      child: MaterialApp(
        home: Scaffold(
          body: ChatMoneyCard(
            amount: amount,
            currency: 'GHS',
            isMe: me,
            contactName: 'Bella',
            status: status,
            isRequest: request,
            memo: memo,
            timestamp: DateTime(2026, 12, 1),
            onAccept: onAccept,
            onDecline: onDecline,
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  group('the reply gesture', () {
    for (final me in [false, true]) {
      final side = me ? 'mine, to the left' : 'theirs, to the right';
      final sign = me ? -1.0 : 1.0;

      testWidgets('a long enough swipe replies once ($side)', (tester) async {
        final calls = await _pumpReply(tester, me: me);
        await tester.drag(find.byType(ChatMoneyCard), Offset(120 * sign, 0));
        await _settle(tester);
        expect(calls.replies, 1);
        expect(calls.accepted + calls.declined, 0);
      });

      testWidgets('a short or wrong-way swipe does nothing ($side)', (
        tester,
      ) async {
        final calls = await _pumpReply(tester, me: me);
        await tester.drag(find.byType(ChatMoneyCard), Offset(40 * sign, 0));
        await _settle(tester);
        await tester.drag(find.byType(ChatMoneyCard), Offset(-120 * sign, 0));
        await _settle(tester);
        expect(calls.replies, 0);
      });
    }

    testWidgets('sliding back before letting go cancels, and the card returns '
        'to its place', (tester) async {
      final calls = await _pumpReply(tester);
      final card = find.byKey(const ValueKey('chat-doc-side'));
      final rest = tester.getTopLeft(card);
      final g = await tester.startGesture(
        tester.getCenter(find.byType(ChatMoneyCard)),
      );
      await g.moveBy(const Offset(30, 0));
      await g.moveBy(const Offset(60, 0));
      await tester.pump();
      expect(tester.getTopLeft(card).dx, greaterThan(rest.dx + 40));
      await g.moveBy(const Offset(-60, 0));
      await tester.pump();
      await g.up();
      await _settle(tester);
      expect(calls.replies, 0);
      expect(tester.getTopLeft(card), rest);
    });

    testWidgets(
      'reduced motion: the card stays put and the swipe still works',
      (tester) async {
        final calls = await _pumpReply(tester, still: true);
        final card = find.byKey(const ValueKey('chat-doc-side'));
        final rest = tester.getTopLeft(card);
        final g = await tester.startGesture(
          tester.getCenter(find.byType(ChatMoneyCard)),
        );
        await g.moveBy(const Offset(30, 0));
        await g.moveBy(const Offset(60, 0));
        await tester.pump();
        expect(tester.getTopLeft(card), rest);
        final arrow = find.ancestor(
          of: find.byKey(const ValueKey('chat-money-reply-arrow')),
          matching: find.byType(Opacity),
        );
        expect(tester.widget<Opacity>(arrow.first).opacity, 1);
        await g.up();
        await tester.pump();
        expect(calls.replies, 1);
      },
    );

    testWidgets('press and hold offers Reply; the card buttons still work', (
      tester,
    ) async {
      final calls = await _pumpReply(tester);
      await tester.longPress(find.text('Payment requested'));
      await _settle(tester);
      final action = find.byKey(const ValueKey('chat-money-reply-action'));
      expect(action, findsOneWidget);
      expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
      await tester.tap(action);
      await _settle(tester);
      expect(calls.replies, 1);
      expect(calls.accepted + calls.declined, 0);

      await tester.tap(find.text('Decline'));
      await _settle(tester);
      expect(calls.declined, 1);
      expect(calls.replies, 1);
    });

    testWidgets('dismissing the sheet does not reply', (tester) async {
      final calls = await _pumpReply(tester);
      await tester.longPress(find.text('Payment requested'));
      await _settle(tester);
      await tester.tapAt(const Offset(195, 10));
      await _settle(tester);
      expect(
        find.byKey(const ValueKey('chat-money-reply-action')),
        findsNothing,
      );
      expect(calls.replies, 0);
    });

    testWidgets('a screen reader gets a Reply action and no amount', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final calls = await _pumpReply(tester);
      final node = tester.getSemantics(find.byType(ChatMoneyReply));
      final data = node.getSemanticsData();
      expect(data.label, 'Money request from Bella, Pending');
      final id = data.customSemanticsActionIds!.singleWhere(
        (i) => CustomSemanticsAction.getAction(i)?.label == 'Reply',
      );
      node.owner!.performAction(node.id, SemanticsAction.customAction, id);
      await tester.pump();
      expect(calls.replies, 1);
      handle.dispose();
    });
  });

  group('how a reply quotes a money event', () {
    test('the line names the event, the amount and the server status', () {
      final event = ChatMoneyEvent.of(_money())!;
      expect(event.label, 'Money request');
      expect(event.line(locked: false), 'Money request · GH₵ 150.00 · Pending');
      expect(event.line(locked: true), 'Money request · GH₵ •••• · Pending');
      expect(
        event.spoken(isMe: false, friendName: 'Bella'),
        'Money request from Bella, Pending',
      );
    });

    test('what the server did not say is not invented', () {
      final event = ChatMoneyEvent.of(
        _money(kind: MessageKind.peerTransfer, amount: null, status: null),
      )!;
      expect(event.line(locked: false), 'Money transfer · —');
    });

    test('a decline is about a request, not a transfer', () {
      final event = ChatMoneyEvent.of(
        _money(kind: MessageKind.peerTransfer, status: 'DECLINED'),
      )!;
      expect(
        event.line(locked: false),
        'Money request · GH₵ 150.00 · Declined',
      );
    });

    test('finance moments and pay-for-me cards', () {
      ChatMessage card(MessageKind kind, Map<String, dynamic> meta) =>
          ChatMessage(
            id: 'c',
            localId: 'c',
            senderId: '2',
            isMe: false,
            text: '',
            kind: kind,
            timestamp: DateTime(2026, 12, 1),
            metadata: meta,
          );
      String? line(MessageKind kind, Map<String, dynamic> meta) =>
          ChatMoneyEvent.of(card(kind, meta))?.line(locked: false);

      expect(
        line(MessageKind.financeMoment, {
          'financeMoment': 'receipt',
          'amountGhs': '1240.50',
          'status': 'PAID',
        }),
        'Receipt · GH₵ 1,240.50 · Paid',
      );
      expect(
        line(MessageKind.financeMoment, {'financeMoment': 'split'}),
        'Split bill · —',
      );
      // The saved status may be old, so it is left to the card.
      expect(
        line(MessageKind.billPayRequest, {
          'payRequestId': 'p1',
          'amountGhs': '80.00',
          'status': 'PENDING',
        }),
        'Pay for me · GH₵ 80.00',
      );
      // Not drawn as cards, so not money events.
      expect(line(MessageKind.financeMoment, {'financeMoment': 'x'}), isNull);
      expect(line(MessageKind.billPayRequest, const {}), isNull);
      expect(line(MessageKind.text, const {}), isNull);
    });

    test('only sentences the server writes are replaced', () {
      const f = ChatMoneyEvent.labelForStoredQuote;
      expect(f('Sent 5.00 USDC'), 'Money transfer');
      expect(f('Fulfilled request: 5.00 USDC sent'), 'Money transfer');
      expect(f('Requested 5.00 USDC'), 'Money request');
      expect(f('Declined request for 5.00 USDC'), 'Money request');
      expect(f('Sent 5.00 cedis for the taxi'), isNull);
      expect(f('Can you send 5.00 USDC'), isNull);
      expect(f(null), isNull);
    });

    test('a request takes the outcome the server reported later', () {
      final request = _money();
      ChatMessage answer(String status, {String? id = 't1'}) => _money(
        id: 'ans-$status',
        kind: MessageKind.peerTransfer,
        me: true,
        status: status,
        transferId: id,
      );
      String? after(List<ChatMessage> thread) => ChatMoneyEvent.withOutcome(
        request,
        ChatMoneyEvent.outcomes(thread),
      ).metadata?['status']?.toString();

      expect(after([request]), 'PENDING');
      expect(after([answer('COMPLETED'), request]), 'COMPLETED');
      expect(after([answer('DECLINED'), request]), 'DECLINED');
      expect(
        after([answer('DECLINED'), answer('COMPLETED'), request]),
        'COMPLETED',
      );
      // A failed try, or an answer to something else, settles nothing.
      expect(after([answer('FAILED'), request]), 'PENDING');
      expect(after([answer('COMPLETED', id: 't2'), request]), 'PENDING');
      expect(after([answer('COMPLETED', id: null), request]), 'PENDING');
    });
  });

  group('in the friend chat', () {
    testWidgets('swiping a request quotes it, and only its kind is sent', (
      tester,
    ) async {
      await _withChat(tester, [_money(text: 'Requested 150.00 USDC')], (
        sent,
      ) async {
        await tester.drag(find.byType(ChatMoneyCard), const Offset(120, 0));
        await _settle(tester);
        expect(_inPreview('Replying to Bella'), findsOneWidget);
        expect(
          _inPreview('Money request · GH₵ 150.00 · Pending'),
          findsOneWidget,
        );

        tester
            .widget<PremiumChatInput>(find.byType(PremiumChatInput))
            .onSendText('Paying tonight');
        await _settle(tester);
        expect(sent.text, 'Paying tonight');
        expect(sent.replyToId, 'req');
        expect(sent.replyToText, 'Money request');
        expect(sent.replyToSenderName, 'Bella');
        expect(find.byKey(const ValueKey('chat_reply_preview')), findsNothing);
      });
    });

    testWidgets('while money is locked neither the preview nor a quote shows '
        'the amount', (tester) async {
      await _withChat(
        tester,
        [
          _text(replyToId: 'req', replyToText: 'Requested 150.00 USDC'),
          _money(text: 'Requested 150.00 USDC'),
        ],
        (sent) async {
          await tester.drag(find.byType(ChatMoneyCard), const Offset(120, 0));
          await _settle(tester);
          expect(_inPreview('••••'), findsOneWidget);
          expect(_inQuote('••••'), findsOneWidget);
          expect(find.textContaining('150'), findsNothing);
        },
        unlocked: false,
      );
    });

    testWidgets('a paid request reads Paid in its card and in the quote, and '
        'cannot be paid again', (tester) async {
      await _withChat(
        tester,
        [
          _text(replyToId: 'req', replyToText: 'Money request'),
          _money(
            id: 'done',
            kind: MessageKind.peerTransfer,
            me: true,
            status: 'COMPLETED',
            minute: 3,
          ),
          _money(),
        ],
        (sent) async {
          expect(_inQuote('Money request · GH₵ 150.00 · Paid'), findsOneWidget);
          expect(find.text('Accept & Pay'), findsNothing);
          expect(find.text('Pending'), findsNothing);
        },
      );
    });

    testWidgets('a quote whose original is not loaded shows no amount', (
      tester,
    ) async {
      await _withChat(
        tester,
        [_text(replyToId: 'older', replyToText: 'Sent 5.00 USDC')],
        (sent) async {
          expect(_inQuote('Money transfer'), findsOneWidget);
          expect(find.textContaining('5.00'), findsNothing);
        },
      );
    });

    testWidgets('a card that waits for launch offers no reply', (tester) async {
      await _withChat(tester, [_text(), _money()], (sent) async {
        expect(find.byType(ChatMoneyCard), findsNothing);
        expect(find.byType(ChatMoneyReply), findsNothing);
      }, launchEdition: true);
    });

    testWidgets('a message the server does not have yet cannot be quoted', (
      tester,
    ) async {
      await _withChat(tester, [_text(serverId: '', text: 'On my way')], (
        sent,
      ) async {
        await tester.drag(find.text('On my way'), const Offset(-120, 0));
        await _settle(tester);
        expect(find.byKey(const ValueKey('chat_reply_preview')), findsNothing);
        expect(
          find.text('You can reply once this message has been sent.'),
          findsOneWidget,
        );
      });
    });
  });

  group('the card says only what the server said', () {
    testWidgets('an unknown status claims neither Paid nor Failed', (
      tester,
    ) async {
      await _pumpCard(tester, status: 'processing');
      expect(find.text('—'), findsOneWidget);
      expect(find.text('Paid'), findsNothing);
      expect(find.text('Failed'), findsNothing);
      expect(find.text('Transfer from Bella'), findsOneWidget);
      expect(find.byKey(const ValueKey('chat-doc-seal')), findsNothing);
    });

    testWidgets('a decline does not read as money received', (tester) async {
      await _pumpCard(tester, status: 'declined');
      expect(find.text('Bella declined your request'), findsOneWidget);
      expect(find.textContaining('Received'), findsNothing);
    });

    testWidgets('a large amount is shown in full', (tester) async {
      await _pumpCard(tester, status: 'completed', amount: 1234567.89);
      expect(find.textContaining('1,234,567.89'), findsOneWidget);
    });

    testWidgets('nobody is asked to pay an unknown amount', (tester) async {
      await _pumpCard(
        tester,
        status: 'pending',
        amount: null,
        request: true,
        onAccept: () {},
        onDecline: () {},
      );
      expect(find.text('Accept & Pay'), findsNothing);
      expect(find.text('Decline'), findsOneWidget);
    });

    testWidgets('the sentence the server wrote is not shown as a memo', (
      tester,
    ) async {
      await _pumpCard(tester, status: 'completed', memo: 'Sent 5.00 USDC');
      expect(find.textContaining('5.00 USDC'), findsNothing);
      await _pumpCard(tester, status: 'completed', memo: 'For the taxi');
      expect(find.textContaining('For the taxi'), findsOneWidget);
    });
  });
}
