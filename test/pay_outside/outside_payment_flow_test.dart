// Paying a shop from the bill to its answer, on one page: what the server's
// answer opens, what is sent, and what happens when something changed meanwhile.

import 'dart:convert';
import 'dart:typed_data';

import 'package:azaman/pay_outside/how_to_pay_page.dart';
import 'package:azaman/pay_outside/money_back_page.dart';
import 'package:azaman/pay_outside/check_receipt_page.dart';
import 'package:azaman/pay_outside/outside_payment.dart';
import 'package:azaman/pay_outside/outside_payment_api.dart';
import 'package:azaman/pay_outside/outside_payment_flow.dart';
import 'package:azaman/pay_outside/payment_message.dart';
import 'package:azaman/pay_outside/picture_text.dart';
import 'package:azaman/pay_outside/show_proof_page.dart';
import 'package:azaman/pay_outside/waiting_page.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:azaman/services/receipt_request.dart';
import 'package:azaman/widgets/paper/az_paper_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/money_access_test_support.dart';
import '../support/unlock_test_support.dart';

Map<String, dynamic> _json(
  String state, {
  String? due = '45.00',
  String amount = '45.00',
  int version = 0,
  String revision = 'r1',
  List<String>? next,
  Map<String, dynamic>? problem,
  Map<String, dynamic>? blocked,
  bool payAtBusiness = false,
  Map<String, dynamic>? refund,
}) {
  final pays = state == 'TO_PAY' || state == 'PROBLEM';
  final open = pays && blocked == null && !payAtBusiness;
  return {
    'kind': 'INVOICE',
    'id': 'inv-1',
    'reference': 'AZM-20261224-481073922',
    'title': 'Invoice',
    'business': {
      'id': 'bp-1',
      'bizId': 'setso',
      'name': 'Setso Kente',
      'logoUrl': null,
      'accentColor': '#14513F',
    },
    'currency': 'GHS',
    'amount': amount,
    'received': '0.00',
    'due': state == 'PAID' ? '0.00' : due,
    'state': state,
    'billOpen': pays,
    'version': version,
    'test': false,
    'notice': null,
    'updatedAt': null,
    'confirmedAt': null,
    'role': 'PAYER',
    'details': open
        ? {
            'channel': 'MOMO',
            'provider': 'MTN MoMo',
            'accountName': 'SETSO KENTE',
            'accountNumber': '0245550142',
            'revision': revision,
          }
        : null,
    'payAtBusiness': payAtBusiness,
    'blocked': blocked,
    'next': next ?? [if (open) 'SEND_PROOF'],
    'attemptsLeft': 5,
    'nudge': null,
    'refund': refund,
    'askAzaman': null,
    'attempts': [
      if (state != 'TO_PAY')
        {
          'number': 1,
          'proof': 'DETAILS',
          'status': state,
          'sentAt': '2026-12-24T10:00:00.000Z',
          'problem': problem,
        },
    ],
  };
}

/// What the shop gives back, as the server writes it.
Map<String, dynamic> _back(
  String state, {
  String amount = '45.00',
  String left = '0.00',
  bool missing = false,
  List<(String amount, String state)> sent = const [],
}) => {
  'state': state,
  'amount': amount,
  'left': left,
  'missing': missing,
  'sent': [
    for (final (i, one) in sent.indexed)
      {
        'number': i + 1,
        'amount': one.$1,
        'state': one.$2,
        'method': 'MOMO',
        'sentOn': '2026-12-25',
        'reference': '5520913387',
      },
  ],
};

OutsidePayment _payment(Map<String, dynamic> json) =>
    OutsidePayment.fromJson(json);

typedef _Sent = ({
  int version,
  String revision,
  bool oldAccount,
  OutsideProof proof,
});

class _Api extends OutsidePaymentApi {
  _Api(this.now);

  /// What the server answers to a read.
  OutsidePayment now;
  final sent = <_Sent>[];

  /// One for each time something is sent: an error, or the new state.
  final answers = <Object>[];
  int reminders = 0;
  Object? readFails;

  @override
  Future<OutsidePayment> read(BillKind kind, String id) async {
    if (readFails case final error?) throw error;
    return now;
  }

