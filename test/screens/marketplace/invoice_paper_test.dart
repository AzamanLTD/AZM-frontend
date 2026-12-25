// The invoice as a sheet of paper: what each state shows, the moment it turns
// paid while it is open, large text, and the still version.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/pay_outside/outside_payment_api.dart';
import 'package:azaman/screens/marketplace/invoice_detail_screen.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/widgets/az_pull_to_refresh.dart';
import 'package:azaman/widgets/paper/az_paper_stamp.dart';
import 'package:azaman/widgets/slide_to_confirm.dart';

import '../../support/money_access_test_support.dart';

Map<String, dynamic> _json(String status) => {
  'id': 'inv-1',
  'businessProfileId': 'bp-1',
  'invoiceRef': 'INV-261224-A3F2',
  'customerId': 10,
  'status': status,
  'currency': 'GHS',
  'subtotalUsdc': 0,
  'billTotalUsdc': 0,
  'subtotalGhs': '1250',
  'billTotalGhs': '1437.5',
  'createdAt': '2026-12-24T10:00:00Z',
  'sentAt': '2026-12-24T10:05:00Z',
  if (status == 'PAID') 'paidAt': '2026-12-24T12:00:00Z',
  if (status == 'PAID') 'customerPaidGhs': '1437.50',
  if (status == 'VOIDED') 'voidedAt': '2026-12-24T12:00:00Z',
  'customer': {'username': 'kelvin'},
  'businessNote': 'Thank you for coming to us.',
  'businessProfile': {
    'businessName': 'Setso Kente and Fabrics of Bonwire',
    'accentColor': '#14513F',
  },
  'location': {'label': 'Adum', 'address': 'Prempeh II Street, Kumasi'},
  'lineItems': [
    {
      'id': 'l1',
      'description': 'Hand-woven kente cloth, six yards',
      'quantity': 2,
      'unitPrice': 0,
      'lineTotal': 0,
      'unitPriceGhs': '625.00',
      'lineTotalGhs': '1250.00',
    },
  ],
  'taxLines': [
    {
      'id': 't1',
      'label': 'VAT and levies',
      'isPercentage': true,
      'value': 15,
      'amountUsdc': 0,
      'amountGhs': '187.50',
    },
  ],
};

/// What the server says about paying this bill to the shop.
class _Payments extends OutsidePaymentApi {
  _Payments(this.state);
  final String state;

  @override
  Future<OutsidePayment> read(BillKind kind, String id) async =>
      OutsidePayment.fromJson({
        'kind': kind.wire,
        'id': id,
        'reference': 'INV-261224-A3F2',
        'business': {'id': 'bp-1', 'name': 'Setso Kente'},
        'amount': '1437.50',
        'due': '1437.50',
        'state': state,
        'version': 0,
        'details': state != 'TO_PAY'
            ? null
            : {
                'channel': 'MOMO',
                'provider': 'MTN MoMo',
                'accountName': 'SETSO KENTE',
                'accountNumber': '0245550142',
                'revision': 'r1',
              },
        'next': [if (state == 'TO_PAY') 'SEND_PROOF'],
        'attempts': [
          if (state != 'TO_PAY') {'sentAt': '2026-12-24T11:00:00Z'},
        ],
      });
}

class _Invoices extends BusinessService {
  _Invoices(this.status);
  String status;
  int reads = 0;

  @override
  Future<BusinessInvoice> getInvoice(String invoiceId) async {
    reads++;
    return BusinessInvoice.fromJson(_json(status));
  }
}

