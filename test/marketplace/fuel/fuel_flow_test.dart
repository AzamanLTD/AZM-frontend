import 'package:azaman/services/api_client.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/config.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/handlers/fuel_handlers.dart';
import 'package:azaman/marketplace/experiences/fuel/fuel_models.dart';
import 'package:azaman/marketplace/experiences/fuel/fuel_station_screen.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/visual/az_tier.dart';

class _LostReply extends ApiClient {
  int calls = 0;
  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    calls++;
    return http.Response('{"success":true,"receipt":{}}', 200);
  }
}

Future<void> _open(
  WidgetTester t, {
  double? wallet = 5000,
  int station = 0,
  ApiClient? client,
}) async {
  t.view.physicalSize = const Size(390 * 3, 844 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        if (client != null) apiClientProvider.overrideWithValue(client),
      ],
      child: MaterialApp(
        home: FuelStationScreen(
          station: FuelStation.fromJson(kDemoFuelStations[station]),
          walletGhs: wallet,
          isDark: false,
          tier: AzTier.still,
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> _tapCta(WidgetTester t) async {
  await t.tap(find.byKey(const ValueKey('fuel-cta')));
  await t.pumpAndSettle();
}

void main() {
  setUp(() {
    AppConfig.enableDemoMode();
    DemoState.instance.reset();
  });

  group('FuelStation model', () {
    test('unknown values are null, never zero', () {
      final s = FuelStation.fromJson({
        'id': 'x',
        'prices': {'PETROL': 'abc'},
      });
      expect(s.grades.single.pricePerLitre, isNull);
      expect(s.grades.single.priceText, '—');
      expect(s.name, '—');
      expect(s.pumpsText, '—');
      expect(fuelLitres(100, null), isNull);
      expect(fuelLitresText(null), '— L');
    });

    test('litres follow the price', () {
      expect(fuelLitres(149.9, 14.99), closeTo(10, .001));
      expect(fuelLitresText(10), '10.00 L');
    });

    test('pumps in use are not counted free', () {
      final s = FuelStation.fromJson(kDemoFuelStations[0]);
      expect(s.freePumps, 5);
      expect(s.pumpsText, '5 of 8 pumps free');
    });
  });

  testWidgets('an incomplete receipt never invites another payment', (t) async {
    final client = _LostReply();
    await _open(t, client: client);
    await t.tap(find.bySemanticsLabel('Pump 3, free'));
    await t.pumpAndSettle();
    await _tapCta(t);
    await _tapCta(t);
    await _tapCta(t);
    expect(find.textContaining('Payment unconfirmed'), findsOneWidget);
    expect(find.text('Close'), findsOneWidget);
    expect(find.byKey(const ValueKey('fuel-receipt')), findsNothing);
    await _tapCta(t);
    expect(client.calls, 1);
  });

  testWidgets('a pump in use cannot be chosen', (t) async {
    await _open(t);
    await t.tap(find.bySemanticsLabel('Pump 2, in use'));
    await t.pumpAndSettle();
    final cta = t.widget<Semantics>(
      find
          .descendant(
            of: find.byKey(const ValueKey('fuel-cta')),
            matching: find.byType(Semantics),
          )
          .first,
    );
    expect(cta.properties.enabled, isFalse);
    expect(find.text('Choose a pump'), findsOneWidget);
  });

  testWidgets('pump, fuel, amount, pay, pour, receipt', (t) async {
    await _open(t);
    await t.tap(find.bySemanticsLabel('Pump 3, free'));
    await t.pumpAndSettle();
    expect(find.text('PICKED'), findsOneWidget);
    expect(find.text('Continue with pump 3'), findsOneWidget);
    await _tapCta(t);

    expect(find.text('Pump 3 · Airport, Accra'), findsOneWidget);
    // Fuel and amount: the dial shows the amount and the estimate.
    expect(find.byKey(const ValueKey('fuel-dial-amount')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('fuel-quick-200')));
    await t.pumpAndSettle();
    expect(find.text('200'), findsWidgets);
    expect(find.text('≈ 13.34 L'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('fuel-grade-DIESEL')));
    await t.pumpAndSettle();
    expect(find.text('≈ 12.75 L'), findsOneWidget);
    await _tapCta(t);

    // Pay: nothing is shown as done until the server answers.
    expect(find.text('Pay ${AzMoney.ghs(200)} from wallet'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('fuel-cta')));
    await t.pump();
    expect(find.byKey(const ValueKey('fuel-gauge')), findsOneWidget);
    expect(find.byKey(const ValueKey('fuel-receipt')), findsNothing);
    // The server answers, the pump pours, then the receipt shows.
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(seconds: 3));
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('fuel-receipt')), findsOneWidget);
    expect(find.text('Est. litres'), findsOneWidget);
    expect(find.text(AzMoney.ghs(200)), findsWidgets);
    expect(find.textContaining('FUEL-'), findsOneWidget);
  });

  testWidgets('a wallet that cannot cover the fill blocks the pay step', (
    t,
  ) async {
    await _open(t, wallet: 30);
    await t.tap(find.bySemanticsLabel('Pump 1, free'));
    await t.pumpAndSettle();
    await _tapCta(t);
    expect(find.text('Not enough in your wallet'), findsOneWidget);
  });

  testWidgets('an unknown wallet shows a dash', (t) async {
    await _open(t, wallet: null);
    await t.tap(find.bySemanticsLabel('Pump 1, free'));
    await t.pumpAndSettle();
    await _tapCta(t);
    expect(t.widget<Text>(find.byKey(const ValueKey('fuel-wallet'))).data, '—');
  });

  testWidgets('the dial is a slider for screen readers', (t) async {
    final handle = t.ensureSemantics();
    await _open(t);
    await t.tap(find.bySemanticsLabel('Pump 1, free'));
    await t.pumpAndSettle();
    await _tapCta(t);
    final dial = find.semantics.byLabel('Amount in cedis');
    t.semantics.increase(dial);
    await t.pump();
    expect(find.text('105'), findsOneWidget);
    await t.pump();
    t.semantics.decrease(dial);
    await t.pump();
    t.semantics.decrease(dial);
    await t.pump();
    expect(find.text('95'), findsOneWidget);
    handle.dispose();
  });
}
