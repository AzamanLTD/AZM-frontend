import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/widgets/receipt/az_receipt_card.dart';
import 'package:azaman/widgets/receipt/az_receipt_data.dart';
import 'package:azaman/widgets/receipt/az_receipt_share.dart';
import 'package:azaman/widgets/seal/az_seal.dart';

Widget _host(Widget child) => MaterialApp(
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

Map<String, dynamic> _json({
  String payment = 'PAID',
  String status = 'PAID',
  String currency = 'GHS',
  String? amount = '2450.00',
  String? store = 'Osu Phones',
  String? createdAt = '2026-12-13T14:05:00',
}) => {
  'id': 'o-1',
  'orderRef': 'ORD-O-1',
  'status': status,
  'payment': payment,
  'fulfilment': 'PICKUP',
  'stage': null,
  'steps': const [],
  'nextStages': const [],
  'canHandOver': false,
  'items': [
    {'name': 'Galaxy A15', 'quantity': 1},
    {'name': 'Phone case', 'quantity': 2},
  ],
  'currency': currency,
  'amount': amount,
  'customer': {'id': 7, 'displayName': 'Ama'},
  if (store != null) 'store': {'id': 'bp-1', 'name': store},
  'pickupCode': '246810',
  'pickupQr': 'azaman-pickup:v1:o-1:246810',
  'deliveryAddress': {'line1': '12 Oxford St', 'city': 'Accra'},
  'createdAt': createdAt,
};

AzReceiptData _data([Map<String, dynamic>? j]) =>
    AzReceiptData.fromShopOrder(ShopOrderView.fromJson(j ?? _json()));

AzSealState _sealState(WidgetTester t) =>
    t.widget<AzSeal>(find.byKey(const ValueKey('receipt-seal'))).state;

String _text(WidgetTester t, String key) =>
    t.widget<Text>(find.byKey(ValueKey(key))).data!;

void main() {
  group('status mapping', () {
    test('only the server PAID payment is paid', () {
      expect(_data().status, AzReceiptStatus.paid);
      expect(_data(_json(payment: 'WAITING')).status, AzReceiptStatus.pending);
      expect(
        _data(_json(payment: 'AT_STORE')).status,
        AzReceiptStatus.payAtStore,
      );
      expect(
        _data(_json(payment: 'PAID', status: 'CANCELLED')).status,
        AzReceiptStatus.failed,
      );
      expect(
        _data(_json(payment: 'PAID', status: 'FAILED')).status,
        AzReceiptStatus.failed,
      );
    });

    test('an unknown payment word is pending, never paid', () {
      expect(
        _data(_json(payment: 'SOMETHING')).status,
        AzReceiptStatus.pending,
      );
    });
  });

  group('card states', () {
    testWidgets('paid shows the confirmed Seal and the word Paid', (t) async {
      await t.pumpWidget(_host(AzReceiptCard(data: _data())));
      expect(_sealState(t), AzSealState.confirmed);
      expect(_text(t, 'receipt-status'), 'Paid');
      expect(_text(t, 'receipt-merchant'), 'Osu Phones');
      expect(_text(t, 'receipt-reference'), 'ORD-O-1');
      expect(find.text('1 × Galaxy A15'), findsOneWidget);
      expect(find.text('2 × Phone case'), findsOneWidget);
    });

    testWidgets('pending shows a waiting Seal and no Paid anywhere', (t) async {
      await t.pumpWidget(
        _host(AzReceiptCard(data: _data(_json(payment: 'WAITING')))),
      );
      expect(_sealState(t), AzSealState.waiting);
      expect(_text(t, 'receipt-status'), 'Payment pending');
      expect(find.text('Paid'), findsNothing);
    });

    testWidgets('pay at the store is waiting, not paid', (t) async {
      await t.pumpWidget(
        _host(AzReceiptCard(data: _data(_json(payment: 'AT_STORE')))),
      );
      expect(_sealState(t), AzSealState.waiting);
      expect(_text(t, 'receipt-status'), 'Pay at the store');
    });

    testWidgets('failed shows the failed Seal and Not paid', (t) async {
      await t.pumpWidget(
        _host(AzReceiptCard(data: _data(_json(status: 'FAILED')))),
      );
      expect(_sealState(t), AzSealState.failed);
      expect(_text(t, 'receipt-status'), 'Not paid');
      expect(find.text('Paid'), findsNothing);
    });

    testWidgets('the Seal is never confirmed unless the status is paid', (
      t,
    ) async {
      for (final s in AzReceiptStatus.values) {
        expect(
          AzReceiptCard.sealStateFor(s) == AzSealState.confirmed,
          s == AzReceiptStatus.paid,
        );
      }
    });
  });

  group('colour', () {
    testWidgets('Azaman blue when the store has no colour', (t) async {
      await t.pumpWidget(_host(AzReceiptCard(data: _data())));
      final box = t.widget<Container>(
        find.byKey(const ValueKey('receipt-upper')),
      );
      expect(box.color, AzReceiptCard.azamanBlue);
    });

    testWidgets('the store colour when known', (t) async {
      final d = AzReceiptData.fromShopOrder(
        ShopOrderView.fromJson(_json()),
        storeColor: 0xFF2E8B57,
      );
      await t.pumpWidget(_host(AzReceiptCard(data: d)));
      final box = t.widget<Container>(
        find.byKey(const ValueKey('receipt-upper')),
      );
      expect(box.color, const Color(0xFF2E8B57));
    });
  });

  group('unknown values', () {
    testWidgets('missing fields print a dash, never 0', (t) async {
      final d = _data(_json(amount: null, store: null, createdAt: null));
      await t.pumpWidget(_host(AzReceiptCard(data: d)));
      expect(_text(t, 'receipt-total'), '—');
      expect(_text(t, 'receipt-merchant'), '—');
      expect(_text(t, 'receipt-date'), '—');
    });

    testWidgets('a USDC order shows no figure and no USDC', (t) async {
      final d = _data(_json(currency: 'USDC', amount: '12.50'));
      await t.pumpWidget(_host(AzReceiptCard(data: d)));
      expect(_text(t, 'receipt-total'), '—');
      expect(find.textContaining('USDC'), findsNothing);
      expect(find.textContaining('12.5'), findsNothing);
    });

    testWidgets('a receipt with nothing known has no digits at all', (t) async {
      await t.pumpWidget(
        _host(
          const AzReceiptCard(
            data: AzReceiptData(status: AzReceiptStatus.pending),
          ),
        ),
      );
      final all = t
          .widgetList<Text>(find.byType(Text))
          .map((w) => w.data ?? '')
          .join(' ');
      expect(RegExp(r'\d').hasMatch(all), isFalse, reason: all);
    });

    testWidgets('lines without a known price show a dash, not 0', (t) async {
      await t.pumpWidget(_host(AzReceiptCard(data: _data())));
      expect(find.text('—'), findsWidgets);
      expect(find.text('0'), findsNothing);
      expect(find.text('GH₵ 0.00'), findsNothing);
    });

    testWidgets('the total is cedis from the one formatter', (t) async {
      await t.pumpWidget(_host(AzReceiptCard(data: _data())));
      expect(_text(t, 'receipt-total'), contains('2,450.00'));
      expect(_text(t, 'receipt-total'), startsWith('GH'));
    });
  });

  group('masking', () {
    test('phone and account numbers are masked to the last three digits', () {
      expect(azMaskSensitive('0244 123 456'), '••••••456');
      expect(azMaskSensitive('+233 24 412 3456'), '••••••456');
      expect(azMaskSensitive('Acct 1234567890123'), 'Acct ••••••123');
      expect(azMaskSensitive('Pay 0244123456 now'), 'Pay ••••••456 now');
    });

    test('short numbers, quantities and refs are left alone', () {
      expect(azMaskSensitive('ORD-1234'), 'ORD-1234');
      expect(azMaskSensitive('2 × Rice'), '2 × Rice');
      expect(azMaskSensitive('ORD-20261213-0042'), 'ORD-20261213-0042');
    });

    test('null and blank stay null', () {
      expect(azMaskSensitive(null), isNull);
      expect(azMaskSensitive('   '), isNull);
    });

    testWidgets('a number in any shared field never reaches the card', (
      t,
    ) async {
      final d = AzReceiptData(
        status: AzReceiptStatus.paid,
        merchantName: 'Kofi 0244123456',
        reference: '0201234567',
        lines: const [
          AzReceiptLine(name: 'Gift for 233244555666', quantity: 1),
        ],
        totalLabel: 'GH₵ 10.00',
        date: DateTime(2026, 12, 13, 9, 5),
      );
      await t.pumpWidget(_host(AzReceiptCard(data: d)));
      final all = t
          .widgetList<Text>(find.byType(Text))
          .map((w) => w.data ?? '')
          .join(' ');
      expect(all, isNot(contains('0244123456')));
      expect(all, isNot(contains('0201234567')));
      expect(all, isNot(contains('233244555666')));
      expect(all, contains('••••••456'));
    });

    testWidgets('pickup code, address and customer name are not on it', (
      t,
    ) async {
      await t.pumpWidget(_host(AzReceiptCard(data: _data())));
      final all = t
          .widgetList<Text>(find.byType(Text))
          .map((w) => w.data ?? '')
          .join(' ');
      expect(all, isNot(contains('246810')));
      expect(all, isNot(contains('246 810')));
      expect(all, isNot(contains('Oxford')));
      expect(all, isNot(contains('Ama')));
    });
  });

  group('share', () {
    testWidgets('renders a PNG and hands the file to the share hook', (
      t,
    ) async {
      final dir = Directory.systemTemp.createTempSync('az_receipt_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      String? sharedPath;
      String? sharedText;
      AzReceiptShare.debugTempDir = () async => dir;
      AzReceiptShare.debugShareFile = (p, text) async {
        sharedPath = p;
        sharedText = text;
      };
      addTearDown(() {
        AzReceiptShare.debugTempDir = null;
        AzReceiptShare.debugShareFile = null;
      });
      late BuildContext ctx;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              ctx = c;
              return const SizedBox();
            },
          ),
        ),
      );
      final pending = AzReceiptShare.share(ctx, _data());
      for (var i = 0; i < 6; i++) {
        await t.pump();
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
      }
      final ok = await t.runAsync(() => pending);
      expect(ok, isTrue);
      expect(sharedPath, isNotNull);
      expect(sharedText, 'Receipt from Azaman');
      final bytes = File(sharedPath!).readAsBytesSync();
      expect(bytes.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
      expect(bytes.length, greaterThan(1000));
    });
  });
}
