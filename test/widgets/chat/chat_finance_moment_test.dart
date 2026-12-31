// Finance moments in a thread: request, split and receipt cards.
//
// What these hold on to:
//   * unknown values read "—", never 0;
//   * "Paid" appears only for a status the server confirmed;
//   * progress is counted only from per-person states the server sent;
//   * the card is a document with its own shape and the issuer's mark on its
//     band; Pay and Decline appear only when the server made a transfer or a
//     pay-for-me request to settle;
//   * the amount is masked while money is locked.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/launch/launch_edition.dart'
    show launchEditionServerProvider, lockedFeaturesServerProvider;
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/shared_bill_models.dart';
import 'package:azaman/services/shared_bill_service.dart';
import 'package:azaman/widgets/shared_bill/bill_pay_request_card.dart';
import '../../fixtures/shared_bill_fixtures.dart' show payRequestMessageJson;
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/chat/chat_document_card.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/chat/chat_finance_moment.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';

import '../../support/fixed_tier_support.dart';
import '../../support/money_access_test_support.dart';

ChatMessage _finance(
  Map<String, dynamic>? meta, {
  bool me = false,
  String type = 'FINANCE_MOMENT',
}) => ChatMessage.fromJson({
  'id': 'f1',
  'senderId': me ? 1 : 2,
  'senderUsername': me ? 'me' : 'Bella',
  'content': '',
  'messageType': type,
  'metadata': meta,
  'createdAt': DateTime(2026, 12, 1).toIso8601String(),
}, myUserId: '1');

Widget _host(
  Widget child, {
  bool unlocked = true,
  AzTier tier = AzTier.still,
  bool launch = false,
  bool releaseCards = false,
}) => ProviderScope(
  overrides: [
    fixedTier(tier),
    if (unlocked) unlockedMoneyAccess(),
    if (releaseCards) lockedFeaturesServerProvider.overrideWith((ref) => {}),
    // The full edition unless a test asks for the launch edition.
    launchEditionServerProvider.overrideWith((ref) => launch),
  ],
  child: MaterialApp(
    theme: ThemeProvider.getThemeData(AzamanTheme.light),
    home: Scaffold(body: Center(child: child)),
  ),
);

Widget _bubble(ChatMessage m) => PremiumMessageBubble(message: m, myUserId: 1);

const _split = {
  'financeMoment': 'split',
  'title': 'Friday dinner',
  'amountGhs': '480.00',
  'people': [
    {'name': 'Bella', 'status': 'PAID'},
    {'name': 'Pyrax', 'status': 'PENDING'},
    {'name': 'Lamar', 'status': 'PAID'},
    {'name': 'Ibrah', 'status': 'PENDING'},
  ],
};

/// Small filled circles inside [of]: what a status dot is drawn as.
Finder _dotsIn(Finder of) => find.descendant(
  of: of,
  matching: find.byWidgetPredicate((w) {
    if (w is! Container) return false;
    final d = w.decoration;
    final width = w.constraints?.maxWidth ?? double.infinity;
    return d is BoxDecoration && d.shape == BoxShape.circle && width <= 12;
  }),
);

