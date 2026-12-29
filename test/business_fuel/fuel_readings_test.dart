import 'package:azaman/business_fuel/fuel_board_data.dart';
import 'package:azaman/business_fuel/fuel_board_screen.dart';
import 'package:azaman/business_fuel/fuel_readings.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';

const scope = (business: 'b1', station: 'tema', grade: 'DIESEL');
const _path = '/fuel/stations/tema/grades/DIESEL/readings';
const _open = {
  'id': 'reading1',
  'locationId': 'tema',
  'grade': 'DIESEL',
  'meter': 'PUMP 2',
  'openedAt': '2026-12-28T12:00:00.000Z',
  'opening': '120.001',
  'closing': null,
  'closedAt': null,
  'dispensed': null,
  'priceGhs': '14.51',
};
final _closed = {
  ..._open,
  'closing': '121.003',
  'closedAt': '2026-12-28T15:00:00.000Z',
  'dispensed': '1.002',
};

class _Server extends BusinessServer {
  @override
  String get kind => 'FUEL';

  bool assigned = true, listed = true, loseReply = false;
  Json? row;
  @override
  Answer read(String path, Map<String, String> query) {
    if (path == _path) {
      return (
        200,
        {
          'success': true,
          'readings': [?row],
        },
      );
    }
    if (path != '/fuel/stations') throw StateError(path);
    return (
      200,
      {
        'success': true,
        'everyStation': false,
        'grades': [
          {'id': 'DIESEL', 'label': 'Diesel', 'unit': 'litre'},
        ],
        'stations': [
          if (assigned)
            {
              'id': 'tema',
              'label': 'Tema',
              'board': [
                if (listed)
                  {
                    'grade': 'DIESEL',
                    'label': 'Diesel',
                    'unit': 'litre',
                    'isAvailable': true,
                    'priceGhs': '16.02',
                    'pricedAt': '2026-12-29T00:00:00Z',
                    'saidAt': '2026-12-29T00:00:00Z',
                  },
              ],
            },
        ],
      },
    );
  }

  @override
  Answer act(String method, String path, Json body) {
    if (method != 'POST') throw StateError(method);
    row = switch (path) {
      _path => _open,
      '$_path/reading1/close' => _closed,
      _ => throw StateError(path),
    };
    if (loseReply) {
      return (
        200,
        {
          'success': true,
          'reading': {...row!, 'locationId': 'other'},
        },
      );
    }
    return (200, {'success': true, 'reading': row});
  }
}

Future<void> _show(WidgetTester tester, _Server server) async {
  await showPage(tester, server, const FuelBoardScreen(businessId: 'b1'));
  await tapKey(
    tester,
    server.listed ? 'fuel-open-tema-DIESEL' : 'fuel-add-tema-Diesel',
  );
  if (server.listed) expect(byKey('fuel-price-save'), findsOneWidget);
  await tapKey(tester, 'fuel-meters');
}

Future<void> _enterOpening(WidgetTester tester) async {
  await tapKey(tester, 'fuel-meter-add');
  await typeIn(tester, 'fuel-meter-name', 'Pump 2');
  await typeIn(tester, 'fuel-meter-value', '120.001');
  await tapKey(tester, 'fuel-meter-review');
}

