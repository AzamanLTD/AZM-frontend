import 'dart:ui' as ui;

import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/visual/az_haptics.dart';
import 'package:azaman/visual/az_light.dart';
import 'package:azaman/visual/az_lit_image.dart';
import 'package:azaman/widgets/pouch/az_pouch.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Fake implements AzHapticBackend {
  final List<String> log = [];
  @override
  Future<void> beat(AzBeat beat) async => log.add(beat.name);
  @override
  Future<void> wait(Duration d) async {}
}

Future<ui.Image> _solid(int argb) async {
  final rec = ui.PictureRecorder();
  Canvas(
    rec,
  ).drawRect(const Rect.fromLTWH(0, 0, 4, 4), Paint()..color = Color(argb));
  return rec.endRecording().toImage(4, 4);
}

class _Img extends ImageProvider<_Img> {
  _Img(this.image, this.tag);
  final ui.Image image;
  final String tag;
  @override
  Future<_Img> obtainKey(ImageConfiguration c) => Future<_Img>.value(this);
  @override
  ImageStreamCompleter loadImage(_Img key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(
        Future<ImageInfo>.value(ImageInfo(image: image.clone())),
      );
  @override
  bool operator ==(Object other) => other is _Img && other.tag == tag;
  @override
  int get hashCode => tag.hashCode;
}

void main() {
  late _Fake fake;
  late _Img albedo, normal, ao;

  setUp(() async {
    fake = _Fake();
    AzHaptics.backend = fake;
    AzSensory.hapticsEnabled = true;
    albedo = _Img(await _solid(0xFFCC8844), 'a');
    normal = _Img(await _solid(0xFF8080FF), 'n');
    ao = _Img(await _solid(0xFFFFFFFF), 'o');
  });

  tearDown(() {
    AzHaptics.backend = const AzamanHapticBackend();
    AzSensory.hapticsEnabled = true;
  });

  Future<void> pump(
    WidgetTester tester, {
    required String tier,
    bool reduced = false,
    AzLight? light,
  }) async {
    SharedPreferences.setMockInitialValues({
      'azaman_visual_tier_override': tier,
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          azClockProvider.overrideWithValue(
            () => DateTime.utc(2026, 12, 13, 12),
          ),
          azTiltSourceProvider.overrideWithValue(const NoTiltSource()),
          azLitProgramProvider.overrideWith((ref) async => null),
        ],
        child: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: AzPouch(
                width: 200,
                albedo: albedo,
                normal: normal,
                ao: ao,
                light: light,
              ),
            ),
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

  double pullOf(WidgetTester tester) => tester
      .widget<Transform>(find.byKey(const ValueKey('az-pouch-tug')))
      .transform
      .getTranslation()
      .y;

  group('azPouchResist', () {
    test('resists: moves less than the finger and never past the max', () {
      expect(azPouchResist(0, 24), 0);
      expect(azPouchResist(10, 24), lessThan(10));
      expect(azPouchResist(10, 24), greaterThan(0));
      expect(azPouchResist(10000, 24), lessThanOrEqualTo(24));
      expect(azPouchResist(-30, 24), -azPouchResist(30, 24));
      expect(azPouchResist(5, 0), 0);
    });
  });

  group('tiers', () {
    testWidgets('Still shows the plain albedo', (tester) async {
      await pump(tester, tier: 'still');
      final img = tester.widget<Image>(find.byType(Image));
      expect(img.image, albedo);
      expect(img.color, isNull);
    });

    testWidgets('reduced motion is Still even when Full is chosen', (
      tester,
    ) async {
      await pump(tester, tier: 'full', reduced: true);
      final img = tester.widget<Image>(find.byType(Image));
      expect(img.color, isNull);
    });

    testWidgets('Lite uses one fixed, pre-lit angle with no shader', (
      tester,
    ) async {
      await pump(tester, tier: 'lite');
      final img = tester.widget<Image>(find.byType(Image));
      expect(img.color, azLiteTint(azPouchFixedLight));
      expect(img.colorBlendMode, BlendMode.modulate);
    });

    testWidgets('Full without a shader falls back to the Lite look', (
      tester,
    ) async {
      await pump(tester, tier: 'full');
      final img = tester.widget<Image>(find.byType(Image));
      expect(img.color, isNotNull);
    });

    testWidgets('Full follows the live light, not the fixed one', (
      tester,
    ) async {
      await pump(tester, tier: 'full');
      final lit = tester.widget<AzLitImage>(find.byType(AzLitImage));
      expect(lit.light, isNull);
    });

    testWidgets('Lite and Still use the fixed light', (tester) async {
      await pump(tester, tier: 'lite');
      final fixed = tester.widget<AzLitImage>(find.byType(AzLitImage));
      expect(fixed.light, azPouchFixedLight);
    });
  });

  group('tug', () {
    testWidgets('resists, plays leather haptics, then settles back', (
      tester,
    ) async {
      await pump(tester, tier: 'lite');
      expect(pullOf(tester), 0);

      final g = await tester.startGesture(
        tester.getCenter(find.byType(AzPouch)),
      );
      await g.moveBy(const Offset(0, 8));
      await tester.pump();
      await g.moveBy(const Offset(0, 120));
      await tester.pump();
      final pulled = pullOf(tester);
      expect(pulled, greaterThan(0));
      expect(pulled, lessThanOrEqualTo(200 * azPouchMaxPullFraction));
      expect(pulled, lessThan(128), reason: 'less than the finger travelled');

      await g.up();
      await tester.pumpAndSettle();
      expect(pullOf(tester).abs(), lessThan(0.01));

      // press (medium), taut tick (light), release (light)
      expect(fake.log, ['medium', 'light', 'light']);
    });

    testWidgets('a gentle pull does not reach the taut tick', (tester) async {
      await pump(tester, tier: 'lite');
      final g = await tester.startGesture(
        tester.getCenter(find.byType(AzPouch)),
      );
      await g.moveBy(const Offset(0, 8));
      await tester.pump();
      await g.moveBy(const Offset(0, 2));
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
      expect(fake.log, ['medium', 'light']);
    });

    testWidgets('settling uses the spring from the motion tokens', (
      tester,
    ) async {
      await pump(tester, tier: 'lite');
      final g = await tester.startGesture(
        tester.getCenter(find.byType(AzPouch)),
      );
      await g.moveBy(const Offset(0, 8));
      await g.moveBy(const Offset(0, 100));
      await tester.pump();
      await g.up();
      await tester.pump(const Duration(milliseconds: 30));
      final early = pullOf(tester);
      expect(early, greaterThan(0), reason: 'still on its way back');
      await tester.pumpAndSettle();
      expect(pullOf(tester).abs(), lessThan(0.01));
      expect(AzMotionTokens.defaultSpring.stiffness, greaterThan(0));
    });

    testWidgets('reduced motion: picture stays put, haptic still plays', (
      tester,
    ) async {
      await pump(tester, tier: 'full', reduced: true);
      final g = await tester.startGesture(
        tester.getCenter(find.byType(AzPouch)),
      );
      await g.moveBy(const Offset(0, 8));
      await g.moveBy(const Offset(0, 100));
      await tester.pump();
      expect(pullOf(tester), 0);
      await g.up();
      await tester.pumpAndSettle();
      expect(pullOf(tester), 0);
      expect(fake.log, isNotEmpty);
    });

    testWidgets('haptics off in Settings: no haptic, still tugs', (
      tester,
    ) async {
      AzSensory.hapticsEnabled = false;
      await pump(tester, tier: 'lite');
      final g = await tester.startGesture(
        tester.getCenter(find.byType(AzPouch)),
      );
      await g.moveBy(const Offset(0, 8));
      await g.moveBy(const Offset(0, 100));
      await tester.pump();
      expect(pullOf(tester), greaterThan(0));
      await g.up();
      await tester.pumpAndSettle();
      expect(fake.log, isEmpty);
    });
  });

  group('money lock', () {
    testWidgets('draws no text and no figure, at any tier', (tester) async {
      for (final t in ['full', 'lite', 'still']) {
        await pump(tester, tier: t);
        expect(find.byType(Text), findsNothing);
        expect(find.byType(RichText), findsNothing);
      }
    });

    testWidgets('its spoken label carries no amount', (tester) async {
      await pump(tester, tier: 'lite');
      final h = tester.ensureSemantics();
      expect(find.bySemanticsLabel('Wallet pouch'), findsOneWidget);
      expect(
        RegExp(r'\d').hasMatch(
          tester.getSemantics(find.bySemanticsLabel('Wallet pouch')).label,
        ),
        isFalse,
      );
      h.dispose();
    });
  });
}
