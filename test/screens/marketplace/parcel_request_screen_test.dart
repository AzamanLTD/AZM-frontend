import 'package:azaman/business_ride/parcel_request.dart';
import 'package:azaman/marketplace/experiences/transit/ride_models.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/screens/marketplace/my_parcels_screen.dart';
import 'package:azaman/screens/marketplace/parcel_request_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../support/business_page_harness.dart';

class _Account extends AuthProvider {
  @override
  bool sessionUnconfirmed = false;
  void pause(bool value) {
    sessionUnconfirmed = value;
    notifyListeners();
  }

  void clear() {
    user = null;
    notifyListeners();
  }

  @override
  User? user = User.fromJson({
    'id': '55',
    'username': 'Ama',
    'email': 'ama@example.test',
    'role': 'USER',
  });
}

final _departure = DateTime.utc(2099, 12, 5, 12);
RideDeparture _trip({bool open = true, Json? limits}) =>
    RideDeparture.fromJson({
      'id': 'trip-1',
      'businessProfileId': 'operator',
      'operator': {'name': 'Cape Transport'},
      'origin': 'Accra Circle',
      'destination': 'Kumasi Asafo',
      'routeName': 'Express',
      'status': 'SCHEDULED',
      'departureAt': _departure.toIso8601String(),
      'parcelRequestsOpen': open,
      'parcelLimits': limits,
      'bookable': false,
    });

class _Counter extends BusinessServer {
  @override
  String get kind => 'LOGISTICS';
  Json? row;
  Json reply = {};
  String? next;
  final cursors = <String?>[];
  @override
  Answer read(String path, Map<String, String> query) {
    if (path == ParcelRequestApi.path) {
      cursors.add(query['cursor']);
      return (
        200,
        {
          'success': true,
          'requests': [if (row != null) row],
          if (next != null) 'nextCursor': next,
        },
      );
    }
    if (path == '/marketplace/transit/parcels') {
      return (200, {'success': true, 'parcels': []});
    }
    throw StateError(path);
  }

  @override
  Answer act(String method, String path, Json body) {
    if (method == 'POST' && path == ParcelRequestApi.path) {
      row = {
        ...body,
        'id': 'request-1',
        'status': 'REQUESTED',
        'senderName': 'Ama',
        'senderPhone': '+233241111111',
        'origin': 'Accra Circle',
        'destination': 'Kumasi Asafo',
        'departureAt': _departure.toIso8601String(),
        ...reply,
      };
    } else if (method == 'DELETE' &&
        path == '${ParcelRequestApi.path}/request-1') {
      row!['status'] = 'CANCELLED';
    } else {
      throw StateError(path);
    }
    return (200, {'success': true, 'request': row});
  }
}

Future<void> _tap(WidgetTester t, String text) async {
  final target = find.text(text).last;
  await t.ensureVisible(target);
  await t.pump();
  await t.tap(target);
  await settle(t);
}

