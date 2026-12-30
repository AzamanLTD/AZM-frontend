import 'dart:async';

import 'package:azaman/marketplace/shop/my_problem_steps.dart';
import 'package:azaman/marketplace/shop/product_question_screen.dart';
import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/business_page_harness.dart';
import '../../support/shop_server.dart';

class _Member extends AuthProvider {
  @override
  User? user;

  void signIn(String id) {
    user = User.fromJson({
      'id': id,
      'username': id,
      'token': 'test',
      'role': 'USER',
    });
    notifyListeners();
  }
}

Json _purchase([Json changes = const {}]) => orderJson('a', {
  'store': {'id': 's', 'name': 'Osu Shirts'},
  'stage': 'HANDED_OVER',
  'status': 'COMPLETED',
  'paymentState': 'CONFIRMED',
  'payment': 'WAITING',
  ...changes,
});

class _Server extends ShopServer {
  _Server() : super(orders: [_purchase()]);
  final member = _Member()..signIn('8');
  int? deny;
  int? chatError;
  Json? reply;

  @override
  Answer read(String path, Map<String, String> query) {
    if (path == '/direct-messages/my-thread') {
      expect(query, {'businessId': 's'});
      return (
        chatError ?? 200,
        {'success': chatError == null, 'messages': <Json>[]},
      );
    }
    expect(path, '/me/shop-orders/a');
    reads.add(path);
    return (deny ?? 200, {'success': deny == null, 'order': orders.single});
  }

  @override
  Answer act(String method, String path, Json body) {
    expect(method, 'POST');
    expect(path, '/me/shop-orders/a/problem');
    final report = problemJson('p1', {...body, 'note': body['note']});
    final saved = _purchase({
      'problems': [report],
    });
    orders = [saved];
    return (
      200,
      {'success': true, 'already': false, 'order': saved, ...?reply},
    );
  }
}

const _help = 'question-report-problem';
const _chat = ProductQuestionScreen.support(
  name: 'Osu Shirts',
  businessId: 's',
  orderId: 'a',
  canReply: true,
);

Future<_Server> _open(
  WidgetTester t, {
  _Server? server,
  Completer<ShopOrderView>? gate,
  Size size = const Size(390, 1100),
  double scale = 1,
}) async {
  final shop = server ?? _Server();
  var loads = 0;
  await showPage(
    t,
    shop,
    _chat,
    size: size,
    text: scale,
    more: [
      authProvider.overrideWith((_) => shop.member),
      shopReplyEventsProvider.overrideWithValue(const Stream<void>.empty()),
      if (gate != null)
        myShopOrderProvider.overrideWith((_, _) async {
          if (loads++ == 0) return ShopOrderView.fromJson(_purchase());
          return gate.future;
        }),
    ],
  );
  return shop;
}

Future<void> _form(WidgetTester t) async {
  await tapKey(t, _help);
  await tapKey(t, 'problem-damaged');
  await tapKey(t, 'more-i-a');
  await tapKey(t, 'problem-next');
  await tapKey(t, 'wish-money');
  await typeIn(t, 'problem-note', 'One shirt was torn.');
}

