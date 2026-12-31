// While the launch edition is on the server refuses in-app payment, so bills
// say who to pay and speak cedis only. With the edition off the pay flow is
// back.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/currency_model.dart';
import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/providers/currency_provider.dart';
import 'package:azaman/screens/marketplace/dinein_tab_screen.dart';
import 'package:azaman/screens/marketplace/invoice_detail_screen.dart';
import 'package:azaman/screens/marketplace/orders_bookings_hub_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/utils/edition_money.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/slide_to_confirm.dart';

BusinessInvoice _invoice({bool cedi = true, Object? total = '120'}) =>
    BusinessInvoice.fromJson({
      'id': 'inv-1',
      'businessProfileId': 'bp-1',
      'invoiceRef': 'INV-1',
      'customerId': 10,
      'status': 'SENT',
      'currency': cedi ? 'GHS' : null,
      'subtotalUsdc': cedi ? 0 : 10,
      'billTotalUsdc': cedi ? 0 : 10,
      'subtotalGhs': cedi ? total : null,
      'billTotalGhs': cedi ? total : null,
      'createdAt': '2026-12-24T10:00:00Z',
      'businessProfile': {'businessName': 'Chop Bar'},
      'lineItems': [
        {
          'id': 'l1',
          'description': 'Jollof',
          'quantity': 2,
          'unitPrice': cedi ? 0 : 5,
          'lineTotal': cedi ? 0 : 10,
          'unitPriceGhs': cedi ? '60.00' : null,
          'lineTotalGhs': cedi ? '120.00' : null,
        },
      ],
    });

FxRateSnapshot _rate() {
  final now = DateTime.now().toUtc();
  return FxRateSnapshot(
    ghsPerUsdc: 12,
    source: 'TEST',
    lastSync: now,
    fetchedAt: now,
    serverFresh: true,
    lastExternalSync: now,
    externalRateAgeSeconds: 0,
    rateFreshnessMaxAgeSeconds: 3600,
  );
}

class _Invoices extends BusinessService {
  _Invoices(this.invoice);
  final BusinessInvoice invoice;
  @override
  Future<BusinessInvoice> getInvoice(String invoiceId) async => invoice;
}

