// The vehicles of a transport business: what needs somebody first, one
// question at a time, an outdated save refused, and a vehicle taken off the
// road that cancels nothing by itself.

import 'dart:convert';

import 'package:azaman/business_ride/fleet_screen.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/services/api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/secure_storage_stub.dart';

typedef Json = Map<String, dynamic>;

Json _vehicle(
  String id,
  String model, {
  int seats = 7,
  bool onRoad = true,
  List<Json> attention = const [],
}) => {
  'id': id,
  'type': 'MPV',
  'make': 'Toyota',
  'model': model,
  'licensePlate': 'GT 4821-22',
  'capacity': seats,
  'isActive': onRoad,
  'driverName': 'Kelvin',
  'imageUrls': <String>[],
  'updatedAt': '2026-12-25T10:00:00.000Z',
  'attention': attention,
};

/// Answers as routes/businessOSRideRoutes.js does.
class _Server {
  _Server({this.rights = const ['*'], this.owner = true});

  final bool owner;
  final List<String> rights;
  final said = <(String, String, Json)>[];
  bool mapDecides = false;
  Json? savedLayout;
  bool omitConfirmation = false;
  String? replacement = 't3';
  int missed = 0;
  bool wrongVehicle = false;
  (int, String, String)? refuse;
  List<Json> trips = [
    {
      'id': 't1',
      'origin': 'Accra',
      'destination': 'Ho',
      'departureAt': '2027-01-04T06:30:00.000Z',
      'seatsSold': 3,
      'seatsReserved': 1,
    },
  ];
  final fleet = <String, Json>{
    'v1': _vehicle(
      'v1',
      'Voxy',
      attention: [
        {
          'kind': 'PAPER_ENDING',
          'text': 'Insurance ends in 6 days',
          'paperId': 'p1',
        },
      ],
    ),
    'v2': _vehicle('v2', 'HiAce', seats: 14),
    'v3': _vehicle('v3', 'Corolla', seats: 3),
  };

  late final client = ApiClient(client: MockClient(_answer));

  static http.Response _json(int status, Json body) => http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: {'content-type': 'application/json'},
  );

  Future<http.Response> _answer(http.Request r) async {
    final path = r.url.path;
    if (path.endsWith('/business/me')) {
      return _json(200, {
        'business': {'businessName': 'Volta Coaches', 'category': 'LOGISTICS'},
        'access': {'isOwner': owner, 'permissions': rights},
      });
    }
    final under = path.split('/transit').last;
    if (r.method == 'GET') {
      if (under == '/fleet') {
        return _json(200, {'success': true, 'fleet': fleet.values.toList()});
      }
      final v = fleet[under.split('/').last]!;
      return _json(200, {
        'success': true,
        'vehicle': v,
        'seats': {
          'total': v['capacity'],
          'decidedByMap': mapDecides,
          'map': savedLayout,
        },
        'comingTrips': trips,
        'repairs': <Json>[],
        'papers': [
          {
            'id': 'p1',
            'kind': 'INSURANCE',
            'name': 'Insurance',
            'endsOn': '2026-12-31',
            'state': 'SOON',
          },
        ],
        'attention': v['attention'],
      });
    }
    final body = r.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(r.body) as Json;
    said.add((r.method, under, body));
    if (refuse case final no?) {
      refuse = null;
      return _json(no.$1, {'success': false, 'code': no.$2, 'message': no.$3});
    }
    if (under == '/fleet') {
      fleet['new'] = {..._vehicle('new', 'x'), ...body};
      return _json(201, {'success': true, 'vehicle': fleet['new']});
    }
    if (under.endsWith('/status')) {
      final id = under.split('/').reversed.elementAt(1);
      final on = body['status'] == 'ACTIVE';
      fleet[id] = {...fleet[id]!, 'isActive': on};
      return _json(200, {
        'success': true,
        'vehicle': fleet[wrongVehicle ? 'v2' : id],
        'comingTrips': on ? <Json>[] : trips,
        'emptyTrips': 0,
      });
    }
    if (under == '/irops/reassign') {
      return _json(200, {
        'success': true,
        'newTripId': replacement,
        'seatChanges': <Json>[],
        'passengersTold': 4 - missed,
        'passengersNotReached': missed,
      });
    }
    if (under.endsWith('/seat-map') && r.method == 'PUT') {
      savedLayout = {
        ...body,
        'vehicleId': under.split('/')[2],
        'updatedAt': mapDecides
            ? '2026-12-28T10:00:01.000Z'
            : '2026-12-28T10:00:00.000Z',
      }..remove('expectedUpdatedAt');
      mapDecides = true;
      return _json(200, {
        'success': true,
        if (!omitConfirmation) 'seatMap': savedLayout,
      });
    }
    if (under.endsWith('/cancel')) {
      return _json(200, {
        'success': true,
        'message': 'Trip cancelled. Give back cash for 1 ticket, GH₵ 60.00.',
      });
    }
    if (under.startsWith('/vehicles/') && r.method == 'PATCH') {
      final id = under.split('/')[2];
      fleet[id] = {...fleet[id]!, ...body}..remove('expectedUpdatedAt');
      return _json(200, {'success': true, 'vehicle': fleet[id]});
    }
    return _json(200, {'success': true});
  }
}

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(_key(key).last);
  await tester.pump();
  await tester.tap(_key(key).last);
  await _settle(tester);
}