Future<void> _pump(
  WidgetTester tester,
  _Invoices service, {
  Size size = const Size(390, 844),
  double text = 1,
  bool still = false,
  Brightness brightness = Brightness.light,
  String? payment,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        launchEditionServerProvider.overrideWith((ref) => true),
        unlockedMoneyAccess(),
        if (payment != null)
          outsidePaymentApiProvider.overrideWithValue(_Payments(payment)),
      ],
      child: MaterialApp(
        theme: ThemeData(brightness: brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(text),
            disableAnimations: still,
          ),
          child: child!,
        ),
        home: InvoiceDetailScreen(invoiceId: 'inv-1', service: service),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

Finder get _slip => find.byKey(const ValueKey('invoice-slip'));
Finder get _paidStamp => find.byKey(const ValueKey('invoice-stamp-PAID'));
Finder get _voidStamp => find.byKey(const ValueKey('invoice-stamp-VOID'));

Future<void> _refresh(WidgetTester tester) async {
  await tester
      .widget<AzPullToRefresh>(find.byType(AzPullToRefresh))
      .onRefresh();
  await tester.pump();
}

void main() {
  testWidgets('an unpaid invoice has its slip, its total and no stamp', (
    tester,
  ) async {
    await _pump(tester, _Invoices('SENT'));
    expect(_slip, findsOneWidget);
    expect(find.byType(AzPaperStamp), findsNothing);
    expect(find.byType(SlideToConfirm), findsNothing);
    expect(find.text('Total to pay'), findsOneWidget);
    expect(find.textContaining('1,437.50'), findsWidgets);
    expect(find.text('@kelvin'), findsOneWidget);
    expect(find.text('VAT and levies 15%'), findsOneWidget);
    expect(find.textContaining('USDC'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the reference is copied to write on the MoMo', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await _pump(tester, _Invoices('SENT'));
    final copy = find.byKey(const ValueKey('invoice-copy-reference'));
    await tester.ensureVisible(copy);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(copy);
    await tester.pump(const Duration(milliseconds: 300));
    expect(copied, 'INV-261224-A3F2');
    expect(find.text('Copied'), findsOneWidget);
  });

  testWidgets('the slip slides on to how the shop is paid, and back', (
    tester,
  ) async {
    await _pump(tester, _Invoices('SENT'), payment: 'TO_PAY');
    final slider = find.byType(SlideToConfirm);
    await tester.ensureVisible(slider);
    await tester.pump();
    await tester.dragFrom(
      tester.getTopLeft(slider) + const Offset(28, 30),
      const Offset(320, 0),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('024 555 0142').hitTestable(), findsOneWidget);
    // It is the same page: the bill is kept under it.
    expect(find.byType(InvoiceDetailScreen), findsOneWidget);
    expect(_slip, findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('024 555 0142'), findsNothing);
    expect(slider, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('while the shop is checking, the slip says so', (tester) async {
    await _pump(tester, _Invoices('SENT'), payment: 'WAITING');
    expect(find.text('Waiting for the shop'), findsOneWidget);
    expect(find.byType(SlideToConfirm), findsNothing);
    expect(_paidStamp, findsNothing);
  });

  testWidgets('it turns paid only when the server says so', (tester) async {
    final service = _Invoices('SENT');
    await _pump(tester, service);
    await _refresh(tester);
    expect(service.reads, 2);
    expect(_paidStamp, findsNothing);

    service.status = 'PAID';
    await _refresh(tester);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(_paidStamp, findsOneWidget);
    expect(_slip, findsNothing);
    expect(find.byKey(const ValueKey('invoice-receipt')), findsOneWidget);
    expect(find.text('Total to pay'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a cancelled invoice is stamped and asks for nothing', (
    tester,
  ) async {
    await _pump(tester, _Invoices('VOIDED'));
    await tester.pump(const Duration(seconds: 1));
    expect(_voidStamp, findsOneWidget);
    expect(_slip, findsNothing);
    expect(find.textContaining('You do not need to pay'), findsOneWidget);
  });

  testWidgets('with less motion the stamp is simply there', (tester) async {
    await _pump(tester, _Invoices('PAID'), still: true);
    expect(_paidStamp, findsOneWidget);
    // Down at once: the falling stamp starts unseen.
    final ink = tester.widget<Opacity>(
      find.descendant(of: _paidStamp, matching: find.byType(Opacity)),
    );
    expect(ink.opacity, 0.9);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.hasRunningAnimations, isFalse);
  });

  for (final status in ['SENT', 'PAID', 'VOIDED']) {
    for (final brightness in Brightness.values) {
      testWidgets('$status fits a small phone at 200% text, '
          '${brightness.name}', (tester) async {
        await _pump(
          tester,
          _Invoices(status),
          size: const Size(320, 640),
          text: 2,
          brightness: brightness,
        );
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
      });
    }
  }
}
