// =============================================================================
// PRESENCE — phone-size screenshots of the Home Presence button and sheet.
//
// Not a golden comparison: these render the REAL Home header and the REAL
// Presence sheet over the fake gateway (customer at a restaurant, staff at
// work, nobody placed, consent), light and dark, so a pull request can show
// what they look like. They only run when AZ_CAPTURE is set:
//
//   $env:AZ_CAPTURE=1; flutter test test/captures/presence_capture_test.dart
//
// and write PNGs to .screenshots/presence/ (not committed), or to
// AZ_CAPTURE_DIR when that is set.
// =============================================================================

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/presence/presence_gateway.dart';
import 'package:azaman/services/presence/presence_location.dart';
import 'package:azaman/services/presence/presence_scanner.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/home/home_persistent_header.dart';

import '../goldens/golden_harness.dart';

final bool _capture = Platform.environment.containsKey('AZ_CAPTURE');
final String _outDir =
    Platform.environment['AZ_CAPTURE_DIR'] ?? '.screenshots/presence';

const _rootKey = Key('capture-root');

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
  branchName: 'Osu, Oxford Street',
  locationId: 'loc-1',
  category: 'FOOD_BEVERAGE',
  actions: [
    PresenceAction(type: PresenceActionType.menu, label: 'Menu'),
    PresenceAction(
      type: PresenceActionType.tab,
      label: 'Your table bill',
      tabId: 'tab_42',
    ),
    PresenceAction(type: PresenceActionType.pay, label: 'Pay'),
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
  branchName: 'Osu, Oxford Street',
  locationId: 'loc-1',
  staff: PresenceStaffContext(
    employeeId: 'emp_9',
    title: 'Server',
    onShift: true,
  ),
);

Future<void> _shoot(
  WidgetTester tester, {
  required bool dark,
  required String shot,
}) async {
  SharedPreferences.setMockInitialValues({'azaman_theme': dark ? 1 : 0});
  AppConfig.setPresenceOverrideForTest(true);
  addTearDown(() => AppConfig.setPresenceOverrideForTest(null));
  tester.view
    ..physicalSize = const Size(390, 844) * 3
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.runAsync(() async {
    await loadGoldenFonts();
    for (final (family, path) in const [
      ('MaterialIcons', 'test/goldens/fonts/MaterialIcons-Regular.otf'),
      (
        'packages/hugeicons_pro/HugeIconsSolid',
        'test/goldens/fonts/hugeicons-solid.ttf',
      ),
      (
        'packages/hugeicons_pro/HugeIconsStroke',
        'test/goldens/fonts/hugeicons-stroke.ttf',
      ),
    ]) {
      final bytes = await File(path).readAsBytes();
      await (FontLoader(family)..addFont(
            Future<ByteData>.value(
              ByteData.view(Uint8List.fromList(bytes).buffer),
            ),
          ))
          .load();
    }
  });

  final gateway = FakePresenceGateway(
    enforceConsent: true,
    preferences: shot == 'consent'
        ? ServerPresencePreferences.allOff
        : _consented,
    session: switch (shot) {
      'customer' => _customer,
      'staff' => _staff,
      _ => null,
    },
  );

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
      child: RepaintBoundary(
        key: _rootKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: kGoldenFontFamily, useMaterial3: true),
          home: const _HomeTop(),
        ),
      ),
    ),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(HomePersistentHeader)),
  );
  final money = container.read(moneyAccessProvider);
  money.finishUnlock(money.beginUnlock());
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }

  if (shot != 'header') {
    await tester.tap(find.byKey(const ValueKey('home-presence-button')));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_rootKey),
    );
    final image = await boundary.toImage(pixelRatio: 3);
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    final dir = Directory(_outDir)..createSync(recursive: true);
    await File(
      '${dir.path}/${shot}_${dark ? 'dark' : 'light'}.png',
    ).writeAsBytes(png.buffer.asUint8List());
  });
}

/// The top of Home: the mode-coloured upper panel with the real header, and
/// the card-coloured lower ground below it.
class _HomeTop extends ConsumerWidget {
  const _HomeTop();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final dark = theme.colors.isDark;
    return Scaffold(
      backgroundColor: homeLowerFill(dark, theme.cardVariant),
      body: Column(
        children: [
          ColoredBox(
            color: homePanelFill(dark),
            child: HomePanelScope(
              colors: homePanelColors(theme),
              child: SafeArea(
                bottom: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    HomePersistentHeader(
                      onOpenSettings: null,
                      handoff: kAlwaysDismissedAnimation,
                      scrollTint: ValueNotifier<double>(0),
                    ),
                    const SizedBox(height: 260),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

void main() {
  for (final shot in ['header', 'customer', 'staff', 'notfound', 'consent']) {
    for (final dark in [false, true]) {
      testWidgets(
        'presence $shot ${dark ? 'dark' : 'light'}',
        (tester) => _shoot(tester, dark: dark, shot: shot),
        skip: !_capture,
      );
    }
  }
}