void main() {
  testWidgets(
    'a report uses the specific purchase and keeps the chat draft private',
    (t) async {
      final server = await _open(t);
      await t.enterText(find.byType(TextField), 'Draft for the shop');
      await t.pump();
      await _form(t);
      await tapKey(t, 'problem-send');
      expect(server.said, hasLength(1));
      expect(server.last.body, {
        'what': 'DAMAGED',
        'wants': 'MONEY_BACK',
        'note': 'One shirt was torn.',
        'lines': [
          {'itemId': 'i-a', 'quantity': 1},
        ],
      });
      expect(find.byType(MyProblemSteps), findsNothing);
      expect(find.text('Draft for the shop'), findsOneWidget);
      expect(
        find.textContaining('Waiting for the shop’s answer'),
        findsOneWidget,
      );
      expect(byKey(_help), findsNothing);
    },
  );

  testWidgets('a large type order report stays reachable on a narrow phone', (
    t,
  ) async {
    final server = await _open(t, size: const Size(320, 640), scale: 2);
    expect(t.takeException(), isNull);
    expect(t.getSize(byKey(_help)).height, greaterThanOrEqualTo(48));
    await tapKey(t, _help);
    expect(find.byType(MyProblemSteps), findsOneWidget);
    expect(t.takeException(), isNull);
    expect(server.said, isEmpty);
  });

  testWidgets('a narrow order chat preserves unsent text after backing out', (
    t,
  ) async {
    final server = await _open(t, size: const Size(320, 620));
    await t.enterText(find.byType(TextField), 'Question to the store');
    await t.pump();
    await tapKey(t, _help);
    expect(find.byType(MyProblemSteps), findsOneWidget);
    await t.pageBack();
    await settle(t);
    expect(find.text('Question to the store'), findsOneWidget);
    expect(server.said, isEmpty);
  });

  for (final change in <String, Json>{
    'different shop': {
      'store': {'id': 'other'},
    },
    'different order': {'id': 'other'},
    'changed reference': {'orderRef': 'ORD-b'},
    'changed total': {'amount': '360.00'},
    'changed lines': {
      'items': [
        {'id': 'i-a', 'quantity': 1},
      ],
    },
    'already reported': {
      'problems': [problemJson('old')],
    },
    'refunded': {'status': 'REFUNDED'},
  }.entries) {
    testWidgets('recheck blocks help on a ${change.key} before opening', (
      t,
    ) async {
      final server = await _open(t);
      server.orders = [_purchase(change.value)];
      await tapKey(t, _help);
      expect(find.byType(MyProblemSteps), findsNothing);
      expect(server.said, isEmpty);
      expect(server.reads.length, greaterThanOrEqualTo(2));
    });
  }

  testWidgets('a refused support thread cannot expose a report button', (
    t,
  ) async {
    await _open(t, server: _Server()..chatError = 403);
    expect(byKey(_help), findsNothing);
  });

  testWidgets('a later support refusal withdraws the previous action', (
    t,
  ) async {
    final server = await _open(t);
    expect(byKey(_help), findsOneWidget);
    server.chatError = 403;
    await t.tap(find.byTooltip('Refresh messages'));
    await settle(t);
    expect(byKey(_help), findsNothing);
    expect(server.said, isEmpty);
  });

  for (final code in [403, 404, 503]) {
    testWidgets(
      'order read failure $code hides help until a successful refresh',
      (t) async {
        final server = await _open(t);
        server.deny = code;
        await tapKey(t, _help);
        expect(find.byType(MyProblemSteps), findsNothing);
        expect(byKey(_help), findsNothing);
        server.deny = null;
        await t.tap(find.byTooltip('Refresh messages'));
        await settle(t);
        expect(byKey(_help), findsOneWidget);
        expect(server.said, isEmpty);
      },
    );
  }

  testWidgets('switching accounts cannot reopen a late order read', (t) async {
    final gate = Completer<ShopOrderView>();
    final server = await _open(t, gate: gate);
    await t.tap(byKey(_help));
    await t.pump();
    server.member.signIn('9');
    server.member.signIn('8');
    gate.complete(ShopOrderView.fromJson(_purchase()));
    await settle(t);
    expect(find.textContaining('Account changed'), findsOneWidget);
    expect(find.byType(MyProblemSteps), findsNothing);
    expect(server.said, isEmpty);
  });

  testWidgets('an account change closes access to the unsent form', (t) async {
    final server = await _open(t);
    await _form(t);
    server.member.signIn('9');
    await settle(t);
    expect(byKey('problem-send'), findsNothing);
    expect(find.text('One shirt was torn.'), findsNothing);
    expect(server.said, isEmpty);
  });

  testWidgets('a competing report is caught again before posting', (t) async {
    final server = await _open(t);
    await _form(t);
    server.orders = [
      _purchase({
        'problems': [problemJson('elsewhere')],
      }),
    ];
    await tapKey(t, 'problem-send');
    expect(server.said, isEmpty);
    expect(find.textContaining('already a request'), findsOneWidget);
  });

  testWidgets('a revoked order cannot receive details from an open form', (
    t,
  ) async {
    final server = await _open(t);
    await _form(t);
    server.deny = 403;
    await tapKey(t, 'problem-send');
    expect(server.said, isEmpty);
    expect(byKey('problem-error'), findsOneWidget);
  });

  for (final reply in <String, Json>{
    'partial': {
      'order': {'id': 'a'},
    },
    'pre-existing': {'already': true},
    'refused': {'success': false},
    'unrelated': {
      'order': _purchase({
        'problems': [problemJson('other')],
      }),
    },
  }.entries) {
    testWidgets('a ${reply.key} reply is checked without repeating the write', (
      t,
    ) async {
      final server = await _open(t);
      await _form(t);
      server.reply = reply.value;
      await tapKey(t, 'problem-send');
      expect(find.text('Check order'), findsOneWidget);
      expect(find.text('One shirt was torn.'), findsOneWidget);
      await tapKey(t, 'problem-send');
      expect(server.said, hasLength(1));
      expect(find.textContaining('already a request'), findsOneWidget);
    });
  }

  testWidgets('an unconfirmed report requires a separate read before retry', (
    t,
  ) async {
    final server = await _open(t);
    await _form(t);
    server.refuse = (503, 'RETRY', 'Unavailable');
    await tapKey(t, 'problem-send');
    expect(find.text('Check order'), findsOneWidget);
    await tapKey(t, 'problem-send');
    expect(find.text('Tell the shop'), findsOneWidget);
    expect(server.said, hasLength(1));
    await tapKey(t, 'problem-send');
    expect(server.said, hasLength(2));
    expect(find.byType(MyProblemSteps), findsNothing);
  });
}
