// Parcels: taken in one question at a time with a code shown once, loaded,
// handed over by the code, returned or not found with a reason, moved to
// another trip; and what the sender and the receiver see.

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/notification_action_dispatcher.dart';
import 'package:azaman/business_ride/parcels_screen.dart';
import 'package:azaman/business_ride/parcel_data.dart' show MyParcel;
import 'package:azaman/business_ride/trip_data.dart' show Trip, rideNowProvider;
import 'package:azaman/screens/marketplace/my_parcels_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';
import '../support/ride_business_server.dart';

const _page = ParcelsScreen(businessId: 'b1');

const _reviewedTrip = {
  'expectedTripId': 't1',
  'expectedUpdatedAt': '2027-01-04T07:00:00.000Z',
};

const _request = <String, dynamic>{
  'id': 'pr1',
  'transitTripId': 't1',
  'origin': 'Accra',
  'destination': 'Ho',
  'departureAt': '2027-01-04T10:00:00.000Z',
  'senderName': 'Esi',
  'senderPhone': '0244000001',
  'receiverName': 'Kwame',
  'receiverPhone': '0244000002',
  'description': 'Tea cups',
  'size': 'SMALL',
  'weightKg': 4.5,
  'fragile': true,
  'status': 'REQUESTED',
};

class _PriceHistory extends RideServer {
  _PriceHistory({required super.rights}) : super(owner: false);

  @override
  Answer read(String path, Map<String, String> query) {
    final (status, result) = super.read(path, query);
    if (path == '/transit/cargo/1') {
      result['history'] = [
        {'step': 'ARRIVED', 'at': '2027-01-04T07:00:00.000Z'},
        {
          'step': 'PRICE_CHANGED',
          'note': 'Staff price correction',
          'at': '2027-01-04T08:00:00.000Z',
        },
      ];
    }
    return (status, result);
  }
}

class _WrongDesk extends RideServer {
  _WrongDesk(this.issue);
  final String issue;
  @override
  Answer act(String method, String path, Json body) {
    final (status, result) = super.act(method, path, body);
    if (issue == 'unavailable') {
      return (503, {'success': false, 'message': 'No response.'});
    }
    if (issue == 'code') result['handoverCode'] = 'XXXXXX';
    if (issue == 'missing') result.remove('parcel');
    if (issue == 'other desk') result['parcel']['businessProfileId'] = 'b2';
    if (issue == 'trip') result['parcel']['transitTripId'] = 't2';
    if (issue == 'price') result['parcel']['priceGhs'] = '0.01';
    if (issue == 'person') result['parcel']['receiverPhone'] = '0244000123';
    if (issue == 'version') {
      result['parcel']['updatedAt'] = _reviewedTrip['expectedUpdatedAt'];
    }
    if (issue == 'inactive') result['parcel']['needsTrip'] = true;
    return (status, result);
  }
}

class _PagedDesk extends RideServer {
  final queries = <Map<String, String>>[];
  bool refusePage = true;

  @override
  Answer read(String path, Map<String, String> query) {
    if (path != '/transit/parcel-requests') return super.read(path, query);
    queries.add(query);
    if (!query.containsKey('cursor')) {
      return RideServer.yes({
        'requests': [_request],
        'nextCursor': 'one+/=?',
      });
    }
    if (refusePage) return (200, {'success': true, 'requests': null});
    return RideServer.yes({
      'requests': [
        {..._request, 'id': 'pr2'},
        {..._request, 'id': 'pr3', 'transitTripId': 't2'},
      ],
    });
  }
}

class _ReviewDesk extends RideServer {
  _ReviewDesk({bool independent = true, this.mismatch = false}) {
    parcels = [
      {
        ...rideParcel('1', status: 'DELIVERED', next: const []),
        'handoverReview': {
          'method': 'WITHOUT_CODE',
          'deliveryId': 'd1',
          'version': 'd1',
          'state': 'PENDING',
          'independent': independent,
        },
      },
    ];
  }
  final bool mismatch;

  @override
  Answer act(String method, String path, Json body) {
    if (method != 'POST' || path != '/transit/cargo/1/review') {
      return super.act(method, path, body);
    }
    final review = {
      'method': 'WITHOUT_CODE',
      'deliveryId': mismatch ? 'other' : 'd1',
      'version': body['decision'] == 'CHECKED' ? 'final' : 'flag',
      'state': body['decision'],
      'independent': true,
    };
    if (!mismatch) parcels.single['handoverReview'] = review;
    return RideServer.yes({'changed': true, 'review': review});
  }
}

