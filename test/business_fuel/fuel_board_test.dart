// What a station has, said in one tap: the answer shown is the server's, an
// old word is asked again, and a price says nothing about stock.

import 'package:azaman/business_fuel/fuel_board_data.dart'
    show fuelBoardProvider;
import 'package:azaman/business_fuel/fuel_board_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/models/fuel_board.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';

final _now = DateTime.utc(2026, 12, 26, 12);
String _ago(Duration d) => _now.subtract(d).toIso8601String();

Json _line(
  String grade,
  bool have, {
  Duration age = const Duration(minutes: 20),
  String? price,
  Duration priceAge = const Duration(minutes: 20),
}) => {
  'grade': grade,
  'label': switch (grade) {
    'PETROL' => 'Petrol',
    'PREMIUM' => 'Premium petrol',
    'DIESEL' => 'Diesel',
    _ => 'Gas (LPG)',
  },
  'unit': grade == 'LPG' ? 'kilogram' : 'litre',
  'state': age.inHours >= 12
      ? 'NOT_CONFIRMED'
      : have
      ? 'AVAILABLE'
      : 'FINISHED',
  'isAvailable': have,
  'saidAt': _ago(age),
  'saidBy': 'Ama',
  'priceGhs': price,
  'pricedAt': price == null ? null : _ago(priceAge),
};

class _Station extends BusinessServer {
  @override
  String get kind => 'FUEL';

  bool everyStation = true;
  Answer? readFailure;
  Json? pending;
  int requestReads = 0;
  Answer? bulkFailure;
  String? replyStation;
  final grades = ['PETROL', 'PREMIUM', 'DIESEL', 'LPG'];
  Map<String, List<Json>> boards = {
    'tema': [_line('PETROL', true, price: '15.50')],
  };

  Json _stop(String id) => {
    'id': id,
    'label': id == 'tema' ? 'Tema Road' : 'Spintex',
    'address': '12 Harbour Road',
    'city': 'Tema',
    'board': boards[id],
  };

  @override
  Answer read(String path, Map<String, String> query) {
    if (path == '/fuel/stations/tema/requests/r1') {
      requestReads++;
      return readFailure ??
          (pending == null
              ? (404, {'success': false})
              : (200, {'success': true, 'request': pending}));
    }
    if (path == '/fuel/requests') {
      requestReads++;
      return (
        200,
        {
          'success': true,
          'requests': [if (pending != null) pending],
        },
      );
    }
    if (path != '/fuel/stations') throw StateError(path);
    return readFailure ??
        (
          200,
          {
            'success': true,
            'freshHours': 12,
            'everyStation': everyStation,
            'grades': [
              for (final g in grades)
                {'id': g, 'label': _line(g, true)['label'], 'unit': 'litre'},
            ],
            'stations': [for (final id in boards.keys) _stop(id)],
          },
        );
  }

  @override
  Answer act(String method, String path, Json body) {
    if (path == '/fuel/stations/tema/requests/r1/acknowledge') {
      final saved = {
        ...pending!,
        'status': 'ACKNOWLEDGED',
        'acknowledgedAt': _now.toIso8601String(),
      };
      pending = null;
      return (200, {'success': true, 'request': saved});
    }
    final parts = path.split('/');
    if (path.startsWith('/fuel/grades/')) {
      if (bulkFailure != null) return bulkFailure!;
      for (final board in boards.values) {
        for (final line in board) {
          if (line['grade'] == parts[3]) {
            line['priceGhs'] = body['priceGhs'];
            line['pricedAt'] = _ago(Duration.zero);
          }
        }
      }
      return (200, {'success': true, 'changed': 2});
    }
    final id = parts[3];
    final board = boards[id]!;
    if (path.endsWith('/still-right')) {
      boards[id] = [
        for (final l in board)
          {
            ...l,
            'saidAt': _ago(Duration.zero),
            'state': l['isAvailable'] == true ? 'AVAILABLE' : 'FINISHED',
          },
      ];
    } else if (method == 'DELETE') {
      board.removeWhere((l) => l['grade'] == parts[5]);
    } else if (body.containsKey('isAvailable')) {
      final before = board.where((l) => l['grade'] == parts[5]).firstOrNull;
      board.removeWhere((l) => l['grade'] == parts[5]);
      board.add({
        ..._line(parts[5], body['isAvailable'] as bool, age: Duration.zero),
        if (before != null) ...{
          'priceGhs': before['priceGhs'],
          'pricedAt': before['pricedAt'],
        },
      });
    } else {
      final line = board.firstWhere((l) => l['grade'] == parts[5]);
      line['priceGhs'] = body['priceGhs'];
      line['pricedAt'] = body['priceGhs'] == null ? null : _ago(Duration.zero);
    }
    return (200, {'success': true, 'station': _stop(replyStation ?? id)});
  }
}

