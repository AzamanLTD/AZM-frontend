import 'package:azaman/services/business_service.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/floor_service.dart';
import 'package:azaman/services/hotel_staff_service.dart';
import 'package:azaman/work/eat/kitchen_data.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _StationClient extends ApiClient {
  final seen = <String?>[];
  http.Response capture(Map<String, String>? headers) {
    seen.add(headers?['x-azaman-business']);
    return http.Response(
      '{"success":true,"floor":{},"table":{},"data":{},"board":{"allOrders":[]}}',
      200,
    );
  }

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async => capture(headers);
  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async => capture(headers);
  @override
  Future<http.Response> patch(
    String endpoint, {
    Map<String, dynamic>? body,
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async => capture(headers);
}

class _WorkplaceClient extends _StationClient {
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async => http.Response(
    '{"business":{"id":"east","businessName":"East","category":"RETAIL"},"access":{"isOwner":false,"permissions":["retail.manage"]}}',
    200,
  );
}

void main() {
  test(
    'permissions returned for another workplace never open its tools',
    () async {
      final scope = ProviderContainer(
        overrides: [
          businessServiceProvider.overrideWithValue(
            BusinessService(apiClient: _WorkplaceClient()),
          ),
        ],
      );
      addTearDown(scope.dispose);
      scope.read(activeWorkplaceProvider.notifier).state = 'west';
      await expectLater(
        scope.read(staffAccessProvider.future),
        throwsFormatException,
      );
      scope.read(activeWorkplaceProvider.notifier).state = 'east';
      expect(
        (await scope.read(staffAccessProvider.future))?.canCountStock,
        isTrue,
      );
    },
  );

  test(
    'changing workplace scopes the floor, kitchen and room reads and actions',
    () async {
      final api = _StationClient();
      final scope = ProviderContainer(
        overrides: [apiClientProvider.overrideWithValue(api)],
      );
      addTearDown(scope.dispose);
      for (final location in ['east', 'west']) {
        scope.read(activeWorkplaceProvider.notifier).state = location;
        final floor = scope.read(floorServiceProvider);
        final kitchen = scope.read(kitchenServiceProvider);
        final rooms = scope.read(hotelStaffServiceProvider);
        await floor.floor();
        await floor.serve('tab');
        await kitchen.board();
        await kitchen.setStatus('ticket', 'READY');
        await kitchen.serve('ticket');
        await rooms.myRooms();
        await rooms.take('room');
        await rooms.checkOut('stay');
        expect(api.seen, List.filled(9, location));
        api.seen.clear();
      }
    },
  );
}
