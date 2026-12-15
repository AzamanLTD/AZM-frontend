// Finance moments in a thread: request, split and receipt cards.
//
// What these hold on to:
//   * unknown values read "—", never 0;
//   * "Paid" appears only for a status the server confirmed;
//   * progress is counted only from per-person states the server sent;
//   * while Send and request is behind the glass there is no pay control and
//     the card opens the early-access sheet instead;
//   * the amount is masked while money is locked.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/chat/chat_finance_moment.dart';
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
  bool launch = false,
  bool unlocked = true,
  AzTier tier = AzTier.still,
}) => ProviderScope(
  overrides: [
    fixedTier(tier),
    launchEditionProvider.overrideWithValue(launch),
    if (unlocked) unlockedMoneyAccess(),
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

  group('card', () {
    testWidgets('a split shows who paid from the server states', (
      tester,
    ) async {
      await tester.pumpWidget(_host(_bubble(_finance(_split))));
      expect(find.text('GH₵ 480.00'), findsOneWidget);
      expect(find.text('Friday dinner'), findsOneWidget);
      expect(find.text('2 of 4 paid'), findsOneWidget);
      expect(find.text('Paid'), findsNothing);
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
        expect(find.text('—'), findsOneWidget);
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
      expect(find.text('Waiting'), findsOneWidget);
      expect(find.text('GH₵ 150.00'), findsOneWidget);
      expect(find.text('Paid'), findsNothing);
      expect(find.textContaining('Sent'), findsNothing);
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
      expect(find.text('••••'), findsOneWidget);
      expect(find.text('Friday dinner'), findsOneWidget);
    });
  });

  group('launch edition', () {
    testWidgets(
      'a request and a split carry an Opening soon pill and nothing that pays',
      (tester) async {
        await tester.pumpWidget(_host(_bubble(_finance(_split)), launch: true));
        expect(
          find.byKey(const ValueKey('chat-finance-opening-soon')),
          findsOneWidget,
        );
        expect(find.text('Pay'), findsNothing);
        expect(find.byType(ElevatedButton), findsNothing);
      },
    );

    testWidgets(
      'a receipt (a payment already confirmed) is untouched by the glass',
      (tester) async {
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
        expect(
          find.byKey(const ValueKey('chat-finance-opening-soon')),
          findsNothing,
        );
      },
    );

    testWidgets('with the edition off there is no pill', (tester) async {
      await tester.pumpWidget(_host(_bubble(_finance(_split))));
      expect(
        find.byKey(const ValueKey('chat-finance-opening-soon')),
        findsNothing,
      );
    });

    testWidgets('the pill opens the early-access sheet', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpWidget(_host(_bubble(_finance(_split)), launch: true));
      await tester.tap(find.byKey(const ValueKey('chat-finance-opening-soon')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.textContaining('Send and request'), findsWidgets);
    });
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
