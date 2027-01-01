import 'package:azaman/config.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/screens/presence/presence_sheet.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/presence/presence_gateway.dart';
import 'package:azaman/services/presence/presence_location.dart';
import 'package:azaman/services/presence/presence_scanner.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/till_phone/till_phone_data.dart';
import 'package:azaman/till_phone/till_phone_page.dart';
import 'package:azaman/widgets/home/presence_header_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/business_page_harness.dart';
import '../support/pickup_staff.dart';
import '../support/secure_storage_stub.dart';
import '../support/till_phone_server.dart';

const _endpoint = '/me/till-baskets/nearby';

class _Store extends TillPhoneServer {
  bool enabled = false;
  bool unavailable = false;
  String? answerSession;
  Object lastFour = '0007';
  final reads = <String?>[];

  @override
  Json basket({int? revision}) => {
    ...super.basket(revision: revision),
    'connectedBy': 'PRESENCE',
    'locationId': 'osu',
  };

  Answer get _answer => (
    200,
    {
      'success': true,
      'nearby': {
        'enabled': enabled,
        'sessionId': answerSession ?? 'ps-1',
        if (enabled) ...{
          'lastFour': lastFour,
          'expiresAt': DateTime.now()
              .toUtc()
              .add(const Duration(minutes: 4))
              .toIso8601String(),
        },
      },
    },
  );

  @override
  Answer read(String path, Map<String, String> query) {
    if (path != _endpoint) return super.read(path, query);
    reads.add(query['sessionId']);
    if (unavailable) {
      return (
        409,
        {
          'success': false,
          'code': 'NEARBY_UNAVAILABLE',
          'message': 'Unavailable',
        },
      );
    }
    return _answer;
  }

  @override
  Answer act(String method, String path, Json body) {
    if (path != _endpoint) return super.act(method, path, body);
    enabled = body['enabled'] as bool;
    return _answer;
  }
}

PresenceSession _session({
  String method = 'BEACON',
  String signal = 'BEACON',
  String role = 'CUSTOMER',
  String location = 'osu',
  int minutes = 10,
}) => PresenceSession.maybeFromJson({
  'id': 'ps-1',
  'role': role,
  'method': method,
  'signal': signal,
  'businessId': 'b1',
  'bizId': 'AZ-ONE',
  'businessName': 'Ama’s Shop',
  'branchName': 'Osu',
  'locationId': location,
  'expiresAt': DateTime.now()
      .toUtc()
      .add(Duration(minutes: minutes))
      .toIso8601String(),
})!;