Map<String, dynamic> _tabJson() => {
  'id': 't-1',
  'status': 'FINALIZED',
  'openedAt': '2026-12-24T11:50:00Z',
  'currency': 'GHS',
  'subtotalGhs': '40.00',
  'taxTotalGhs': '0.00',
  'tipGhs': '0.00',
  'grandTotalGhs': '40.00',
  'businessProfile': {'bizId': 'BIZ-1', 'businessName': 'Chop Bar'},
  'items': <Object>[],
};

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  required bool launch,
  List<Override> overrides = const [],
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        launchEditionServerProvider.overrideWith((ref) => launch),
        fxRateProvider.overrideWith((ref) async => _rate()),
        ...overrides,
      ],
      child: MaterialApp(home: home),
    ),
  );
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('amounts', () {
    const launch = EditionMoney(cediOnly: true);
    const full = EditionMoney(cediOnly: false);

    test('a cedi bill shows its own exact cedis in both editions', () {
      for (final money in [launch, full]) {
        expect(money.billTotal(_invoice()), 'GH₵\u00A0120.00');
      }
    });

    test('a missing cedi figure is a dash, never zero', () {
      expect(launch.billTotal(_invoice(total: null)), '—');
      expect(launch.billTotal(_invoice(total: 'oops')), '—');
    });

    test('an older USDC bill reads in cedis at launch, or as a dash', () {
      final bill = _invoice(cedi: false);
      expect(full.billTotal(bill), '10.00 USDC');
      expect(launch.billTotal(bill), '—');
      expect(
        EditionMoney(cediOnly: true, snapshot: _rate()).billTotal(bill),
        allOf(startsWith('about GH₵'), contains('120.00')),
      );
    });
  });

  test('the top of Orders says who to pay', () {
    final tab = DineInTab.fromJson(_tabJson());
    final tasks = hubTasks(
      now: DateTime(2026, 12, 24, 12),
      tabs: [tab],
      invoices: [_invoice()],
      payDirect: const EditionMoney(cediOnly: true),
    );
    expect(tasks.first.title, 'Bill ready · GH₵ 40.00');
    expect(tasks.first.detail, 'Chop Bar · pay at the table');
    expect(tasks.last.title, 'Bill · GH₵\u00A0120.00');
    expect(tasks.last.detail, 'Chop Bar · INV-1 · pay the business');
    expect(tasks.where((t) => t.title.startsWith('Pay')), isEmpty);
  });

  test('the hub keeps room bills distinct after a kitchen update', () {
    final room = DineInTab.fromJson({
      ..._tabJson(),
      'reservationId': 'stay-1',
      'businessProfile': {'businessName': 'Keta Hotel'},
    }).withItems([]);
    final tasks = hubTasks(
      now: DateTime(2026, 12, 24, 12),
      tabs: [room],
      invoices: [],
      payDirect: const EditionMoney(cediOnly: true),
    );
    expect(room.reservationId, 'stay-1');
    expect(tasks.single.detail, 'Keta Hotel · review with the front desk');
  });

  testWidgets('an invoice says to pay the business, in cedis', (tester) async {
    for (final cedi in [true, false]) {
      await _pump(
        tester,
        InvoiceDetailScreen(
          key: ValueKey(cedi),
          invoiceId: 'inv-1',
          service: _Invoices(_invoice(cedi: cedi)),
        ),
        launch: true,
      );
      expect(find.text('Pay the business'), findsOneWidget);
      expect(find.byType(SlideToConfirm), findsNothing);
      expect(find.textContaining('USDC'), findsNothing);
      expect(find.textContaining('120.00'), findsWidgets);
      expect(
        find.textContaining("An estimate at today's rate"),
        cedi ? findsNothing : findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('with payments on, an invoice is paid in the app', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pump(
      tester,
      InvoiceDetailScreen(
        invoiceId: 'inv-1',
        service: _Invoices(_invoice(cedi: false)),
      ),
      launch: false,
    );
    expect(find.byType(SlideToConfirm), findsOneWidget);
    expect(find.text('Pay the business'), findsNothing);
  });

  for (final launch in [true, false]) {
    testWidgets('a ready table bill, launch edition $launch', (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      var posts = 0;
      await _pump(
        tester,
        const DineInTabScreen(tabId: 't-1'),
        launch: launch,
        overrides: [
          apiClientProvider.overrideWithValue(
            ApiClient(
              client: MockClient((request) async {
                if (request.method == 'POST') posts++;
                return request.url.path.contains('shared-bills')
                    ? http.Response('{"code":"SHARED_BILLS_DISABLED"}', 404)
                    : http.Response(jsonEncode({'tab': _tabJson()}), 200);
              }),
            ),
          ),
        ],
      );
      expect(
        find.text('Pay at the table'),
        launch ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('Confirm & Pay'),
        launch ? findsNothing : findsOneWidget,
      );
      expect(find.text('GH₵ 40.00'), findsOneWidget);
      expect(posts, 0);
      await tester.pumpWidget(const SizedBox());
    });
  }

  test(
    'an earlier USDC choice is not followed at launch, and is kept',
    () async {
      SharedPreferences.setMockInitialValues({'display_currency': 'usdc'});
      final launch = CurrencyNotifier(cediOnly: true);
      await launch.ready;
      expect(launch.state, DisplayCurrency.ghs);
      await launch.set(DisplayCurrency.usdc);
      expect(launch.state, DisplayCurrency.ghs);

      final full = CurrencyNotifier();
      await full.ready;
      expect(full.state, DisplayCurrency.usdc);
    },
  );

  test('the drawn background does not name USDC at launch', () {
    String words({required bool cediOnly}) => doodlePack(
      DoodlePage.home,
      cediOnly: cediOnly,
    ).whereType<DoodleWord>().map((w) => w.word).join(',');
    expect(words(cediOnly: true), isNot(contains('USDC')));
    expect(words(cediOnly: false), contains('USDC'));
  });
}