void main() {
  test('manual units have three decimal places and zero is a real reading', () {
    expect(meterValue('0'), 0);
    expect(meterText(meterValue('0.07')!), '0.070');
    expect(meterValue('999999999.999'), 999999999999);
    for (final value in ['-1', '1e2', '1.0001', '1000000000', '', '.']) {
      expect(meterValue(value), isNull);
    }
    expect(meterName(' P.2-A_1 '), 'P.2-A_1');
    expect(meterName(' pump   2 '), 'PUMP 2');
    for (final name in ['Pump/1', '', 'A' * 25, '._-']) {
      expect(meterName(name), isNull);
    }
  });

  test('reading identity, opening price and dispensed units are verified', () {
    expect(ManualFuelReading.read(scope, _open).dispensed, isNull);
    expect(ManualFuelReading.read(scope, _closed).dispensed, 1002);
    expect(
      ManualFuelReading.read(scope, {..._closed, 'priceGhs': null}).price,
      isNull,
    );
    for (final patch in <Json>[
      {'grade': 'PETROL'},
      {'locationId': 'other'},
      {'priceGhs': '1.008'},
      {'opening': '121.005'},
      {'dispensed': '1.003'},
      {'closedAt': null},
      {'closing': null},
      {'id': ''},
    ]) {
      expect(
        () => ManualFuelReading.read(scope, {..._closed, ...patch}),
        throwsFormatException,
      );
    }
  });

  testWidgets(
    'an opening and closing take review and preserve the opening price',
    (tester) async {
      final server = _Server();
      await _show(tester, server);
      await _enterOpening(tester);
      expect(server.said, isEmpty);
      await tapKey(tester, 'fuel-meter-confirm');
      expect(server.said.single.path, _path);
      expect(server.last.body, {
        'meter': 'PUMP 2',
        'opening': '120.001',
        'requestId': hasLength(36),
      });
      final first = server.last.body['requestId'];
      expect(find.textContaining('14.51'), findsOneWidget);
      expect(find.textContaining('Dispensed'), findsNothing);
      await tapKey(tester, 'fuel-meter-reading1');
      await typeIn(tester, 'fuel-meter-value', '120');
      expect(
        tester.widget<SettingsButton>(byKey('fuel-meter-review')).onTap,
        isNull,
      );
      await typeIn(tester, 'fuel-meter-value', '121.003');
      await tapKey(tester, 'fuel-meter-review');
      expect(find.textContaining('Difference · 1.002 L'), findsOneWidget);
      await tapKey(tester, 'fuel-meter-confirm');
      expect(server.last.path, '$_path/reading1/close');
      expect(server.last.body, {
        'requestId': isNot(first),
        'closing': '121.003',
        'expectedOpening': '120.001',
      });
      expect(find.textContaining('Dispensed · 1.002 L'), findsOneWidget);
      expect(find.textContaining('14.51'), findsOneWidget);
      expect(server.said, hasLength(2));
    },
  );

  testWidgets('a removed grade still permits closing an open meter', (
    tester,
  ) async {
    final server = _Server()
      ..listed = false
      ..row = _open;
    await _show(tester, server);
    expect(byKey('fuel-meter-add'), findsNothing);
    await tapKey(tester, 'fuel-meter-reading1');
    await typeIn(tester, 'fuel-meter-value', '121.003');
    await tapKey(tester, 'fuel-meter-review');
    await tapKey(tester, 'fuel-meter-confirm');
    expect(server.said.single.path, '$_path/reading1/close');
    expect(find.textContaining('Dispensed · 1.002 L'), findsOneWidget);
  });

  testWidgets('an uncertain reply only retries the exact reviewed request', (
    tester,
  ) async {
    final server = _Server()..loseReply = true;
    await _show(tester, server);
    await _enterOpening(tester);
    await tapKey(tester, 'fuel-meter-confirm');
    final sent = server.said.single;
    expect(find.textContaining('Reading not confirmed'), findsOneWidget);
    expect(byKey('fuel-meter-value'), findsNothing);
    expect(byKey('fuel-meter-reading1'), findsNothing);
    server.loseReply = false;
    await tapKey(tester, 'fuel-meter-review');
    await tapKey(tester, 'fuel-meter-confirm');
    expect(server.said, hasLength(2));
    expect(server.last.body, sent.body);
    expect(byKey('fuel-meter-reading1'), findsOneWidget);
  });

  testWidgets('losing station access during review prevents sending', (
    tester,
  ) async {
    final server = _Server();
    await _show(tester, server);
    final container = ProviderScope.containerOf(
      tester.element(byKey('fuel-meter-add')),
      listen: false,
    );
    await _enterOpening(tester);
    server.assigned = false;
    container.invalidate(fuelBoardProvider('b1'));
    await settle(tester);
    await tapKey(tester, 'fuel-meter-confirm');
    expect(server.said, isEmpty);
    expect(byKey('fuel-meter-review'), findsNothing);
    expect(byKey('fuel-meter-add'), findsNothing);
  });
}
