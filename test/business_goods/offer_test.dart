// An offer on one product: a percent says the new price, an amount says it
// comes off once; it is started and ended from the product, by those who may.

import 'package:azaman/business_goods/good_screen.dart';
import 'package:azaman/utils/offer_words.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';

const _root = '/marketing/promotions';

class _Shop extends BusinessServer {
  _Shop({this.kind = 'RETAIL', super.rights, super.owner});

  @override
  final String kind;
  bool offersDown = false;
  int offerReads = 0;
  String? price = '45.00';
  List<Json> offers = [];

  @override
  Answer read(String path, Map<String, String> query) {
    if (path == _root) {
      offerReads++;
      return offersDown
          ? (500, {'success': false, 'message': 'Later'})
          : (200, {'data': offers});
    }
    if (path == '/business/catalog/sections') {
      return (200, {'success': true, 'sections': <Json>[]});
    }
    return (
      200,
      {
        'success': true,
        'product': {
          'id': 'g1',
          'name': 'Shirt',
          'priceGhs': price,
          'revision': 'r1',
          'counted': false,
        },
      },
    );
  }

  @override
  Answer act(String method, String path, Json body) {
    if (method == 'POST') offers = [_offer(id: 'new', body: body)];
    if (method == 'DELETE') {
      offers = [
        for (final o in offers)
          if (!path.endsWith('/${o['id']}')) o,
      ];
      return (200, {'ok': true});
    }
    return (200, {'data': offers.firstOrNull ?? <String, dynamic>{}});
  }
}

Json _offer({
  String id = 'o1',
  Json body = const {},
  List<String> goods = const ['g1'],
  int endsIn = 3,
}) => {
  'id': id,
  'name': 'An offer',
  'isActive': true,
  'code': null,
  'discountType': 'PERCENT',
  'discountValue': '20',
  'amountOffGhs': null,
  'scope': 'PRODUCT',
  'applicableProductIds': goods,
  'startDate': '2026-01-01T00:00:00.000Z',
  'endDate': DateTime.now()
      .toUtc()
      .add(Duration(days: endsIn))
      .toIso8601String(),
  ...body,
};

const _page = GoodScreen(businessId: 'b1', goodId: 'g1');

