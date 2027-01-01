import 'dart:async';
import 'package:flutter/widgets.dart';

import 'package:azaman/business_ride/parcel_data.dart';
import 'package:azaman/business_ride/parcel_request.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/screens/marketplace/my_parcels_screen.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/business_page_harness.dart';
import '../../support/ride_business_server.dart';

Future<void> _refresh(WidgetTester tester) =>
    tester.widget<SettingsPage>(find.byType(SettingsPage)).onRefresh!();

class _Account extends AuthProvider {
  @override
  User? user = User.fromJson({
    'id': '55',
    'username': 'Ama',
    'email': 'ama@example.test',
    'role': 'USER',
  });

  @override
  bool sessionUnconfirmed = false;
  void requireConfirmation(bool pending) {
    sessionUnconfirmed = pending;
    notifyListeners();
  }

  void signOut() {
    user = null;
    notifyListeners();
  }
}

const _next = '2026-12-29T04:12:55.003Z~8483fbe0-9cb6-453e-8330-b7a371f391e2';

class _History extends RideServer {
  final cursors = <String?>[];
  bool repeatCursor = false;
  int lookups = 0;
  Json request = {
    'id': 'old-request',
    'transitTripId': 'trip',
    'origin': 'Tamale',
    'destination': 'Kumasi',
    'departureAt': '2026-12-28T10:00:00Z',
    'senderName': 'Ama',
    'receiverName': 'Esi',
    'senderPhone': '',
    'receiverPhone': '',
    'description': 'Book parcel',
    'size': 'SMALL',
    'weightKg': 1,
    'fragile': false,
    'status': 'DECLINED',
    'declineReason': 'CAPACITY',
  };

  @override
  Answer read(String path, Map<String, String> query) {
    if (path == '/marketplace/transit/parcels/m1') {
      lookups++;
      return RideServer.yes({
        'parcel': {
          'id': 'm1',
          'status': lookups == 1 ? 'IN_TRANSIT' : 'DELIVERED',
          'handoverCode': '482915',
        },
      });
    }
    if (path == '/marketplace/transit/parcel-requests/old-request') {
      lookups++;
      return RideServer.yes({'request': request});
    }
    if (path != '/marketplace/transit/parcels') return super.read(path, query);
    final cursor = query['cursor'];
    cursors.add(cursor);
    return RideServer.yes({
      'parcels': [
        {
          'id': cursor == null ? 'new' : 'old',
          'status': cursor == null ? 'LOADED' : 'RETURNED',
          'description': cursor == null ? 'New parcel' : 'Earlier parcel',
        },
      ],
      'nextCursor': cursor == null || repeatCursor ? _next : null,
    });
  }
}

