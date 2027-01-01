import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_presence_gate.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/services/presence/presence_gateway.dart';
import 'package:azaman/services/presence/presence_location.dart';
import 'package:azaman/services/presence/presence_scanner.dart';
import 'package:azaman/services/presence/presence_models.dart' show ScanNone;
import 'package:azaman/visual/az_tier.dart';

import '../support/chat_server_fake.dart' show SignedInMember;
import '../support/fixed_tier_support.dart';

class _Diner extends SignedInMember {
  @override
  bool get isAuthenticated => true;
}

PresenceSession _session({
  PresenceRole role = PresenceRole.customer,
  PresenceMatchMethod method = PresenceMatchMethod.beacon,
  PresenceSignal signal = PresenceSignal.beacon,
  String branch = 'branch-a',
  bool expired = false,
}) => PresenceSession(
  id: 'session-1',
  role: role,
  method: method,
  signal: signal,
  businessId: 'eat-1',
  bizId: 'BIZ-EAT1',
  businessName: 'Kitchen',
  locationId: branch,
  expiresAt: expired
      ? DateTime.utc(2020)
      : DateTime.now().add(const Duration(minutes: 2)),
);

class _VisitGateway extends FakePresenceGateway {
  _VisitGateway() : super(session: _session(), enforceConsent: true);
  bool updatedTerms = false;
  @override
  Future<PresenceStatus> fetchStatus() async {
    final status = await super.fetchStatus();
    return updatedTerms
        ? PresenceStatus(
            enabled: true,
            consentVersion: status.consentVersion + 1,
          )
        : status;
  }
}

void main() {
  test(
    'only a current customer beacon at this restaurant and branch qualifies',
    () {
      bool accepts(PresenceSession s) =>
          eatPresenceMatches(s, 'eat-1', 'branch-a');
      expect(accepts(_session()), isTrue);
      expect(eatPresenceMatches(_session(), 'eat-1', null), isTrue);
      expect(eatPresenceMatches(_session(), 'other', null), isFalse);
      expect(eatPresenceMatches(_session(branch: ''), 'eat-1', null), isFalse);
      expect(accepts(_session(branch: 'branch-b')), isFalse);
      expect(accepts(_session(role: PresenceRole.staff)), isFalse);
      expect(accepts(_session(method: PresenceMatchMethod.gps)), isFalse);
      expect(accepts(_session(signal: PresenceSignal.dineInTab)), isFalse);
      expect(accepts(_session(expired: true)), isFalse);
    },
  );

  late FakePresenceScanner scanner;
  late _VisitGateway gateway;
  late FakePresenceLocationSource location;
  late ProviderContainer container;
  final verified = <PresenceSession>[];
  setUp(() {
    verified.clear();
    AppConfig.setPresenceOverrideForTest(true);
    SharedPreferences.setMockInitialValues({});
    gateway = _VisitGateway();
    scanner = FakePresenceScanner();
    location = FakePresenceLocationSource();
    container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((_) => _Diner()),
        fixedTier(AzTier.still),
        presenceScannerProvider.overrideWithValue(scanner),
        presenceApiGatewayProvider.overrideWithValue(gateway),
        presenceLocationSourceProvider.overrideWithValue(location),
      ],
    );
    final money = container.read(moneyAccessProvider);
    money.finishUnlock(money.beginUnlock());
  });
  tearDown(() {
    container.dispose();
    AppConfig.setPresenceOverrideForTest(null);
  });
  Future<void> show(WidgetTester t, [String branch = 'branch-a']) async {
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: EatPresenceGate(
              businessId: 'eat-1',
              locationId: branch,
              onVerified: verified.add,
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String label) async {
    await t.tap(find.text(label));
    await t.pumpAndSettle();
  }

  Future<void> establish(WidgetTester t) async {
    await show(t);
    await tap(t, 'Scan');
    await tap(t, 'Turn on and scan');
    expect(verified.single.id, 'session-1');
    verified.clear();
    await t.pumpWidget(const SizedBox());
    await t.pump();
  }

  testWidgets(
    'returning to the same branch reuses a current visit without scanning',
    (t) async {
      await establish(t);
      await show(t);
      expect(verified.single.id, 'session-1');
      expect(scanner.scanCount, 1);
      expect(gateway.resolveCalls, 1);
      expect(gateway.meCalls, 2);
      expect(location.calls, isEmpty);
    },
  );
  testWidgets('another branch still needs a new scan', (t) async {
    await establish(t);
    await show(t, 'branch-b');
    expect(verified, isEmpty);
    expect(find.text('Scan'), findsOneWidget);
    expect(scanner.scanCount, 1);
  });
  testWidgets('a higher consent requirement blocks the previous visit', (
    t,
  ) async {
    await establish(t);
    gateway.updatedTerms = true;
    await show(t);
    expect(verified, isEmpty);
    expect(find.text('Scan'), findsOneWidget);
    expect(scanner.scanCount, 1);
  });
  testWidgets('a server-ended visit cannot be restored from a prior screen', (
    t,
  ) async {
    await establish(t);
    await gateway.endPresence();
    await show(t);
    expect(verified, isEmpty);
    expect(find.text('Scan'), findsOneWidget);
  });

  testWidgets('verification starts only after consent and never reads GPS', (
    t,
  ) async {
    await show(t);
    expect(gateway.statusCalls, 0);
    await tap(t, 'Scan');
    await tap(t, 'Not now');
    expect(gateway.savedPreferences, isEmpty);
    expect(scanner.scanCount, 0);
    await tap(t, 'Scan');
    await tap(t, 'Turn on and scan');
    expect(gateway.savedPreferences.single.shareWithVenue, isFalse);
    expect(scanner.permissionRequests, [true]);
    expect(location.calls, isEmpty);
    expect(gateway.resolveCalls, 1);
    expect(verified.single.id, 'session-1');
  });

  testWidgets('off, no signal and mismatched venue never unlock a table', (
    t,
  ) async {
    scanner.scenario = FakePresenceScenario.bluetoothOff;
    await show(t);
    await tap(t, 'Scan');
    await tap(t, 'Turn on and scan');
    expect(find.textContaining('Turn on Bluetooth'), findsOneWidget);
    scanner.scenario = FakePresenceScenario.none;
    await tap(t, 'Scan');
    expect(find.textContaining('No matching device'), findsOneWidget);
    expect(gateway.resolveCalls, 0);
    scanner.scenario = FakePresenceScenario.foundOne;
    gateway.session = _session(branch: 'branch-b');
    await tap(t, 'Scan');
    expect(find.textContaining('confirm this branch'), findsOneWidget);
    expect(verified, isEmpty);
    expect(location.calls, isEmpty);
    gateway.session = _session();
    await tap(t, 'Scan');
    expect(verified, hasLength(1));
  });

  testWidgets('a pending scan cannot complete into another branch', (t) async {
    scanner.scenario = FakePresenceScenario.manual;
    await show(t);
    await tap(t, 'Scan');
    await tap(t, 'Turn on and scan');
    expect(scanner.pendingCount, 1);
    await show(t, 'branch-b');
    scanner.completeManual(0, const ScanNone());
    await t.pumpAndSettle();
    expect(verified, isEmpty);
    expect(find.text('Scan'), findsOneWidget);
    expect(find.textContaining('No matching device'), findsNothing);
  });
}
