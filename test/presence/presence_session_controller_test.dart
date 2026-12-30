// test/presence/presence_session_controller_test.dart
// =============================================================================
// AZAMAN PRESENCE — the Home Presence button's flow, end to end on fakes:
//   status → consent → challenge → scan → resolve → session.
//
// Uses the FakePresenceGateway (which behaves like the server: 404-style
// "off", consent enforcement, one open session), the FakePresenceScanner and
// a fake GPS source.
// =============================================================================

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/models/employee_models.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/presence_preferences_provider.dart';
import 'package:azaman/providers/presence_session_controller.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/presence/presence_gateway.dart';
import 'package:azaman/services/presence/presence_config.dart';
import 'package:azaman/services/presence/presence_location.dart';
import 'package:azaman/services/presence/presence_models.dart';
import 'package:azaman/services/presence/presence_scanner.dart';

const _consented = ServerPresencePreferences(
  nearbyDiscovery: true,
  notifications: false,
  personalisation: false,
  consentVersion: 1,
);

PresenceSession customerSession({List<PresenceAction>? actions}) =>
    PresenceSession(
      id: 'ps_1',
      role: PresenceRole.customer,
      method: PresenceMatchMethod.venueSignal,
      signal: PresenceSignal.dineInTab,
      businessId: 'b-1',
      bizId: 'BIZ-EAT01',
      businessName: 'Kofi’s Kitchen',
      branchName: 'Osu',
      locationId: 'loc-1',
      actions:
          actions ??
          const [
            PresenceAction(type: PresenceActionType.menu, label: 'Menu'),
            PresenceAction(
              type: PresenceActionType.tab,
              label: 'Your table bill',
              tabId: 'tab_42',
            ),
          ],
    );

const PresenceSession staffSession = PresenceSession(
  id: 'ps_2',
  role: PresenceRole.staff,
  method: PresenceMatchMethod.venueSignal,
  signal: PresenceSignal.shift,
  businessId: 'b-1',
  bizId: 'BIZ-EAT01',
  businessName: 'Kofi’s Kitchen',
  branchName: 'Osu',
  locationId: 'loc-1',
  staff: PresenceStaffContext(
    employeeId: 'emp_9',
    title: 'Server',
    onShift: true,
  ),
);

class Rig {
  Rig(this.container, this.gateway, this.scanner, this.location, this.builds);

  final ProviderContainer container;
  final FakePresenceGateway gateway;
  final FakePresenceScanner scanner;
  final FakePresenceLocationSource location;

  /// How many times each staff provider was built.
  final Map<String, int> builds;

  PresenceSessionController get controller =>
      container.read(presenceSessionControllerProvider.notifier);
  PresenceSessionState get state =>
      container.read(presenceSessionControllerProvider);

  static Rig create({
    bool enabled = true,
    bool unlocked = true,
    ServerPresencePreferences prefs = _consented,
    PresenceSession? session,
    FakePresenceScenario scenario = FakePresenceScenario.unsupported,
    PresenceGpsCorroboration? fix = const PresenceGpsCorroboration(
      lat: 5.556,
      lng: -0.196,
      accuracyM: 15,
    ),
  }) {
    AppConfig.setPresenceOverrideForTest(true);
    final gateway = FakePresenceGateway(
      enabled: enabled,
      enforceConsent: true,
      preferences: prefs,
      session: session,
    );
    final scanner = FakePresenceScanner(scenario: scenario);
    final location = FakePresenceLocationSource(fix: fix);
    final builds = <String, int>{};
    void bump(String k) => builds[k] = (builds[k] ?? 0) + 1;
    final container = ProviderContainer(
      overrides: [
        presenceApiGatewayProvider.overrideWithValue(gateway),
        presenceScannerProvider.overrideWithValue(scanner),
        presenceLocationSourceProvider.overrideWithValue(location),
        staffAccessProvider.overrideWith((ref) async {
          bump('staffAccess');
          return null;
        }),
        workerDashboardProvider.overrideWith((ref) async {
          bump('workerDashboard');
          return null;
        }),
        myEmployeeProvider.overrideWith((ref) async {
          bump('myEmployee');
          return null;
        }),
        myShiftsProvider.overrideWith((ref) async {
          bump('myShifts');
          return const <Shift>[];
        }),
      ],
    );
    final money = container.read(moneyAccessProvider);
    if (unlocked) money.finishUnlock(money.beginUnlock());
    return Rig(container, gateway, scanner, location, builds);
  }

