import 'dart:convert';

import 'package:azaman/demo/demo_fuel_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _FuelClient extends Fake implements ApiClient {
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    expect(endpoint, '/demo/fuel/stations');
    return http.Response(
      jsonEncode({
        'stations': [
          {
            'id': 'tema',
            'name': 'Tema',
            'area': 'Tema',
            'open': 'Always open',
            'pumps': 12,
            'prices': {'PETROL': 14.75, 'DIESEL': 19.99},
          },
        ],
      }),
      200,
    );
  }
}

void main() {
  testWidgets(
    'prices and free pumps wrap on a narrow phone at double text size',
    (tester) async {
      tester.view
        ..physicalSize = const Size(320, 568)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiClientProvider.overrideWithValue(_FuelClient())],
          child: const MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: Size(320, 568),
                textScaler: TextScaler.linear(2),
              ),
              child: DemoFuelScreen(isDark: false, tier: AzTier.still),
            ),
          ),
        ),
      );
      await tester.pump();
      final price = find.textContaining('Diesel ');
      final pumps = find.text('12 of 12 pumps free');
      expect(price, findsOneWidget);
      expect(tester.getSize(price).height, greaterThan(30));
      await tester.ensureVisible(pumps);
      await tester.pump();
      expect(pumps.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
