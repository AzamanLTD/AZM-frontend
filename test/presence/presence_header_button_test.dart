// test/presence/presence_header_button_test.dart
// =============================================================================
// AZAMAN PRESENCE — the Home top-bar button and its sheet.
//
//   * while the build gate or the server flag is off, the sonar PREVIEW
//     shows instead (owner, 8 Dec 2026) and a tap makes no request;
//   * nothing at all on a locked app;
//   * present between the notification bell and the profile avatar, the
//     bell's size, when presence is on;
//   * a tap gives a haptic and runs a fresh check;
//   * the sheet's customer, staff, not-placed and consent states.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/services/presence/presence_gateway.dart';
import 'package:azaman/services/presence/presence_location.dart';
import 'package:azaman/services/presence/presence_scanner.dart';
import 'package:azaman/widgets/az_toggle.dart';
import 'package:azaman/widgets/home/home_persistent_header.dart';
import 'package:azaman/widgets/notification_bell.dart';

const _consented = ServerPresencePreferences(
  nearbyDiscovery: true,
  notifications: false,
  personalisation: false,
  consentVersion: 1,
);

const PresenceSession _customer = PresenceSession(
  id: 'ps_1',
  role: PresenceRole.customer,
  method: PresenceMatchMethod.venueSignal,
  signal: PresenceSignal.dineInTab,
  businessId: 'b-1',
  bizId: 'BIZ-EAT01',
  businessName: 'Kofi’s Kitchen',
  branchName: 'Osu',
  locationId: 'loc-1',
  actions: [
    PresenceAction(type: PresenceActionType.menu, label: 'Menu'),
    PresenceAction(
      type: PresenceActionType.tab,
      label: 'Your table bill',
      tabId: 'tab_42',
    ),
  ],
);

const PresenceSession _staff = PresenceSession(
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

final _button = find.byKey(const ValueKey('home-presence-button'));
final _preview = find.byKey(const ValueKey('home-sonar-preview'));

Future<FakePresenceGateway> _pump(
  WidgetTester tester, {
  bool gate = true,
  bool enabled = true,
  ServerPresencePreferences prefs = _consented,
  PresenceSession? session,
  bool unlock = true,
  FakePresenceGateway? existing,
}) async {
  SharedPreferences.setMockInitialValues({'azaman_theme': 0});
  AppConfig.setPresenceOverrideForTest(gate);
  addTearDown(() => AppConfig.setPresenceOverrideForTest(null));
  tester.view
    ..physicalSize = const Size(390, 844) * 3
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  final gateway =
      existing ??
      FakePresenceGateway(
        enabled: enabled,
        enforceConsent: true,
        preferences: prefs,
        session: session,
      );
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          body: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: HomePersistentHeader(
                onOpenSettings: null,
                handoff: kAlwaysDismissedAnimation,
                scrollTint: ValueNotifier<double>(0),
              ),
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/business-market/dine-in/:tabId',
        builder: (_, state) =>
            Scaffold(body: Text('bill ${state.pathParameters['tabId']}')),
      ),
      GoRoute(
        path: '/business/:bizId',
        builder: (_, state) =>
            Scaffold(body: Text('store ${state.pathParameters['bizId']}')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        presenceApiGatewayProvider.overrideWithValue(gateway),
        presenceScannerProvider.overrideWithValue(
          FakePresenceScanner(scenario: FakePresenceScenario.unsupported),
        ),
        presenceLocationSourceProvider.overrideWithValue(
          FakePresenceLocationSource(),
        ),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  if (unlock) {
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomePersistentHeader)),
    );
    final money = container.read(moneyAccessProvider);
    money.finishUnlock(money.beginUnlock());
  }
  await tester.pumpAndSettle();
  return gateway;
}

Future<List<MethodCall>> _recordHaptics(WidgetTester tester) async {
  final calls = <MethodCall>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'HapticFeedback.vibrate') calls.add(call);
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return calls;
}