void main() {
  late _Store server;
  late TillSocket socket;
  late PickupStaff shopper;
  late GoRouter router;
  late FakePresenceScanner scanner;
  late FakePresenceGateway gateway;

  Future<void> show(
    WidgetTester tester, {
    PresenceSession? session,
    bool confirmed = true,
  }) async {
    stubSecureStorage(token: 'shopper');
    SharedPreferences.setMockInitialValues({});
    AppConfig.setPresenceOverrideForTest(true);
    addTearDown(() => AppConfig.setPresenceOverrideForTest(null));
    server = _Store();
    socket = TillSocket();
    addTearDown(socket.close);
    shopper = PickupStaff()..sessionUnconfirmed = !confirmed;
    scanner = FakePresenceScanner(scenario: FakePresenceScenario.foundOne);
    gateway = FakePresenceGateway(
      enforceConsent: true,
      session: session ?? _session(),
      preferences: const ServerPresencePreferences(
        nearbyDiscovery: true,
        notifications: false,
        personalisation: false,
        consentVersion: 1,
      ),
    );
    router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: Center(
              child: Consumer(
                builder: (context, ref, _) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const PresenceHeaderButton(),
                    TextButton(
                      key: const ValueKey('check-selected-till'),
                      onPressed: () => checkNearbyTill(context, ref, (
                        businessId: 'b1',
                        locationId: 'osu',
                      )),
                      child: const Text('Check this till'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/till-basket/:id',
          builder: (_, state) =>
              TillPhonePage.basket(state.pathParameters['id']!),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((_) => shopper),
          apiClientProvider.overrideWithValue(server.client),
          socketServiceProvider.overrideWithValue(socket),
          presenceApiGatewayProvider.overrideWithValue(gateway),
          presenceLocationSourceProvider.overrideWithValue(
            FakePresenceLocationSource(),
          ),
          presenceScannerProvider.overrideWithValue(scanner),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PresenceHeaderButton)),
    );
    final lock = container.read(moneyAccessProvider);
    lock.finishUnlock(lock.beginUnlock());
    await settle(tester);
  }

  Future<void> leave(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox.shrink());

  testWidgets(
    'a GPS match needs an explicit Bluetooth retry and separate opt-in',
    (tester) async {
      await show(
        tester,
        session: _session(method: 'GPS', signal: 'GPS'),
      );
      scanner.scenario = FakePresenceScenario.permissionDenied;
      await tapKey(tester, 'home-presence-button');
      expect(scanner.permissionRequests, [false]);
      expect(server.reads, isEmpty);
      await tapKey(tester, 'presence-check-till');
      expect(scanner.permissionRequests, [false, true]);
      expect(
        find.textContaining('Bluetooth access was denied'),
        findsOneWidget,
      );
      expect(server.reads, isEmpty);
      scanner.scenario = FakePresenceScenario.foundOne;
      gateway.session = _session();
      await tapKey(tester, 'presence-retry');
      expect(scanner.permissionRequests, [false, true, true]);
      expect(server.reads, ['ps-1']);
      expect(byKey('nearby-enable'), findsOneWidget);
      expect(server.said, isEmpty);
      await leave(tester);
    },
  );

  testWidgets(
    'a nearby listing is only a hint until the selected branch is confirmed',
    (tester) async {
      const candidate = PresenceCandidate(
        locationId: 'osu',
        businessId: 'b1',
        bizId: 'AZ-ONE',
        businessName: 'Ama’s Shop',
        branchName: 'Osu',
        storefrontMode: StorefrontMode.catalogueAndPayment,
      );
      expect(candidate.nearbyTillHint, {
        'nearbyBusiness': 'b1',
        'nearbyLocation': 'osu',
      });
      expect(candidate.openStoreRoute, '/business/AZ-ONE');
      await show(tester);
      expect(server.reads, isEmpty);
      await tapKey(tester, 'check-selected-till');
      expect(server.reads, ['ps-1']);
      expect(byKey('nearby-enable'), findsOneWidget);
      expect(server.said, isEmpty);
      await leave(tester);
    },
  );

  testWidgets('a nearby listing cannot opt in at another branch', (
    tester,
  ) async {
    await show(tester, session: _session(location: 'other'));
    await tapKey(tester, 'check-selected-till');
    expect(find.textContaining('confirm this branch'), findsOneWidget);
    expect(server.reads, isEmpty);
    expect(server.said, isEmpty);
    expect(byKey('nearby-enable'), findsNothing);
    await leave(tester);
  });

  testWidgets(
    'Home reads without opting in, preserves leading zeroes, reopens and stops',
    (tester) async {
      await show(tester);
      expect(server.reads, isEmpty);
      await tapKey(tester, 'home-presence-button');
      expect(server.said, isEmpty);
      expect(server.reads, ['ps-1']);
      expect(find.textContaining('0007'), findsNothing);
      await tapKey(tester, 'nearby-enable');
      expect(server.said.single.method, 'POST');
      expect(server.last.path, _endpoint);
      expect(server.last.body, {'sessionId': 'ps-1', 'enabled': true});
      expect(find.textContaining('0007'), findsOneWidget);
      final checks = scanner.scanCount;
      Navigator.of(tester.element(byKey('nearby-stop'))).pop();
      await settle(tester);
      await tapKey(tester, 'check-selected-till');
      expect(scanner.scanCount, checks);
      expect(find.textContaining('0007'), findsOneWidget);
      Navigator.of(tester.element(byKey('nearby-stop'))).pop();
      await settle(tester);
      await tapKey(tester, 'home-presence-button');
      expect(scanner.scanCount, checks);
      expect(server.said, hasLength(1));
      expect(find.textContaining('0007'), findsOneWidget);
      await tapKey(tester, 'nearby-stop');
      expect(server.last.path, _endpoint);
      expect(server.last.body, {'sessionId': 'ps-1', 'enabled': false});
      expect(find.textContaining('0007'), findsNothing);
      expect(byKey('nearby-enable'), findsOneWidget);
      await leave(tester);
    },
  );

  testWidgets(
    'only a matching incoming request reaches the existing approval and receipt page',
    (tester) async {
      await show(tester);
      await tapKey(tester, 'home-presence-button');
      await tapKey(tester, 'nearby-enable');
      server.status = 'ASKING';
      socket.basket({...server.basket(), 'locationId': 'elsewhere'});
      socket.basket({...server.basket(), 'connectedBy': 'ASKED'});
      socket.basket({
        ...server.basket(),
        'shop': {...server.shop, 'id': 'other'},
      });
      await settle(tester);
      expect(byKey('nearby-review'), findsNothing);
      socket.basket(server.basket());
      await settle(tester);
      expect(byKey('nearby-review'), findsOneWidget);
      await tapKey(tester, 'nearby-review');
      expect(byKey('till-question'), findsOneWidget);
      expect(find.textContaining('at Osu'), findsOneWidget);
      expect(server.said, hasLength(1));
      await tapKey(tester, 'till-yes');
      expect(server.last.path, '/me/till-baskets/k1/yes');
      expect(byKey('till-not-mine'), findsOneWidget);
      expect(byKey('till-stamp-PAID'), findsNothing);
      server.status = 'DONE';
      socket.basket(server.basket());
      await settle(tester);
      expect(byKey('till-stamp-PAID'), findsOneWidget);
      shopper.select('next');
      await settle(tester);
      expect(byKey('till-stamp-PAID'), findsNothing);
      expect(find.textContaining('AZM-20261225'), findsNothing);
      await leave(tester);
    },
  );

  testWidgets('reopening recovers a pending request without another opt-in', (
    tester,
  ) async {
    await show(tester);
    server
      ..openNow = true
      ..status = 'ASKING'
      ..enabled = true;
    await tapKey(tester, 'home-presence-button');
    await tapKey(tester, 'nearby-review');
    expect(byKey('till-question'), findsOneWidget);
    expect(server.said, isEmpty);
    await tapKey(tester, 'till-not-mine');
    expect(server.said.first.path, '/me/till-baskets/k1/not-mine');
    await leave(tester);
  });

  testWidgets(
    'a failed stop does not promise privacy and account change removes digits',
    (tester) async {
      await show(tester);
      server.enabled = true;
      await tapKey(tester, 'home-presence-button');
      server.refuse = (503, 'UNAVAILABLE', 'Try later');
      await tapKey(tester, 'nearby-stop');
      expect(byKey('nearby-retry'), findsOneWidget);
      expect(byKey('nearby-enable'), findsNothing);
      expect(server.enabled, isTrue);
      expect(find.textContaining('0007'), findsNothing);
      expect(byKey('nearby-stop'), findsOneWidget);
      await tapKey(tester, 'nearby-retry');
      expect(find.textContaining('0007'), findsOneWidget);
      expect(server.said, hasLength(1));
      shopper.select('next');
      await settle(tester);
      expect(find.textContaining('0007'), findsNothing);
      expect(byKey('nearby-stop'), findsNothing);
      await leave(tester);
    },
  );

  testWidgets('resume checks sharing again before revealing receipt digits', (
    tester,
  ) async {
    await show(tester);
    server.enabled = true;
    await tapKey(tester, 'home-presence-button');
    expect(find.textContaining('0007'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.textContaining('0007'), findsNothing);
    server.enabled = false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(find.textContaining('0007'), findsNothing);
    expect(byKey('nearby-enable'), findsOneWidget);
    expect(server.said, isEmpty);
    await leave(tester);
  });

  testWidgets('sharing ends on expiry without an automatic write', (
    tester,
  ) async {
    await show(tester);
    server.enabled = true;
    await tapKey(tester, 'home-presence-button');
    expect(find.textContaining('0007'), findsOneWidget);
    await tester.pump(const Duration(minutes: 5));
    expect(find.textContaining('0007'), findsNothing);
    expect(byKey('nearby-enable'), findsOneWidget);
    await tester.pump(const Duration(minutes: 6));
    expect(byKey('nearby-enable'), findsNothing);
    expect(server.said, isEmpty);
    await leave(tester);
  });

  for (final reason in [
    'staff',
    'gps',
    'tab',
    'signal',
    'no location',
    'expired',
    'unconfirmed',
    'unavailable',
  ]) {
    testWidgets('no receipt sharing for $reason', (tester) async {
      final session = switch (reason) {
        'staff' => _session(role: 'STAFF'),
        'gps' => _session(method: 'GPS', signal: 'GPS'),
        'tab' => _session(method: 'VENUE_SIGNAL', signal: 'DINE_IN_TAB'),
        'signal' => _session(signal: 'GPS'),
        'no location' => _session(location: ''),
        'expired' => _session(minutes: -1),
        _ => _session(),
      };
      await show(tester, session: session, confirmed: reason != 'unconfirmed');
      server.unavailable = reason == 'unavailable';
      await tapKey(tester, 'home-presence-button');
      expect(server.reads.length, server.unavailable ? 1 : 0);
      expect(server.said, isEmpty);
      expect(byKey('nearby-enable'), findsNothing);
      expect(byKey('nearby-stop'), findsNothing);
      await leave(tester);
    });
  }

  test(
    'invalid digits, another session and unknown roles cannot authorize an offer',
    () async {
      stubSecureStorage(token: 'shopper');
      final store = _Store()..enabled = true;
      final api = TillPhoneApi(store.client);
      for (final digits in [7, '12345', '0A01']) {
        store.lastFour = digits;
        await expectLater(api.nearby('ps-1'), throwsFormatException);
      }
      store.lastFour = '0007';
      store.answerSession = 'another';
      await expectLater(api.nearby('ps-1'), throwsFormatException);
      expect(PresenceSession.maybeFromJson({'role': 'UNKNOWN'}), isNull);
    },
  );
}
