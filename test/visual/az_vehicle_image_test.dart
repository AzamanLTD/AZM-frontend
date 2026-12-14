import 'package:azaman/visual/az_light.dart';
import 'package:azaman/visual/az_lit_image.dart';
import 'package:azaman/visual/az_vehicle_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  String tier = 'full',
  bool reduced = false,
}) async {
  SharedPreferences.setMockInitialValues({'azaman_visual_tier_override': tier});
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        azClockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 13, 12)),
        azTiltSourceProvider.overrideWithValue(const NoTiltSource()),
        // No shader in tests: Full falls back to the Lite look, which is the
        // documented fallback.
        azLitProgramProvider.overrideWith((ref) async => null),
      ],
      child: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: MaterialApp(
          home: Scaffold(body: Center(child: child)),
        ),
      ),
    ),
  );
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('real model shows the matching lit picture, named', (
    tester,
  ) async {
    await _pump(
      tester,
      AzVehicleImage.real(make: 'Toyota', model: 'Voxy', width: 80, height: 50),
    );
    expect(
      find.byKey(const ValueKey('az-vehicle-toyota-voxy')),
      findsOneWidget,
    );
    expect(find.byType(AzLitImage), findsOneWidget);
    final lit = tester.widget<AzLitImage>(find.byType(AzLitImage));
    expect((lit.albedo as AssetImage).assetName, contains('mpv_voxy_albedo'));
    expect((lit.normal as AssetImage).assetName, contains('mpv_voxy_normal'));
    expect((lit.ao as AssetImage).assetName, contains('mpv_voxy_ao'));
    expect(lit.semanticLabel, 'Toyota Voxy');
  });

  testWidgets('generic picture names only the type, not a model', (
    tester,
  ) async {
    await _pump(
      tester,
      AzVehicleImage.generic(type: 'MINIBUS', width: 56, height: 36),
    );
    final lit = tester.widget<AzLitImage>(find.byType(AzLitImage));
    expect(lit.semanticLabel, 'Minibus');
  });

  testWidgets('no picture yet shows the neutral placeholder only', (
    tester,
  ) async {
    await _pump(
      tester,
      AzVehicleImage.real(
        make: 'Nissan',
        model: 'Urvan',
        width: 56,
        height: 36,
      ),
    );
    expect(
      find.byKey(const ValueKey('az-vehicle-placeholder')),
      findsOneWidget,
    );
    expect(find.byType(AzLitImage), findsNothing);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('unknown type in a list shows the placeholder', (tester) async {
    await _pump(tester, AzVehicleImage.generic(type: 'TRUCK', width: 56));
    expect(
      find.byKey(const ValueKey('az-vehicle-placeholder')),
      findsOneWidget,
    );
    expect(find.byType(AzLitImage), findsNothing);
  });

  group('tiers', () {
    Image img(WidgetTester t) => t.widget<Image>(find.byType(Image));

    testWidgets('Still: the plain albedo', (tester) async {
      await _pump(
        tester,
        AzVehicleImage.real(make: 'Toyota', model: 'HiAce', width: 80),
        tier: 'still',
      );
      expect(img(tester).color, isNull);
      expect(
        (img(tester).image as AssetImage).assetName,
        contains('van_hiace_albedo'),
      );
    });

    testWidgets('reduced motion: plain albedo even when Full is chosen', (
      tester,
    ) async {
      await _pump(
        tester,
        AzVehicleImage.real(make: 'Toyota', model: 'HiAce', width: 80),
        tier: 'full',
        reduced: true,
      );
      expect(img(tester).color, isNull);
    });

    testWidgets('Lite: the albedo with one baked multiply', (tester) async {
      await _pump(
        tester,
        AzVehicleImage.real(make: 'Toyota', model: 'HiAce', width: 80),
        tier: 'lite',
      );
      expect(img(tester).color, isNotNull);
      expect(img(tester).colorBlendMode, BlendMode.modulate);
    });

    testWidgets('Full without a shader falls back to the Lite look', (
      tester,
    ) async {
      await _pump(
        tester,
        AzVehicleImage.real(make: 'Toyota', model: 'HiAce', width: 80),
        tier: 'full',
      );
      expect(img(tester).color, isNotNull);
    });
  });
}