class _ConnectionDesk extends RideServer {
  _ConnectionDesk({this.mismatch = false, bool canManage = true})
    : super(owner: canManage, rights: const ['transit.cargo.view']) {
    parcels = [
      {
        ...rideParcel('1', status: 'IN_TRANSIT', next: const ['DELIVERED']),
        'transferArrivalId': 'arrival-1',
      },
    ];
    trips = [
      rideTrip('wrong'),
      {
        ...rideTrip('late', at: '2027-01-04T07:00:00.000Z'),
        'origin': 'Ho',
        'destination': 'Accra',
      },
      {
        ...rideTrip('closed', status: 'CANCELLED'),
        'origin': 'Ho',
        'destination': 'Accra',
      },
      {...rideTrip('next'), 'origin': 'Ho', 'destination': 'Accra'},
    ];
  }

  final bool mismatch;

  @override
  Answer act(String method, String path, Json body) {
    if (method != 'POST' || path != '/transit/cargo/1/transfer') {
      return super.act(method, path, body);
    }
    final parcel = {
      ...rideParcel('1'),
      'transitTripId': mismatch ? 'other' : 'next',
      'transitTrip': trips.last,
    };
    if (!mismatch) parcels = [parcel];
    return RideServer.yes({'parcel': parcel, 'changed': true});
  }
}

class _DeclineDesk extends RideServer {
  _DeclineDesk({this.mismatch = false}) {
    parcelRequests = [_request];
  }
  final bool mismatch;

  @override
  Answer act(String method, String path, Json body) {
    if (method != 'POST' || path != '/transit/parcel-requests/pr1/decline') {
      return super.act(method, path, body);
    }
    if (!mismatch) parcelRequests.clear();
    return RideServer.yes({
      'request': {
        ..._request,
        'status': 'DECLINED',
        'declineReason': mismatch ? 'SIZE' : body['reason'],
      },
    });
  }
}

class _LimitsDesk extends RideServer {
  Json values = {'maxWeightKg': null, 'maxSize': null, 'allowFragile': true};
  bool mismatch = true;
  @override
  Answer read(String path, Map<String, String> query) =>
      path == '/transit/parcel-limits'
      ? RideServer.yes({'parcelLimits': values})
      : super.read(path, query);

  @override
  Answer act(String method, String path, Json body) {
    if (path != '/transit/parcel-limits') return super.act(method, path, body);
    if (!mismatch) values = body;
    return RideServer.yes({'parcelLimits': values});
  }
}