Future<void> _type(WidgetTester tester, String key, String text) async {
  await tester.enterText(_key(key), text);
  await tester.pump();
}

class _Manager extends AuthProvider {
  @override
  User? user = User.fromJson({
    'id': '55',
    'username': 'Manager',
    'role': 'USER',
  });
  void signOutOfFleet() {
    user = null;
    notifyListeners();
  }
}

Future<void> _pump(
  WidgetTester tester,
  _Server server, {
  _Manager? manager,
  double text = 1,
  Size size = const Size(390, 844),
}) async {
  stubSecureStorage(token: 'signed-in');
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(server.client),
        if (manager != null) authProvider.overrideWith((_) => manager),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: const FleetScreen(businessId: 'b1'),
      ),
    ),
  );
  await _settle(tester);
}

void main() {
  Future<void> review(WidgetTester tester) async {
    final button = find.text('Review layout');
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    await _settle(tester);
  }

  testWidgets(
    'a manager reviews the first seat grid and reopens the saved layout',
    (tester) async {
      final server = _Server();
      await _pump(tester, server);
      await _tap(tester, 'vehicle-v1');
      await _tap(tester, 'vehicle-seat-layout');
      await _tap(tester, 'seat-1A');
      await _tap(tester, 'seat-1A');
      await review(tester);
      expect(find.textContaining('Seats removed: 1A'), findsOneWidget);
      expect(server.said, isEmpty);
      await _tap(tester, 'seat-confirm');
      expect(server.said.single.$1, 'PUT');
      expect(server.said.single.$2, '/vehicles/v1/seat-map');
      expect(server.said.single.$3, containsPair('expectedUpdatedAt', null));
      expect((server.said.single.$3['layout'] as List).first['type'], 'NONE');
      await _tap(tester, 'vehicle-seat-layout');
      await _tap(tester, 'seat-1A');
      await review(tester);
      await _tap(tester, 'seat-confirm');
      expect(
        server.said.last.$3['expectedUpdatedAt'],
        '2026-12-28T10:00:00.000Z',
      );
    },
  );

  testWidgets('the seat sheet cannot save after the manager signs out', (
    tester,
  ) async {
    final manager = _Manager();
    final server = _Server();
    await _pump(tester, server, manager: manager);
    await _tap(tester, 'vehicle-v1');
    await _tap(tester, 'vehicle-seat-layout');
    await _tap(tester, 'seat-1A');
    await review(tester);
    manager.signOutOfFleet();
    await tester.pump();
    await _tap(tester, 'seat-confirm');
    expect(server.said, isEmpty);
    expect(find.text('Review layout'), findsNothing);
    expect(find.text('Seat layout saved.'), findsNothing);
  });

  testWidgets('an unconfirmed write never claims a saved layout', (
    tester,
  ) async {
    final server = _Server()..omitConfirmation = true;
    await _pump(tester, server);
    await _tap(tester, 'vehicle-v1');
    await _tap(tester, 'vehicle-seat-layout');
    await review(tester);
    await _tap(tester, 'seat-confirm');
    expect(find.text('Seat layout saved.'), findsNothing);
    expect(find.text('Return to vehicle'), findsOneWidget);
  });

  testWidgets('another editor wins. The stale draft cannot be sent twice', (
    tester,
  ) async {
    final server = _Server()
      ..refuse = (409, 'SEAT_MAP_CHANGED', 'Seat layout changed.');
    await _pump(tester, server);
    await _tap(tester, 'vehicle-v1');
    await _tap(tester, 'vehicle-seat-layout');
    await review(tester);
    await _tap(tester, 'seat-confirm');
    expect(find.text('Return to vehicle'), findsOneWidget);
    expect(find.text('Review layout'), findsNothing);
    expect(server.said, hasLength(1));
  });

  testWidgets('a narrow phone can undo a change at large text', (tester) async {
    final server = _Server();
    await _pump(tester, server, size: const Size(320, 640), text: 2);
    await _tap(tester, 'vehicle-v1');
    await _tap(tester, 'vehicle-seat-layout');
    await _tap(tester, 'seat-1A');
    await tester.ensureVisible(find.text('Undo', skipOffstage: false));
    await tester.pump();
    await tester.tap(find.text('Undo'));
    await _settle(tester);
    await review(tester);
    expect(find.text('Review seat changes'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(server.said, isEmpty);
  });

  testWidgets('view-only staff never receive the edit action', (tester) async {
    final server = _Server(owner: false, rights: ['transit.fleet.view']);
    await _pump(tester, server);
    await _tap(tester, 'vehicle-v1');
    expect(_key('vehicle-seat-layout'), findsNothing);
    expect(server.said, isEmpty);
  });

  testWidgets('what needs somebody stands first, in the server’s words', (
    tester,
  ) async {
    await _pump(tester, _Server());
    expect(find.text('Insurance ends in 6 days'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Toyota Voxy')).dy,
      lessThan(tester.getTopLeft(find.text('Toyota Corolla')).dy),
    );
    expect(find.text('GT 4821-22 · 14 seats'), findsOneWidget);
  });

  testWidgets('adding asks four things and saves once', (tester) async {
    final server = _Server();
    await _pump(tester, server);
    await _tap(tester, 'vehicle-add');
    await _tap(tester, 'vehicle-kind-MINIBUS');
    await _tap(tester, 'vehicle-next');
    await _type(tester, 'vehicle-make', 'Hyundai');
    await _type(tester, 'vehicle-model', 'H-1');
    await _tap(tester, 'vehicle-next');
    await _type(tester, 'vehicle-plate', 'GR 77-25');
    await _tap(tester, 'vehicle-next');
    expect(server.said, isEmpty);
    await _type(tester, 'vehicle-seats', '9');
    await _tap(tester, 'vehicle-next');
    expect(server.said.single.$3, {
      'type': 'MINIBUS',
      'make': 'Hyundai',
      'model': 'H-1',
      'licensePlate': 'GR 77-25',
      'capacity': 9,
    });
  });

  testWidgets('a plate already in use brings the plate question back', (
    tester,
  ) async {
    final server = _Server()
      ..refuse = (409, 'PLATE_TAKEN', 'You already have a vehicle with it.');
    await _pump(tester, server);
    await _tap(tester, 'vehicle-add');
    await _tap(tester, 'vehicle-kind-CAR');
    await _tap(tester, 'vehicle-next');
    await _type(tester, 'vehicle-make', 'Kia');
    await _tap(tester, 'vehicle-next');
    await _type(tester, 'vehicle-plate', 'GT 1-20');
    await _tap(tester, 'vehicle-next');
    await _type(tester, 'vehicle-seats', '4');
    await _tap(tester, 'vehicle-next');
    expect(find.text('What is the number plate?'), findsOneWidget);
    expect(find.text('You already have a vehicle with it.'), findsOneWidget);
    expect(_key('vehicle-add').hitTestable(), findsNothing);
  });

  testWidgets('a correction sends one thing and the mark that was read', (
    tester,
  ) async {
    final server = _Server();
    await _pump(tester, server);
    await _tap(tester, 'vehicle-v1');
    await _tap(tester, 'vehicle-details');
    await _tap(tester, 'vehicle-seats-row');
    await _type(tester, 'vehicle-seats', '6');
    await _tap(tester, 'vehicle-next');
    expect(server.said.single.$2, '/vehicles/v1');
    expect(server.said.single.$3, {
      'capacity': 6,
      'expectedUpdatedAt': '2026-12-25T10:00:00.000Z',
    });
  });

  testWidgets('drawn seats are counted, not typed', (tester) async {
    final server = _Server()..mapDecides = true;
    await _pump(tester, server);
    await _tap(tester, 'vehicle-v1');
    await _tap(tester, 'vehicle-details');
    await _tap(tester, 'vehicle-seats-row');
    expect(find.text('How many passengers does it carry?'), findsNothing);
  });

  testWidgets('off the road: each trip with passengers is moved or cancelled', (
    tester,
  ) async {
    final server = _Server();
    server.trips = [
      server.trips.single,
      {...server.trips.single, 'id': 't2', 'destination': 'Keta'},
    ];
    await _pump(tester, server);
    await _tap(tester, 'vehicle-v1');
    await _tap(tester, 'vehicle-off');
    expect(server.said, isEmpty);
    await _tap(tester, 'off-do');
    expect(find.text('2 trips have passengers'), findsOneWidget);
    // Four passengers do not fit the Corolla.
    await _tap(tester, 'off-move-t1');
    expect(_key('off-to-v3'), findsNothing);
    await _tap(tester, 'off-to-v2');
    expect(server.said.last.$2, '/irops/reassign');
    expect(server.said.last.$3['targetVehicleId'], 'v2');
    expect(find.text('1 trip has passengers'), findsOneWidget);
    await _tap(tester, 'off-cancel-t2');
    expect(server.said, hasLength(2));
    await tester.tap(find.text('Cancel the trip'));
    await _settle(tester);
    expect(server.said.last.$2, '/trips/t2/cancel');
    expect(find.textContaining('Give back cash for 1 ticket'), findsOneWidget);
    expect(_key('vehicle-back'), findsOneWidget);
  });

  for (final invalid in <String?>[null, 't1']) {
    testWidgets('an unconfirmed replacement ($invalid) keeps the trip open', (
      tester,
    ) async {
      final server = _Server()..replacement = invalid;
      await _pump(tester, server);
      await _tap(tester, 'vehicle-v1');
      await _tap(tester, 'vehicle-off');
      await _tap(tester, 'off-do');
      await _tap(tester, 'off-move-t1');
      await _tap(tester, 'off-to-v2');
      expect(_key('off-error'), findsOneWidget);
      expect(_key('off-to-v2'), findsOneWidget);
      expect(find.textContaining('passengers were told'), findsNothing);
    });
  }

  testWidgets('a different vehicle cannot confirm a status change', (
    tester,
  ) async {
    final server = _Server()..wrongVehicle = true;
    await _pump(tester, server);
    await _tap(tester, 'vehicle-v1');
    await _tap(tester, 'vehicle-off');
    await _tap(tester, 'off-do');
    expect(_key('off-error'), findsOneWidget);
    expect(_key('off-move-t1'), findsNothing);
  });

  testWidgets('the fleet manager sees who could not be reached', (
    tester,
  ) async {
    final server = _Server()..missed = 1;
    await _pump(tester, server);
    await _tap(tester, 'vehicle-v1');
    await _tap(tester, 'vehicle-off');
    await _tap(tester, 'off-do');
    await _tap(tester, 'off-move-t1');
    await _tap(tester, 'off-to-v2');
    expect(
      find.textContaining('3 passengers were told. 1 could not be reached'),
      findsOneWidget,
    );
  });

  testWidgets('fleet access alone cannot move or cancel trips', (tester) async {
    final server = _Server(
      owner: false,
      rights: ['transit.fleet.view', 'transit.fleet.manage'],
    );
    await _pump(tester, server);
    await _tap(tester, 'vehicle-v1');
    await _tap(tester, 'vehicle-off');
    await _tap(tester, 'off-do');
    expect(find.textContaining('Somebody who plans the trips'), findsOneWidget);
    expect(_key('off-move-t1'), findsNothing);
    expect(_key('off-cancel-t1'), findsNothing);
    expect(server.said, hasLength(1));
  });

  testWidgets('a refused move leaves the trip on the list', (tester) async {
    final server = _Server();
    await _pump(tester, server);
    await _tap(tester, 'vehicle-v1');
    await _tap(tester, 'vehicle-off');
    await _tap(tester, 'off-do');
    await _tap(tester, 'off-move-t1');
    server.refuse = (409, 'VEHICLE_BUSY', 'It is on another trip then.');
    await _tap(tester, 'off-to-v2');
    expect(find.text('It is on another trip then.'), findsOneWidget);
    expect(find.textContaining('The passengers were told'), findsNothing);
  });

  testWidgets('somebody who may only look finds nothing to change', (
    tester,
  ) async {
    await _pump(tester, _Server(owner: false, rights: ['transit.fleet.view']));
    expect(_key('vehicle-add'), findsNothing);
    await _tap(tester, 'vehicle-v1');
    for (final key in ['vehicle-off', 'vehicle-repair']) {
      expect(_key(key), findsNothing, reason: key);
    }
    await _tap(tester, 'vehicle-details');
    expect(_key('paper-add'), findsNothing);
    expect(_key('vehicle-picture'), findsNothing);
  });

  testWidgets('large words fit on a small phone', (tester) async {
    await _pump(tester, _Server(), text: 2, size: const Size(320, 640));
    await _tap(tester, 'vehicle-v1');
    await _tap(tester, 'vehicle-details');
    await _tap(tester, 'vehicle-off');
    await _tap(tester, 'off-do');
    expect(tester.takeException(), isNull);
  });
}
