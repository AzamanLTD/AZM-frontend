// Goldens for the marketplace portholes: the row in each tier, light and
// dark, and the five scenes large for close inspection. Regenerate only
// deliberately, with the pinned Flutter version, and inspect the pictures.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/portholes/porthole_glass.dart';
import 'package:azaman/marketplace/portholes/porthole_row.dart';
import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/visual/az_light.dart';
import 'package:azaman/visual/az_tier.dart';

import '../golden_harness.dart';

Widget _row(AzTier tier, bool dark) => ProviderScope(
  // No sensor and a fixed clock: Full shows the sun-placed glint, and the sun
  // is placed by the time of day, so without a fixed time the picture would
  // change with the hour the suite runs.
  overrides: [
    azTiltSourceProvider.overrideWithValue(const NoTiltSource()),
    azClockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 15, 12)),
  ],
  child: ColoredBox(
    color: dark ? const Color(0xFF0B0D12) : Colors.white,
    child: PortholeRow(
      tierOverride: tier,
      ink: dark ? Colors.white : const Color(0xFF14171F),
      mutedInk: dark ? Colors.white70 : Colors.black54,
      accent: const Color(0xFF0B4EA2),
      isDark: dark,
      onOpen: (_, _) {},
    ),
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(PortholeShaders.reset);

  for (final tier in AzTier.values) {
    for (final dark in [false, true]) {
      final name = 'portholes_row_${tier.name}_${dark ? 'dark' : 'light'}';
      testWidgets(name, (tester) async {
        await pumpGoldenSurface(
          tester,
          brightness: dark ? Brightness.dark : Brightness.light,
          surfaceSize: const Size(360, 150),
          home: Scaffold(
            backgroundColor: dark ? const Color(0xFF0B0D12) : Colors.white,
            body: RepaintBoundary(
              key: const ValueKey('golden-target'),
              child: _row(tier, dark),
            ),
          ),
        );
        if (tier == AzTier.full) {
          // The glass shader loads outside the fake clock: wait for it.
          await tester.runAsync(() async {
            await PortholeShaders.glass();
            await Future<void>.delayed(Duration.zero);
          });
          await tester.pump();
        }
        // Full and Lite are captured mid-burst, which is deterministic.
        await tester.pump(const Duration(milliseconds: 800));
        await expectLater(
          find.byKey(const ValueKey('golden-target')),
          matchesGoldenFile('$name.png'),
        );
        await tester.pumpAndSettle(const Duration(milliseconds: 200));
      });
    }
  }

  testWidgets('portholes_scenes_large_still', (tester) async {
    await pumpGoldenSurface(
      tester,
      brightness: Brightness.light,
      surfaceSize: const Size(900, 200),
      home: Scaffold(
        backgroundColor: Colors.white,
        body: RepaintBoundary(
          key: const ValueKey('golden-target'),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              for (final v in PortholeVertical.values)
                PortholeDisc(
                  vertical: v,
                  isDark: false,
                  size: 160,
                  animated: false,
                ),
            ],
          ),
        ),
      ),
    );
    await expectLater(
      find.byKey(const ValueKey('golden-target')),
      matchesGoldenFile('portholes_scenes_large_still.png'),
    );
  });
}