void main() {
  testWidgets('only confirmed parcel limits close the editor', (tester) async {
    final server = _LimitsDesk();
    await showRide(tester, server, _page);
    await tapKey(tester, 'parcel-limits');
    await typeIn(tester, 'parcel-limit-kg', '5.5');
    await tapKey(tester, 'limit-size-Medium');
    await tapKey(tester, 'parcel-limits-save');
    expect(find.textContaining('Save not confirmed'), findsOneWidget);
    server.mismatch = false;
    await tapKey(tester, 'parcel-limits-save');
    expect(server.last.body, {
      'maxWeightKg': 5.5,
      'maxSize': 'MEDIUM',
      'allowFragile': true,
    });
    expect(byKey('parcel-limits-save'), findsNothing);
  });

  testWidgets('read-only staff never see operator settings', (tester) async {
    await showRide(
      tester,
      RideServer(owner: false, rights: const ['transit.cargo.view']),
      _page,
    );
    expect(byKey('parcel-limits'), findsNothing);
  });

  testWidgets(
    'decline needs a reason and confirmation and refreshes the queue',
    (tester) async {
      final server = _DeclineDesk();
      await showRide(tester, server, _page);
      await tapKey(tester, 'inspect-pr1');
      await tapKey(tester, 'parcel-decline');
      await tapKey(tester, 'parcel-confirm-decline');
      expect(server.said, isEmpty);
      await tapKey(tester, 'parcel-reason-CONTENTS');
      expect(server.said, isEmpty);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(server.said, isEmpty);
      await tapKey(tester, 'parcel-decline');
      await tapKey(tester, 'parcel-reason-CAPACITY');
      await tapKey(tester, 'parcel-confirm-decline');
      expect(server.said, hasLength(1));
      expect(server.last.path, '/transit/parcel-requests/pr1/decline');
      expect(server.last.body, {'reason': 'CAPACITY'});
      expect(byKey('inspect-pr1'), findsNothing);
      expect(byKey('parcel-add'), findsOneWidget);
      expect(find.text('482915'), findsNothing);
    },
  );

  testWidgets('a mismatched decline confirmation stays on inspection', (
    tester,
  ) async {
    final server = _DeclineDesk(mismatch: true);
    await showRide(tester, server, _page);
    await tapKey(tester, 'inspect-pr1');
    await tapKey(tester, 'parcel-decline');
    await tapKey(tester, 'parcel-reason-WEIGHT');
    await tapKey(tester, 'parcel-confirm-decline');
    expect(find.textContaining('Decline not confirmed'), findsOneWidget);
    expect(server.said, hasLength(1));
    expect(byKey('parcel-confirm-decline'), findsOneWidget);
  });

  testWidgets(
    'station pages keep trip scope and retry the same opaque cursor',
    (tester) async {
      final server = _PagedDesk();
      await showRide(
        tester,
        server,
        ParcelsScreen(businessId: 'b1', trip: Trip.fromJson(rideTrip('t1'))),
      );
      await tester.tap(find.text('Next requests'));
      await settle(tester);
      expect(byKey('inspect-pr1'), findsNothing);
      expect(find.text('Retry requests'), findsOneWidget);
      server.refusePage = false;
      await tester.tap(find.text('Retry requests'));
      await settle(tester);
      expect(server.queries.last, {'tripId': 't1', 'cursor': 'one+/=?'});
      expect(server.queries.last, server.queries[1]);
      expect(byKey('inspect-pr2'), findsOneWidget);
      expect(byKey('inspect-pr3'), findsNothing);
      expect(find.text('Next requests'), findsNothing);
      await tester.tap(find.text('Previous requests'));
      await settle(tester);
      expect(server.queries.last, {'tripId': 't1'});
      expect(byKey('inspect-pr1'), findsOneWidget);
      expect(byKey('inspect-pr2'), findsNothing);
    },
  );

  testWidgets('inspect a request before taking it in at the agreed price', (
    tester,
  ) async {
    final server = RideServer()
      ..parcelRequests = [
        _request,
        {..._request, 'status': 'CANCELLED', 'id': 'cancelled'},
      ];
    await showRide(tester, server, _page);
    expect(byKey('inspect-cancelled'), findsNothing);
    expect(find.text('0244000002'), findsNothing);
    expect(byKey('parcel-add'), findsOneWidget);
    await tapKey(tester, 'inspect-pr1');
    expect(find.text('For Kwame'), findsOneWidget);
    expect(find.text('0244000002'), findsOneWidget);
    expect(find.text('4.5'), findsOneWidget);
    expect(byKey('onto-t1'), findsNothing);
    await typeIn(tester, 'parcel-kilos', '5.25');
    await tapKey(tester, 'parcel-next');
    await typeIn(tester, 'parcel-price', '20');
    await tapKey(tester, 'parcel-next');
    expect(server.said, isEmpty);
    await tapKey(tester, 'parcel-agreed');
    await typeIn(tester, 'parcel-price', '25');
    await tapKey(tester, 'parcel-next');
    expect(server.said, isEmpty);
    await tapKey(tester, 'parcel-agreed');
    await tapKey(tester, 'parcel-next');
    expect(server.said, hasLength(1));
    expect(server.last.path, '/transit/cargo');
    expect(server.last.body, {
      'parcelRequestId': 'pr1',
      'transitTripId': 't1',
      'description': 'Tea cups',
      'weightKg': 5.25,
      'fragile': true,
      'senderName': 'Esi',
      'senderPhone': '0244000001',
      'receiverName': 'Kwame',
      'receiverPhone': '0244000002',
      'priceGhs': '25.00',
    });
    expect(find.text('482915'), findsOneWidget);
    server.parcelRequests.clear();
    await tapKey(tester, 'parcel-done');
    expect(byKey('inspect-pr1'), findsNothing);
  });

  for (final issue in [
    'unavailable',
    'code',
    'missing',
    'other desk',
    'trip',
    'price',
    'person',
    'inactive',
  ]) {
    testWidgets('intake with a $issue response cannot show a code or repeat', (
      tester,
    ) async {
      final server = _WrongDesk(issue)..parcelRequests = [_request];
      await showRide(tester, server, _page);
      await tapKey(tester, 'inspect-pr1');
      await tapKey(tester, 'parcel-next');
      await typeIn(tester, 'parcel-price', '20');
      await tapKey(tester, 'parcel-agreed');
      await tapKey(tester, 'parcel-next');
      expect(server.said, hasLength(1));
      expect(find.textContaining('check the waybill list'), findsOneWidget);
      expect(byKey('parcel-next'), findsNothing);
      expect(find.text('482915'), findsNothing);
      expect(find.text('The parcel is taken in'), findsNothing);
    });
  }

  testWidgets(
    'returning to the same account cannot redisplay a collection code',
    (tester) async {
      final account = _Member();
      final server = RideServer()..parcelRequests = [_request];
      await showPage(
        tester,
        server,
        _page,
        more: [
          authProvider.overrideWith((_) => account),
          rideNowProvider.overrideWithValue(() => rideNow),
        ],
      );
      await tapKey(tester, 'inspect-pr1');
      await tapKey(tester, 'parcel-next');
      await typeIn(tester, 'parcel-price', '20');
      await tapKey(tester, 'parcel-agreed');
      await tapKey(tester, 'parcel-next');
      expect(find.text('482915'), findsOneWidget);
      final original = account.user!;
      account.signOut();
      account.resume(original);
      await settle(tester);
      expect(find.text('482915'), findsNothing);
      expect(byKey('parcel-next'), findsNothing);
      expect(server.said, hasLength(1));
    },
  );

  for (final price in [false, true]) {
    testWidgets(
      'signing out closes an open ${price ? 'price edit' : 'walk-in intake'}',
      (tester) async {
        final account = _Member();
        final server = RideServer()..parcels = [rideParcel('1')];
        await showPage(
          tester,
          server,
          price ? const ParcelScreen(businessId: 'b1', parcelId: '1') : _page,
          more: [
            authProvider.overrideWith((_) => account),
            rideNowProvider.overrideWithValue(() => rideNow),
          ],
        );
        await tapKey(tester, price ? 'parcel-price-row' : 'parcel-add');
        if (!price) await tapKey(tester, 'onto-t1');
        final field = price ? 'new-price' : 'parcel-what';
        await typeIn(tester, field, price ? '88' : 'My parcel');
        account.signOut();
        await settle(tester);
        expect(find.textContaining('Access changed.'), findsOneWidget);
        expect(byKey(field), findsNothing);
        expect(byKey(price ? 'price-save' : 'parcel-next'), findsNothing);
        expect(server.said, isEmpty);
      },
    );
  }

  for (final issue in ['price', 'version', 'other desk', 'trip', 'missing']) {
    testWidgets('price needs a matching newer receipt after $issue', (
      tester,
    ) async {
      final server = _WrongDesk(issue)..parcels = [rideParcel('1')];
      await showRide(
        tester,
        server,
        const ParcelScreen(businessId: 'b1', parcelId: '1'),
      );
      await tapKey(tester, 'parcel-price-row');
      await typeIn(tester, 'new-price', '30');
      await tapKey(tester, 'price-save');
      expect(server.said, hasLength(1));
      expect(
        find.textContaining('check the price on the waybill'),
        findsOneWidget,
      );
      expect(byKey('price-save'), findsNothing);
    });
  }

  testWidgets('closed request does not show a waybill or a code', (
    tester,
  ) async {
    final server = RideServer()..parcelRequests = [_request];
    await showRide(
      tester,
      server,
      _page,
      text: 1.6,
      size: const Size(320, 640),
    );
    await tapKey(tester, 'inspect-pr1');
    await tapKey(tester, 'parcel-next');
    await typeIn(tester, 'parcel-price', '20');
    await tapKey(tester, 'parcel-agreed');
    server.refuse = (409, 'PARCEL_REQUEST_CLOSED', 'This request has closed.');
    await tapKey(tester, 'parcel-next');
    expect(find.text('This request has closed.'), findsOneWidget);
    expect(find.text('482915'), findsNothing);
    expect(find.text('The parcel is taken in'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  const noticePage = ParcelsScreen(businessId: 'b1', requestTripId: 't1');

  testWidgets('a cargo notice opens only this trip and no manual intake', (
    tester,
  ) async {
    final server =
        RideServer(owner: false, rights: const ['transit.cargo.manage'])
          ..parcelRequests = [
            _request,
            {..._request, 'transitTripId': 't2', 'id': 'other'},
          ];
    await showRide(tester, server, noticePage);
    expect(server.requestTrips, ['t1']);
    expect(byKey('inspect-pr1'), findsOneWidget);
    expect(byKey('inspect-other'), findsNothing);
    expect(byKey('parcel-add'), findsNothing);
    expect(byKey('parcel-find'), findsNothing);
  });

  testWidgets('a notice cannot open the queue for read-only staff', (
    tester,
  ) async {
    final server = RideServer(
      owner: false,
      rights: const ['transit.cargo.view'],
    )..parcelRequests = [_request];
    await showRide(tester, server, noticePage);
    expect(server.requestTrips, isEmpty);
    expect(byKey('inspect-pr1'), findsNothing);
    expect(
      find.textContaining('Could not confirm parcel intake'),
      findsOneWidget,
    );
  });

  testWidgets('trip intake only shows requests for that departure', (
    tester,
  ) async {
    final server =
        RideServer(owner: false, rights: const ['transit.cargo.manage'])
          ..parcelRequests = [
            _request,
            {..._request, 'transitTripId': 't2', 'id': 'other'},
          ];
    await showRide(
      tester,
      server,
      ParcelsScreen(businessId: 'b1', trip: Trip.fromJson(rideTrip('t1'))),
    );
    expect(server.requestTrips, ['t1']);
    expect(byKey('inspect-pr1'), findsOneWidget);
    expect(byKey('inspect-other'), findsNothing);
  });

  testWidgets('one is taken in, and its code is shown', (tester) async {
    final server = RideServer();
    await showRide(tester, server, _page);
    expect(find.textContaining('No parcels yet'), findsOneWidget);
    await tapKey(tester, 'parcel-add');
    await tapKey(tester, 'onto-t1');
    await typeIn(tester, 'parcel-what', 'A box of plates');
    await tapKey(tester, 'parcel-Medium');
    await tapKey(tester, 'parcel-It breaks easily');
    await tapKey(tester, 'parcel-next');
    await typeIn(tester, 'parcel-kilos', '4.5');
    await tapKey(tester, 'parcel-next');
    await typeIn(tester, 'parcel-sender', 'Esi');
    await tapKey(tester, 'parcel-next');
    await typeIn(tester, 'parcel-receiver', 'Kwame');
    // The receiver is called when it arrives: their number is needed.
    await tapKey(tester, 'parcel-next');
    expect(find.text('Who collects it?'), findsOneWidget);
    await typeIn(tester, 'parcel-receiver-phone', '0244000002');
    await tapKey(tester, 'parcel-next');
    await typeIn(tester, 'parcel-price', '25');
    server.refuse = (409, 'TRIP_CLOSED', 'This trip has left.');
    await tapKey(tester, 'parcel-next');
    expect(find.text('This trip has left.'), findsOneWidget);
    server.said.clear();
    await tester.tap(byKey('parcel-next'));
    await tester.tap(byKey('parcel-next'), warnIfMissed: false);
    await settle(tester);

    expect(server.said, hasLength(1));
    expect(server.last.path, '/transit/cargo');
    expect(server.last.body, {
      'transitTripId': 't1',
      'description': 'A box of plates',
      'size': 'MEDIUM',
      'weightKg': 4.5,
      'fragile': true,
      'senderName': 'Esi',
      'receiverName': 'Kwame',
      'receiverPhone': '0244000002',
      'priceGhs': '25.00',
    });
    expect(find.text('482915'), findsOneWidget);
    expect(find.text('W-7KQ2M9'), findsOneWidget);
    expect(find.textContaining('You see this code only now'), findsOneWidget);
  });

  testWidgets('an independent manager can flag and resolve a delivery record', (
    tester,
  ) async {
    final server = _ReviewDesk();
    await showRide(
      tester,
      server,
      const ParcelScreen(businessId: 'b1', parcelId: '1'),
    );
    await tapKey(tester, 'parcel-follow-up');
    expect(server.said, isEmpty);
    await tapKey(tester, 'parcel-review-confirm');
    expect(server.last.body, {
      'deliveryId': 'd1',
      'version': 'd1',
      'decision': 'FOLLOW_UP',
    });
    expect(find.text('Needs follow-up'), findsOneWidget);
    expect(byKey('parcel-follow-up'), findsNothing);
    await tapKey(tester, 'parcel-review');
    await tapKey(tester, 'parcel-review-confirm');
    expect(server.last.body, {
      'deliveryId': 'd1',
      'version': 'flag',
      'decision': 'CHECKED',
    });
    expect(find.text('Reviewed'), findsOneWidget);
    expect(byKey('parcel-review'), findsNothing);
  });

  testWidgets('the original operator cannot review their own delivery', (
    tester,
  ) async {
    await showRide(
      tester,
      _ReviewDesk(independent: false),
      const ParcelScreen(businessId: 'b1', parcelId: '1'),
    );
    expect(find.text('Handover recorded without a code'), findsOneWidget);
    expect(byKey('parcel-review'), findsNothing);
    expect(byKey('parcel-follow-up'), findsNothing);
  });

  testWidgets('a mismatched review is never announced as recorded', (
    tester,
  ) async {
    await showRide(
      tester,
      _ReviewDesk(mismatch: true),
      const ParcelScreen(businessId: 'b1', parcelId: '1'),
    );
    await tapKey(tester, 'parcel-review');
    await tapKey(tester, 'parcel-review-confirm');
    expect(find.text('Review recorded.'), findsNothing);
    expect(byKey('parcel-review'), findsOneWidget);
  });

  testWidgets(
    'receive a connection only after checking the matching onward trip',
    (tester) async {
      final server = _ConnectionDesk();
      await showRide(
        tester,
        server,
        const ParcelScreen(businessId: 'b1', parcelId: '1'),
      );
      await tapKey(tester, 'parcel-transfer');
      for (final id in ['wrong', 'late', 'closed']) {
        expect(byKey('onto-$id'), findsNothing);
      }
      await tapKey(tester, 'onto-next');
      await tapKey(tester, 'parcels-move');
      expect(find.text('Parcel received at Ho?'), findsOneWidget);
      expect(server.said, isEmpty);
      await tapKey(tester, 'parcel-received');
      expect(server.last.path, '/transit/cargo/1/transfer');
      expect(server.last.body, {
        'fromTripId': 't1',
        'tripId': 'next',
        'arrivalId': 'arrival-1',
        'origin': 'Ho',
        'destination': 'Accra',
        'receivedAtStation': true,
        'departureAt': '2027-01-04T10:00:00.000Z',
      });
      expect(
        find.text('Received at Ho. Load it on the next coach.'),
        findsOneWidget,
      );
      expect(byKey('parcel-transfer'), findsNothing);
    },
  );

  testWidgets('a different departure in the answer never confirms receipt', (
    tester,
  ) async {
    final server = _ConnectionDesk(mismatch: true);
    await showRide(
      tester,
      server,
      const ParcelScreen(businessId: 'b1', parcelId: '1'),
    );
    await tapKey(tester, 'parcel-transfer');
    await tapKey(tester, 'onto-next');
    await tapKey(tester, 'parcels-move');
    await tapKey(tester, 'parcel-received');
    expect(byKey('move-error'), findsOneWidget);
    expect(find.textContaining('Load it on the next coach'), findsNothing);
  });

  testWidgets('a read-only desk has no station receipt action', (tester) async {
    await showRide(
      tester,
      _ConnectionDesk(canManage: false),
      const ParcelScreen(businessId: 'b1', parcelId: '1'),
    );
    expect(byKey('parcel-transfer'), findsNothing);
  });

  testWidgets('those without a trip stand first and move together', (
    tester,
  ) async {
    final server = RideServer()
      ..trips = [
        rideTrip('t1', status: 'CANCELLED'),
        rideTrip('t5', at: '2027-01-04T15:00:00.000Z'),
      ]
      ..parcels = [
        rideParcel('2', status: 'IN_TRANSIT'),
        rideParcel('1', needsTrip: true),
        rideParcel('3', needsTrip: true),
      ];
    await showRide(tester, server, _page);
    double top(String key) => tester.getTopLeft(byKey(key)).dy;
    expect(top('parcel-1'), lessThan(top('parcel-2')));
    await tapKey(tester, 'parcels-stranded');
    await tapKey(tester, 'onto-t5');
    await tapKey(tester, 'parcels-move');
    expect(server.last.path, '/transit/cargo/move');
    expect(server.last.body, {
      'parcelIds': ['1', '3'],
      'tripId': 't5',
      'expectedParcels': [
        {'id': '1', ..._reviewedTrip},
        {'id': '3', ..._reviewedTrip},
      ],
      'expectedDepartureAt': '2027-01-04T15:00:00.000Z',
      'origin': 'Accra',
      'destination': 'Ho',
    });
    expect(byKey('parcels-stranded'), findsNothing);
    expect(byKey('parcels-move'), findsNothing);
  });

  testWidgets('found by its number, then put on the coach', (tester) async {
    final server = RideServer()..parcels = [rideParcel('1')];
    await showRide(tester, server, _page);
    await typeIn(tester, 'parcel-find', 'W-NOPE');
    await tapKey(tester, 'parcel-find-go');
    expect(find.text('No parcel has this number.'), findsOneWidget);
    await typeIn(tester, 'parcel-find', 'W-7KQ2M1');
    await tapKey(tester, 'parcel-find-go');
    expect(find.text('For Kwame'), findsOneWidget);
    expect(find.text('GH₵\u00A025.00'), findsOneWidget);
    expect(find.textContaining('ama'), findsOneWidget);
    await tapKey(tester, 'parcel-load');
    expect(server.last.path, '/transit/cargo/1/status');
    expect(server.last.body, {..._reviewedTrip, 'status': 'LOADED'});
  });

  testWidgets('handed over by the code; a wrong one is said', (tester) async {
    final server = RideServer()
      ..parcels = [
        rideParcel(
          '1',
          status: 'IN_TRANSIT',
          next: const ['DELIVERED', 'RETURNED', 'LOST'],
        ),
      ]
      ..refuse = (409, 'CODE_WRONG', 'That code is not right.');
    await showRide(
      tester,
      server,
      const ParcelScreen(businessId: 'b1', parcelId: '1'),
    );
    await tapKey(tester, 'parcel-hand');
    await typeIn(tester, 'hand-code', '111111');
    await tapKey(tester, 'hand-over');
    expect(find.text('That code is not right.'), findsOneWidget);
    await typeIn(tester, 'hand-code', '482915');
    await tapKey(tester, 'hand-over');
    expect(server.last.path, '/transit/cargo/1/handover');
    expect(server.last.body, {..._reviewedTrip, 'code': '482915'});
    expect(find.text('Handed over to Kwame.'), findsOneWidget);
  });

  testWidgets('without the code only after a question', (tester) async {
    final server = RideServer()
      ..parcels = [
        rideParcel('1', status: 'IN_TRANSIT', next: const ['DELIVERED']),
      ];
    await showRide(
      tester,
      server,
      const ParcelScreen(businessId: 'b1', parcelId: '1'),
    );
    await tapKey(tester, 'parcel-hand');
    await tapKey(tester, 'hand-without');
    expect(server.said, isEmpty);
    await tapKey(tester, 'without-yes');
    expect(server.last.body, {..._reviewedTrip, 'status': 'DELIVERED'});
  });

  testWidgets('returned needs a reason and closes further changes', (
    tester,
  ) async {
    final server = RideServer()..parcels = [rideParcel('1')];
    await showRide(
      tester,
      server,
      const ParcelScreen(businessId: 'b1', parcelId: '1'),
    );
    await tapKey(tester, 'parcel-return');
    await tapKey(tester, 'reason-save');
    expect(server.said, isEmpty);
    await tapKey(tester, 'reason-Nobody collected it');
    await tapKey(tester, 'reason-save');
    expect(server.last.body, {
      ..._reviewedTrip,
      'status': 'RETURNED',
      'reason': 'Nobody collected it',
    });
    expect(byKey('parcel-new-code'), findsNothing);
    expect(byKey('parcel-return'), findsNothing);
  });

  for (final manager in [false, true]) {
    testWidgets('waybill price history follows management access ($manager)', (
      tester,
    ) async {
      final server = _PriceHistory(
        rights: ['transit.cargo.view', if (manager) 'transit.cargo.manage'],
      )..parcels = [rideParcel('1')];
      await showRide(
        tester,
        server,
        const ParcelScreen(businessId: 'b1', parcelId: '1'),
      );
      expect(find.text('Arrived'), findsWidgets);
      expect(
        find.text('Price changed'),
        manager ? findsOneWidget : findsNothing,
      );
      expect(
        find.textContaining('Staff price correction'),
        manager ? findsOneWidget : findsNothing,
      );
    });
  }

  test('price events never enter customer tracking or obscure an arrival', () {
    final parcel = MyParcel.fromJson(const {
      'status': 'IN_TRANSIT',
      'steps': [
        {'step': 'PRICE_RECORDED'},
        {'step': 'ARRIVED', 'words': 'Arrived'},
        {'step': 'PRICE_CHANGED'},
      ],
    });
    expect(parcel.arrived, isTrue);
    expect(parcel.steps.single.step, 'ARRIVED');
  });

  for (final value in [null, '0.00', 'invalid', '25.00']) {
    testWidgets('closed waybill permits only a missing price ($value)', (
      tester,
    ) async {
      final server = RideServer()
        ..parcels = [
          {
            ...rideParcel('1', status: 'RETURNED', next: const []),
            'priceGhs': value,
          },
        ];
      await showRide(
        tester,
        server,
        const ParcelScreen(businessId: 'b1', parcelId: '1'),
      );
      await tapKey(tester, 'parcel-price-row');
      if (value == null) {
        await typeIn(tester, 'new-price', '9');
        await tapKey(tester, 'price-save');
        expect(server.last.body, {..._reviewedTrip, 'priceGhs': '9.00'});
        await tapKey(tester, 'parcel-price-row');
      } else {
        expect(server.said, isEmpty);
      }
      expect(byKey('new-price'), findsNothing);
      expect(byKey('parcel-new-code'), findsNothing);
    });
  }

  testWidgets('an open parcel can have a new price and code', (tester) async {
    final server = RideServer()..parcels = [rideParcel('1')];
    await showRide(
      tester,
      server,
      const ParcelScreen(businessId: 'b1', parcelId: '1'),
    );
    await tapKey(tester, 'parcel-price-row');
    await typeIn(tester, 'new-price', '30');
    await tapKey(tester, 'price-save');
    expect(server.last.method, 'PATCH');
    expect(server.last.body, {..._reviewedTrip, 'priceGhs': '30.00'});
    await tapKey(tester, 'parcel-new-code');
    expect(server.last.path, '/transit/cargo/1/code');
    expect(server.last.body, {
      ..._reviewedTrip,
      'expectedUpdatedAt': '2027-01-04T07:01:00.000Z',
    });
    expect(find.text('777111'), findsOneWidget);
  });

  testWidgets('who only looks has no buttons', (tester) async {
    final server = RideServer(
      owner: false,
      rights: const ['transit.cargo.view'],
    )..parcels = [rideParcel('1', needsTrip: true)];
    await showRide(tester, server, _page);
    expect(server.requestTrips, isEmpty);
    expect(byKey('parcel-add'), findsNothing);
    expect(byKey('parcels-stranded'), findsNothing);
    await tapKey(tester, 'parcel-1');
    for (final key in [
      'parcel-move-first',
      'parcel-load',
      'parcel-new-code',
      'parcel-return',
      'parcel-lost',
    ]) {
      expect(byKey(key), findsNothing, reason: key);
    }
  });

  testWidgets('fits a small phone with large text', (tester) async {
    final server = RideServer()..parcels = [rideParcel('1', needsTrip: true)];
    await showRide(
      tester,
      server,
      _page,
      text: 1.6,
      size: const Size(320, 640),
    );
    expect(tester.takeException(), isNull);
    await tapKey(tester, 'parcel-1');
    expect(tester.takeException(), isNull);
    await tapKey(tester, 'parcel-new-code');
    await tapKey(tester, 'parcel-lost');
    expect(tester.takeException(), isNull);
  });

  for (final code in [false, true]) {
    testWidgets(
      'sign out retires an open ${code ? 'handover' : 'return'} form',
      (tester) async {
        final account = _Member();
        final server = RideServer()
          ..parcels = [
            rideParcel(
              '1',
              status: 'IN_TRANSIT',
              next: const ['DELIVERED', 'RETURNED'],
            ),
          ];
        await showPage(
          tester,
          server,
          const ParcelScreen(businessId: 'b1', parcelId: '1'),
          more: [authProvider.overrideWith((_) => account)],
        );
        await tapKey(tester, code ? 'parcel-hand' : 'parcel-return');
        final field = code ? 'hand-code' : 'reason-own';
        final submit = code ? 'hand-over' : 'reason-save';
        final draft = code ? '482915' : 'No collection';
        await typeIn(tester, field, draft);
        expect(byKey(submit), findsOneWidget);
        account.signOut();
        await settle(tester);
        expect(byKey(submit), findsNothing);
        expect(byKey(field), findsNothing);
        expect(byKey('hand-without'), findsNothing);
        expect(find.text(draft), findsNothing);
        expect(find.textContaining('Access changed.'), findsOneWidget);
        expect(server.said, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('the receiver sees where it is and the code to say', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final account = _Member();
    await showPage(
      tester,
      _MyParcels(),
      const MyParcelsScreen(),
      more: [authProvider.overrideWith((_) => account)],
    );
    expect(find.text('From Esi · Arrived'), findsOneWidget);
    await tapKey(tester, 'my-parcel-m1');
    expect(find.text('Say this code to collect it'), findsOneWidget);
    expect(find.text('482915'), findsOneWidget);
    expect(find.text('On the way'), findsOneWidget);
    account.signOut();
    await settle(tester);
    expect(find.text('482915'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('a parcel update opens its waybill and rejects unsafe ids', () {
    String? route(String id) => NotificationActionDispatcher.resolve({
      'type': 'PARCEL_UPDATE',
      'action': 'OPEN_PARCEL',
      'route': '/marketplace/transit/my-trips',
      'parcelId': id,
    }).route;
    expect(route('m1'), '/bookings?tab=trips&parcel=m1');
    for (final bad in ['', '../mine', 'a&tab=stays', '%2F']) {
      expect(route(bad), '/bookings?tab=trips');
    }
  });

  testWidgets('an unavailable parcel can be retried without showing a code', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final api = _MyParcels()..missing = true;
    await showPage(
      tester,
      api,
      const MyParcelScreen(parcelId: 'm1'),
      more: [authProvider.overrideWith((_) => _Member())],
    );
    expect(find.text('482915'), findsNothing);
    api.missing = false;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(api.paths, List.filled(2, '/marketplace/transit/parcels/m1'));
    expect(find.text('482915'), findsOneWidget);
  });

  for (final id in ['m1', 'other']) {
    testWidgets('direct waybill checks the returned id for $id', (
      tester,
    ) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final api = _MyParcels();
      await showPage(
        tester,
        api,
        MyParcelScreen(parcelId: id),
        more: [authProvider.overrideWith((_) => _Member())],
      );
      expect(api.paths, ['/marketplace/transit/parcels/$id']);
      expect(find.text('482915'), id == 'm1' ? findsOneWidget : findsNothing);
    });
  }
}

class _Member extends AuthProvider {
  @override
  User? user = User.fromJson({
    'id': '55',
    'username': 'Ama',
    'email': 'ama@example.test',
    'role': 'USER',
  });
  void resume(User value) {
    user = value;
    notifyListeners();
  }

  void signOut() {
    user = null;
    notifyListeners();
  }
}

class _MyParcels extends RideServer {
  bool missing = false;
  final paths = <String>[];
  @override
  Answer read(String path, Map<String, String> query) {
    if (!path.startsWith('/marketplace/transit/parcels')) {
      return super.read(path, query);
    }
    paths.add(path);
    if (missing) return (404, {'success': false, 'message': 'Unavailable'});
    if (path == '/marketplace/transit/parcels') return _list;
    return (
      200,
      {'success': true, 'parcel': (_list.$2['parcels'] as List).single},
    );
  }

  Answer get _list => (
    200,
    {
      'success': true,
      'parcels': [
        {
          'id': 'm1',
          'waybillNumber': 'W-7KQ2M1',
          'you': 'RECEIVER',
          'status': 'IN_TRANSIT',
          'description': 'A bag of clothes',
          'senderName': 'Esi',
          'receiverName': 'Kwame',
          'operator': {'id': 'b1', 'name': 'Volta Coaches'},
          'trip': {
            'origin': 'Accra',
            'destination': 'Ho',
            'departureAt': '2027-01-04T10:00:00.000Z',
          },
          'handoverCode': '482915',
          'steps': [
            {
              'step': 'IN_TRANSIT',
              'text': 'On the way',
              'at': '2027-01-04T10:01:00.000Z',
            },
            {
              'step': 'ARRIVED',
              'text': 'Arrived',
              'at': '2027-01-04T12:31:00.000Z',
            },
          ],
        },
      ],
    },
  );
}
