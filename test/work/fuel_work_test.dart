// Work mode, Fuel: pumps, a customer's pump request, walk-in sales and the
// shift close. DEMO ONLY against a proposed contract.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/handlers/work_fuel_handlers.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/work/fuel/fuel_data.dart';
import 'package:azaman/work/fuel/work_fuel_tab.dart';
import 'package:azaman/work/work_ui.dart';

ApiClient _demoApi() => ApiClient(
  client: MockClient((req) async {
    final path = req.url.path.replaceFirst(RegExp(r'^.*/api'), '');
    final endpoint = req.url.hasQuery ? '$path?${req.url.query}' : path;
    final body = req.body.isEmpty
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(jsonDecode(req.body) as Map);
    final http.Response? res = switch (req.method) {
      'GET' => await DemoServer.get(endpoint),
      'POST' => await DemoServer.post(endpoint, body),
      _ => null,
    };
    return res ?? http.Response('{"success":false}', 404);
  }),
);

FuelService _svc() => FuelService(_demoApi());

Future<void> _frames(WidgetTester tester, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _real(WidgetTester tester, [int ms = 250]) =>
    tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));

StaffAccess _access(Set<String> rights) => StaffAccess(
  business: BusinessProfile.fromJson({
    'id': 'b1',
    'bizId': 'AZB-FUEL01',
    'businessName': 'Tema Fuel Stop',
    'category': 'OTHER',
  }),
  permissions: rights,
);