class _Unconfirmed extends _Station {
  @override
  Answer act(String method, String path, Json body) {
    if (path.startsWith('/fuel/grades/')) {
      // Only the first station changed, despite the reported count.
      boards['tema'] = [_line('PETROL', true, price: '18.00')];
      return (200, {'success': true, 'changed': 2});
    }
    if (path.endsWith('/still-right')) {
      boards['tema'] = [_line('PETROL', false, price: '15.50')];
    }
    return (200, {'success': true, 'station': _stop('tema')});
  }
}

Future<void> _show(WidgetTester tester, _Station server, {double text = 1}) =>
    showPage(
      tester,
      server,
      FuelBoardScreen(businessId: 'b1', clock: () => _now),
      text: text,
    );

String _words(WidgetTester tester, String key) =>
    tester.widget<Text>(byKey('fuel-words-$key')).data!;

bool _chosen(WidgetTester tester, String key) =>
    tester.widget<SettingsButton>(byKey('fuel-$key')).solid;

void main() {
  Json request() => {
    'id': 'r1',
    'businessProfileId': 'b1',
    'locationId': 'tema',
    'station': 'Tema Road',
    'reference': 'Z7AB45',
    'amountGhs': '80.75',
    'grade': 'LPG',
    'status': 'PENDING',
    'createdAt': _ago(const Duration(minutes: 1)),
    'expiresAt': _now.add(const Duration(minutes: 9)).toIso8601String(),
    'acknowledgedAt': null,
  };

  testWidgets(
    'an owner can match and acknowledge a request without an employment or price',
    (tester) async {
      final server = _Station()
        ..boards = {'tema': []}
        ..pending = request();
      await _show(tester, server);
      expect(find.text('Station requests'), findsOneWidget);
      expect(find.text('Z7A B45'), findsOneWidget);
      expect(find.textContaining('80.75'), findsOneWidget);
      expect(find.text('Not paid'), findsOneWidget);
      await tapKey(tester, 'fuel-check-r1');
      expect(find.textContaining('Tema Road · LPG'), findsOneWidget);
      expect(server.said, isEmpty);
      await tapKey(tester, 'fuel-ack-confirm');
      expect(server.said, hasLength(1));
      expect(server.last.method, 'POST');
      expect(server.last.path, '/fuel/stations/tema/requests/r1/acknowledge');
      expect(server.last.body, isEmpty);
      expect(server.requestReads, greaterThanOrEqualTo(3));
      expect(byKey('fuel-check-r1'), findsNothing);
      expect(
        find.textContaining('Z7A B45 acknowledged at 12:00. Not paid.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('a refused business never reveals a pending request', (
    tester,
  ) async {
    final server = _Station()
      ..pending = request()
      ..readFailure = (403, {'success': false, 'message': 'Access refused.'});
    await _show(tester, server);
    expect(server.requestReads, 0);
    expect(find.text('Z7A B45'), findsNothing);
    expect(find.byType(SettingsProblem), findsOneWidget);
    expect(server.said, isEmpty);
  });

  testWidgets(
    'losing access during review closes the queue and prevents a write',
    (tester) async {
      final server = _Station()..pending = request();
      await _show(tester, server);
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(FuelBoardScreen)),
        listen: false,
      );
      await tapKey(tester, 'fuel-check-r1');
      server.readFailure = (
        403,
        {'success': false, 'message': 'Access refused.'},
      );
      scope.invalidate(fuelBoardProvider('b1'));
      await settle(tester);
      await tapKey(tester, 'fuel-ack-confirm');
      expect(server.said, isEmpty);
      expect(byKey('fuel-check-r1'), findsNothing);
      expect(byKey('fuel-last-ack'), findsNothing);
      expect(find.byType(SettingsProblem), findsOneWidget);
    },
  );

  test('a word grows old on a page that stays open', () {
    final line = FuelLine.tryParse(_line('PETROL', true, price: '15.50'))!;
    expect(line.wordsAt(_now), 'Available, 20 min ago');
    final late = _now.add(const Duration(hours: 13));
    expect(line.stateAt(late), FuelState.notConfirmed);
    expect(line.wordsAt(late), 'Not confirmed. Last word 13 hours ago');
    expect(line.priceNoteAt(_now), 'a litre');
    expect(
      line.priceNoteAt(_now.add(const Duration(days: 3))),
      'a litre, 3 days ago',
    );
  });

  test('what cannot be read is no line, and a price needs its day', () {
    expect(FuelLine.listOf(null), isNull);
    expect(FuelLine.listOf(<Object>[]), isEmpty);
    expect(FuelLine.listOf(['x', <String, Object>{}]), isEmpty);
    final line = FuelLine.tryParse({
      ..._line('PETROL', true, price: '15.50'),
      'pricedAt': null,
    })!;
    expect(line.priceText, isNull);
    // A driver is told the state, not the old word.
    final driver = FuelLine.tryParse(
      _line('PETROL', true, age: const Duration(hours: 13))
        ..remove('isAvailable'),
    )!;
    expect(driver.said, isNull);
    expect(driver.stateAt(_now), FuelState.notConfirmed);
  });

  testWidgets('one tap says it is finished, and the price stays', (
    tester,
  ) async {
    final server = _Station();
    await _show(tester, server);
    expect(_words(tester, 'tema-PETROL'), 'Available, 20 min ago, by Ama');
    expect(_chosen(tester, 'tema-PETROL-have'), isTrue);

    await tapKey(tester, 'fuel-tema-PETROL-finished');
    expect(server.last.method, 'PUT');
    expect(server.last.path, '/fuel/stations/tema/grades/PETROL');
    expect(server.last.body, {'isAvailable': false});
    expect(_words(tester, 'tema-PETROL'), startsWith('Finished, just now'));
    expect(_chosen(tester, 'tema-PETROL-finished'), isTrue);
    expect(find.textContaining('15.50'), findsOneWidget);
  });

  testWidgets('a refusal changes nothing and says why', (tester) async {
    final server = _Station()
      ..refuse = (403, 'OUTLET_FORBIDDEN', 'You do not have that station.');
    await _show(tester, server);
    await tapKey(tester, 'fuel-tema-PETROL-finished');
    expect(_chosen(tester, 'tema-PETROL-have'), isTrue);
    expect(find.text('You do not have that station.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });

  for (final status in [401, 403, 404, 410]) {
    testWidgets(
      'a refused refresh ($status) hides the board until a fresh read',
      (tester) async {
        final server = _Station();
        await _show(tester, server);
        final scope = ProviderScope.containerOf(
          tester.element(find.byType(FuelBoardScreen)),
          listen: false,
        );
        expect(byKey('fuel-tema-PETROL-have'), findsOneWidget);
        server.readFailure = (
          status,
          {'success': false, 'message': 'Access refused.'},
        );
        scope.invalidate(fuelBoardProvider('b1'));
        await settle(tester);
        expect(byKey('fuel-tema-PETROL-have'), findsNothing);
        expect(find.textContaining('15.50'), findsNothing);
        expect(find.byType(SettingsProblem), findsOneWidget);
        server.readFailure = (503, {'success': false});
        await tester.tap(find.text('Try again'));
        await settle(tester);
        expect(byKey('fuel-tema-PETROL-have'), findsNothing);
        expect(find.textContaining('15.50'), findsNothing);
        server.readFailure = null;
        server.boards = {
          'spintex': [_line('DIESEL', true)],
        };
        await tester.tap(find.text('Try again'));
        await settle(tester);
        expect(byKey('fuel-spintex-DIESEL-have'), findsOneWidget);
        expect(byKey('fuel-tema-PETROL-have'), findsNothing);
        expect(server.said, isEmpty);
      },
    );
  }

  testWidgets('a temporary outage labels the last board and allows retry', (
    tester,
  ) async {
    final server = _Station();
    await _show(tester, server);
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(FuelBoardScreen)),
      listen: false,
    );
    server.readFailure = (503, {'success': false});
    scope.invalidate(fuelBoardProvider('b1'));
    await settle(tester);
    expect(
      find.textContaining('Showing the last loaded board.'),
      findsOneWidget,
    );
    expect(byKey('fuel-tema-PETROL-have'), findsOneWidget);
    server.readFailure = null;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(find.byType(SettingsProblem), findsNothing);
    expect(byKey('fuel-tema-PETROL-have'), findsOneWidget);
  });

  testWidgets('a refused board hides an open editor and blocks a late save', (
    tester,
  ) async {
    final server = _Station();
    await _show(tester, server);
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(FuelBoardScreen)),
      listen: false,
    );
    await tapKey(tester, 'fuel-open-tema-PETROL');
    expect(byKey('fuel-price-save'), findsOneWidget);
    server.readFailure = (403, {'success': false});
    scope.invalidate(fuelBoardProvider('b1'));
    await settle(tester);
    expect(byKey('fuel-price-save'), findsNothing);
    expect(byKey('fuel-price'), findsNothing);
    await expectLater(
      scope
          .read(fuelBoardProvider('b1').notifier)
          .price('tema', 'PETROL', '19.00'),
      throwsFormatException,
    );
    expect(server.said, isEmpty);
  });

  for (final retired in [false, true]) {
    testWidgets(
      'resume closes a price editor for a removed grade (retired: $retired)',
      (tester) async {
        final server = _Station();
        await _show(tester, server);
        final scope = ProviderScope.containerOf(
          tester.element(find.byType(FuelBoardScreen)),
          listen: false,
        );
        await tapKey(tester, 'fuel-open-tema-PETROL');
        expect(byKey('fuel-price-save'), findsOneWidget);
        if (retired) {
          server.grades.remove('PETROL');
        } else {
          server.boards['tema'] = [];
        }
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await settle(tester);
        expect(byKey('fuel-price-save'), findsNothing);
        final board = scope.read(fuelBoardProvider('b1').notifier);
        await expectLater(
          board.price('tema', 'PETROL', '18.00'),
          throwsFormatException,
        );
        await expectLater(
          board.say('tema', 'PETROL', have: true),
          throwsFormatException,
        );
        await expectLater(board.drop('tema', 'PETROL'), throwsFormatException);
        expect(server.said, isEmpty);
      },
    );
  }

  testWidgets(
    'a grade added elsewhere cannot be added again by a stale editor',
    (tester) async {
      final server = _Station();
      await _show(tester, server);
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(FuelBoardScreen)),
        listen: false,
      );
      await tapKey(tester, 'fuel-add-tema-Diesel');
      expect(byKey('fuel-is-have'), findsOneWidget);
      server.boards['tema']!.add(_line('DIESEL', false));
      scope.invalidate(fuelBoardProvider('b1'));
      await settle(tester);
      expect(byKey('fuel-is-have'), findsNothing);
      await expectLater(
        scope
            .read(fuelBoardProvider('b1').notifier)
            .say('tema', 'DIESEL', have: true, adding: true),
        throwsFormatException,
      );
      expect(server.said, isEmpty);
    },
  );

  testWidgets(
    'a bulk price requires the original station set even at the same count',
    (tester) async {
      final server = _Station();
      server.boards['spintex'] = [_line('PETROL', false)];
      await _show(tester, server);
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(FuelBoardScreen)),
        listen: false,
      );
      await tapKey(tester, 'fuel-open-tema-PETROL');
      await tapKey(tester, 'fuel-where-At all my stations');
      server.boards.remove('spintex');
      server.boards['accra'] = [_line('PETROL', true)];
      scope.invalidate(fuelBoardProvider('b1'));
      await settle(tester);
      expect(byKey('fuel-price-save'), findsNothing);
      await expectLater(
        scope.read(fuelBoardProvider('b1').notifier).priceEverywhere(
          'tema',
          'PETROL',
          '18.00',
          {'tema', 'spintex'},
        ),
        throwsFormatException,
      );
      expect(server.said, isEmpty);
    },
  );

  for (final operation in [
    'price',
    'clear',
    'stock',
    'remove',
    'bulk',
    'repeat',
  ]) {
    testWidgets('a success flag alone cannot confirm $operation', (
      tester,
    ) async {
      final server = _Unconfirmed();
      server.boards['spintex'] = [_line('PETROL', false)];
      await _show(tester, server);
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(FuelBoardScreen)),
        listen: false,
      );
      final board = scope.read(fuelBoardProvider('b1').notifier);
      final result = switch (operation) {
        'price' => board.price('tema', 'PETROL', '18.00'),
        'clear' => board.price('tema', 'PETROL', null),
        'stock' => board.say('tema', 'PETROL', have: false),
        'remove' => board.drop('tema', 'PETROL'),
        'bulk' => board.priceEverywhere('tema', 'PETROL', '18.00', {
          'tema',
          'spintex',
        }),
        _ => board.stillRight('tema'),
      };
      final check = expectLater(result, throwsFormatException);
      await settle(tester);
      await check;
      expect(server.said, hasLength(1));
    });
  }

  testWidgets('a reply for another station does not confirm a price change', (
    tester,
  ) async {
    final server = _Station()..replyStation = 'spintex';
    await _show(tester, server);
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(FuelBoardScreen)),
      listen: false,
    );
    final result = scope
        .read(fuelBoardProvider('b1').notifier)
        .price('tema', 'PETROL', '18.00');
    final check = expectLater(result, throwsFormatException);
    await settle(tester);
    await check;
    expect(server.said, hasLength(1));
    expect(find.textContaining('18.00'), findsOneWidget);
  });

  testWidgets('a rejected write rechecks the station list', (tester) async {
    final server = _Station();
    await _show(tester, server);
    server.refuse = (403, 'OUTLET_FORBIDDEN', 'Station changed.');
    server.boards = {
      'spintex': [_line('DIESEL', true)],
    };
    await tapKey(tester, 'fuel-tema-PETROL-finished');
    expect(byKey('fuel-tema-PETROL-have'), findsNothing);
    expect(byKey('fuel-spintex-DIESEL-have'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets(
    'confirmation checks the price and refreshes a conflict without retrying',
    (tester) async {
      final server = _Station()
        ..boards = {
          'tema': [
            _line(
              'PETROL',
              true,
              price: '15.50',
              age: const Duration(hours: 15),
            ),
            _line('DIESEL', false, age: const Duration(hours: 15)),
          ],
        };
      await _show(tester, server);
      server.boards['tema'] = [
        _line('PETROL', false, price: '16.00', age: Duration.zero),
      ];
      server.refuse = (409, 'BOARD_CHANGED', 'Check the latest board.');
      await tapKey(tester, 'fuel-right-tema');
      expect(server.last.body['expectedBoard'], [
        {'grade': 'PETROL', 'isAvailable': true, 'priceGhs': '15.50'},
        {'grade': 'DIESEL', 'isAvailable': false, 'priceGhs': null},
      ]);
      expect(server.said, hasLength(1));
      expect(byKey('fuel-right-tema'), findsNothing);
      expect(_chosen(tester, 'tema-PETROL-finished'), isTrue);
    },
  );

  testWidgets('an old word is asked again, and one tap keeps all of it', (
    tester,
  ) async {
    final server = _Station()
      ..boards = {
        'tema': [
          _line('PETROL', true, age: const Duration(hours: 15)),
          _line('DIESEL', false, age: const Duration(hours: 15)),
        ],
      };
    await _show(tester, server);
    expect(
      _words(tester, 'tema-PETROL'),
      'You had it, 15 hours ago. Is that still so?',
    );
    // Neither answer stands until somebody gives it.
    expect(_chosen(tester, 'tema-PETROL-have'), isFalse);
    expect(_chosen(tester, 'tema-PETROL-finished'), isFalse);

    await tapKey(tester, 'fuel-right-tema');
    expect(server.last.path, '/fuel/stations/tema/still-right');
    expect(_chosen(tester, 'tema-PETROL-have'), isTrue);
    expect(_chosen(tester, 'tema-DIESEL-finished'), isTrue);
    // It was said just now, so it is not asked again.
    expect(byKey('fuel-right-tema'), findsNothing);
  });

  testWidgets('a fuel is added by saying whether there is any', (tester) async {
    final server = _Station();
    await _show(tester, server);
    expect(find.text('Petrol'), findsOneWidget);
    await tapKey(tester, 'fuel-add-tema-Diesel');
    expect(find.text('Is there any now?'), findsOneWidget);
    await tapKey(tester, 'fuel-is-have');
    expect(server.last.path, '/fuel/stations/tema/grades/DIESEL');
    expect(server.last.body, {'isAvailable': true});
    expect(_chosen(tester, 'tema-DIESEL-have'), isTrue);
    expect(byKey('fuel-add-tema-Diesel'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a price here, or at every station', (tester) async {
    final server = _Station()
      ..boards = {
        'tema': [_line('PETROL', true, price: '15.50')],
        'spintex': [_line('PETROL', false, price: '15.20')],
      };
    await _show(tester, server);
    await tapKey(tester, 'fuel-open-tema-PETROL');
    expect(find.text('What does a litre cost?'), findsOneWidget);
    await typeIn(tester, 'fuel-price', '0');
    await tapKey(tester, 'fuel-price-save');
    expect(server.said, isEmpty);
    await typeIn(tester, 'fuel-price', '14.9');
    await tapKey(tester, 'fuel-price-save');
    // Only the price: it does not say there is any.
    expect(server.last.path, '/fuel/stations/tema/grades/PETROL');
    expect(server.last.body, {'priceGhs': '14.90'});
    expect(find.textContaining('14.90'), findsOneWidget);
    expect(find.textContaining('15.20'), findsOneWidget);

    await tapKey(tester, 'fuel-open-tema-PETROL');
    await typeIn(tester, 'fuel-price', '14');
    await tapKey(tester, 'fuel-where-At all my stations');
    await tapKey(tester, 'fuel-price-save');
    expect(server.last.path, '/fuel/grades/PETROL/price');
    expect(server.last.body, {
      'priceGhs': '14.00',
      'expectedStationIds': ['spintex', 'tema'],
    });
    expect(find.textContaining('14.00'), findsNWidgets(2));
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets(
    'a bulk conflict refreshes the station set and closes a stale price sheet',
    (tester) async {
      final server = _Station()
        ..bulkFailure = (
          409,
          {
            'success': false,
            'code': 'STATION_SET_CHANGED',
            'message': 'Check the stations.',
          },
        );
      server.boards['spintex'] = [_line('PETROL', true)];
      await _show(tester, server);
      await tapKey(tester, 'fuel-open-tema-PETROL');
      await typeIn(tester, 'fuel-price', '14');
      await tapKey(tester, 'fuel-where-At all my stations');
      server.boards.remove('spintex');
      await tapKey(tester, 'fuel-price-save');
      await settle(tester);
      expect(byKey('fuel-price-save'), findsNothing);
      expect(server.said, hasLength(1));
      expect(find.textContaining('14.00'), findsNothing);
    },
  );

  testWidgets('somebody at one station is not offered all of them', (
    tester,
  ) async {
    final server = _Station()
      ..everyStation = false
      ..boards = {
        'tema': [_line('PETROL', true)],
        'spintex': [_line('PETROL', true)],
      };
    await _show(tester, server);
    await tapKey(tester, 'fuel-open-tema-PETROL');
    expect(byKey('fuel-where-At all my stations'), findsNothing);
    expect(byKey('fuel-price-off'), findsNothing);
  });

  testWidgets('not sold here takes the line away, after asking', (
    tester,
  ) async {
    final server = _Station();
    await _show(tester, server);
    await tapKey(tester, 'fuel-open-tema-PETROL');
    await tapKey(tester, 'fuel-drop');
    expect(server.said, isEmpty);
    await tester.tap(find.text('Yes, take it off'));
    await settle(tester);
    expect(server.last.method, 'DELETE');
    expect(byKey('fuel-tema-PETROL-have'), findsNothing);
    expect(find.text('What do you sell here?'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('large text on a small phone fits', (tester) async {
    final server = _Station()
      ..boards = {
        'tema': [
          _line(
            'PREMIUM',
            true,
            price: '115.50',
            priceAge: const Duration(days: 9),
          ),
          _line('LPG', false),
        ],
      };
    await showPage(
      tester,
      server,
      FuelBoardScreen(businessId: 'b1', clock: () => _now),
      text: 2,
      size: const Size(320, 640),
    );
    expect(tester.takeException(), isNull);
    await tapKey(tester, 'fuel-open-tema-PREMIUM');
    expect(tester.takeException(), isNull);
  });
}