void main() {
  group('visibility', () {
    testWidgets('build gate off: the sonar preview shows, and a tap makes '
        'no request', (tester) async {
      final gateway = await _pump(tester, gate: false, session: _customer);
      expect(_button, findsNothing);
      expect(_preview, findsOneWidget);
      expect(find.byType(NotificationBell), findsOneWidget);
      final haptics = await _recordHaptics(tester);

      await tester.tap(_preview);
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.descendant(of: _preview, matching: find.byType(CustomPaint)),
        findsWidgets,
      );
      await tester.pumpAndSettle();

      expect(haptics, isNotEmpty);
      expect(gateway.statusCalls, 0);
      expect(gateway.challengeCalls, 0);
      expect(gateway.resolveCalls, 0);
    });

    testWidgets('server flag off: the sonar preview, no challenge', (
      tester,
    ) async {
      final gateway = await _pump(tester, enabled: false, session: _customer);
      expect(_button, findsNothing);
      expect(_preview, findsOneWidget);
      await tester.tap(_preview);
      await tester.pumpAndSettle();
      expect(gateway.challengeCalls, 0);
    });

    testWidgets('locked app: no sonar button of either kind', (tester) async {
      await _pump(tester, unlock: false, session: _customer);
      expect(_button, findsNothing);
      expect(_preview, findsNothing);
    });

    testWidgets('on: between the bell and the avatar, the bell\'s size', (
      tester,
    ) async {
      await _pump(tester);
      expect(_button, findsOneWidget);
      final bell = tester.getRect(find.byType(NotificationBell));
      final presence = tester.getRect(_button);
      final avatar = tester.getRect(find.byType(Hero));
      expect(presence.left, greaterThanOrEqualTo(bell.right));
      expect(presence.right, lessThanOrEqualTo(avatar.left));
      expect(presence.size, bell.size);
      expect(presence.center.dy, closeTo(bell.center.dy, 0.5));
    });
  });

  group('tap', () {
    testWidgets('gives a haptic and runs a fresh check', (tester) async {
      final gateway = await _pump(tester, session: _customer);
      final haptics = await _recordHaptics(tester);
      final before = gateway.challengeCalls;

      await tester.tap(_button);
      await tester.pumpAndSettle();

      expect(haptics, isNotEmpty);
      expect(gateway.challengeCalls, before + 1);
      expect(gateway.resolveCalls, 1);
      expect(gateway.resolveRequests.single['trigger'], 'MANUAL');
    });

    testWidgets('an open session is read on first show, without a scan', (
      tester,
    ) async {
      final gateway = FakePresenceGateway(
        session: _customer,
        preferences: _consented,
      );
      // Open a session at the fake first, as a previous check would have.
      await gateway.resolve(challengeId: 'c', nonce: 'n', observations: []);
      final calls = gateway.resolveCalls;
      await _pump(tester, existing: gateway);
      expect(gateway.challengeCalls, 0);
      expect(gateway.resolveCalls, calls);
      expect(gateway.meCalls, 1);
      final icon = tester.widget<Icon>(
        find.descendant(of: _button, matching: find.byType(Icon)),
      );
      expect(icon.icon, HugeIconsSolid.radar03);
    });
  });

  group('sheet', () {
    testWidgets('customer: you are at the place, its actions, Stop', (
      tester,
    ) async {
      final gateway = await _pump(tester, session: _customer);
      await tester.tap(_button);
      await tester.pumpAndSettle();

      expect(find.text('You’re at'), findsOneWidget);
      expect(find.text('Kofi’s Kitchen'), findsOneWidget);
      expect(find.text('Osu'), findsOneWidget);
      expect(find.text('Menu'), findsOneWidget);
      expect(find.text('Your table bill'), findsOneWidget);
      expect(find.text('Wrong place? Stop sharing'), findsOneWidget);

      await tester.tap(find.text('Wrong place? Stop sharing'));
      await tester.pumpAndSettle();
      expect(gateway.endCalls, 1);
      expect(find.text('Stopped'), findsOneWidget);
    });

    testWidgets('the table bill opens the dine-in tab built from its id', (
      tester,
    ) async {
      await _pump(tester, session: _customer);
      await tester.tap(_button);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Your table bill'));
      await tester.pumpAndSettle();
      expect(find.text('bill tab_42'), findsOneWidget);
    });

    testWidgets('staff: working at the place, tickets refreshed', (
      tester,
    ) async {
      await _pump(tester, session: _staff);
      await tester.tap(_button);
      await tester.pumpAndSettle();

      expect(find.text('Working at'), findsOneWidget);
      expect(find.text('Kofi’s Kitchen'), findsOneWidget);
      expect(find.text('Osu · Server · On shift'), findsOneWidget);
      expect(find.text('Tickets refreshed'), findsOneWidget);
      expect(find.text('Menu'), findsNothing);
    });

    testWidgets('nothing found: an honest message and Try again', (
      tester,
    ) async {
      final gateway = await _pump(tester);
      await tester.tap(_button);
      await tester.pumpAndSettle();

      expect(find.text('We couldn’t place you'), findsOneWidget);
      expect(find.textContaining('aren’t read on this phone yet'), findsOne);
      await tester.tap(find.byKey(const ValueKey('presence-retry')));
      await tester.pumpAndSettle();
      expect(gateway.resolveCalls, 2);
    });

    testWidgets('consent: share-with-place starts off; Turn on saves and '
        'checks', (tester) async {
      final gateway = await _pump(
        tester,
        prefs: ServerPresencePreferences.allOff,
        session: _customer,
      );
      await tester.tap(_button);
      await tester.pumpAndSettle();

      expect(find.text('See what you can do here'), findsOneWidget);
      expect(find.text('Let the place I’m at see I’m here'), findsOneWidget);
      final toggle = tester.widget<AzToggle>(find.byType(AzToggle));
      expect(toggle.value, isFalse);
      expect(gateway.challengeCalls, 0);

      await tester.tap(find.byType(AzToggle));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('presence-consent-turn-on')));
      await tester.pumpAndSettle();

      final saved = gateway.savedPreferences.single;
      expect(saved.consentVersion, 1);
      expect(saved.nearbyDiscovery, isTrue);
      expect(saved.shareWithVenue, isTrue);
      expect(find.text('You’re at'), findsOneWidget);
    });

    testWidgets('consent: Not now writes nothing and closes', (tester) async {
      final gateway = await _pump(
        tester,
        prefs: ServerPresencePreferences.allOff,
      );
      await tester.tap(_button);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('presence-consent-not-now')));
      await tester.pumpAndSettle();
      expect(gateway.savedPreferences, isEmpty);
      expect(find.text('See what you can do here'), findsNothing);
    });
  });
}
