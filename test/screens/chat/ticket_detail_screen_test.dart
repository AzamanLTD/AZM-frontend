// The ticket detail page: what it shows for every state, the actions that
// really exist, the money gate and the tap from a ticket in the thread.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/launch/launch_edition.dart'
    show launchEditionServerProvider;
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/chat_ticket_detail.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/chat/ticket_detail_screen.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';

import '../../support/fixed_tier_support.dart';
import '../../support/money_access_test_support.dart';

const _me = TicketParty(name: 'Kofi', isYou: true);
const _bella = TicketParty(name: 'Bella');

TicketDetail _detail(
  String status, {
  required bool mine,
  String? transfer,
  bool request = true,
}) => TicketDetail(
  isRequest: request,
  fromMe: mine,
  state: switch (status) {
    'PAID' => TicketState.paid,
    'DECLINED' => TicketState.declined,
    'EXPIRED' => TicketState.expired,
    _ => TicketState.pending,
  },
  me: _me,
  peer: _bella,
  currency: 'GHS',
  amount: 45,
  note: 'Coffee run',
  reference: 'AZM-REQ-3',
  method: 'Azaman transfer',
  at: DateTime(2026, 12, 14, 14, 5),
  transferId: transfer,
);

Widget _host(Widget child, {bool unlocked = true}) => ProviderScope(
  overrides: [
    fixedTier(AzTier.still),
    if (unlocked) unlockedMoneyAccess(),
    launchEditionServerProvider.overrideWith((ref) => false),
  ],
  child: MaterialApp(
    theme: ThemeProvider.getThemeData(AzamanTheme.light),
    home: child,
  ),
);

