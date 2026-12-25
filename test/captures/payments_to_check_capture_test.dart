// PAYMENTS TO CHECK — phone-size screenshots of the shop's page, drawn from the
// answers of the stand-in server. Only with AZ_CAPTURE set:
//
//   $env:AZ_CAPTURE=1; flutter test test/captures/payments_to_check_capture_test.dart --update-goldens
//
// and written to docs/screenshots/payments_to_check/.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/business_payments/shop_payments_api.dart';
import 'package:azaman/business_payments/shop_payments_page.dart';
import 'package:azaman/pay_outside/money_back.dart';
import 'package:azaman/pay_outside/money_back_page.dart';
import 'package:azaman/pay_outside/outside_payment.dart' show OutsideBill;
import 'package:azaman/pay_outside/outside_payment_api.dart' show BillKind;

import '../support/money_access_test_support.dart';
import '../support/secure_storage_stub.dart';
import '../support/shop_payments_server.dart';
import 'capture_kit.dart';

/// A drawn stand-in for a customer's picture of their payment message.
Future<List<int>> _message() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, 540, 900),
    Paint()..color = const Color(0xFFF4F1EA),
  );
  canvas.drawRRect(
    RRect.fromLTRBR(36, 190, 504, 560, const Radius.circular(28)),
    Paint()..color = Colors.white,
  );
  void write(String text, double top, double size, FontWeight weight) =>
      (TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: 'Inter',
            color: const Color(0xFF20242A),
            fontSize: size,
            height: 1.45,
            fontWeight: weight,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 410))..paint(canvas, Offset(64, top));
  write('MobileMoney', 90, 38, FontWeight.w700);
  write(
    'Payment made for GHS 60.00 to CHEF ABBY KITCHEN. '
    'Transaction ID: 74183020782. Fee charged: GHS 0.00. '
    'Reference: table 6.',
    220,
    29,
    FontWeight.w400,
  );
  final image = await recorder.endRecording().toImage(540, 900);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

Future<void> _serif() async {
  final serif = await File(
    'assets/fonts/DMSerifDisplay-Regular.ttf',
  ).readAsBytes();
  await (FontLoader(
    'DMSerifDisplay',
  )..addFont(Future.value(ByteData.view(serif.buffer)))).load();
}

String _ago(Duration d) => DateTime.now().subtract(d).toUtc().toIso8601String();

ShopPaymentsServer _server(List<int> picture) => ShopPaymentsServer([
  paymentJson(
    customer: 'Akosua Asante',
    attempts: [proofJson(sentAt: _ago(const Duration(hours: 28)))],
  ),
  paymentJson(
    kind: 'TABLE_SHARE',
    id: 'part-1',
    reference: 'SB-261225-4DC2',
    customer: 'Efua Mensah',
    amount: '62.00',
    attempts: [
      proofJson(
        amount: '60.00',
        due: '62.00',
        transactionId: '74183020782',
        pictures: [1],
        sentAt: _ago(const Duration(minutes: 42)),
      ),
    ],
  ),
  paymentJson(
    kind: 'ORDER',
    id: 'ord-1',
    reference: 'ORD-261225-4F65',
    title: 'Banku and tilapia',
    customer: 'Kwame Nkansah',
    amount: '78.00',
    attempts: [
      proofJson(
        amount: '78.00',
        due: '78.00',
        pictures: [1],
        sentAt: _ago(const Duration(minutes: 9)),
      ),
    ],
  ),
  cameJson(id: 'inv-9', amount: '184.50'),
])..picture = picture;