void main() {
  testWidgets(
    'a sender sees the station reason and cannot cancel a declined request',
    (t) async {
      final api = _Counter();
      api.act('POST', ParcelRequestApi.path, {
        'transitTripId': 'trip-1',
        'receiverName': 'Kofi',
        'receiverPhone': '0244000001',
        'description': 'Books',
        'size': 'SMALL',
        'weightKg': 2,
        'fragile': false,
      });
      api.row!.addAll({'status': 'DECLINED', 'declineReason': 'CAPACITY'});
      await showPage(
        t,
        api,
        const MyParcelsScreen(),
        more: [authProvider.overrideWith((_) => _Account())],
      );
      expect(find.text('Find another departure'), findsOneWidget);
      expect(find.text('Declined · No space on this trip'), findsOneWidget);
      expect(find.text('Cancel request'), findsNothing);
    },
  );

  testWidgets('customer pages discard older rows on sign-out', (t) async {
    final api = _Counter()..next = 'page+/=?';
    final user = _Account();
    api.act('POST', ParcelRequestApi.path, {
      'transitTripId': 'trip-1',
      'receiverName': 'Kofi',
      'receiverPhone': '0244000001',
      'description': 'Books',
      'size': 'SMALL',
      'weightKg': 2,
      'fragile': false,
    });
    await showPage(
      t,
      api,
      const MyParcelsScreen(),
      more: [authProvider.overrideWith((_) => user)],
    );
    expect(find.byKey(const ValueKey('request-1')), findsOneWidget);
    api.next = null;
    api.row = {...api.row!, 'id': 'request-2'};
    await _tap(t, 'Next requests');
    expect(api.cursors, [null, 'page+/=?']);
    expect(find.byKey(const ValueKey('request-1')), findsNothing);
    expect(find.byKey(const ValueKey('request-2')), findsOneWidget);
    expect(find.text('Next requests'), findsNothing);
    user.clear();
    await settle(t);
    expect(find.byKey(const ValueKey('request-2')), findsNothing);
    expect(find.text('Previous requests'), findsNothing);
  });

  test(
    'parcel eligibility comes from the operator and is independent of seats',
    () {
      expect(canRequestParcel(_trip(), DateTime.utc(2026)), isTrue);
      expect(canRequestParcel(_trip(open: false), DateTime.utc(2026)), isFalse);
      expect(canRequestParcel(_trip(), _departure), isFalse);
    },
  );

  test('parcel collector numbers must identify one routable recipient', () {
    expect(parcelCollectorPhone('024 555 1234'), '+233245551234');
    expect(parcelCollectorPhone('+233 (0)24 555 1234'), '+233245551234');
    expect(parcelCollectorPhone('+44 7700 900123'), '+447700900123');
    for (final invalid in [
      '0105551234',
      '+233024',
      '0245551234/0244444444',
      '+0245551234',
    ]) {
      expect(parcelCollectorPhone(invalid), isNull);
    }
  });

  testWidgets('same departure cannot confirm another package or collector', (
    t,
  ) async {
    final api = _Counter();
    await showPage(
      t,
      api,
      ParcelRequestScreen(trip: _trip()),
      more: [authProvider.overrideWith((_) => _Account())],
    );
    await typeIn(t, 'Contents', 'Books');
    await typeIn(t, 'Weight in kg', '2.5');
    await typeIn(t, 'Collector name', 'Kofi');
    await typeIn(t, 'Collector phone', '0245551234');
    await _tap(t, 'Review request');
    api.refuse = (408, 'TIMEOUT', 'Check again.');
    await _tap(t, 'Send request');
    for (final wrong in <Json>[
      {'receiverPhone': '+233245551235'},
      {'receiverName': 'Another collector'},
      {'description': 'Other parcel'},
      {'size': 'LARGE'},
      {'weightKg': 3.5},
      {'fragile': true},
    ]) {
      api.reply = wrong;
      await _tap(t, 'Retry request');
      expect(find.text('Retry request'), findsOneWidget);
      expect(find.text('Bring it to the station for inspection'), findsNothing);
    }
    api.reply = {'receiverPhone': '+233245551234'};
    await _tap(t, 'Retry request');
    expect(find.text('Bring it to the station for inspection'), findsOneWidget);
    expect(api.said, hasLength(8));
    for (final attempt in api.said) {
      expect(attempt.body, api.said.first.body);
    }
  });

  testWidgets('operator limits block unsuitable parcels before review', (
    t,
  ) async {
    final api = _Counter();
    final trip = _trip(
      limits: {'maxWeightKg': 2, 'maxSize': 'SMALL', 'allowFragile': false},
    );
    await showPage(
      t,
      api,
      ParcelRequestScreen(trip: trip),
      size: const Size(320, 680),
      more: [authProvider.overrideWith((_) => _Account())],
    );
    expect(find.textContaining('Up to 2 kg'), findsOneWidget);
    expect(
      t.widget<TextButton>(find.widgetWithText(TextButton, 'Medium')).onPressed,
      isNull,
    );
    expect(
      t
          .widget<SwitchListTile>(
            find.widgetWithText(SwitchListTile, 'Fragile'),
          )
          .onChanged,
      isNull,
    );
    await typeIn(t, 'Contents', 'Books');
    await typeIn(t, 'Weight in kg', '2.5');
    await typeIn(t, 'Collector name', 'Kofi');
    await typeIn(t, 'Collector phone', '0244000002');
    await _tap(t, 'Review request');
    expect(find.textContaining('weight limit'), findsOneWidget);
    expect(api.row, isNull);
    await typeIn(t, 'Weight in kg', '2');
    await _tap(t, 'Review request');
    api.refuse = (409, 'PARCEL_WEIGHT_LIMIT', 'Too heavy.');
    await _tap(t, 'Send request');
    expect(find.textContaining('Parcel limits changed'), findsOneWidget);
    expect(api.row, isNull);
  });

  testWidgets(
    'review, lost response, retry and cancellation on a narrow phone',
    (t) async {
      final api = _Counter();
      await showPage(
        t,
        api,
        ParcelRequestScreen(trip: _trip()),
        size: const Size(320, 680),
        more: [authProvider.overrideWith((_) => _Account())],
      );
      expect(find.text('Accra Circle'), findsOneWidget);
      expect(find.text('Kumasi Asafo'), findsOneWidget);
      await typeIn(t, 'Contents', 'Books');
      await typeIn(t, 'Weight in kg', '2.5');
      await typeIn(t, 'Collector name', 'Kofi');
      await typeIn(t, 'Collector phone', '123');
      await _tap(t, 'Review request');
      expect(find.text('Enter a valid phone number.'), findsOneWidget);
      await typeIn(t, 'Collector phone', '0245551234');
      await _tap(t, 'Review request');
      expect(api.said, isEmpty);
      api.refuse = (503, 'UNAVAILABLE', 'Try again');
      await _tap(t, 'Send request');
      expect(find.text('Retry request'), findsOneWidget);
      await _tap(t, 'Retry request');
      expect(api.said.length, 2);
      expect(api.said.first.body, api.said.last.body);
      expect(api.said.last.body.containsKey('senderPhone'), isFalse);
      expect(api.said.last.body['transitTripId'], 'trip-1');
      expect(
        find.text('Bring it to the station for inspection'),
        findsOneWidget,
      );
      await _tap(t, 'Cancel request');
      await _tap(t, 'Keep request');
      expect(api.said.length, 2);
      expect(find.text('Cancel request'), findsOneWidget);
      await _tap(t, 'Cancel request');
      expect(api.said.length, 2);
      await _tap(t, 'Cancel request');
      expect(api.last.method, 'DELETE');
      expect(find.text('Cancelled'), findsOneWidget);
    },
  );
  testWidgets('large text and account switch hide the previous draft', (
    t,
  ) async {
    final account = _Account();
    await showPage(
      t,
      _Counter(),
      ParcelRequestScreen(trip: _trip()),
      text: 2,
      size: const Size(320, 640),
      more: [authProvider.overrideWith((_) => account)],
    );
    await typeIn(t, 'Contents', 'Books');
    expect(t.takeException(), isNull);
    account.pause(true);
    await settle(t);
    expect(find.text('Books'), findsNothing);
    expect(find.text('Sign in to request a parcel.'), findsOneWidget);
    account.pause(false);
    await settle(t);
    expect(find.text('Books'), findsOneWidget);
    account.clear();
    await settle(t);
    expect(find.text('Books'), findsNothing);
    expect(find.text('Sign in to request a parcel.'), findsOneWidget);
  });
}