Future<void> _open(
  WidgetTester t,
  TicketDetail d, {
  bool unlocked = true,
  Size size = const Size(390, 844),
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(_host(TicketDetailScreen(detail: d), unlocked: unlocked));
  await t.pump(const Duration(milliseconds: 400));
}

bool _has(String key) => find.byKey(ValueKey(key)).evaluate().isNotEmpty;

void main() {
  test('a missing or unknown transfer status cannot open a paid receipt', () {
    for (final status in [null, 'NOT_RECOGNISED']) {
      final msg = ChatMessage.fromJson({
        'id': 'no-proof',
        'senderId': 2,
        'content': '',
        'messageType': 'TRANSFER_SENT',
        'metadata': {
          'amountGhs': '25.00',
          if (status != null) 'status': status,
        },
        'createdAt': DateTime(2026, 12, 14).toIso8601String(),
      }, myUserId: '1');
      final detail = TicketDetail.fromMessage(msg, fromMe: false, me: _me)!;
      expect(detail.state, TicketState.unknown);
      expect(detail.paid, isFalse);
      expect(detail.open, isFalse);
    }
  });
  testWidgets('received open request: amount, Pending, Pay and Decline', (
    t,
  ) async {
    await _open(t, _detail('PENDING', mine: false, transfer: 't1'));
    expect(find.byKey(const ValueKey('ticket-amount')), findsOneWidget);
    expect(find.text('GH\u{20B5} 45.00'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Bella is asking you for'), findsOneWidget);
    expect(_has('ticket-pay'), isTrue);
    expect(_has('ticket-decline'), isTrue);
    expect(_has('ticket-receipt') || _has('ticket-share'), isFalse);
    expect(_has('ticket-seal'), isFalse, reason: 'nothing confirmed');
    expect(find.text('AZM-REQ-3'), findsOneWidget);
    expect(find.text('Azaman transfer'), findsOneWidget);
    expect(find.text('Mon 14 Dec 2026'), findsOneWidget);
    expect(find.text('14:05'), findsOneWidget);
  });

  testWidgets('Pay closes the page and hands the choice back', (t) async {
    TicketDetailAction? got;
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      _host(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async =>
                  got = await Navigator.of(context).push<TicketDetailAction>(
                    MaterialPageRoute(
                      builder: (_) => TicketDetailScreen(
                        detail: _detail('PENDING', mine: false, transfer: 't1'),
                      ),
                    ),
                  ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ticket-pay')));
    await t.pumpAndSettle();
    expect(got, TicketDetailAction.pay);
  });

  testWidgets('my own open request: waits, offers no action', (t) async {
    await _open(t, _detail('PENDING', mine: true, transfer: 't1'));
    expect(find.text('Waiting for Bella to pay'), findsOneWidget);
    for (final k in const [
      'ticket-pay',
      'ticket-decline',
      'ticket-receipt',
      'ticket-share',
      'ticket-request-again',
    ]) {
      expect(_has(k), isFalse, reason: k);
    }
  });

  testWidgets('paid: the Seal, View receipt and Share', (t) async {
    await _open(t, _detail('PAID', mine: false));
    expect(find.text('Paid'), findsOneWidget);
    expect(_has('ticket-receipt'), isTrue);
    expect(_has('ticket-share'), isTrue);
    expect(_has('ticket-pay'), isFalse);
    expect(find.text('Confirmed by Azaman'), findsOneWidget);
  });

  testWidgets('declined and expired: Request again for my own request', (
    t,
  ) async {
    await _open(t, _detail('DECLINED', mine: true));
    expect(find.text('Declined'), findsOneWidget);
    expect(_has('ticket-request-again'), isTrue);
    await _open(t, _detail('EXPIRED', mine: true));
    expect(find.text('Expired'), findsOneWidget);
    expect(_has('ticket-request-again'), isTrue);
    await _open(t, _detail('DECLINED', mine: false));
    expect(_has('ticket-request-again'), isFalse);
  });

  testWidgets('from and to carry squircle pictures', (t) async {
    await _open(t, _detail('PAID', mine: false));
    expect(find.byKey(const ValueKey('ticket-from-avatar')), findsOneWidget);
    expect(find.byKey(const ValueKey('ticket-to-avatar')), findsOneWidget);
    expect(find.byKey(const ValueKey('ticket-peer-avatar')), findsOneWidget);
  });

  testWidgets('unknown values read a dash', (t) async {
    const d = TicketDetail(
      isRequest: false,
      fromMe: true,
      state: TicketState.pending,
      me: _me,
      peer: TicketParty(name: '—'),
      currency: 'GHS',
    );
    await _open(t, d);
    expect(find.text('—'), findsWidgets);
    expect(find.textContaining('0.00'), findsNothing);
  });

  testWidgets('locked money hides the amount and the reference', (t) async {
    await _open(t, _detail('PAID', mine: false), unlocked: false);
    expect(find.text('GH\u{20B5} ••••'), findsOneWidget);
    expect(find.text('GH\u{20B5} 45.00'), findsNothing);
    expect(find.text('AZM-REQ-3'), findsNothing);
    expect(find.byKey(const ValueKey('ticket-copy')), findsNothing);
  });

  testWidgets('fits a 360 by 640 screen with every action', (t) async {
    await _open(
      t,
      _detail('PENDING', mine: false, transfer: 't1'),
      size: const Size(360, 640),
    );
    expect(t.takeException(), isNull);
    final pay = t.getSize(find.byKey(const ValueKey('ticket-pay')));
    expect(pay.height, greaterThanOrEqualTo(48));
    expect(
      t.getRect(find.byKey(const ValueKey('ticket-pay'))).bottom,
      lessThanOrEqualTo(640),
      reason: 'the main choice is on screen without a scroll',
    );
  });

  testWidgets('tapping a request ticket in the thread opens its detail', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final msg = ChatMessage.fromJson({
      'id': 'f1',
      'senderId': 2,
      'senderUsername': 'Bella',
      'content': '',
      'messageType': 'FINANCE_MOMENT',
      'metadata': {
        'financeMoment': 'request',
        'title': 'Gym day pass',
        'amountGhs': '80.00',
        'status': 'PENDING',
        'transferId': 'tr1',
      },
      'createdAt': DateTime(2026, 12, 14).toIso8601String(),
    }, myUserId: '1');
    await t.pumpWidget(
      _host(Scaffold(body: PremiumMessageBubble(message: msg, myUserId: 1))),
    );
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.byKey(const ValueKey('chat-doc-open')));
    await t.pumpAndSettle();
    expect(find.byType(TicketDetailScreen), findsOneWidget);
    expect(find.text('GH\u{20B5} 80.00'), findsWidgets);
  });
}