void main() {
  if (!capturing) {
    test('needs AZ_CAPTURE', () {}, skip: 'set AZ_CAPTURE to draw');
    return;
  }

  Finder key(String name) => find.byKey(ValueKey(name));

  Future<void> shot(
    WidgetTester tester,
    String name, {
    List<String> taps = const [],
    bool dark = false,
    double text = 1,
    Size size = const Size(390, 844),
    (BillKind, String)? open,
    Future<void> Function(WidgetTester tester)? then,
  }) async {
    stubSecureStorage(token: 'signed-in');
    await tester.runAsync(_serif);
    final picture = await tester.runAsync(_message);
    final server = _server(picture!);
    Future<void> rest() async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    await capturePage(
      tester,
      file: 'payments_to_check/$name.png',
      dark: dark,
      textScale: text,
      size: size,
      page: open == null
          ? const ShopPaymentsPage(shop: 'biz-1')
          : ShopPaymentsPage.one(open: open),
      overrides: <Override>[
        shopPaymentsApiProvider.overrideWithValue(
          ShopPaymentsApi(client: server.client),
        ),
        unlockedMoneyAccess(),
      ],
      before: () async {
        await rest();
        for (final tap in taps) {
          await tester.ensureVisible(key(tap));
          await tester.pump();
          await tester.tap(key(tap));
          await rest();
        }
        await then?.call(tester);
        await rest();
      },
    );
  }

  const part = 'payment-row-TABLE_SHARE:part-1';
  for (final dark in [false, true]) {
    final tone = dark ? 'dark' : 'light';
    testWidgets('list $tone', (t) => shot(t, 'list_$tone', dark: dark));
    testWidgets(
      'payment $tone',
      (t) => shot(t, 'payment_$tone', dark: dark, taps: [part]),
    );
    testWidgets(
      'came $tone',
      (t) => shot(t, 'came_$tone', dark: dark, taps: [part, 'say-came']),
    );
  }
  testWidgets(
    'wrong amount',
    (t) => shot(
      t,
      'amount',
      taps: [part, 'say-amount'],
      then: (t) => t.enterText(key('answer-amount'), '60'),
    ),
  );
  testWidgets(
    'not come',
    (t) => shot(t, 'not_come', taps: [part, 'say-not-come']),
  );
  testWidgets(
    'answered',
    (t) => shot(t, 'answered', taps: [part, 'say-came', 'answer-send']),
  );
  testWidgets(
    'give back',
    (t) => shot(
      t,
      'give_back',
      open: (BillKind.invoice, 'inv-9'),
      taps: ['say-give-back'],
    ),
  );
  testWidgets(
    'give back, how',
    (t) => shot(
      t,
      'give_back_how',
      open: (BillKind.invoice, 'inv-9'),
      taps: ['say-give-back', 'answer-send'],
    ),
  );
  // The customer's side of money given back.
  for (final (name, state, one, dark) in [
    ('back_sent', 'SENT', 'SENT', false),
    ('back_sent_dark', 'SENT', 'SENT', true),
    ('back_missing', 'OWED', 'MISSING', false),
    ('back_arrived', 'RECEIVED', 'RECEIVED', false),
  ]) {
    testWidgets('customer $name', (tester) async {
      stubSecureStorage(token: 'signed-in');
      await tester.runAsync(_serif);
      await capturePage(
        tester,
        file: 'payments_to_check/customer_$name.png',
        dark: dark,
        size: const Size(390, 844),
        page: MoneyBackPage(
          bill: const OutsideBill(
            shopName: 'Chef Abby Kitchen',
            amount: '184.50',
            reference: 'AZM-20261224-481073922',
            accounts: [],
          ),
          back: MoneyBack(
            state: state,
            amount: '60.00',
            left: state == 'OWED' ? '60.00' : '0.00',
            missing: one == 'MISSING',
            sent: [
              MoneySentBack(
                number: 1,
                amount: '60.00',
                state: one,
                method: PayMethod.momo,
                sentOn: '2026-12-25',
                reference: '5520913387',
              ),
            ],
          ),
          onArrived: state == 'RECEIVED' ? null : () async {},
          onMissing: state == 'SENT' ? () async {} : null,
          onMessage: () {},
          onAskAzaman: one == 'MISSING' ? () {} : null,
        ),
      );
    });
  }
  testWidgets('large text', (t) => shot(t, 'large', text: 1.6, taps: [part]));
}