const _attend = {'fuel.pumps.attend', 'fuel.shifts.manage'};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const secureStorage = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  setUp(() {
    DemoState.instance.reset();
    DemoState.instance.workMode = true;
    demoFuelPaidAfter = const Duration(seconds: 6);
    demoFuelApproveAfter = const Duration(seconds: 8);
    SocketService.instance.disconnect();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, (call) async => null);
  });

  group('the demo station', () {
    test('prices, a grade with no price, and the four pumps', () async {
      final st = await _svc().station();
      expect(st.prices['PETROL'], 1540);
      expect(st.prices['DIESEL'], 1680);
      expect(st.prices['PREMIUM'], isNull);
      expect(priceText(st.prices['PREMIUM']), '—');
      expect(st.pumps.map((p) => p.state), [
        'ASKING',
        'IDLE',
        'PUMPING',
        'NOT_MINE',
      ]);
      expect(st.pumps.last.mine, isFalse);
      expect(st.asking, 1);
    });

    test('authorise is refused until the payment is confirmed', () async {
      var r = await _svc().request('rq1');
      expect(r.paid, isFalse);
      expect(r.litres, '12.99');
      await expectLater(
        _svc().authorise('rq1'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            'PAYMENT_NOT_CONFIRMED',
          ),
        ),
      );
      demoFuelPaidAfter = Duration.zero;
      r = await _svc().request('rq1');
      expect(r.paid, isTrue);
      await _svc().authorise('rq1');
      final st = await _svc().station();
      expect(st.pumps.first.state, 'PUMPING');
      expect(st.pumps.first.preset, '200.00');
      await expectLater(_svc().authorise('rq1'), throwsA(isA<ApiException>()));
    });

    test('a paid request cannot be declined; an unpaid one can', () async {
      await _svc().request('rq1');
      await _svc().decline('rq1');
      expect((await _svc().station()).pumps.first.state, 'IDLE');
    });

    test('a paid request refuses a decline', () async {
      demoFuelPaidAfter = Duration.zero;
      await _svc().request('rq1');
      await expectLater(
        _svc().decline('rq1'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            'PAID_REFUND_NEEDED',
          ),
        ),
      );
    });

    test(
      'walk-in: cash is recorded at once, litres follow the price',
      () async {
        final s = await _svc().sell(
          pump: 2,
          grade: 'DIESEL',
          amount: '168.00',
          method: 'CASH',
          phone: '',
          key: 'k1',
        );
        expect(s.paid, isTrue);
        expect(s.litres, '10.00');
        final shift = await _svc().shift();
        expect(shift.cash, 144000 + 16800);
        expect(shift.sales, 39);
      },
    );

    test(
      'walk-in: no price, not my pump and a bad phone are refused',
      () async {
        Future<void> bad(String code, Future<FuelSale> f) => expectLater(
          f,
          throwsA(isA<ApiException>().having((e) => e.code, 'code', code)),
        );
        await bad(
          'NO_PRICE',
          _svc().sell(
            pump: 1,
            grade: 'PREMIUM',
            amount: '50',
            method: 'CASH',
            phone: '',
            key: 'a',
          ),
        );
        await bad(
          'NOT_YOUR_PUMP',
          _svc().sell(
            pump: 4,
            grade: 'PETROL',
            amount: '50',
            method: 'CASH',
            phone: '',
            key: 'b',
          ),
        );
        await bad(
          'BAD_PHONE',
          _svc().sell(
            pump: 1,
            grade: 'PETROL',
            amount: '50',
            method: 'MOMO',
            phone: '12',
            key: 'c',
          ),
        );
      },
    );

    test(
      'walk-in MoMo waits, is paid only after the provider, same key never doubles',
      () async {
        final a = await _svc().sell(
          pump: 1,
          grade: 'PETROL',
          amount: '50',
          method: 'MOMO',
          phone: '0244000111',
          key: 'same',
        );
        expect(a.waiting, isTrue);
        expect((await _svc().shift()).momo, 498000);
        demoFuelPaidAfter = Duration.zero;
        final b = await _svc().sell(
          pump: 1,
          grade: 'PETROL',
          amount: '50',
          method: 'MOMO',
          phone: '0244000111',
          key: 'same',
        );
        expect(b.id, a.id);
        expect(b.paid, isTrue);
        expect((await _svc().shift()).momo, 498000 + 5000);
        expect((await _svc().shift()).sales, 39);
      },
    );

    test(
      'the shift close: readings, a lower one refused, approval after a wait',
      () async {
        var sh = await _svc().shift();
        expect(sh.total, 642000);
        expect(sh.readings.first.closing, isNull);
        await expectLater(_svc().closeShift(), throwsA(isA<ApiException>()));
        await expectLater(
          _svc().reading(1, '100.0'),
          throwsA(
            isA<ApiException>().having((e) => e.code, 'code', 'READING_LOWER'),
          ),
        );
        await _svc().reading(1, '184630.4');
        sh = await _svc().shift();
        expect(sh.readings.first.difference, '0.0');
        await _svc().closeShift();
        expect((await _svc().shift()).status, 'PENDING_APPROVAL');
        demoFuelApproveAfter = Duration.zero;
        expect((await _svc().shift()).status, 'CLOSED');
      },
    );

    test('end-of-shift items follow the day', () {
      expect(
        workFuelOpenItems(DemoState.instance).join(' '),
        allOf(contains('customer is waiting'), contains('not closed')),
      );
    });

    test('rights decide the views', () {
      expect(fuelViewsFor(_access(_attend)), [
        FuelView.pumps,
        FuelView.walkin,
        FuelView.shift,
      ]);
      expect(fuelViewsFor(_access({'fuel.shifts.manage'})), [FuelView.shift]);
      expect(fuelViewsFor(_access({'shifts.view'})), isEmpty);
    });
  });

  group('screens', () {
    setUp(AppConfig.enableDemoMode);
    tearDown(AppConfig.clearDemoModeOverrideForTest);

    Future<void> pump(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(390, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            themeProvider.overrideWith((ref) => ThemeProvider()),
            apiClientProvider.overrideWithValue(_demoApi()),
          ],
          child: MaterialApp(
            home: Scaffold(body: SingleChildScrollView(child: child)),
          ),
        ),
      );
      await _real(tester);
      await _frames(tester, 6);
    }

    Future<void> tap(WidgetTester tester, String key) async {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pump();
      await _real(tester);
      await _frames(tester, 4);
    }

    Widget section() => WorkFuelSection(
      access: _access(_attend),
      tone: WorkTone.of(null),
      poll: const Duration(milliseconds: 200),
    );

    testWidgets('pumps: prices with a dash, pills and the asking pump', (
      tester,
    ) async {
      await pump(tester, section());
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('price-PREMIUM'))).data,
        '—',
      );
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('price-PETROL'))).data,
        '15.40',
      );
      expect(find.text('Customer asking'), findsOneWidget);
      expect(find.text('Pumping'), findsOneWidget);
      expect(find.text('Not mine'), findsOneWidget);
      expect(find.text('Pumps 1'), findsOneWidget);
    });

    testWidgets(
      'request: authorise stays disabled until the provider confirms',
      (tester) async {
        await pump(tester, section());
        await tap(tester, 'pump-1');
        expect(find.byKey(const ValueKey('req-waiting')), findsOneWidget);
        expect(
          find.textContaining('Do not start the pump yet'),
          findsOneWidget,
        );
        var btn = tester.widget<WorkButton>(
          find.byKey(const ValueKey('req-authorise')),
        );
        expect(btn.onTap, isNull);
        demoFuelPaidAfter = Duration.zero;
        await tester.pump(const Duration(milliseconds: 250));
        await _real(tester);
        await _frames(tester, 4);
        expect(find.byKey(const ValueKey('req-paid')), findsOneWidget);
        btn = tester.widget<WorkButton>(
          find.byKey(const ValueKey('req-authorise')),
        );
        expect(btn.onTap, isNotNull);
        await tap(tester, 'req-authorise');
        expect(find.text('Customer asking'), findsNothing);
        expect(find.text('Pumping'), findsNWidgets(2));
      },
    );

    testWidgets(
      'walk-in: keypad, litres, no-price grade blocks, cash records',
      (tester) async {
        await pump(tester, section());
        await tap(tester, 'fuel-view-walkin');
        await tap(tester, 'key-1');
        await tap(tester, 'key-5');
        await tap(tester, 'key-0');
        expect(find.text('GH₵ 150'), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const ValueKey('walkin-litres'))).data,
          'About 9.74 L at 15.40',
        );
        await tap(tester, 'walkin-grade-PREMIUM');
        expect(find.textContaining('has no price'), findsOneWidget);
        expect(
          tester
              .widget<WorkButton>(find.byKey(const ValueKey('walkin-cash')))
              .onTap,
          isNull,
        );
        await tap(tester, 'walkin-grade-PETROL');
        await tap(tester, 'walkin-cash');
        expect(find.byKey(const ValueKey('walkin-paid')), findsOneWidget);
        expect(find.textContaining('not settled'), findsOneWidget);
      },
    );

    testWidgets('walk-in MoMo: pending, then paid after the provider', (
      tester,
    ) async {
      await pump(tester, section());
      await tap(tester, 'fuel-view-walkin');
      await tap(tester, 'key-5');
      await tap(tester, 'key-0');
      await tap(tester, 'walkin-momo');
      await tester.enterText(
        find.byKey(const ValueKey('walkin-phone')),
        '0244000111',
      );
      await tester.pump();
      await tap(tester, 'walkin-momo-send');
      expect(find.byKey(const ValueKey('walkin-waiting')), findsOneWidget);
      expect(find.byKey(const ValueKey('walkin-paid')), findsNothing);
      demoFuelPaidAfter = Duration.zero;
      await tester.pump(const Duration(milliseconds: 250));
      await _real(tester);
      await _frames(tester, 4);
      expect(find.byKey(const ValueKey('walkin-paid')), findsOneWidget);
    });

    testWidgets(
      'shift: send stays off until readings, then pending, then closed',
      (tester) async {
        await pump(tester, section());
        await tap(tester, 'fuel-view-shift');
        expect(find.text('GH₵ 6,420.00'), findsOneWidget);
        expect(find.text('Enter'), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const ValueKey('shift-diff'))).data,
          '—',
        );
        expect(
          tester
              .widget<WorkButton>(find.byKey(const ValueKey('shift-send')))
              .onTap,
          isNull,
        );
        await tap(tester, 'reading-1');
        await tester.enterText(
          find.byKey(const ValueKey('reading-field')),
          '184630.4',
        );
        await tap(tester, 'reading-save');
        expect(
          tester
              .widget<WorkButton>(find.byKey(const ValueKey('shift-send')))
              .onTap,
          isNotNull,
        );
        await tap(tester, 'shift-send');
        expect(find.byKey(const ValueKey('shift-pending')), findsOneWidget);
        expect(find.byKey(const ValueKey('shift-closed')), findsNothing);
        demoFuelApproveAfter = Duration.zero;
        await tester.pump(const Duration(milliseconds: 250));
        await _real(tester);
        await _frames(tester, 4);
        expect(find.byKey(const ValueKey('shift-closed')), findsOneWidget);
      },
    );

    testWidgets('a server without these routes says so plainly', (
      tester,
    ) async {
      DemoState.instance.workMode = false;
      await pump(tester, section());
      expect(find.byKey(const ValueKey('fuel-problem')), findsOneWidget);
    });
  });
}
