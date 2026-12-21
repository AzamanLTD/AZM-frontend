// Shared bills and "pay for me" in the app: the shapes /api/shared-bills
// really sends (money as exact cedi strings), the wire calls (one
// Idempotency-Key per payment, the second factor in the body), the switch
// being off, the chat card's words and buttons, and the table bill view:
// nobody waits for a split (each pays what they ordered), anyone can say who
// had a line, only the host sees "Change split", anyone can pay the rest.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/restaurant/eat_table_join.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/shared_bill_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/shared_bill_service.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/security/second_factor.dart';
import 'package:azaman/widgets/shared_bill/bill_pay_request_card.dart';
import 'package:azaman/widgets/shared_bill/shared_bill_sheets.dart';
import 'package:azaman/widgets/shared_bill/table_bill_view.dart';

import 'fixtures/shared_bill_fixtures.dart';

http.Response _json(int status, Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const secureStorage = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ApiClient.operationAccountOverride = () async => 'acct-test';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, (call) async => null);
  });
  tearDown(() {
    ApiClient.operationAccountOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, null);
  });

  group('money', () {
    test('cedi strings are shown exactly, grouped, never through a double', () {
      expect(ghs('120'), 'GH₵ 120.00');
      expect(ghs('1234.5'), 'GH₵ 1,234.50');
      expect(ghs('0.1'), 'GH₵ 0.10');
      expect(ghs(null), 'GH₵ 0.00');
      expect(pesewas('31.46'), 3146);
      expect(pesewas('0.07'), 7);
      expect(pesewas('nonsense'), 0);
      expect(cedisFromPesewas(3146), '31.46');
      expect(cedisFromPesewas(5), '0.05');
    });
  });

  group('table bill', () {
    test('reads people, lines by who ordered them, the split and who paid', () {
      final t = TableBill.fromJson(tableBillJson());
      expect(t.isHost, isTrue);
      expect(t.people.map((p) => p.name), ['ama', 'kofi', 'esi']);
      final groups = t.linesByPerson;
      expect(groups.map((g) => g.$1?.name), ['ama', 'kofi', 'esi', null]);
      expect(groups.last.$2.single.addedByStaff, isTrue);
      final bill = t.bill!;
      expect(bill.splitMode, 'BY_ITEM');
      expect(t.splitMode, 'BY_ITEM');
      expect(bill.progress, closeTo(10270 / 27025, 1e-9));
      final paid = bill.shares.first;
      expect(paid.paidByFriend, isTrue);
      expect(paid.paidBy?.name, 'kofi');
      expect(bill.shares[2].pendingPayer?.name, 'yaw');
      expect(t.myShare?.id, 's-ama');
      expect(t.restGhs, '167.55');
      expect(t.canPayRest, isTrue);
      expect(t.canChangeSplit, isFalse);
      final sobolo = t.items.last;
      expect(sobolo.sharedByTable, isTrue);
      expect(sobolo.locked, isTrue);
      expect(sobolo.paidForBy.map((p) => p.name), ['ama', 'kofi', 'esi']);
    });

    test('the fixture follows the default split: each part is what that person ordered', () {
      for (final stage in ['ready', 'paying']) {
        final t = TableBill.fromJson(tableBillJson(stage: stage));
        final bill = t.bill!;
        var sum = 0;
        for (final share in bill.shares) {
          final lines = share.breakdown.fold<int>(0, (a, b) => a + pesewas(b.amountGhs));
          expect(lines, pesewas(share.amountGhs), reason: share.person.name);
          sum += pesewas(share.amountGhs);
          // Their own line is what they ordered.
          final own = t.items.where((l) => l.orderedBy?.id == share.person.id);
          expect(
            share.breakdown.any((b) => own.any((l) => l.name == b.name && b.amountGhs == l.lineTotalGhs)),
            isTrue,
            reason: share.person.name,
          );
        }
        expect(sum, pesewas(bill.totalGhs));
      }
      final open = TableBill.fromJson(tableBillJson(stage: 'open'));
      expect(open.bill, isNull);
      expect(open.previewByItem.map((p) => p.amountGhs), ['102.70', '129.72', '37.83']);
    });

    testWidgets('the view lists the table, the parts and "Paid by Kofi for you"', (
      tester,
    ) async {
      final t = TableBill.fromJson(tableBillJson());
      tester.view
        ..physicalSize = const Size(420, 1800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TableBillView(bill: t, colors: ThemeProvider().colors),
          ),
        ),
      );
      expect(find.text('3 at this table'), findsOneWidget);
      expect(find.text('Split by what you ordered'), findsOneWidget);
      expect(find.text('Paid by Kofi for you'), findsOneWidget);
      expect(find.text('Sent to Yaw'), findsOneWidget);
      expect(find.text('To pay'), findsOneWidget);
      expect(find.text('Added by the waiter'), findsOneWidget);
      expect(find.text('Shared by the table'), findsOneWidget);
      expect(find.text('GH₵ 270.25'), findsWidgets);
      // Someone has paid: the split is fixed, so no "Change split".
      expect(find.byKey(const Key('bill-change-split')), findsNothing);
    });

    testWidgets('the host sees "Change split" until anyone pays; a guest never does', (tester) async {
      tester.view
        ..physicalSize = const Size(420, 1800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var changes = 0;
      Future<void> pump(Map<String, dynamic> json) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TableBillView(
              bill: TableBill.fromJson(json),
              colors: ThemeProvider().colors,
              onChangeSplit: () => changes++,
              onLineTap: (_) {},
            ),
          ),
        ),
      );
      await pump(tableBillJson(stage: 'ready'));
      await tester.tap(find.byKey(const Key('bill-change-split')));
      expect(changes, 1);
      await pump(tableBillJson(stage: 'ready', viewerId: 9, viewerRole: 'GUEST'));
      expect(find.byKey(const Key('bill-change-split')), findsNothing);
      // Anyone can say who had a line.
      expect(find.byKey(const Key('bill-lines-hint')), findsOneWidget);
    });

    testWidgets('tapping a line offers "I had this" and "Shared by the table"', (tester) async {
      final t = TableBill.fromJson(tableBillJson(stage: 'ready', viewerId: 9, viewerRole: 'GUEST'));
      final jollof = t.items.first;
      expect(jollof.canClaim, isTrue);
      expect(jollof.canUnclaim, isFalse);
      String? picked;
      final theme = ThemeProvider();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => picked = await showLineSheet(
                  context,
                  theme: theme,
                  line: jollof,
                  nameOf: (p) => p?.id == '9' ? 'You' : (p?.firstName ?? 'Someone'),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('I had this'), findsOneWidget);
      expect(find.text('You share it with Ama.'), findsOneWidget);
      expect(find.text('Shared by the table'), findsOneWidget);
      expect(find.text("I didn't have this"), findsNothing);
      await tester.tap(find.byKey(const Key('line-CLAIM')));
      await tester.pumpAndSettle();
      expect(picked, 'CLAIM');
    });
  });

  test('a guest the host took off the bill is told so when they scan again', () {
    expect(
      eatTableJoinRefusal('REMOVED_FROM_TABLE', 'Forbidden'),
      contains('took you off'),
    );
  });

  group('wire', () {
    test('switch off: the table bill is null, the screen stays as it was', () async {
      final api = ApiClient(
        client: MockClient(
          (req) async => _json(403, {
            'success': false,
            'code': 'SHARED_BILLS_DISABLED',
            'message': 'Shared bills are not switched on yet.',
          }),
        ),
      );
      expect(await SharedBillService(api).tableBill('t-1'), isNull);
    });

    test('paying my share: one key per payment, kept on retry; the factor rides in the body', () async {
      final seen = <http.Request>[];
      var fail = true;
      final api = ApiClient(
        client: MockClient((req) async {
          seen.add(req);
          if (fail) {
            fail = false;
            throw http.ClientException('lost');
          }
          return _json(200, {'success': true, 'alreadyPaid': false, 'receipt': receiptJson()});
        }),
      );
      final service = SharedBillService(api);
      const factor = SecondFactor.password('pw');
      await expectLater(
        service.payMyShare('t-1', shareId: 's-ama', secondFactor: factor),
        throwsA(anything),
      );
      final receipt = await service.payMyShare(
        't-1',
        shareId: 's-ama',
        secondFactor: factor,
      );
      // What the screen showed rides along, so a changed part is refused.
      await service.payMyShare('t-1', expectedAmountGhs: '129.72', secondFactor: factor);
      expect(jsonDecode(seen.last.body)['expectedAmountGhs'], '129.72');
      seen.removeLast();
      expect(seen, hasLength(2));
      expect(seen.every((r) => r.url.path.endsWith('/shared-bills/dine-in/t-1/pay')), isTrue);
      final keys = seen.map((r) => r.headers['Idempotency-Key']).toSet();
      expect(keys, hasLength(1));
      expect(keys.single, isNotEmpty);
      final body = jsonDecode(seen.last.body) as Map<String, dynamic>;
      expect(body['shareId'], 's-ama');
      expect(body['password'], 'pw');
      expect(receipt.onBehalf, isTrue);
      expect(receipt.paidBy?.name, 'kofi');
      expect(receipt.billRemainingGhs, '167.55');
    });

    test('paying the rest: its own key, the amount shown, one receipt per part', () async {
      final seen = <http.Request>[];
      final api = ApiClient(
        client: MockClient((req) async {
          seen.add(req);
          return _json(200, {
            'success': true,
            'alreadyPaid': false,
            'amountGhs': '167.55',
            'receipt': receiptJson(),
            'receipts': [receiptJson(), receiptJson()],
          });
        }),
      );
      final receipts = await SharedBillService(api).payRest(
        't-1',
        expectedAmountGhs: '167.55',
        secondFactor: const SecondFactor.password('pw'),
      );
      expect(receipts, hasLength(2));
      expect(seen.single.url.path, endsWith('/shared-bills/dine-in/t-1/pay-rest'));
      expect(seen.single.headers['Idempotency-Key'], isNotEmpty);
      final body = jsonDecode(seen.single.body) as Map<String, dynamic>;
      expect(body['expectedAmountGhs'], '167.55');
      expect(body['password'], 'pw');
    });

    test('saying who had a line sends the action to that line', () async {
      late http.Request sent;
      final api = ApiClient(
        client: MockClient((req) async {
          sent = req;
          return _json(200, {'success': true, ...tableBillJson(stage: 'ready')});
        }),
      );
      final t = await SharedBillService(api).setLine('t-1', itemId: 'i2', action: 'CLAIM');
      expect(sent.method, 'PUT');
      expect(sent.url.path, endsWith('/shared-bills/dine-in/t-1/lines/i2'));
      expect(jsonDecode(sent.body), {'action': 'CLAIM'});
      expect(t.splitMode, 'BY_ITEM');
    });

    test('asking a friend sends their user id and my share', () async {
      late Map<String, dynamic> sent;
      final api = ApiClient(
        client: MockClient((req) async {
          sent = jsonDecode(req.body) as Map<String, dynamic>;
          return _json(201, {'success': true, 'request': {'id': 'r-1'}, 'messageId': 'm-1'});
        }),
      );
      final id = await SharedBillService(api).askFriend('t-1', friendUserId: '9', shareId: 's-ama');
      expect(id, 'r-1');
      expect(sent, {'friendUserId': 9, 'shareId': 's-ama'});
    });

    test('a custom split sends user ids as numbers and exact amounts', () async {
      late Map<String, dynamic> sent;
      final api = ApiClient(
        client: MockClient((req) async {
          sent = jsonDecode(req.body) as Map<String, dynamic>;
          return _json(200, {'success': true, ...tableBillJson()});
        }),
      );
      await SharedBillService(api).setSplit(
        't-1',
        mode: 'CUSTOM',
        amounts: {'7': '200.00', '9': '70.25'},
      );
      expect(sent['mode'], 'CUSTOM');
      expect(sent['amounts'], [
        {'userId': 7, 'amountGhs': '200.00'},
        {'userId': 9, 'amountGhs': '70.25'},
      ]);
    });
  });

  group('pay for me card', () {
    test('a BILL_PAY_REQUEST message is a bill card; older kinds unchanged', () {
      final m = ChatMessage.fromJson(payRequestMessageJson(), myUserId: '9');
      expect(m.kind, MessageKind.billPayRequest);
      final r = BillPayRequest.fromMessageMetadata(m.metadata)!;
      expect(
        r.headline(forPayer: true),
        "Pay Ama's bill at Auntie Muni's Kitchen — GH₵ 120.00",
      );
      expect(
        ChatMessage.fromJson({...payRequestMessageJson(), 'messageType': 'TEXT'}, myUserId: '9').kind,
        MessageKind.text,
      );
    });

    Future<void> pumpCard(WidgetTester tester, BillPayRequest r, {required bool isMe, bool canPay = true, bool locked = false, VoidCallback? onPay, VoidCallback? onDecline}) async {
      final theme = ThemeProvider();
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Center(
                child: BillPayRequestCardBody(
                  request: r,
                  isMe: isMe,
                  tone: ChatTone.of(theme),
                  canPay: canPay,
                  locked: locked,
                  onPay: onPay,
                  onDecline: onDecline,
                  onCancel: () {},
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('a hidden or missing amount never permits payment', (tester) async {
      final card = BillPayRequest.fromMessageMetadata(payRequestMetadata())!;
      var paid = 0;
      await pumpCard(tester, card, isMe: false, locked: true, onPay: () => paid++);
      expect(find.text(ghs(card.amountGhs)), findsNothing);
      await tester.tap(find.byKey(const Key('bill-pay-pay')));
      final missing = BillPayRequest.fromJson({'id':'missing','status':'PENDING','canPay':true});
      expect(missing.canPay, isFalse);
      await pumpCard(tester, missing, isMe: false, onPay: () => paid++);
      expect(find.text(ghs('0.00')), findsNothing);
      expect(find.text('\u2014'), findsOneWidget);
      await tester.tap(find.byKey(const Key('bill-pay-pay')));
      expect(paid, 0);
    });

    testWidgets('the friend sees Pay and Decline; Pay waits for the live state', (tester) async {
      var paid = 0;
      var declined = 0;
      final r = BillPayRequest.fromMessageMetadata(payRequestMetadata())!;
      await pumpCard(tester, r, isMe: false, onPay: () => paid++, onDecline: () => declined++);
      expect(find.text("Pay Ama's bill at Auntie Muni's Kitchen"), findsOneWidget);
      expect(find.text('GH₵ 120.00'), findsOneWidget);
      await tester.tap(find.byKey(const Key('bill-pay-pay')));
      await tester.tap(find.byKey(const Key('bill-pay-decline')));
      expect((paid, declined), (1, 1));

      await pumpCard(tester, r, isMe: false, canPay: false, onPay: () => paid++);
      await tester.tap(find.byKey(const Key('bill-pay-pay')));
      expect(paid, 1);
    });

    testWidgets('the sender sees it waiting, and can take it back', (tester) async {
      final r = BillPayRequest.fromMessageMetadata(payRequestMetadata())!;
      await pumpCard(tester, r, isMe: true);
      expect(find.text('Waiting for them to pay'), findsOneWidget);
      expect(find.byKey(const Key('bill-pay-cancel')), findsOneWidget);
      expect(find.byKey(const Key('bill-pay-pay')), findsNothing);
    });

    testWidgets('a card paid another way offers nothing to pay', (tester) async {
      final r = BillPayRequest.fromMessageMetadata({...payRequestMetadata(), 'status': 'EXPIRED'})!;
      await pumpCard(tester, r, isMe: false);
      expect(find.text('Already paid another way'), findsOneWidget);
      expect(find.byKey(const Key('bill-pay-pay')), findsNothing);
    });
  });
}