  /// Reads the staff providers the way the worker screens do, so an
  /// invalidation shows up as a second build.
  void watchStaffProviders() {
    container.listen(staffAccessProvider, (_, _) {});
    container.listen(workerDashboardProvider, (_, _) {});
    container.listen(myEmployeeProvider, (_, _) {});
    container.listen(myShiftsProvider, (_, _) {});
  }

  void dispose() {
    container.dispose();
    AppConfig.setPresenceOverrideForTest(null);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('invisible while off', () {
    test(
      'server flag off: Off, no challenge, no resolve, not visible',
      () async {
        final rig = Rig.create(enabled: false, session: customerSession());
        addTearDown(rig.dispose);
        await rig.container.read(presenceStatusProvider.future);
        expect(rig.container.read(presenceVisibleProvider), isFalse);

        await rig.controller.rescan();
        expect(rig.state, isA<PresenceSessionOff>());
        expect(rig.gateway.challengeCalls, 0);
        expect(rig.gateway.resolveCalls, 0);
        expect(rig.scanner.scanCount, 0);
      },
    );

    test('build gate off: no request of any kind', () async {
      final rig = Rig.create(session: customerSession());
      addTearDown(rig.dispose);
      AppConfig.setPresenceOverrideForTest(false);
      expect(
        (await rig.container.read(presenceStatusProvider.future)).enabled,
        isFalse,
      );
      expect(rig.container.read(presenceVisibleProvider), isFalse);
      await rig.controller.rescan();
      expect(rig.state, isA<PresenceSessionOff>());
      expect(rig.gateway.statusCalls, 0);
      expect(rig.gateway.challengeCalls, 0);
    });

    test('locked app: no request and not visible', () async {
      final rig = Rig.create(unlocked: false, session: customerSession());
      addTearDown(rig.dispose);
      await rig.container.read(presenceStatusProvider.future);
      expect(rig.container.read(presenceVisibleProvider), isFalse);
      await rig.controller.rescan();
      expect(rig.state, isA<PresenceSessionOff>());
      expect(rig.gateway.statusCalls, 1); // only the provider's own read
      expect(rig.gateway.challengeCalls, 0);
    });

    test('visible once the server says on and the app is unlocked', () async {
      final rig = Rig.create();
      addTearDown(rig.dispose);
      await rig.container.read(presenceStatusProvider.future);
      expect(rig.container.read(presenceVisibleProvider), isTrue);
    });

    test(
      'flag switched off mid-session: Off, and the flag is re-read',
      () async {
        final rig = Rig.create(session: customerSession());
        addTearDown(rig.dispose);
        await rig.container.read(presenceStatusProvider.future);
        await rig.controller.rescan();
        expect(rig.state, isA<PresenceSessionPlaced>());

        rig.gateway.enabled = false;
        await rig.controller.end();
        expect(rig.state, isA<PresenceSessionOff>());
        await rig.container.read(presenceStatusProvider.future);
        expect(rig.container.read(presenceVisibleProvider), isFalse);
      },
    );
  });

  group('consent gating', () {
    test('no consent: asks, and never challenges or scans', () async {
      final rig = Rig.create(
        prefs: ServerPresencePreferences.allOff,
        session: customerSession(),
      );
      addTearDown(rig.dispose);
      await rig.controller.rescan();
      expect(rig.state, isA<PresenceSessionNeedsConsent>());
      expect(rig.gateway.challengeCalls, 0);
      expect(rig.scanner.scanCount, 0);
      expect(rig.location.calls, isEmpty);
    });

    test('Turn on writes consentVersion 1, discovery on, share off by '
        'default, then checks with the location prompt allowed', () async {
      final rig = Rig.create(
        prefs: ServerPresencePreferences.allOff,
        session: customerSession(),
      );
      addTearDown(rig.dispose);
      await rig.controller.rescan();
      await rig.controller.giveConsent(shareWithVenue: false);

      final saved = rig.gateway.savedPreferences.single;
      expect(saved.consentVersion, 1);
      expect(saved.nearbyDiscovery, isTrue);
      expect(saved.shareWithVenue, isFalse);
      expect(saved.notifications, isFalse);
      expect(saved.personalisation, isFalse);
      expect(
        rig.container.read(presencePreferencesProvider).nearbyDiscovery,
        isTrue,
      );
      expect(rig.location.calls, [true]);
      expect(rig.scanner.permissionRequests, [true]);
      expect(rig.state, isA<PresenceSessionPlaced>());
    });

    test('the venue-sharing choice is saved when turned on', () async {
      final rig = Rig.create(prefs: ServerPresencePreferences.allOff);
      addTearDown(rig.dispose);
      await rig.controller.rescan();
      await rig.controller.giveConsent(shareWithVenue: true);
      expect(rig.gateway.savedPreferences.single.shareWithVenue, isTrue);
    });

    test('Not now writes nothing', () async {
      final rig = Rig.create(prefs: ServerPresencePreferences.allOff);
      addTearDown(rig.dispose);
      await rig.controller.rescan();
      rig.controller.declineConsent();
      expect(rig.gateway.savedPreferences, isEmpty);
      expect(rig.state, isA<PresenceSessionIdle>());
    });

    test('an already-consented check never allows a location prompt', () async {
      final rig = Rig.create(session: customerSession());
      addTearDown(rig.dispose);
      await rig.controller.rescan();
      expect(rig.location.calls, [false]);
      expect(rig.scanner.permissionRequests, [false]);
    });

    test(
      'a server CONSENT_REQUIRED on challenge goes back to consent',
      () async {
        final rig = Rig.create(session: customerSession());
        addTearDown(rig.dispose);
        rig.gateway.challengeRefusal = 'CONSENT_REQUIRED';
        await rig.controller.rescan();
        expect(rig.state, isA<PresenceSessionNeedsConsent>());
        expect(rig.gateway.resolveCalls, 0);
      },
    );

    test('discovery off in settings turns it off at the server', () async {
      final rig = Rig.create(session: customerSession());
      addTearDown(rig.dispose);
      await rig.controller.rescan();
      await rig.controller.syncDiscoveryOff();
      expect(rig.gateway.savedPreferences.single.nearbyDiscovery, isFalse);
      expect(rig.gateway.currentSession, isNull);
      await rig.controller.rescan();
      expect(rig.state, isA<PresenceSessionNeedsConsent>());
    });
  });

  group('resolve', () {
    test('unsupported scanning never blocks: resolves on venue signals '
        'and GPS with no observations', () async {
      final rig = Rig.create(session: customerSession());
      addTearDown(rig.dispose);
      await rig.controller.rescan();

      final body = rig.gateway.resolveRequests.single;
      expect(body['observations'], isEmpty);
      expect(body['gps'], {'lat': 5.556, 'lng': -0.196, 'accuracyM': 15.0});
      expect(body['trigger'], 'MANUAL');
      expect(body['nonce'], rig.gateway.nonce);
      final state = rig.state as PresenceSessionPlaced;
      expect(state.scannerSupported, isFalse);
      expect(state.session.venueName, 'Kofi’s Kitchen');
    });

    test('a host without the Android scanner stays unsupported', () async {
      const scanner = PlatformPresenceScanner();
      expect(PlatformPresenceScanner.scansBeacons, isFalse);
      expect(
        await scanner.scan(
          purpose: PresenceScanPurpose.customerDiscovery,
          tuning: PresenceTuning.standard,
        ),
        isA<ScanUnsupported>(),
      );
    });

    test('a scanner that hears beacons sends canonical keys', () async {
      final rig = Rig.create(
        session: customerSession(),
        scenario: FakePresenceScenario.foundMany,
      );
      addTearDown(rig.dispose);
      await rig.controller.rescan();
      final obs = rig.gateway.resolveRequests.single['observations'] as List;
      expect(obs, hasLength(3));
      expect(
        (obs.first as Map)['beaconKey'],
        'IBEACON:f7826da64fa24e988024bc5b71e0893e:1:101',
      );
      expect((rig.state as PresenceSessionPlaced).scannerSupported, isTrue);
    });

    test('no GPS fix is fine: resolve still runs without gps', () async {
      final rig = Rig.create(session: customerSession(), fix: null);
      addTearDown(rig.dispose);
      await rig.controller.rescan();
      expect(rig.gateway.resolveRequests.single.containsKey('gps'), isFalse);
      expect(rig.state, isA<PresenceSessionPlaced>());
    });

    test('nothing placed the member: NotPlaced, honestly', () async {
      final rig = Rig.create();
      addTearDown(rig.dispose);
      await rig.controller.rescan();
      expect(rig.state, isA<PresenceSessionNotPlaced>());
      expect((rig.state as PresenceSessionNotPlaced).scannerSupported, isFalse);
    });

    test(
      'leaving the foreground discards the check before GPS or resolve',
      () async {
        final rig = Rig.create(scenario: FakePresenceScenario.manual);
        addTearDown(rig.dispose);
        final check = rig.controller.rescan(requestBluetooth: true);
        await Future<void>.delayed(Duration.zero);
        expect(rig.scanner.permissionRequests, [true]);
        rig.scanner.completeManual(0, scanInterrupted);
        await check;
        expect(rig.state, isA<PresenceSessionIdle>());
        expect(rig.location.calls, isEmpty);
        expect(rig.gateway.resolveCalls, 0);
      },
    );

    test('a spent challenge is replaced once, not looped', () async {
      final rig = Rig.create(session: customerSession());
      addTearDown(rig.dispose);
      var refusals = 0;
      final gateway = _ChallengeInvalidOnce(rig.gateway, () => refusals++);
      final provider =
          StateNotifierProvider<
            PresenceSessionController,
            PresenceSessionState
          >((ref) => PresenceSessionController(ref, gateway: gateway));
      final controller = rig.container.read(provider.notifier);
      await controller.rescan(requestBluetooth: true);
      expect(refusals, 1);
      expect(rig.gateway.challengeCalls, 2);
      expect(rig.scanner.permissionRequests, [true, false]);
      expect(controller.state, isA<PresenceSessionPlaced>());
    });

    test('too many checks: a calm message, no resolve', () async {
      final rig = Rig.create(session: customerSession());
      addTearDown(rig.dispose);
      rig.gateway.challengeRefusal = 'TOO_MANY_CHALLENGES';
      await rig.controller.rescan();
      expect(rig.state, isA<PresenceSessionFailed>());
      expect(rig.gateway.resolveCalls, 0);
    });
  });

  group('customer vs staff', () {
    test('customer: Placed with actions; staff screens untouched', () async {
      final rig = Rig.create(session: customerSession());
      addTearDown(rig.dispose);
      rig.watchStaffProviders();
      await Future<void>.delayed(Duration.zero);
      final before = Map<String, int>.of(rig.builds);

      await rig.controller.rescan();
      final state = rig.state as PresenceSessionPlaced;
      expect(state.session.isStaff, isFalse);
      expect(state.session.actions, hasLength(2));
      await Future<void>.delayed(Duration.zero);
      expect(rig.builds, before);
    });

    test(
      'staff: Working, tickets refreshed, every staff provider rebuilt',
      () async {
        final rig = Rig.create(session: staffSession);
        addTearDown(rig.dispose);
        rig.watchStaffProviders();
        await Future<void>.delayed(Duration.zero);
        expect(rig.builds, {
          'staffAccess': 1,
          'workerDashboard': 1,
          'myEmployee': 1,
          'myShifts': 1,
        });

        await rig.controller.rescan();
        final state = rig.state as PresenceSessionWorking;
        expect(state.refreshed, isTrue);
        expect(state.session.staff!.onShift, isTrue);
        await Future<void>.delayed(Duration.zero);
        expect(rig.builds, {
          'staffAccess': 2,
          'workerDashboard': 2,
          'myEmployee': 2,
          'myShifts': 2,
        });
      },
    );
  });

  group('session lifecycle', () {
    test('loadCurrent reads /me without challenging or scanning', () async {
      final rig = Rig.create(session: staffSession);
      addTearDown(rig.dispose);
      await rig.controller.rescan(); // opens the session at the fake
      final provider =
          StateNotifierProvider<
            PresenceSessionController,
            PresenceSessionState
          >((ref) => PresenceSessionController(ref));
      final fresh = rig.container.read(provider.notifier);
      final challengesBefore = rig.gateway.challengeCalls;
      await fresh.loadCurrent();
      expect(fresh.state, isA<PresenceSessionWorking>());
      expect((fresh.state as PresenceSessionWorking).refreshed, isFalse);
      expect(rig.gateway.challengeCalls, challengesBefore);
      expect(rig.gateway.meCalls, 1);
    });

    test('Wrong place? Stop sharing ends the session at the server', () async {
      final rig = Rig.create(session: customerSession());
      addTearDown(rig.dispose);
      await rig.controller.rescan();
      await rig.controller.end();
      expect(rig.gateway.endCalls, 1);
      expect(rig.gateway.currentSession, isNull);
      expect(rig.state, isA<PresenceSessionEnded>());
    });

    test('opening an action records STOREFRONT_OPENED for the place', () async {
      final rig = Rig.create(session: customerSession());
      addTearDown(rig.dispose);
      await rig.controller.rescan();
      rig.controller.recordActionOpened(customerSession());
      await Future<void>.delayed(Duration.zero);
      final event = rig.gateway.submittedBatches.single.events.single;
      expect(event.type, PresenceEventType.storefrontOpened);
      expect(event.locationId, 'loc-1');
    });

    test(
      'a second press while checking does not start another check',
      () async {
        final rig = Rig.create(
          session: customerSession(),
          scenario: FakePresenceScenario.manual,
        );
        addTearDown(rig.dispose);
        final first = rig.controller.rescan();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        await rig.controller.rescan();
        expect(rig.scanner.scanCount, 1);
        rig.scanner.completeManual(0, const ScanNone());
        await first;
        expect(rig.state, isA<PresenceSessionPlaced>());
      },
    );
  });
}

/// Wraps the fake so the first resolve is refused as CHALLENGE_INVALID.
class _ChallengeInvalidOnce implements PresenceApiGateway {
  _ChallengeInvalidOnce(this.inner, this.onRefuse);

