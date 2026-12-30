import 'dart:convert';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/work/shop/delivery_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../support/secure_storage_stub.dart';

class _Store extends ApiClient {
  final calls = <String>[];
  final writes = <Map<String, dynamic>>[];
  bool fail = false;
  final options = <String, dynamic>{
    'pickup': true,
    'delivery': true,
    'deliveryPlan': {
      'inHouse': true,
      'couriers': ['Kite', 'Bee'],
    },
  };

  http.Response answer(String endpoint, Map<String, String>? headers) {
    calls.add('${headers?["x-azaman-business"]} $endpoint');
    return http.Response(
      jsonEncode({'success': !fail, 'options': options}),
      200,
    );
  }

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async => answer(endpoint, headers);

  @override
  Future<http.Response> patch(
    String endpoint, {
    Map<String, dynamic>? body,
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    writes.add(body!);
    if (!fail) options.addAll(body);
    return answer(endpoint, headers);
  }
}

Future<_Store> _open(
  WidgetTester tester, {
  String shop = 'north',
  String right = 'retail.manage',
  String category = 'RETAIL',
  bool selfServiceDineIn = false,
  Map<String, dynamic>? initial,
}) async {
  stubSecureStorage(token: 'signed-in');
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(360, 1500);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = _Store();
  if (initial != null) api.options.addAll(initial);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        staffAccessProvider.overrideWith(
          (ref) async => StaffAccess(
            business: BusinessProfile.fromJson({
              'id': shop,
              'businessName': 'North Shop',
              'category': category,
              'selfServiceDineIn': selfServiceDineIn,
            }),
            permissions: {right},
          ),
        ),
        apiClientProvider.overrideWithValue(api),
      ],
      child: const MaterialApp(home: DeliverySettings(businessId: 'north')),
    ),
  );
  await frames(tester);
  return api;
}

Future<void> frames(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  Future<void> turnBothOff(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('delivery-setting-Delivery')));
    await frames(tester);
    await tester.tap(find.text('Pickup'));
    await frames(tester);
    await tester.tap(find.text('Save changes'));
    await frames(tester);
  }

  testWidgets('a QR restaurant can save table-only service and read it back', (
    tester,
  ) async {
    final api = await _open(
      tester,
      category: 'FOOD_BEVERAGE',
      right: 'storefront.manage',
      selfServiceDineIn: true,
    );
    await turnBothOff(tester);
    expect(api.writes.single, {'pickup': false, 'delivery': false});
    expect(find.text('Delivery settings saved.'), findsOneWidget);
    await tester.tap(find.text('Reload settings'));
    await frames(tester);
    expect(find.text('Save changes'), findsNothing);
    await tester.tap(find.text('Pickup'));
    await frames(tester);
    await tester.tap(find.text('Save changes'));
    await frames(tester);
    expect(api.writes.last, {'pickup': true});
    expect(
      api.calls,
      List.filled(4, 'north /business-os/shop/fulfilment-settings'),
    );
  });

  for (final category in ['RETAIL', 'FOOD_BEVERAGE']) {
    testWidgets(
      '$category cannot disable the last service without restaurant QR',
      (tester) async {
        final api = await _open(
          tester,
          category: category,
          selfServiceDineIn: category == 'RETAIL',
        );
        await turnBothOff(tester);
        expect(api.writes, isEmpty);
        expect(find.text('Keep pickup or delivery on.'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'a restaurant can restore delivery if QR ordering was disabled later',
    (tester) async {
      final api = await _open(
        tester,
        category: 'FOOD_BEVERAGE',
        initial: {'pickup': false, 'delivery': false, 'deliveryPlan': null},
      );
      await tester.tap(find.byKey(const ValueKey('delivery-setting-Delivery')));
      await frames(tester);
      await tester.tap(find.text('Save changes'));
      await frames(tester);
      expect(api.writes.single, {'delivery': true});
      expect(find.text('Delivery settings saved.'), findsOneWidget);
    },
  );

  testWidgets('a refused QR-only save cannot display success', (tester) async {
    final api = await _open(
      tester,
      category: 'FOOD_BEVERAGE',
      selfServiceDineIn: true,
    );
    api.fail = true;
    await turnBothOff(tester);
    expect(api.writes.single, {'pickup': false, 'delivery': false});
    expect(find.text('Delivery settings saved.'), findsNothing);
    expect(find.textContaining('Save not confirmed'), findsOneWidget);
  });

  testWidgets(
    'manager saves two ordered services and retries an unconfirmed update',
    (tester) async {
      final api = await _open(tester);
      expect(find.text('Kite'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, ' kite ');
      await tester.pump();
      await tester.tap(find.text('Save changes'));
      await frames(tester);
      expect(find.text('Choose a different backup service.'), findsOneWidget);
      expect(api.writes, isEmpty);
      await tester.enterText(find.byType(TextField).last, ' Finch ');
      api.fail = true;
      await tester.pump();
      await tester.tap(find.text('Save changes'));
      await frames(tester);
      expect(find.textContaining('Save not confirmed'), findsOneWidget);
      expect(find.text('Delivery settings saved.'), findsNothing);
      api.fail = false;
      await tester.pump();
      await tester.tap(find.text('Save changes'));
      await frames(tester);
      expect(api.writes.last, {
        'deliveryPlan': {
          'inHouse': true,
          'couriers': ['Kite', 'Finch'],
        },
      });
      expect(find.text('Delivery settings saved.'), findsOneWidget);
      await tester.tap(find.text('Reload settings'));
      await frames(tester);
      expect(find.text('Finch'), findsOneWidget);
      expect(
        api.calls,
        List.filled(4, 'north /business-os/shop/fulfilment-settings'),
      );
    },
  );

  testWidgets('disabling delivery retains saved services and requires pickup', (
    tester,
  ) async {
    final api = await _open(tester, right: '*');
    await tester.tap(find.byKey(const ValueKey('delivery-setting-Delivery')));
    await frames(tester);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('Pickup'));
    await frames(tester);
    await tester.tap(find.text('Save changes'));
    await frames(tester);
    expect(api.writes, isEmpty);
    expect(find.text('Keep pickup or delivery on.'), findsOneWidget);
    await tester.tap(find.text('Pickup'));
    await frames(tester);
    await tester.tap(find.text('Save changes'));
    await frames(tester);
    expect(api.writes.single, {'delivery': false});
  });

  testWidgets('another workplace cannot open the editor', (tester) async {
    expect((await _open(tester, shop: 'south')).calls, isEmpty);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('order access alone never fetches settings', (tester) async {
    expect((await _open(tester, right: 'orders.manage')).calls, isEmpty);
    expect(find.byType(TextField), findsNothing);
  });
}