void main() {
  testWidgets('a percent says the new price, and is sent once', (tester) async {
    final server = _Shop();
    await showPage(tester, server, _page);
    expect(find.text('Offer'), findsOneWidget);
    await tapKey(tester, 'good-offer-row');
    expect(find.text('How much comes off?'), findsOneWidget);
    await tapKey(tester, 'offer-next');
    expect(find.text('How much comes off?'), findsOneWidget);

    await typeIn(tester, 'offer-much', '20');
    await settle(tester);
    expect(find.text('GH₵\u00A045.00 becomes GH₵\u00A036.00'), findsOneWidget);
    await tapKey(tester, 'offer-next');
    await tapKey(tester, 'offer-start');
    expect(server.said, isEmpty, reason: 'no last day yet');

    await tapKey(tester, 'offer-long-3 days');
    await tester.tap(byKey('offer-start'));
    await tester.tap(byKey('offer-start'), warnIfMissed: false);
    await settle(tester);
    expect(server.said, hasLength(1));
    expect(server.last.method, 'POST');
    expect(server.last.path, _root);
    final now = DateTime.now().toUtc();
    final body = {...server.last.body};
    final from = DateTime.parse('${body.remove('startDate')}');
    final until = DateTime.parse('${body.remove('endDate')}');
    expect(now.difference(from).inMinutes, 0);
    expect(
      until,
      DateTime.utc(from.year, from.month, from.day + 2, 23, 59, 59),
    );
    expect(body, {
      'name': '20% off: Shirt',
      'discountType': 'PERCENT',
      'discountValue': '20',
      'scope': 'PRODUCT',
      'applicableProductIds': ['g1'],
    });
    expect(find.text('20% off'), findsOneWidget);
    expect(find.text('The offer is on.'), findsOneWidget);
  });

  testWidgets('an amount comes off once, and is less than the price', (
    tester,
  ) async {
    final server = _Shop();
    await showPage(tester, server, _page);
    await tapKey(tester, 'good-offer-row');
    await tapKey(tester, 'offer-kind-Cedis');
    expect(find.textContaining('once in an order'), findsOneWidget);
    await typeIn(tester, 'offer-much', '45');
    expect(find.text('It must be less than GH₵\u00A045.00.'), findsOneWidget);
    await typeIn(tester, 'offer-much', '5');
    await settle(tester);
    await tapKey(tester, 'offer-next');
    await tapKey(tester, 'offer-long-1 week');
    server.refuse = (400, 'INVALID_PROMOTION', 'endDate must be later.');
    await tapKey(tester, 'offer-start');
    expect(find.text('endDate must be later.'), findsOneWidget);
    await tapKey(tester, 'offer-start');
    expect(server.last.body['discountType'], 'FLAT');
    expect(server.last.body['amountOffGhs'], '5.00');
    expect(server.last.body.containsKey('discountValue'), isFalse);
    expect(find.text('GH₵\u00A05.00 off'), findsOneWidget);
  });

  testWidgets('it is ended from the product, after a question', (tester) async {
    final server = _Shop()
      ..offers = [
        _offer(goods: ['g1', 'g2']),
        _offer(id: 'old', endsIn: -1),
        _offer(id: 'other', goods: ['g9']),
      ];
    await showPage(tester, server, _page);
    expect(find.text('20% off'), findsOneWidget);
    expect(find.text('End it'), findsOneWidget);
    expect(find.text('Offer'), findsNothing);
    await tapKey(tester, 'good-offer-row');
    expect(find.textContaining('1 other product'), findsOneWidget);
    await tapKey(tester, 'offer-end-yes');
    expect(server.last.method, 'DELETE');
    expect(server.last.path, '$_root/o1');
    expect(find.text('20% off'), findsNothing);
    expect(find.text('Offer'), findsOneWidget);
  });

  testWidgets('a restaurant and those without the right see none', (
    tester,
  ) async {
    await showPage(tester, _Shop(kind: 'FOOD_BEVERAGE'), _page);
    expect(byKey('good-offer-row'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    final server = _Shop(owner: false, rights: ['retail.manage']);
    await showPage(tester, server, _page);
    expect(byKey('good-offer-row'), findsNothing);
    expect(server.offerReads, 0);
    await tester.pumpWidget(const SizedBox());
    final looks = _Shop(owner: false, rights: ['marketing.view'])
      ..offers = [_offer()];
    await showPage(tester, looks, _page);
    expect(find.text('20% off'), findsOneWidget);
    expect(find.text('End it'), findsNothing);
  });

  testWidgets('offers that cannot be read say so, and are read again', (
    tester,
  ) async {
    final server = _Shop()..offersDown = true;
    await showPage(tester, server, _page);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('None'), findsNothing);
    expect(find.textContaining('Could not be read'), findsOneWidget);
    server.offersDown = false;
    await tapKey(tester, 'good-offer-row');
    expect(find.text('None'), findsWidgets);
  });

  testWidgets('without a price there is nothing to take off', (tester) async {
    await showPage(tester, _Shop()..price = null, _page);
    expect(find.text('Set a price first'), findsOneWidget);
    await tapKey(tester, 'good-offer-row');
    expect(find.text('How much comes off?'), findsNothing);
  });

  testWidgets('both questions fit a small phone with large text', (
    tester,
  ) async {
    await showPage(tester, _Shop(), _page, text: 2, size: const Size(320, 640));
    await tapKey(tester, 'good-offer-row');
    await typeIn(tester, 'offer-much', '12.5');
    await settle(tester);
    expect(tester.takeException(), isNull);
    await tapKey(tester, 'offer-next');
    expect(tester.takeException(), isNull);
  });

  test('half a pesewa goes up, as the server counts', () {
    expect(withPercentOff('45.00', '20'), '36.00');
    expect(withPercentOff('0.05', '50'), '0.03');
    expect(withPercentOff('10.01', '12.5'), '8.76');
    expect(withPercentOff('10.00', '0'), isNull);
    expect(withPercentOff('10.00', '100'), isNull);
    expect(withPercentOff('0.01', '10'), isNull);
    expect(withPercentOff(null, '10'), isNull);
  });
}
