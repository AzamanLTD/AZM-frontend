// Capture evidence for the Home Recent cue and the sonar button
// (owner direction, 8 Dec 2026):
//
//   rest      — Home at rest: the Recent pill with its down arrow (and, on a
//               phone where Recent sits below the fold, the floating copy
//               above the nav band); the sonar button in the header.
//   scanning  — the sonar preview mid-sweep: rings ripple from the button.
//   card      — after the sweep: the honest "Nearby stores are coming" card
//               at the front of the reminder deck.
//
// Sizes: 360x640 (small) and 390x844 (regular), light and dark.

import 'dart:io';
import 'dart:typed_data';

import 'package:azaman/models/notification_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/hologram_provider.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/home_screen.dart';
import 'dart:ui' show ImageByteFormat;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../support/money_access_test_support.dart';

const _rootKey = ValueKey('home-header-capture-root');
const _sizes = [Size(360, 640), Size(390, 844)];

bool _fontsLoaded = false;
Future<void> _loadFace(String family, String path) async {
  final bytes = await File(path).readAsBytes();
  final loader = FontLoader(family)
    ..addFont(
      Future<ByteData>.value(ByteData.view(Uint8List.fromList(bytes).buffer)),
    );
  await loader.load();
}

Future<void> _loadFonts() async {
  if (_fontsLoaded) return;
  await _loadFace('Inter', 'assets/fonts/Inter-Variable.ttf');
  // Package icons resolve under the package-qualified family key —
  // the bare family name leaves tofu squares in the captures.
  await _loadFace(
    'packages/hugeicons_pro/HugeIconsSolid',
    'test/goldens/fonts/hugeicons-solid.ttf',
  );
  await _loadFace(
    'packages/hugeicons_pro/HugeIconsStroke',
    'test/goldens/fonts/hugeicons-stroke.ttf',
  );
  await _loadFace(
    'MaterialIcons',
    'test/goldens/fonts/MaterialIcons-Regular.otf',
  );
  _fontsLoaded = true;
}

class _SeededNotifications extends NotificationNotifier {
  _SeededNotifications(super.ref, List<AppNotification> seed) {
    state = seed;
  }
}

Future<void> _pumpHome(
  WidgetTester tester, {
  required AzamanTheme theme,
  required Size surface,
}) async {
  SharedPreferences.setMockInitialValues({
    'has_seen_flippable_card_hint': true,
    'azaman_theme': theme == AzamanTheme.dark ? 1 : 0,
  });
  await tester.runAsync(_loadFonts);
  await tester.binding.setSurfaceSize(surface);
  final container = ProviderContainer(
    overrides: [
      unlockedMoneyAccess(),
      authProvider.overrideWith((ref) => AuthProvider()),
      unreadCountProvider.overrideWith((ref) => 0),
      balanceDataProvider.overrideWith(
        (ref) => const BalanceData(availableBalance: 100),
      ),
      oracleRateProvider.overrideWith((ref) => 1.0),
      notificationProvider.overrideWith(
        (ref) => _SeededNotifications(ref, const []),
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: Consumer(
        builder: (context, ref, _) {
          final bg = ref.watch(themeProvider.select((t) => t.colors.surface));
          // The capture boundary wraps the WHOLE app: the notification
          // centre mounts in the root overlay (an ancestor of Home's
          // Scaffold), so a Home-only boundary would crop it. The
          // opaque themed surface sits INSIDE the boundary — toImage()
          // rasterises only this subtree.
          return RepaintBoundary(
            key: _rootKey,
            child: ColoredBox(
              color: bg,
              child: MaterialApp(
                theme: ThemeProvider.getThemeData(theme),
                // The notification centre mounts in the ROOT overlay
                // (above home's own MediaQuery wrapper) — override the
                // window there too, exactly as production does with one
                // real window.
                // The shell's floating nav pill (48 high on a 16 gutter)
                // publishes its height as the bottom padding; a stand-in
                // pill is drawn where it sits so the captures read true.
                builder: (context, child) => MediaQuery(
                  data: MediaQueryData(
                    size: surface,
                    padding: const EdgeInsets.only(bottom: 64),
                  ),
                  child: Stack(
                    children: [
                      child!,
                      Positioned(
                        left: 60,
                        right: 60,
                        bottom: 16,
                        height: 48,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: const Color(0xFF2A2A2E),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                home: Scaffold(body: AzamanHomePage(onOpenSettings: () {})),
              ),
            ),
          );
        },
      ),
    ),
  );
  // Entrance choreography drains (bounded — no repeating controllers
  // are waited on).
  for (var t = 0; t < 600; t += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Captures the WHOLE window (the notification centre lives in the root
/// overlay, an ancestor of Home's Scaffold — a Home-only boundary would
/// crop it). The opaque themed surface sits INSIDE the boundary.
Future<Uint8List> _capture(
  WidgetTester tester,
  String name, {
  required AzamanTheme theme,
  required int imgW,
  required int imgH,
}) async {
  late Uint8List rgba;
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_rootKey),
    );
    final image = await boundary.toImage(pixelRatio: 2.0);
    final png = (await image.toByteData(format: ImageByteFormat.png))!;
    final dir = Directory('.screenshots/home_recent_sonar')
      ..createSync(recursive: true);
    await File('${dir.path}/$name.png').writeAsBytes(png.buffer.asUint8List());
    rgba = (await image.toByteData(
      format: ImageByteFormat.rawRgba,
    ))!.buffer.asUint8List();
  });
  // Every pixel opaque: the capture must never composite over a clear
  // buffer.
  for (var i = 3; i < rgba.length; i += 4) {
    expect(
      rgba[i],
      255,
      reason: '$name: capture must be fully opaque (pixel ${(i - 3) ~/ 4})',
    );
  }
  expect(
    rgba.length,
    imgW * 2 * imgH * 2 * 4,
    reason: '$name: unexpected raster dimensions',
  );
  return rgba;
}

void main() {
  for (final size in _sizes) {
    for (final theme in [AzamanTheme.light, AzamanTheme.dark]) {
      final tag = '${size.width.toInt()}x${size.height.toInt()}_${theme.name}';
      testWidgets('recent cue + sonar $tag', (tester) async {
        await _pumpHome(tester, theme: theme, surface: size);
        final w = size.width.toInt();
        final h = size.height.toInt();
        await _capture(tester, 'rest_$tag', theme: theme, imgW: w, imgH: h);

        final sonar = find.byKey(const ValueKey('home-sonar-preview'));
        expect(sonar, findsOneWidget);
        await tester.tap(sonar);
        await tester.pump(const Duration(milliseconds: 500));
        await _capture(tester, 'scanning_$tag', theme: theme, imgW: w, imgH: h);

        for (var t = 0; t < 2000; t += 50) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(find.text('Nearby stores are coming'), findsOneWidget);
        await _capture(tester, 'card_$tag', theme: theme, imgW: w, imgH: h);
        await tester.binding.setSurfaceSize(null);
      });
    }
  }
}