  final FakePresenceGateway inner;
  final void Function() onRefuse;
  bool _refused = false;

  @override
  bool get isAvailable => inner.isAvailable;
  @override
  Future<PresenceStatus> fetchStatus() => inner.fetchStatus();
  @override
  Future<PresenceChallenge> requestChallenge() => inner.requestChallenge();
  @override
  Future<PresenceResolveResult> resolve({
    bool discoveryOnly = false,
    required String challengeId,
    required String nonce,
    required List<BeaconObservation> observations,
    PresenceGpsCorroboration? gps,
    PresenceTrigger? trigger,
  }) {
    if (!_refused) {
      _refused = true;
      onRefuse();
      throw const PresenceRefusedException(
        'CHALLENGE_INVALID',
        statusCode: 409,
      );
    }
    return inner.resolve(
      challengeId: challengeId,
      nonce: nonce,
      observations: observations,
      gps: gps,
      trigger: trigger,
    );
  }

  @override
  Future<PresenceMe> fetchMe() => inner.fetchMe();
  @override
  Future<int> endPresence() => inner.endPresence();
  @override
  Future<void> submitEvents(PresenceEventBatch batch) =>
      inner.submitEvents(batch);
  @override
  Future<ServerPresencePreferences> fetchPreferences() =>
      inner.fetchPreferences();
  @override
  Future<ServerPresencePreferences> savePreferences(
    ServerPresencePreferences preferences,
  ) => inner.savePreferences(preferences);
}
