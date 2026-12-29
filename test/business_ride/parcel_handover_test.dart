import 'package:azaman/business_ride/parcel_data.dart';
import 'package:azaman/business_ride/parcels_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';
import '../support/ride_business_server.dart';

const _desk = ParcelScreen(businessId: 'b1', parcelId: '1');
const _next = '2027-01-04T07:04:00.123Z';

class _Desk extends RideServer {
  _Desk() {
    parcels = [
      rideParcel('1', status: 'IN_TRANSIT', next: const ['DELIVERED']),
    ];
  }

  int reads = 0;
  bool offline = false;
  late Answer Function(Json) write;

  @override
  Answer read(String path, Map<String, String> query) {
    if (path == '/transit/cargo/1') {
      reads++;
      if (offline) return (503, {'success': false});
    }
    return super.read(path, query);
  }

  @override
  Answer act(String method, String path, Json body) {
    if (path == '/transit/cargo/move' ||
        path == '/transit/cargo/1/code' ||
        path == '/transit/cargo/1/handover' ||
        path == '/transit/cargo/1/status') {
      return write(body);
    }
    return super.act(method, path, body);
  }

  Json delivered({bool byAnother = false, String method = 'CODE'}) => {
    ...rideParcel('1', status: 'DELIVERED', next: const []),
    'updatedAt': _next,
    'handoverReview': {
      'method': method,
      'state': 'PENDING',
      'deliveryId': 'event1',
      'version': 'event1',
      'independent': byAnother,
    },
  };
}

Future<void> _sendCode(WidgetTester tester, _Desk server) async {
  await showRide(tester, server, _desk);
  await tapKey(tester, 'parcel-hand');
  await typeIn(tester, 'hand-code', '082915');
  await tapKey(tester, 'hand-over');
}