  @override
  Future<OutsidePayment> remind(OutsidePayment payment) async {
    reminders++;
    return now;
  }

  /// What was said about money back, with the version it was said of.
  final said = <(String, int)>[];

  @override
  Future<OutsidePayment> gotBack(OutsidePayment payment) =>
      _said('received', payment);

  @override
  Future<OutsidePayment> notBack(OutsidePayment payment) =>
      _said('missing', payment);

  Future<OutsidePayment> _said(String what, OutsidePayment payment) async {
    said.add((what, payment.version));
    final answer = answers.removeAt(0);
    if (answer is OutsidePayment) return now = answer;
    throw answer;
  }

  @override
  Future<OutsidePayment> send(
    OutsidePayment payment,
    OutsideProof proof, {
    required String revision,
    bool oldAccount = false,
  }) async {
    sent.add((
      version: payment.version,
      revision: revision,
      oldAccount: oldAccount,
      proof: proof,
    ));
    final answer = answers.removeAt(0);
    if (answer is OutsidePayment) return now = answer;
    throw answer;
  }
}

const _sms =
    'Payment made for GHS 45.00 to SETSO KENTE Current Balance: GHS 3412.60 . '
    'Reference: AZM-20261224-481073922. Transaction ID: 41772093855. Fee '
    'charged: GHS0.00';

class _Reader extends PictureTextReader {
  const _Reader();
  @override
  Future<String> read(String path) async => _sms;
}

ApiException _refused(String code) =>
    ApiException(message: 'Refused: $code', statusCode: 409, code: code);

