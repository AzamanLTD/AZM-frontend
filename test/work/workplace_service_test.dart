import 'package:azaman/services/business_service.dart';
import 'package:azaman/work/work_session.dart';
import 'package:azaman/services/marketplace_booking_service.dart';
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

class _DeskClient extends _StationClient {
  bool missing = false;
  @override
  http.Response capture(Map<String, String>? headers) {
    seen.add(headers?['x-azaman-business']);
    return http.Response(
      missing
          ? '{"success":true}'
          : '{"success":true,"policy":{"allowIdCheck":false}}',
      200,
    );
  }

  @override
  Future<http.Response> put(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async => capture(headers);
}

class _WrongJob extends _StationClient {
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    const employee =
        '{"id":"e1","businessProfileId":"wrong","status":"ACTIVE"}';
    return http.Response(
      '{"success":true,"employee":$employee,"dashboard":{"employee":$employee}}',
      200,
    );
  }
}

class _AccessClient extends _StationClient {
  _AccessClient(
    this.status, {
    this.category = 'RETAIL',
    this.permission = 'retail.manage',
  });
  final String category;
  final String permission;
  final int status;
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    seen.add(headers?['x-azaman-business']);
    return http.Response(
      '{"business":{"id":"east","businessName":"East","category":"$category"},"access":{"isOwner":false,"permissions":["$permission"]}}',
      status,
    );
  }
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
    'live Work leaves unsupported totals and handovers unknown without probing demo routes',
    () async {
      final client = _StationClient();
      final scope = ProviderContainer(
        overrides: [apiClientProvider.overrideWithValue(client)],
      );
      addTearDown(scope.dispose);
      expect((await scope.read(workOpenItemsProvider.future)).known, isFalse);
      expect((await scope.read(workTodayProvider.future)).metrics, isEmpty);
      expect(client.seen, isEmpty);
    },
  );

  test(
    'a mismatched employer cannot supply staff identity or dashboard data',
    () async {
      final scope = ProviderContainer(
        overrides: [apiClientProvider.overrideWithValue(_WrongJob())],
      );
      addTearDown(scope.dispose);
      scope.read(activeWorkplaceProvider.notifier).state = 'chosen';
      expect(await scope.read(myEmployeeProvider.future), isNull);
      await expectLater(
        scope.read(workerDashboardProvider.future),
        throwsFormatException,
      );
    },
  );

  test(
    'hotel and operator scans, search and policy stay with the opened desk',
    () async {
      final client = _DeskClient();
      final desk = MarketplaceBookingService(
        apiClient: client,
        workplaceId: 'desk-2',
      );
      await desk.verifyCheckInToken('stay-token');
      await desk.directCheckIn('stay');
      await desk.searchByAzamanId('member');
      await desk.boardTransit('trip-token');
      await desk.boardByIdCheck('trip', 'member');
      expect(await desk.transitBoardingAllowsIdCheck(), isFalse);
      expect(await desk.setTransitBoardingAllowsIdCheck(false), isFalse);
      expect(client.seen, List.filled(7, 'desk-2'));
      client.missing = true;
      await expectLater(
        desk.transitBoardingAllowsIdCheck(),
        throwsA(isA<MarketplaceBookingException>()),
      );
      await expectLater(
        desk.setTransitBoardingAllowsIdCheck(true),
        throwsA(isA<MarketplaceBookingException>()),
      );
    },
  );

  for (final (vertical, category, permission) in [
    ('Eat', 'FOOD_BEVERAGE', 'restaurant.floor.serve'),
    ('Shop', 'RETAIL', 'retail.manage'),
    ('Stay', 'HOSPITALITY', 'hotel.housekeeping.manage'),
    ('Ride', 'LOGISTICS', 'transit.manifests.manage'),
    ('Fuel', 'FUEL', 'fuel.board.manage'),
  ]) {
    test(
      '$vertical uses the displayed job before a manual selection',
      () async {
        final client = _AccessClient(
          200,
          category: category,
          permission: permission,
        );
        final scope = ProviderContainer(
          overrides: [
            apiClientProvider.overrideWithValue(client),
            businessServiceProvider.overrideWithValue(
              BusinessService(apiClient: client),
            ),
            myWorkplacesProvider.overrideWith(
              (ref) async => [
                Workplace(
                  id: 'east',
                  businessName: 'East',
                  vertical: vertical,
                  roleLabel: 'Staff',
                ),
                Workplace(
                  id: 'west',
                  businessName: 'West',
                  vertical: vertical,
                  roleLabel: 'Manager',
                ),
              ],
            ),
          ],
        );
        addTearDown(scope.dispose);
        final access = (await scope.read(staffAccessProvider.future))!;
        expect(access.business.id, 'east');
        expect(access.business.category, category);
        expect(access.can(permission), isTrue);
        expect(access.can('settings.manage'), isFalse);
        expect(scope.read(workBusinessIdProvider), 'east');
        expect(client.seen, ['east']);
        scope.read(activeWorkplaceProvider.notifier).state = 'west';
        expect(scope.read(workBusinessIdProvider), 'west');
        await expectLater(
          scope.read(staffAccessProvider.future),
          throwsFormatException,
        );
        expect(client.seen.last, 'west');
      },
    );
  }

  test('a failed response cannot grant a role or claim ownership', () async {
    final svc = BusinessService(apiClient: _AccessClient(503));
    await expectLater(svc.getStaffAccess(), throwsFormatException);
    await expectLater(svc.getMyBusiness(), throwsFormatException);
    expect(
      await BusinessService(apiClient: _AccessClient(403)).getStaffAccess(),
      isNull,
    );
  });

  test(
    'owner product and report requests both identify the managed business',
    () async {
      final client = _StationClient();
      final svc = BusinessService(
        apiClient: client,
        catalogueWorkplace: 'owner',
      );
      await svc.getMyProducts();
      await svc.getBusinessStats();
      expect(client.seen, ['owner', 'owner']);
    },
  );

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
        await kitchen.setStatus(
          KitchenTicket.fromJson({'id': 'ticket', 'status': 'PREPARING'}),
          'READY',
        );
        await kitchen.serve(
          KitchenTicket.fromJson({'id': 'ticket', 'status': 'READY'}),
        );
        await rooms.myRooms();
        await rooms.take('room');
        await rooms.checkOut('stay');
        expect(api.seen, List.filled(9, location));
        api.seen.clear();
      }
    },
  );
}