void main() {
  for (final field in [
    'id',
    'businessProfileId',
    'transitTripId',
    'status',
    'updatedAt',
    'codeBlocked',
    'handoverCode',
  ]) {
    testWidgets('a code receipt with mismatched $field exposes no code', (
      tester,
    ) async {
      final server = _Desk();
      server.write = (_) {
        final saved = {...server.parcels.single, 'updatedAt': _next};
        // A fresh read that otherwise agrees with the response cannot turn
        // an invalid one-time code reply into a valid receipt.
        server.parcels = [saved];
        return RideServer.yes({
          'changed': true,
          'parcel': {
            ...saved,
            if (field != 'handoverCode')
              field: field == 'codeBlocked' ? true : 'other',
          },
          'handoverCode': field == 'handoverCode' ? '01234' : '012345',
        });
      };
      await showRide(tester, server, _desk);
      await tapKey(tester, 'parcel-new-code');
      expect(server.last.body['expectedTripId'], 't1');
      expect(find.text('012345'), findsNothing);
      expect(find.text('01234'), findsNothing);
      expect(server.said, hasLength(1));
      expect(server.reads, 2);
    });
  }

  testWidgets('a lost renewal retires the old code even if the read is stale', (
    tester,
  ) async {
    final server = _Desk();
    server.write = (_) {
      server.parcels.single['updatedAt'] = _next;
      return RideServer.yes({
        'changed': true,
        'parcel': server.parcels.single,
        'handoverCode': '001234',
      });
    };
    await showRide(tester, server, _desk);
    await tapKey(tester, 'parcel-new-code');
    expect(find.text('001234'), findsOneWidget);
    server.write = (_) => (503, {'success': false});
    await tapKey(tester, 'parcel-new-code');
    expect(server.last.body['expectedUpdatedAt'], _next);
    expect(find.text('001234'), findsNothing);
    expect(server.said, hasLength(2));
  });

  for (final problem in [
    'PARCEL_CHANGED',
    'TRIP_CHANGED',
    'partial',
    'duplicate',
    'rescheduled',
  ]) {
    testWidgets(
      'an unconfirmed batch ($problem) requires a new list before another move',
      (tester) async {
        final server = _Desk()
          ..parcels = [
            rideParcel('1', needsTrip: true),
            rideParcel('2', needsTrip: true),
          ]
          ..trips = [rideTrip('t2')];
        server.write = (_) {
          if (problem.endsWith('_CHANGED')) {
            return (
              409,
              {'success': false, 'message': 'Check again.', 'code': problem},
            );
          }
          final trip = server.trips.single;
          final rows = [
            for (final parcel in server.parcels)
              {
                ...parcel,
                'transitTripId': 't2',
                'transitTrip': trip,
                'updatedAt': _next,
              },
          ];
          return RideServer.yes({
            'trip': {
              ...trip,
              if (problem == 'rescheduled') 'departureAt': _next,
            },
            'moved': 2,
            'parcels': [
              rows.first,
              if (problem != 'partial')
                problem == 'duplicate' ? rows.first : rows.last,
            ],
          });
        };
        await showRide(tester, server, const ParcelsScreen(businessId: 'b1'));
        await tapKey(tester, 'parcels-stranded');
        await tapKey(tester, 'onto-t2');
        await tapKey(tester, 'parcels-move');
        expect(byKey('move-error'), findsOneWidget);
        expect(byKey('parcels-move'), findsNothing);
        expect(server.said, hasLength(1));
        expect(server.last.body['expectedParcels'], hasLength(2));
      },
    );
  }

  testWidgets('a failed response only allows checking status, never replay', (
    tester,
  ) async {
    final server = _Desk();
    server.write = (_) {
      server.offline = true;
      server.parcels = [server.delivered()];
      return (503, {'success': false});
    };
    await _sendCode(tester, server);
    expect(find.textContaining('Result unknown'), findsOneWidget);
    expect(byKey('hand-over'), findsNothing);
    expect(byKey('hand-without'), findsNothing);
    expect(find.text('082915'), findsNothing);
    server.offline = false;
    await tapKey(tester, 'hand-check');
    expect(
      find.textContaining('Your handover is already recorded'),
      findsOneWidget,
    );
    expect(find.textContaining('Collection code accepted'), findsOneWidget);
    expect(server.said, hasLength(1));
    expect(server.last.body, {
      'code': '082915',
      'expectedTripId': 't1',
      'expectedUpdatedAt': '2027-01-04T07:00:00.000Z',
    });
    await tapKey(tester, 'hand-back');
    expect(byKey('parcel-hand'), findsNothing);
    expect(byKey('parcel-review'), findsNothing);
  });

  testWidgets('a competing photo record cannot be mistaken for our code', (
    tester,
  ) async {
    final server = _Desk();
    server.write = (_) {
      server.parcels = [
        server.delivered(byAnother: true, method: 'PROOF_LINK'),
      ];
      return (409, {'success': false, 'code': 'PARCEL_CHANGED'});
    };
    await _sendCode(tester, server);
    expect(find.textContaining('Another team member recorded'), findsOneWidget);
    expect(find.textContaining('contents are not verified'), findsOneWidget);
    expect(find.text('Handed over to Kwame.'), findsNothing);
    expect(byKey('hand-code'), findsNothing);
    expect(byKey('hand-without'), findsNothing);
    expect(server.said, hasLength(1));
  });

  testWidgets(
    'a wrong code refreshes the revision and shows remaining attempts',
    (tester) async {
      final server = _Desk();
      server.write = (_) {
        server.parcels.single['updatedAt'] = _next;
        return (409, {'success': false, 'code': 'CODE_WRONG', 'triesLeft': 1});
      };
      await _sendCode(tester, server);
      expect(find.text('One try left.'), findsOneWidget);
      expect(find.text('082915'), findsNothing);
      server.write = (_) {
        server.parcels.single['codeBlocked'] = true;
        return (409, {'success': false, 'code': 'CODE_WRONG', 'triesLeft': 0});
      };
      await typeIn(tester, 'hand-code', '111111');
      await tapKey(tester, 'hand-over');
      expect(server.last.body['expectedUpdatedAt'], _next);
      expect(server.said, hasLength(2));
      expect(find.textContaining('Too many wrong codes.'), findsOneWidget);
      expect(byKey('hand-code'), findsNothing);
      expect(byKey('hand-over'), findsNothing);
    },
  );

  testWidgets('a rebooked trip requires a new review even after a wrong code', (
    tester,
  ) async {
    final server = _Desk();
    server.write = (_) {
      server.parcels.single.addAll({
        'updatedAt': _next,
        'transitTripId': 't2',
        'transitTrip': {'id': 't2'},
      });
      return (409, {'success': false, 'code': 'CODE_WRONG', 'triesLeft': 3});
    };
    await _sendCode(tester, server);
    expect(find.textContaining('The trip or receiver changed'), findsOneWidget);
    expect(byKey('hand-code'), findsNothing);
    expect(byKey('hand-without'), findsNothing);
  });

  testWidgets(
    'matching replay is called already recorded, never a new handover',
    (tester) async {
      final server = _Desk();
      server.write = (_) {
        server.parcels = [server.delivered()];
        return RideServer.yes({
          'changed': false,
          'parcel': server.parcels.single,
        });
      };
      await _sendCode(tester, server);
      expect(find.text('This handover was already recorded.'), findsOneWidget);
      expect(find.text('Handed over to Kwame.'), findsNothing);
      expect(byKey('parcel-hand'), findsNothing);
    },
  );

  testWidgets(
    'a revoked handover closes access without re-reading private details',
    (tester) async {
      final server = _Desk();
      server.write = (_) =>
          (403, {'code': 'CARGO_ACCESS_CHANGED', 'success': false});
      await _sendCode(tester, server);
      expect(find.textContaining('Access changed'), findsOneWidget);
      expect(byKey('hand-code'), findsNothing);
      expect(byKey('hand-without'), findsNothing);
      expect(server.reads, 1);
      expect(server.said, hasLength(1));
    },
  );

  testWidgets('no change is offered without a dated trip revision', (
    tester,
  ) async {
    final server = _Desk();
    server.parcels.single.remove('updatedAt');
    await showRide(tester, server, _desk);
    expect(byKey('parcel-hand'), findsNothing);
    expect(server.said, isEmpty);
  });

  testWidgets('a mismatched receipt cannot confirm manual delivery', (
    tester,
  ) async {
    final server = _Desk();
    server.write = (_) => RideServer.yes({
      'changed': true,
      'parcel': {...server.delivered(), 'businessProfileId': 'b2'},
    });
    await showRide(tester, server, _desk);
    await tapKey(tester, 'parcel-hand');
    await tapKey(tester, 'hand-without');
    await tapKey(tester, 'without-yes');
    expect(find.textContaining('Handover not confirmed'), findsOneWidget);
    expect(find.text('Handed over to Kwame.'), findsNothing);
    expect(server.said, hasLength(1));
    expect(server.last.body['expectedTripId'], 't1');
    expect(server.last.body['status'], 'DELIVERED');
    expect(server.last.body.containsKey('code'), isFalse);
  });

  test('invalid or contradictory trip fields never enable delivery', () {
    final valid = rideParcel('1', status: 'LOST', next: const ['DELIVERED']);
    expect(Parcel.fromJson(valid).canHandOver, isTrue);
    for (final bad in <Json>[
      {'transitTripId': null},
      {
        'transitTrip': {'id': 'wrong'},
      },
      {'updatedAt': '2027-01-04'},
      {'updatedAt': '2027-02-30T07:00:00.000Z'},
      {'businessProfileId': null},
      {'status': 'LOADED'},
      {'needsTrip': true},
    ]) {
      expect(Parcel.fromJson({...valid, ...bad}).canHandOver, isFalse);
    }
  });
}
