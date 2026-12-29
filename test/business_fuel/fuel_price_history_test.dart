import 'package:azaman/business_fuel/fuel_board_screen.dart';
import 'package:azaman/business_fuel/fuel_price_history.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';

Json _event(Json fields) => {
  'action': 'FUEL_BOARD_CHANGED',
  'targetType': 'BUSINESS_LOCATION',
  'targetId': 's1',
  'actorName': 'Ama',
  'createdAt': '2026-12-29T10:30:00Z',
  'metadata': {
    'businessProfileId': 'b1',
    'station': 'Tema',
    'grade': 'PETROL',
    ...fields,
  },
};

class _History extends BusinessServer {
  _History({bool audit = true})
    : super(
        owner: false,
        rights: ['fuel.board.manage', if (audit) 'audit.view'],
      );

  @override
  String get kind => 'FUEL';

  final queries = <Map<String, String>>[];

  @override
  Answer read(String path, Map<String, String> query) {
    if (path == '/fuel/requests') {
      return (200, {'success': true, 'requests': <Json>[]});
    }
    if (path == '/fuel/stations') {
      return (
        200,
        {
          'success': true,
          'grades': [
            {'id': 'PETROL', 'label': 'Petrol', 'unit': 'litre'},
          ],
          'everyStation': false,
          'stations': [
            {'id': 's1', 'label': 'Tema', 'board': []},
          ],
        },
      );
    }
    if (path != '/audit-log') throw StateError(path);
    queries.add(query);
    final page = int.parse(query['page']!);
    return (
      200,
      {
        'success': true,
        'pagination': {'page': page, 'pages': 2},
        'entries': [
          if (page == 1)
            _event({'isAvailable': true})
          else
            _event({'priceGhs': '15.50'}),
        ],
      },
    );
  }

  @override
  Answer act(String method, String path, Json body) => throw StateError(path);
}

void main() {
  test('stock, price removal and grade removal are distinct', () {
    expect(fuelPriceRecord(_event({'isAvailable': false}), 'b1'), isNull);
    final clear = _event({'priceGhs': null});
    expect(fuelPriceRecord(clear, 'b1')!.title, 'Petrol · Price cleared');
    final drop = _event({})..['action'] = 'FUEL_BOARD_GRADE_REMOVED';
    expect(fuelPriceRecord(drop, 'b1')!.title, 'Petrol · Grade removed');
  });

  test('bulk changes never name individual stations', () {
    final event = _event({'grade': 'LPG', 'priceGhs': '17.50', 'stations': 3})
      ..['action'] = 'FUEL_PRICE_CHANGED_EVERYWHERE'
      ..['targetType'] = 'BUSINESS'
      ..['targetId'] = 'b1';
    final record = fuelPriceRecord(event, 'b1')!;
    expect(record.title, endsWith('17.50 / kg'));
    expect(record.detail, contains('3 stations'));
    expect(record.detail, isNot(contains('Tema')));
  });

  test('rejects another workplace, damaged prices and missing timestamps', () {
    final row = _event({'priceGhs': '15.00'});
    expect(() => fuelPriceRecord(row, 'b2'), throwsFormatException);
    expect(
      () => fuelPriceRecord(_event({'priceGhs': 'bad'}), 'b1'),
      throwsFormatException,
    );
    row.remove('createdAt');
    expect(() => fuelPriceRecord(row, 'b1'), throwsFormatException);
  });

  testWidgets('board access alone does not expose the audit log', (
    tester,
  ) async {
    final server = _History(audit: false);
    await showPage(tester, server, const FuelBoardScreen(businessId: 'b1'));
    expect(find.text('Tema'), findsOneWidget);
    expect(byKey('fuel-price-history'), findsNothing);
    expect(server.queries, isEmpty);
  });

  testWidgets('a page of stock changes still offers older prices', (
    tester,
  ) async {
    final server = _History();
    await showPage(tester, server, const FuelBoardScreen(businessId: 'b1'));
    expect(server.queries, isEmpty);
    await tapKey(tester, 'fuel-price-history');
    expect(find.text('No price changes on this page.'), findsOneWidget);
    await tapKey(tester, 'fuel-older');
    expect(server.queries.last, {
      'action': 'FUEL_',
      'limit': '25',
      'page': '2',
    });
    expect(find.textContaining('15.50 / L'), findsOneWidget);
    expect(
      find.textContaining('Tema\n29 Dec 2026, 10:30:00 GMT · Ama'),
      findsOneWidget,
    );
    expect(server.said, isEmpty);
  });
}