void main() {
  group('ChatFinanceData', () {
    test('an unknown kind or a missing payload is not a finance moment', () {
      expect(ChatFinanceData.fromMessage(_finance(null)), isNull);
      expect(
        ChatFinanceData.fromMessage(_finance({'financeMoment': 'gift'})),
        isNull,
      );
      expect(
        ChatFinanceData.fromMessage(_finance(_split, type: 'TEXT')),
        isNull,
      );
    });

    test(
      'progress is null, not zero, when the server sent no person states',
      () {
        final d = ChatFinanceData.fromMessage(
          _finance({
            'financeMoment': 'split',
            'people': [
              {'name': 'Bella'},
              {'name': 'Lamar'},
            ],
          }),
        )!;
        expect(d.paidCount, isNull);
        expect(ChatFinanceData.fromMessage(_finance(_split))!.paidCount, 2);
      },
    );

    test('only the server word PAID confirms', () {
      bool paid(String? s) => ChatFinanceData.fromMessage(
        _finance({'financeMoment': 'receipt', if (s != null) 'status': s}),
      )!.confirmedPaid;
      expect(paid('PAID'), isTrue);
      expect(paid('paid'), isTrue);
      expect(paid('PENDING'), isFalse);
      expect(paid('SENT'), isFalse);
      expect(paid(null), isFalse);
    });
  });

  group('split pictures', () {
    const withPictures = {
      'financeMoment': 'split',
      'title': 'Friday dinner',
      'amountGhs': '480.00',
      'people': [
        {'name': 'Bella', 'status': 'PAID', 'avatarUrl': 'art:person:woman:1'},
        {
          'name': 'Lamar',
          'status': 'PENDING',
          'profilePictureUrl': 'art:person:cap:7',
        },
        {'name': 'Ibrah', 'status': 'PENDING'},
      ],
    };

    test('a picture is read from the person, under either server key', () {
      final people = ChatFinanceData.fromMessage(
        _finance(withPictures),
      )!.people;
      expect(people[0].avatarUrl, 'art:person:woman:1');
      expect(people[1].avatarUrl, 'art:person:cap:7');
      expect(people[2].avatarUrl, isNull);
    });

    testWidgets('each row gives its picture to the avatar, not initials only', (
      tester,
    ) async {
      await tester.pumpWidget(_host(_bubble(_finance(withPictures))));
      String? urlOf(String name) {
        final row = find.byKey(ValueKey('chat-share-$name'));
        final avatar = find.descendant(
          of: row,
          matching: find.byType(ChatAvatar),
        );
        return tester.widget<ChatAvatar>(avatar).imageUrl;
      }

      expect(urlOf('Bella'), 'art:person:woman:1');
      expect(urlOf('Lamar'), 'art:person:cap:7');
      // No picture sent: the calm initials tile stays.
      expect(urlOf('Ibrah'), isNull);
    });

    testWidgets('on a 360 wide phone the viewer row keeps its name and a one '
        'line status beside the amount and Pay', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final meta = {
        'financeMoment': 'split',
        'title': 'Friday dinner',
        'amountGhs': '480.00',
        'people': [
          {'name': 'Bella', 'status': 'PAID', 'amountGhs': '120.00'},
          {
            'name': 'Pyrax',
            'status': 'PENDING',
            'amountGhs': '120.00',
            'you': true,
            'requestId': 'r-1',
          },
        ],
      };
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fixedTier(AzTier.still),
            unlockedMoneyAccess(),
            launchEditionServerProvider.overrideWith((ref) => false),
          ],
          child: MaterialApp(
            theme: ThemeProvider.getThemeData(AzamanTheme.light),
            home: Scaffold(
              body: Center(
                child: ChatFinanceMomentCard(
                  data: ChatFinanceData.fromMessage(_finance(meta))!,
                  isMe: false,
                  onPayShare: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      final row = find.byKey(const ValueKey('chat-share-Pyrax'));
      expect(row, findsOneWidget);
      // "You" is shown whole, "Waiting" stays on one line, and Pay is there.
      final you = tester.getSize(
        find.descendant(of: row, matching: find.text('You')),
      );
      final waiting = tester.getSize(
        find.descendant(of: row, matching: find.text('Waiting')),
      );
      expect(you.height, lessThan(24));
      expect(
        waiting.height,
        lessThan(18),
        reason: 'one line, never "Wai/ting"',
      );
      expect(find.byKey(const Key('chat-share-pay')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('the demo split carries a picture for every person', () {
      final demo = DemoSeedData.friendMessages('101')['messages'] as List;
      final split = demo.cast<Map>().firstWhere(
        (m) => (m['metadata'] as Map?)?['financeMoment'] == 'split',
      );
      final people = (split['metadata'] as Map)['people'] as List;
      for (final p in people.cast<Map>()) {
        expect(p['avatarUrl'], isNotNull, reason: '${p['name']} needs a face');
      }
    });
  });

  group('card', () {
    testWidgets('a split shows who paid from the server states', (
      tester,
    ) async {
      await tester.pumpWidget(_host(_bubble(_finance(_split))));
      expect(find.text('GH₵ 480.00'), findsOneWidget);
      expect(find.text('Friday dinner'), findsOneWidget);
      expect(find.text('2 of 4 paid'), findsOneWidget);
      // The card itself is not paid; only the two people the server marked.
      expect(find.byKey(const ValueKey('chat-finance-paid')), findsNothing);
      expect(find.text('Paid'), findsNWidgets(2));
    });

    testWidgets(
      'no per-person states: progress is a dash, amount missing is a dash',
      (tester) async {
        await tester.pumpWidget(
          _host(
            _bubble(
              _finance({
                'financeMoment': 'split',
                'people': [
                  {'name': 'Bella'},
                  {'name': 'Lamar'},
                ],
              }),
            ),
          ),
        );
        expect(find.text('— of 2 paid'), findsOneWidget);
        // The total and every part the server did not send read "—".
        final total = tester.widget<Text>(
          find.byKey(const ValueKey('chat-doc-amount')),
        );
        expect(total.data, '—');
        expect(find.textContaining('0.00'), findsNothing);
        expect(find.textContaining('0 of'), findsNothing);
      },
    );

    testWidgets('an open request says Waiting and never Paid or Sent', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          _bubble(
            _finance({
              'financeMoment': 'request',
              'amountGhs': '150',
              'status': 'PENDING',
            }),
          ),
        ),
      );
      expect(find.text('Pending'), findsOneWidget);
      expect(find.text('GH₵ 150.00'), findsOneWidget);
      expect(find.text('Paid'), findsNothing);
      expect(find.text('Sent'), findsNothing);
    });

    testWidgets('a receipt is Paid only when the server said so', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          _bubble(
            _finance({
              'financeMoment': 'receipt',
              'amountGhs': '64.50',
              'status': 'PAID',
            }),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('chat-finance-paid')), findsOneWidget);
      await tester.pumpWidget(
        _host(
          _bubble(_finance({'financeMoment': 'receipt', 'amountGhs': '64.50'})),
        ),
      );
      expect(find.byKey(const ValueKey('chat-finance-paid')), findsNothing);
      expect(find.text('Payment not confirmed'), findsOneWidget);
    });

    testWidgets('the amount is masked while money is locked', (tester) async {
      await tester.pumpWidget(
        _host(_bubble(_finance(_split)), unlocked: false),
      );
      expect(find.textContaining('480'), findsNothing);
      // The total and each person's part are all masked.
      expect(find.text('GH₵ ••••'), findsWidgets);
      expect(find.byKey(const ValueKey('chat-doc-reveal')), findsOneWidget);
      expect(find.text('Friday dinner'), findsOneWidget);
    });
  });

  group('document', () {
    testWidgets('an open request from a friend offers Pay and Decline', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          _bubble(
            _finance({
              'financeMoment': 'request',
              'title': 'Speaker rental',
              'amountGhs': '150.00',
              'status': 'PENDING',
              'transferId': 't1',
            }),
          ),
        ),
      );
      expect(find.byKey(const Key('chat-finance-pay')), findsOneWidget);
      expect(find.byKey(const Key('chat-finance-decline')), findsOneWidget);
    });

    testWidgets('no pay control without something the server can settle', (
      tester,
    ) async {
      // A request with no transfer behind it, a request I sent, a paid one,
      // and a split with no pay-for-me request on my row.
      for (final m in [
        _finance({
          'financeMoment': 'request',
          'amountGhs': '150.00',
          'status': 'PENDING',
        }),
        _finance({
          'financeMoment': 'request',
          'amountGhs': '150.00',
          'status': 'PENDING',
          'transferId': 't1',
        }, me: true),
        _finance({
          'financeMoment': 'request',
          'amountGhs': '150.00',
          'status': 'PAID',
          'transferId': 't1',
        }),
        _finance(_split),
      ]) {
        await tester.pumpWidget(_host(_bubble(m)));
        expect(find.byKey(const Key('chat-finance-pay')), findsNothing);
        expect(find.byKey(const Key('chat-share-pay')), findsNothing);
        expect(find.byType(ElevatedButton), findsNothing);
      }
    });

    testWidgets('a request I sent says it is waiting, with no Pay', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          _bubble(
            _finance({
              'financeMoment': 'request',
              'amountGhs': '150.00',
              'status': 'PENDING',
              'transferId': 't1',
            }, me: true),
          ),
        ),
      );
      expect(find.text('Waiting for them to pay'), findsOneWidget);
      expect(find.text('Paid'), findsNothing);
    });

    testWidgets('a split is per-person rows; only my open row can pay', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          _bubble(
            _finance({
              'financeMoment': 'split',
              'amountGhs': '480.00',
              'people': [
                {'name': 'Bella', 'status': 'PAID', 'amountGhs': '120.00'},
                {
                  'name': 'Pyrax',
                  'status': 'PENDING',
                  'amountGhs': '120.00',
                  'you': true,
                  'requestId': 'r1',
                },
                {'name': 'Ibrah', 'status': 'PENDING'},
              ],
            }),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('chat-share-Bella')), findsOneWidget);
      expect(find.byKey(const ValueKey('chat-share-Ibrah')), findsOneWidget);
      // One pay pill (mine), a missing part reads "—", never 0.
      expect(find.byKey(const Key('chat-share-pay')), findsOneWidget);
      expect(find.text('—'), findsWidgets);
      expect(find.text('You'), findsOneWidget);
    });

    testWidgets('it sits on a side like a bubble: theirs left, mine right', (
      tester,
    ) async {
      await tester.pumpWidget(_host(_bubble(_finance(_split))));
      expect(find.byKey(const ValueKey('chat-doc-card')), findsOneWidget);
      final screen = tester.getSize(find.byType(Scaffold));
      final theirs = tester.getRect(
        find.byKey(const ValueKey('chat-doc-card')),
      );
      expect(theirs.left, lessThan(screen.width * 0.1));
      // Bubble-sized: no more than about 78 percent of the thread.
      expect(theirs.width, lessThanOrEqualTo(screen.width * 0.8));

      await tester.pumpWidget(_host(_bubble(_finance(_split, me: true))));
      final mine = tester.getRect(find.byKey(const ValueKey('chat-doc-card')));
      expect(mine.right, greaterThan(screen.width * 0.9));
      expect(mine.width, lessThanOrEqualTo(screen.width * 0.8));
    });

    testWidgets('receipts follow the sender and keep a compact silhouette', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          _bubble(
            _finance({
              'financeMoment': 'receipt',
              'amountGhs': '12.00',
              'status': 'PAID',
            }),
          ),
        ),
      );
      final card = tester.getRect(find.byKey(const ValueKey('chat-doc-card')));
      final screen = tester.getSize(find.byType(Scaffold));
      expect(card.left, lessThan(screen.width * .1));
      expect(card.width, lessThanOrEqualTo(248));
      expect(card.height, lessThan(150));
      await tester.pumpWidget(
        _host(
          _bubble(
            _finance({
              'financeMoment': 'receipt',
              'amountGhs': '12.00',
              'status': 'PAID',
            }, me: true),
          ),
        ),
      );
      expect(
        tester.getRect(find.byKey(const ValueKey('chat-doc-card'))).right,
        greaterThan(screen.width * .9),
      );
    });

    testWidgets('the chip says Pending, Paid, Declined or Expired only as the '
        'server said so', (tester) async {
      Future<void> chip(String? status, String word) async {
        await tester.pumpWidget(
          _host(
            _bubble(
              _finance({
                'financeMoment': 'request',
                'amountGhs': '30.00',
                'status': ?status,
              }),
            ),
          ),
        );
        expect(find.text(word), findsOneWidget, reason: '$status');
      }

      await chip(null, 'Pending');
      await chip('PENDING', 'Pending');
      await chip('PAID', 'Paid');
      await chip('DECLINED', 'Declined');
      await chip('EXPIRED', 'Expired');
    });

    testWidgets('a declined or expired request offers no Pay or Decline', (
      tester,
    ) async {
      for (final status in ['DECLINED', 'EXPIRED']) {
        await tester.pumpWidget(
          _host(
            _bubble(
              _finance({
                'financeMoment': 'request',
                'amountGhs': '30.00',
                'status': status,
                'transferId': 't1',
              }),
            ),
          ),
        );
        expect(find.byKey(const Key('chat-finance-pay')), findsNothing);
        expect(find.byKey(const Key('chat-finance-decline')), findsNothing);
      }
    });

    testWidgets('a bill carries the business mark and itemised lines', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          _bubble(
            _finance({
              'financeMoment': 'bill',
              'businessName': "Chef Abby's",
              'amountGhs': '312.00',
              'items': [
                {'name': 'Jollof', 'qty': 2, 'amountGhs': '160.00'},
              ],
            }),
          ),
        ),
      );
      expect(find.text("Chef Abby's"), findsWidgets);
      expect(
        find.byKey(const ValueKey('chat-doc-mark-business')),
        findsOneWidget,
      );
      expect(find.text('Jollof  x2'), findsOneWidget);
      expect(find.text('GH₵ 160.00'), findsOneWidget);
      expect(find.text('GH₵ 312.00'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);
      expect(find.text('Paid'), findsNothing);
    });

    testWidgets('a request from a friend carries the friend, not Azaman', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          _bubble(_finance({'financeMoment': 'request', 'amountGhs': '150'})),
        ),
      );
      expect(
        find.byKey(const ValueKey('chat-doc-mark-person')),
        findsOneWidget,
      );
      expect(find.text('Bella'), findsWidgets);
    });

    testWidgets('a receipt with no business is issued by Azaman', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          _bubble(
            _finance({
              'financeMoment': 'receipt',
              'amountGhs': '64.50',
              'status': 'PAID',
            }),
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey('chat-doc-mark-azaman')),
        findsOneWidget,
      );
      expect(find.text('Issued by Azaman'), findsOneWidget);
    });

    testWidgets('receipt details expand in place and collapse again', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          _bubble(
            _finance({
              'financeMoment': 'receipt',
              'status': 'PAID',
              'amountGhs': '30.00',
              'items': [
                {'name': 'Meat pie', 'qty': 3, 'amountGhs': '30.00'},
              ],
            }),
          ),
        ),
      );
      expect(find.textContaining('Meat pie'), findsNothing);
      await tester.tap(find.text('View receipt'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Meat pie'), findsOneWidget);
      await tester.tap(find.text('Hide items'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Meat pie'), findsNothing);
    });

    testWidgets('the seal appears only for a server-confirmed receipt', (
      tester,
    ) async {
      Future<void> pump(Map<String, dynamic> meta) =>
          tester.pumpWidget(_host(_bubble(_finance(meta))));
      await pump({
        'financeMoment': 'receipt',
        'amountGhs': '64.50',
        'status': 'PAID',
      });
      expect(find.byKey(const ValueKey('chat-doc-seal')), findsOneWidget);
      await pump({'financeMoment': 'receipt', 'amountGhs': '64.50'});
      expect(find.byKey(const ValueKey('chat-doc-seal')), findsNothing);
      await pump({
        'financeMoment': 'request',
        'amountGhs': '64.50',
        'status': 'PAID',
      });
      expect(find.byKey(const ValueKey('chat-doc-seal')), findsNothing);
    });

    testWidgets('the delivery slides in once, never twice', (tester) async {
      ChatDocumentDelivery.instance.resetForTest();
      final request = _finance({'financeMoment': 'request', 'amountGhs': '9'});
      await tester.pumpWidget(_host(_bubble(request), tier: AzTier.full));
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pump(const Duration(seconds: 2));
      expect(tester.hasRunningAnimations, isFalse);
      // The same document again (a scroll back): no replay.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_host(_bubble(request), tier: AzTier.full));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('Still never moves the card', (tester) async {
      ChatDocumentDelivery.instance.resetForTest();
      await tester.pumpWidget(
        _host(
          _bubble(_finance({'financeMoment': 'request', 'amountGhs': '9'})),
        ),
      );
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('launch edition', () {
    testWidgets(
      'a live pay-for-me request cannot offer wallet payment before custody',
      (tester) async {
        final message = ChatMessage.fromJson(
          payRequestMessageJson(),
          myUserId: '9',
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              fixedTier(AzTier.still),
              unlockedMoneyAccess(),
              launchEditionServerProvider.overrideWith((ref) => true),
              billPayRequestProvider('r-1').overrideWith(
                (ref) async => BillPayRequest.fromJson({
                  'id': 'r-1',
                  'canPay': true,
                  'status': 'PENDING',
                  'amountGhs': '120.00',
                }),
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: BillPayRequestCard(message: message, isMe: false),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('bill-pay-decline')), findsOneWidget);
        expect(find.byKey(const Key('bill-pay-pay')), findsNothing);
        expect(find.textContaining('From your wallet'), findsNothing);
        expect(
          find.textContaining('Payment through chat is unavailable'),
          findsOneWidget,
        );
      },
    );

    testWidgets('releasing cards does not release wallet payments', (
      tester,
    ) async {
      for (final meta in [
        {
          'financeMoment': 'request',
          'amountGhs': '150.00',
          'status': 'PENDING',
          'transferId': 't1',
        },
        {
          'financeMoment': 'split',
          'amountGhs': '120.00',
          'people': [
            {
              'name': 'Ama',
              'status': 'PENDING',
              'amountGhs': '120.00',
              'you': true,
              'requestId': 'r1',
            },
          ],
        },
      ]) {
        await tester.pumpWidget(
          _host(_bubble(_finance(meta)), launch: true, releaseCards: true),
        );
        expect(find.byKey(const ValueKey('chat-doc-card')), findsOneWidget);
        expect(find.byKey(const Key('chat-finance-pay')), findsNothing);
        expect(find.byKey(const Key('chat-share-pay')), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a request and a split do not appear, and leave no gap', (
      tester,
    ) async {
      await tester.pumpWidget(_host(_bubble(_finance(_split)), launch: true));
      expect(find.byKey(const ValueKey('chat-finance-split')), findsNothing);
      expect(find.byType(ChatFinanceMomentCard), findsNothing);
      expect(find.text('Pay'), findsNothing);
      expect(find.byType(ElevatedButton), findsNothing);
    });

    testWidgets('a receipt (a payment already confirmed) still shows', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          _bubble(
            _finance({
              'financeMoment': 'receipt',
              'amountGhs': '64.50',
              'status': 'PAID',
            }),
          ),
          launch: true,
        ),
      );
      expect(find.byType(ChatFinanceMomentCard), findsOneWidget);
    });

    testWidgets('with the edition off the split card shows', (tester) async {
      await tester.pumpWidget(_host(_bubble(_finance(_split))));
      expect(find.byKey(const ValueKey('chat-finance-split')), findsOneWidget);
    });
  });

  group('status label', () {
    const key = ValueKey('status-under-test');
    for (final status in const [
      ChatDocStatus.confirmed('Paid', chipKey: key),
      ChatDocStatus.waiting('Waiting', chipKey: key),
      ChatDocStatus.closed('Declined', chipKey: key),
      ChatDocStatus.unknown(chipKey: key),
    ]) {
      testWidgets('${status.kind.name}: a rounded label with words, no dot', (
        tester,
      ) async {
        await tester.pumpWidget(
          _host(
            Consumer(
              builder: (context, ref, _) => ChatDocumentCard(
                issuer: const ChatDocIssuer.person(name: 'Bella'),
                docLabel: 'Request',
                tone: ChatTone.of(ref.watch(themeProvider)),
                amountText: 'GH₵ 150.00',
                fromMe: false,
                status: status,
              ),
            ),
          ),
        );
        final chip = find.byKey(key);
        expect(
          find.descendant(of: chip, matching: find.text(status.label)),
          findsOneWidget,
        );
        final box = tester.widget<Container>(chip).decoration as BoxDecoration;
        expect(box.borderRadius, BorderRadius.circular(99));
        expect(box.color, isNotNull);
        expect(_dotsIn(find.byType(ChatDocumentCard)), findsNothing);
        // Flush with the end of the header line, whatever the word.
        final header = find
            .ancestor(of: chip, matching: find.byType(Row))
            .first;
        expect(
          tester.getRect(chip).right,
          closeTo(tester.getRect(header).right, 0.5),
        );
      });
    }

    for (final moment in const [
      {'financeMoment': 'request', 'amountGhs': '150', 'status': 'PENDING'},
      {'financeMoment': 'receipt', 'amountGhs': '64.50', 'status': 'PAID'},
      {'financeMoment': 'bill', 'amountGhs': '80.00', 'status': 'PENDING'},
      _split,
    ]) {
      testWidgets('a ${moment['financeMoment']} ticket has no status dot', (
        tester,
      ) async {
        await tester.pumpWidget(_host(_bubble(_finance(moment))));
        final card = find.byType(ChatDocumentCard);
        expect(card, findsOneWidget);
        expect(_dotsIn(card), findsNothing);
      });
    }
  });

  group('progress bar', () {
    testWidgets('Still draws it filled at once, Full animates', (tester) async {
      await tester.pumpWidget(_host(_bubble(_finance(_split))));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpWidget(
        _host(_bubble(_finance(_split)), tier: AzTier.full),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('demo seed', () {
    test('the demo threads carry a split, a request and a receipt', () {
      ChatFinanceKind? kindOf(Map<String, dynamic> j) =>
          ChatFinanceData.fromMessage(
            ChatMessage.fromJson(j, myUserId: '1'),
          )?.kind;
      final kinds = <ChatFinanceKind>{};
      for (final id in ['101', '102']) {
        final list = DemoSeedData.friendMessages(id)['messages'] as List;
        for (final j in list) {
          final k = kindOf(Map<String, dynamic>.from(j as Map));
          if (k != null) kinds.add(k);
        }
      }
      expect(kinds, ChatFinanceKind.values.toSet());
    });
  });
}
