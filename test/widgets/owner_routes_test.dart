import 'dart:convert';
import 'package:azaman/work/ride/ride_live_data.dart';
import 'package:azaman/screens/marketplace/owner_routes.dart';
import 'package:azaman/services/api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _RoutesApi extends ApiClient {
  final ids = <String?>[];
  final writes = <Map>[];
  bool lost = false;
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    expect(endpoint, '/business-os/transit/routes');
    ids.add(headers?['x-azaman-business']);
    return http.Response(
      jsonEncode({
        'success': true,
        'templates': [
          {'origin': 'Accra', 'destination': 'Tamale', 'typicalFareGhs': '250'},
        ],
      }),
      200,
    );
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    if (endpoint.endsWith('/fleet/maintenance')) {
      expect(headers?['x-azaman-business'], 'bus');
      writes.add(body);
      return http.Response(
        jsonEncode({
          'success': true,
          'record': {
            'businessProfileId': lost ? 'other' : 'bus',
            'vehicleId': 'v',
            'id': 'r',
            'status': 'SCHEDULED',
          },
        }),
        201,
      );
    }
    expect(endpoint, '/business-os/transit/routes');
    ids.add(headers?['x-azaman-business']);
    writes.add(body);
    if (lost) throw const FormatException();
    return http.Response(
      jsonEncode({
        'success': true,
        'template': {...body, 'businessProfileId': 'bus', 'id': 'tpl'},
      }),
      201,
    );
  }
}

void main() {
  test(
    'repair flags use the chosen fleet and require a matching acknowledgement',
    () async {
      final api = _RoutesApi();
      final service = RideLiveService(api, workplaceId: 'bus');
      await service.reportMaintenance('v', 'Brakes');
      expect(api.writes.single['description'], 'Brakes');
      expect(api.writes.single.containsKey('costGhs'), isFalse);
      api.lost = true;
      await expectLater(
        service.reportMaintenance('v', 'Brakes'),
        throwsFormatException,
      );
      await expectLater(
        RideLiveService(api).reportMaintenance('v', 'Brakes'),
        throwsFormatException,
      );
      expect(api.writes, hasLength(2));
    },
  );
  for (final lost in [false, true]) {
    testWidgets(
      'a return route needs a new fare and a confirmed response (lost $lost)',
      (t) async {
        final api = _RoutesApi()..lost = lost;
        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        await t.pumpWidget(
          ProviderScope(
            overrides: [apiClientProvider.overrideWithValue(api)],
            child: MaterialApp(
              home: Scaffold(body: OwnerRoutes('bus', scroll)),
            ),
          ),
        );
        await t.pumpAndSettle();
        await t.tap(find.text('Set return'));
        await t.pumpAndSettle();
        await t.tap(find.text('Save route'));
        await t.pumpAndSettle();
        expect(api.writes, isEmpty);
        await t.enterText(find.byType(TextField).last, '240.50');
        await t.tap(find.text('Save route'));
        await t.pumpAndSettle();
        expect(api.ids, ['bus', 'bus']);
        expect(api.writes.single, {
          'origin': 'Tamale',
          'destination': 'Accra',
          'name': 'Tamale to Accra',
          'typicalFareGhs': '240.50',
        });
        expect(
          find.text('Tamale → Accra'),
          lost ? findsNothing : findsOneWidget,
        );
        if (lost) {
          expect(find.text('Refresh routes'), findsOneWidget);
          expect(find.text('Save route'), findsNothing);
        }
      },
    );
  }
}