Future<void> _pump(
  WidgetTester tester,
  _Api api, {
  Widget Function(OutsidePaymentDoor)? bill,
  VoidCallback? onPaid,
  FakePhone? lockedPhone,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (lockedPhone == null) unlockedMoneyAccess(),
        if (lockedPhone != null) ...[
          phoneLockProvider.overrideWithValue(lockedPhone),
          appUnlockGatewayProvider.overrideWithValue(FakeUnlockServer()),
        ],
        outsidePaymentApiProvider.overrideWithValue(api),
      ],
      child: MaterialApp(
        home: OutsidePaymentFlow(
          kind: BillKind.invoice,
          id: 'inv-1',
          bill: bill,
          onPaid: onPaid,
          proof: (page) => ShowProofPage(
            bill: page.bill,
            onSend: page.onSend,
            onCheck: page.onCheck,
            reader: const _Reader(),
            pick: ({required small, required camera, required most}) async => [
              XFile.fromData(Uint8List(0), path: '/none/a.png'),
            ],
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
}

/// Long enough for a slide; the page breathes, so it never settles.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _press(WidgetTester tester, String key) async {
  final target = find.byKey(ValueKey(key)).hitTestable();
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.pump();
  await tester.tap(target);
  await _settle(tester);
}

Future<void> _sendRead(WidgetTester tester) async {
  await _press(tester, 'pay-i-have-paid');
  expect(find.byType(ShowProofPage), findsOneWidget);
  await _press(tester, 'proof-pick');
  expect(find.byType(CheckReceiptPage), findsOneWidget);
  await _press(tester, 'receipt-send');
}

const _asks = ['REFUND_RECEIVED', 'REFUND_MISSING'];

OutsidePayment _onItsWay({int version = 4}) => _payment(
  _json(
    'REFUND',
    version: version,
    next: _asks,
    refund: _back('SENT', sent: [('45.00', 'SENT')]),
  ),
);

OutsidePayment _arrived() => _payment(
  _json(
    'REFUNDED',
    version: 5,
    next: const [],
    refund: _back('RECEIVED', sent: [('45.00', 'RECEIVED')]),
  ),
);

/// Says that the money arrived, and is sure of it.
Future<void> _sayArrived(WidgetTester tester) async {
  await _press(tester, 'back-arrived');
  await tester.tap(find.text('Yes, I have it').last);
  await _settle(tester);
}

void main() {
  group('money the shop gives back', () {
    testWidgets('is said to have arrived only by the customer', (tester) async {
      final api = _Api(_onItsWay())..answers.add(_arrived());
      await _pump(tester, api);
      expect(find.text('Setso Kente says it sent this'), findsOneWidget);
      expect(
        find.textContaining('Mobile money, 25 Dec 2026, 5520913387'),
        findsOneWidget,
      );

      await _press(tester, 'back-arrived');
      expect(
        find.text('Is GH₵\u00A045.00 back with you?'),
        findsOneWidget,
        reason: 'one slip of the thumb must not end what the shop owes',
      );
      await tester.tap(find.text('Not yet'));
      await _settle(tester);
      expect(api.said, isEmpty);

      await _sayArrived(tester);
      expect(api.said, [('received', 4)]);
      expect(find.text('You have your money back'), findsOneWidget);
      expect(find.byKey(const ValueKey('back-arrived')), findsNothing);
      expect(find.byKey(const ValueKey('back-missing')), findsNothing);
    });

    testWidgets('did not arrive: the shop has to send it again', (
      tester,
    ) async {
      final api = _Api(_onItsWay())
        ..answers.add(
          _payment(
            _json(
              'REFUND',
              version: 5,
              next: const ['REFUND_RECEIVED', 'ASK_AZAMAN'],
              refund: _back(
                'OWED',
                left: '45.00',
                missing: true,
                sent: [('45.00', 'MISSING')],
              ),
            ),
          ),
        );
      await _pump(tester, api);
      await _press(tester, 'back-missing');
      expect(api.said, [('missing', 4)]);
      expect(find.text('Setso Kente has to send it again'), findsOneWidget);
      expect(find.text('I have it already'), findsOneWidget);
      expect(find.byKey(const ValueKey('back-ask')), findsOneWidget);
    });

    testWidgets('a part on its way is not the whole', (tester) async {
      await _pump(
        tester,
        _Api(
          _payment(
            _json(
              'REFUND',
              next: _asks,
              refund: _back('OWED', left: '25.00', sent: [('20.00', 'SENT')]),
            ),
          ),
        ),
      );
      expect(find.text('GH₵\u00A020.00'), findsOneWidget);
      expect(find.text('Still to be sent'), findsOneWidget);
      expect(find.text('GH₵\u00A025.00'), findsOneWidget);
    });

    testWidgets('a part of a paid bill opens the same page', (tester) async {
      await _pump(
        tester,
        _Api(
          _payment(
            _json(
              'PAID',
              next: const ['REFUND_RECEIVED'],
              refund: _back('OWED', amount: '10.00', left: '10.00'),
            ),
          ),
        ),
      );
      expect(find.text('Setso Kente has to give this back'), findsOneWidget);
      expect(find.text('GH₵\u00A010.00'), findsOneWidget);
      expect(find.text('GH₵\u00A045.00'), findsOneWidget);
    });

    testWidgets('locked money asks who it is before anything is said', (
      tester,
    ) async {
      final api = _Api(_onItsWay());
      await _pump(tester, api, lockedPhone: FakePhone());
      await _sayArrived(tester);
      expect(api.said, isEmpty);
    });

    testWidgets('a change by the shop meanwhile is shown, and said', (
      tester,
    ) async {
      final api = _Api(_onItsWay())..answers.add(_refused('STALE_RECORD'));
      await _pump(tester, api);
      api.now = _payment(
        _json(
          'REFUND',
          version: 6,
          next: _asks,
          refund: _back('OWED', left: '25.00', sent: [('20.00', 'SENT')]),
        ),
      );
      await _sayArrived(tester);
      expect(api.said, hasLength(1), reason: 'never said again by itself');
      expect(find.text('GH₵\u00A020.00'), findsOneWidget);
      expect(find.textContaining('changed this meanwhile'), findsOneWidget);
    });

    testWidgets('no answer, and it was saved: the page shows it', (
      tester,
    ) async {
      final api = _Api(_onItsWay())
        ..answers.add(http.ClientException('no answer'));
      await _pump(tester, api);
      api.now = _arrived();
      await _sayArrived(tester);
      expect(find.byType(MoneyBackPage), findsOneWidget);
      expect(find.text('You have your money back'), findsOneWidget);
      expect(find.textContaining('not saved'), findsNothing);
    });
  });

  testWidgets('from the account to the wait, without leaving the page', (
    tester,
  ) async {
    final api = _Api(_payment(_json('TO_PAY')))
      ..answers.add(_payment(_json('WAITING', version: 1)));
    await _pump(tester, api);
    expect(find.text('024 555 0142'), findsOneWidget);
    await _sendRead(tester);

    final sent = api.sent.single;
    expect(sent.version, 0);
    expect(sent.revision, 'r1');
    expect(sent.oldAccount, isFalse);
    expect((sent.proof as DetailsProof).transactionId, '41772093855');
    expect(find.byType(WaitingPage), findsOneWidget);
    // The steps before are gone, so back leaves instead of sending again.
    expect(find.byType(HowToPayPage), findsNothing);
    expect(find.byType(ShowProofPage), findsNothing);
    expect(
      tester.widget<AzPaperStage>(find.byType(AzPaperStage)).faces,
      hasLength(1),
    );
  });

  testWidgets(
    'with money locked, how to pay waits for the person to prove it',
    (tester) async {
      final phone = FakePhone();
      await _pump(
        tester,
        _Api(_payment(_json('TO_PAY'))),
        lockedPhone: phone,
        bill: (door) => TextButton(
          key: const ValueKey('open'),
          onPressed: door.open,
          child: const Text('Your bill'),
        ),
      );
      // Looking at the bill's own page asks nothing.
      expect(phone.asked, 0);
      await _press(tester, 'open');
      expect(unlockPage(), findsOneWidget);
      expect(find.byType(HowToPayPage), findsNothing);
      await _press(tester, 'unlock-close');
      expect(find.byType(HowToPayPage), findsNothing);
      expect(find.text('Your bill').hitTestable(), findsOneWidget);

      phone.answer = true;
      await _press(tester, 'open');
      await _settle(tester);
      expect(find.byType(HowToPayPage), findsOneWidget);
    },
  );

  testWidgets('money that locked again on the way sends nothing unproved', (
    tester,
  ) async {
    final phone = FakePhone(answer: true);
    final api = _Api(_payment(_json('TO_PAY')))
      ..answers.add(_payment(_json('WAITING', version: 1)));
    await _pump(tester, api, lockedPhone: phone);
    phone.answer = false;
    await _press(tester, 'pay-i-have-paid');
    await _press(tester, 'proof-pick');
    await _press(tester, 'receipt-send');
    expect(unlockPage(), findsOneWidget);
    await _press(tester, 'unlock-close');
    expect(api.sent, isEmpty);
    // What they filled in is still there, and it is not called sent.
    expect(find.byType(CheckReceiptPage), findsOneWidget);
    expect(find.byType(WaitingPage), findsNothing);

    phone.answer = true;
    await _press(tester, 'receipt-send');
    await _settle(tester);
    expect(api.sent, hasLength(1));
    expect(find.byType(WaitingPage), findsOneWidget);
  });

  testWidgets('back goes one step at a time and keeps what was there', (
    tester,
  ) async {
    await _pump(
      tester,
      _Api(_payment(_json('TO_PAY'))),
      bill: (door) => AzPaperPage(
        title: 'Your bill',
        accent: null,
        builder: (_, _) => TextButton(
          key: const ValueKey('open'),
          onPressed: door.open,
          child: Text(door.payment?.canSend ?? false ? 'Pay it' : '—'),
        ),
      ),
    );
    expect(find.text('Pay it'), findsOneWidget);
    await _press(tester, 'open');
    await _press(tester, 'pay-i-have-paid');
    await _press(tester, 'proof-pick');
    expect(find.byType(CheckReceiptPage), findsOneWidget);
    for (final gone in [CheckReceiptPage, ShowProofPage, HowToPayPage]) {
      expect(find.byType(gone), findsOneWidget);
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(find.byType(gone), findsNothing);
    }
    expect(find.text('Pay it').hitTestable(), findsOneWidget);
  });

  testWidgets('an account changed meanwhile: the shop is told which was paid', (
    tester,
  ) async {
    final api = _Api(_payment(_json('TO_PAY')))
      ..answers.addAll([
        _refused('DETAILS_CHANGED'),
        _payment(_json('WAITING', version: 1)),
      ]);
    await _pump(tester, api);
    await _sendRead(tester);
    expect([for (final s in api.sent) s.oldAccount], [false, true]);
    expect({for (final s in api.sent) s.revision}, {'r1'});
    expect(find.byType(WaitingPage), findsOneWidget);
  });

  testWidgets('a bill that changed is shown before anything is sent', (
    tester,
  ) async {
    final api = _Api(_payment(_json('TO_PAY')))
      ..answers.add(_refused('STALE_RECORD'));
    await _pump(tester, api);
    await _press(tester, 'pay-i-have-paid');
    await _press(tester, 'proof-pick');
    api.now = _payment(
      _json('TO_PAY', due: '60.00', amount: '60.00', version: 2),
    );
    await _press(tester, 'receipt-send');
    expect(api.sent, hasLength(1));
    expect(
      find.textContaining(RegExp(r'It is now GH₵.60\.00')),
      findsOneWidget,
    );
    expect(find.byType(CheckReceiptPage), findsOneWidget);
  });

  testWidgets('a bill settled meanwhile is shown as it is', (tester) async {
    final api = _Api(_payment(_json('TO_PAY')))
      ..answers.add(_refused('STALE_RECORD'));
    var paid = 0;
    await _pump(tester, api, onPaid: () => paid++);
    await _press(tester, 'pay-i-have-paid');
    await _press(tester, 'proof-pick');
    api.now = _payment(_json('PAID', version: 3));
    await _press(tester, 'receipt-send');
    expect(find.text('Confirmed'), findsOneWidget);
    expect(paid, 1);
  });

  testWidgets('less than the bill: what is left can be paid', (tester) async {
    final api = _Api(
      _payment(
        _json(
          'PROBLEM',
          due: '20.00',
          version: 2,
          problem: {'reason': 'LESS', 'received': '25.00', 'note': null},
        ),
      ),
    );
    await _pump(tester, api);
    expect(
      find.textContaining(
        RegExp(r'We received GH₵.25\.00\. GH₵.20\.00 is left'),
      ),
      findsOneWidget,
    );
    await _press(tester, 'waiting-rest');
    expect(find.byType(HowToPayPage), findsOneWidget);
    expect(
      find.textContaining(RegExp(r'^GH₵.20\.00$')).hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('a bill that cannot be paid here says why', (tester) async {
    await _pump(
      tester,
      _Api(
        _payment(
          _json(
            'TO_PAY',
            blocked: {
              'code': 'PAID_BY_SHARES',
              'message': 'Each person pays their own part of this bill.',
              'instead': {'kind': 'TABLE_SHARE', 'id': 's-1'},
            },
          ),
        ),
      ),
    );
    expect(
      find.text('Each person pays their own part of this bill.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('pay-instead')), findsOneWidget);
    expect(find.byKey(const ValueKey('pay-i-have-paid')), findsNothing);
  });

  testWidgets('no answer from the server can be tried again', (tester) async {
    final api = _Api(_payment(_json('TO_PAY')))
      ..readFails = http.ClientException('gone');
    await _pump(tester, api);
    expect(find.text('Not opened'), findsOneWidget);
    api.readFails = null;
    await _press(tester, 'pay-try-again');
    expect(find.text('024 555 0142'), findsOneWidget);
  });

  test('only what the customer agreed to is sent, never the message', () {
    final body = detailsBody(
      DetailsProof(
        amount: '45.00',
        readFrom: ReadFrom.picture,
        network: MomoNetwork.telecel,
        paidAt: DateTime.utc(2026, 12, 24, 10),
        typed: const {'amount'},
      ),
    );
    expect(body, {
      'amount': '45.00',
      'network': 'TELECEL',
      'paidAt': '2026-12-24T10:00:00.000Z',
      'readBy': 'PICTURE_TEXT',
      'typed': ['amount'],
      'incomplete': true,
      'missing': ['transactionId', 'receiverName', 'reference'],
    });
    expect(jsonEncode(body), isNot(contains('alance')));
  });

  test('several pictures go in their order', () {
    final jpeg = Uint8List.fromList([0xff, 0xd8, 0xff, 0]);
    expect(
      () => ReceiptRequest.several(Uri.parse('https://a.test'), [jpeg]),
      returnsNormally,
    );
    expect(
      () => ReceiptRequest.several(Uri.parse('https://a.test'), [
        jpeg,
        Uint8List.fromList([1, 2]),
      ]),
      throwsFormatException,
    );
  });
}