void main() {
  testWidgets(
    'a background waybill waits for the foreground and a confirmed session',
    (tester) async {
      final account = _Account();
      final api = _History();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      await showPage(
        tester,
        api,
        const MyParcelScreen(parcelId: 'm1'),
        more: [authProvider.overrideWith((_) => account)],
      );
      expect(api.lookups, 0);
      expect(byKey('my-parcel-code'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(api.lookups, 1);
      expect(byKey('my-parcel-code'), findsOneWidget);
      account.requireConfirmation(true);
      await settle(tester);
      expect(byKey('my-parcel-code'), findsNothing);
      expect(api.lookups, 1);
      account.requireConfirmation(false);
      await settle(tester);
      expect(api.lookups, 2);
      expect(byKey('my-parcel-code'), findsNothing);
      expect(find.textContaining('Handed over'), findsWidgets);
    },
  );

  for (final mode in ['older', 'duplicate', 'mismatch', 'open']) {
    testWidgets(
      'parcel notification checks the exact request and drops it on sign-out ($mode)',
      (tester) async {
        final api = _History();
        final account = _Account();
        if (mode == 'mismatch') api.request['id'] = 'another';
        if (mode == 'open') api.request['status'] = 'REQUESTED';
        await showPage(
          tester,
          api,
          const MyParcelsScreen(requestId: 'old-request'),
          more: [
            authProvider.overrideWith((_) => account),
            myParcelRequestsProvider.overrideWith((ref) {
              final user = ref.watch(authProvider.select((s) => s.user?.id));
              return ParcelRequestPage([
                if (mode == 'duplicate' && user != null)
                  ParcelRequest.fromJson(api.request),
              ], null);
            }),
          ],
        );
        expect(api.lookups, 1);
        if (mode == 'mismatch' || mode == 'open') {
          expect(
            find.text('Could not verify this parcel request.'),
            findsOneWidget,
          );
          expect(find.text('Cancel request'), findsNothing);
          expect(find.text('Find another departure'), findsNothing);
        } else {
          expect(find.textContaining('No space on this trip'), findsOneWidget);
          expect(find.text('Find another departure'), findsOneWidget);
          await _refresh(tester);
          await settle(tester);
          expect(api.lookups, 2);
        }
        account.signOut();
        await settle(tester);
        expect(find.textContaining('No space on this trip'), findsNothing);
        expect(api.said, isEmpty);
      },
    );
  }
  testWidgets('waybills page independently and disappear on sign-out', (
    tester,
  ) async {
    final api = _History();
    final account = _Account();
    await showPage(
      tester,
      api,
      const MyParcelsScreen(),
      more: [
        authProvider.overrideWith((_) => account),
        myParcelRequestsProvider.overrideWith(
          (_) => const ParcelRequestPage([], null),
        ),
      ],
    );
    expect(find.text('New parcel'), findsOneWidget);
    api.repeatCursor = true;
    await tester.tap(find.text('Next waybills'));
    await settle(tester);
    expect(find.text('Could not load waybills.'), findsOneWidget);
    api.repeatCursor = false;
    await tester.tap(find.text('Retry waybills'));
    await settle(tester);
    expect(find.text('New parcel'), findsNothing);
    expect(find.text('Earlier parcel'), findsOneWidget);
    expect(find.textContaining('Returned'), findsOneWidget);
    await tester.tap(find.text('Previous waybills'));
    await settle(tester);
    expect(find.text('New parcel'), findsOneWidget);
    expect(api.cursors, [null, _next, _next, null]);
    account.signOut();
    await settle(tester);
    expect(find.text('New parcel'), findsNothing);
    expect(find.text('Next waybills'), findsNothing);
  });

  test('waybill summaries never retain codes even from older servers', () {
    final page = WaybillPage.read({
      'success': true,
      'parcels': [
        {'id': 'p1', 'status': 'PENDING', 'handoverCode': '000135'},
      ],
    });
    expect(page.rows.single.code, isNull);
    expect(page.nextCursor, isNull);
    for (final invalid in [
      {'success': false, 'parcels': []},
      {
        'success': true,
        'parcels': [
          {'id': 'one'},
          {'id': 'one'},
        ],
      },
      {
        'success': true,
        'parcels': [
          {'id': '../other'},
        ],
      },
      {'success': true, 'parcels': [], 'nextCursor': _next},
    ]) {
      expect(() => WaybillPage.read(invalid), throwsFormatException);
    }
  });

  test('arrival follows the server step and closed waybills have no code', () {
    MyParcel parcel(String status, Object code) => MyParcel.fromJson({
      'id': 'p1',
      'status': status,
      'handoverCode': code,
      'steps': const [
        {'step': 'ARRIVED', 'text': 'Ready at the station'},
      ],
    });
    final arrived = parcel('IN_TRANSIT', '000135');
    expect(arrived.arrived, isTrue);
    expect(arrived.code, '000135');
    for (final status in ['RETURNED', 'DELIVERED', 'BAD']) {
      expect(parcel(status, '000135').code, isNull);
    }
    for (final bad in ['12345', 123456, 'bad123']) {
      expect(parcel('IN_TRANSIT', bad).code, isNull);
    }
  });

  test('only a dated delivery on a closed waybill shows a known method', () {
    ParcelStep history(
      String method, {
      String status = 'DELIVERED',
      String step = 'DELIVERED',
      String? at = '2026-12-29T04:12:55.003Z',
    }) => MyParcel.fromJson({
      'id': 'm1',
      'status': status,
      'steps': [
        {
          'step': step,
          'at': at,
          'handoverMethod': method,
          'by': 'Private',
          'note': 'Private',
        },
      ],
    }).steps.single;
    expect(history('CODE').confirmation, 'Collection code accepted');
    expect(
      history('WITHOUT_CODE').confirmation,
      'Operator recorded handover without a code',
    );
    expect(
      history('PROOF_LINK').confirmation,
      'Operator recorded a proof link',
    );
    expect(history('CODE').by, isNull);
    expect(history('CODE').note, isNull);
    expect(history('UNKNOWN').confirmation, isNull);
    expect(history('CODE', at: null).confirmation, isNull);
    expect(history('CODE', step: 'LOADED').confirmation, isNull);
    expect(history('CODE', status: 'RETURNED').confirmation, isNull);
    expect(history('CODE', status: 'IN_TRANSIT').confirmation, isNull);
  });

  testWidgets('the station can renew a blocked code before collection', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    var reads = 0;
    await showPage(
      tester,
      RideServer(),
      const MyParcelScreen(parcelId: 'm1'),
      more: [
        myParcelProvider('m1').overrideWith((_) {
          reads++;
          return MyParcel.fromJson({
            'id': 'm1',
            'status': reads < 3 ? 'IN_TRANSIT' : 'DELIVERED',
            'codeBlocked': reads == 1,
            'handoverCode': reads == 1 ? '123456' : '004567',
            if (reads == 3)
              'steps': [
                {
                  'step': 'DELIVERED',
                  'at': '2026-12-29T04:12:55.003Z',
                  'handoverMethod': 'CODE',
                },
              ],
          });
        }),
      ],
    );
    expect(byKey('my-parcel-code'), findsNothing);
    expect(find.textContaining('collection code is blocked'), findsOneWidget);
    await _refresh(tester);
    await settle(tester);
    expect(byKey('my-parcel-code'), findsOneWidget);
    expect(find.textContaining('collection code is blocked'), findsNothing);
    await _refresh(tester);
    await settle(tester);
    expect(byKey('my-parcel-code'), findsNothing);
    expect(
      find.textContaining('04:12 · Collection code accepted'),
      findsOneWidget,
    );
  });

  testWidgets('refresh waits for requests after the waybill read fails', (
    tester,
  ) async {
    final requests = Completer<ParcelRequestPage>();
    var requestReads = 0;
    var waybillReads = 0;
    await showPage(
      tester,
      RideServer(),
      const MyParcelsScreen(),
      more: [
        myParcelRequestsProvider.overrideWith((_) {
          if (++requestReads == 2) return requests.future;
          return const ParcelRequestPage([], null);
        }),
        myParcelsProvider.overrideWith((_) async {
          if (++waybillReads == 2) throw const FormatException();
          return const WaybillPage([], null);
        }),
      ],
    );
    var finished = false;
    final refresh = _refresh(tester).whenComplete(() => finished = true);
    await settle(tester);
    expect(finished, isFalse);
    expect(requestReads, 2);
    expect(waybillReads, 2);
    requests.complete(const ParcelRequestPage([], null));
    await refresh;
    await settle(tester);
    expect(finished, isTrue);
    await _refresh(tester);
    await settle(tester);
    expect(find.textContaining('No waybills yet'), findsOneWidget);
    expect(waybillReads, 3);
    expect(requestReads, 3);
  });

  testWidgets(
    'leaving the app hides the code and return checks for collection',
    (tester) async {
      var reads = 0;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await showPage(
        tester,
        RideServer(),
        const MyParcelScreen(parcelId: 'm1'),
        more: [
          myParcelProvider('m1').overrideWith(
            (_) => MyParcel.fromJson({
              'id': 'm1',
              'status': ++reads == 1 ? 'IN_TRANSIT' : 'DELIVERED',
              'handoverCode': '756311',
            }),
          ),
        ],
      );
      expect(byKey('my-parcel-code'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(byKey('my-parcel-code'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(reads, 2);
      expect(byKey('my-parcel-code'), findsNothing);
      expect(find.textContaining('Handed over'), findsWidgets);
    },
  );

  testWidgets('refresh hides the collection code until the waybill returns', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final pending = Completer<MyParcel?>();
    var reads = 0;
    await showPage(
      tester,
      RideServer(),
      const MyParcelScreen(parcelId: 'm1'),
      more: [
        myParcelProvider('m1').overrideWith((_) {
          if (++reads == 2) return pending.future;
          return MyParcel.fromJson(const {
            'id': 'm1',
            'status': 'IN_TRANSIT',
            'handoverCode': '756311',
          });
        }),
      ],
    );
    expect(byKey('my-parcel-code'), findsOneWidget);
    var finished = false;
    final refresh = _refresh(tester).whenComplete(() => finished = true);
    await settle(tester);
    expect(finished, isFalse);
    expect(byKey('my-parcel-code'), findsNothing);
    pending.complete(null);
    await refresh;
    await settle(tester);
    expect(finished, isTrue);
    expect(find.text('This parcel is not here any more.'), findsOneWidget);
    expect(byKey('my-parcel-code'), findsNothing);
  });
}
