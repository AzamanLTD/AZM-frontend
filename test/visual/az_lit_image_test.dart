import 'dart:async';
import 'dart:ui' as ui;

import 'package:azaman/visual/az_light.dart';
import 'package:azaman/visual/az_lit_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Behaviour tests, not pixel goldens: the shader path is only checked for
/// which branch is taken (a golden would differ between machines, and no
/// Linux goldens are stored for this widget).

Future<ui.Image> _solid(int argb, {int w = 4, int h = 4}) async {
  final rec = ui.PictureRecorder();
  Canvas(rec).drawRect(
    Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    Paint()..color = Color(argb),
  );
  return rec.endRecording().toImage(w, h);
}

class _Img extends ImageProvider<_Img> {
  _Img(this.image, this.tag);
  final ui.Image image;
  final String tag;

  @override
  Future<_Img> obtainKey(ImageConfiguration configuration) =>
      Future<_Img>.value(this);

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

class _Broken extends ImageProvider<_Broken> {
  @override
  Future<_Broken> obtainKey(ImageConfiguration c) =>
      Future<_Broken>.value(this);
  @override
  ImageStreamCompleter loadImage(_Broken key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(Future<ImageInfo>.error(StateError('bad')));
}

void main() {
  late _Img albedo, normal, ao;

  setUp(() async {
    albedo = _Img((await _solid(0xFFCC8844)), 'albedo');
    normal = _Img((await _solid(0xFF8080FF)), 'normal');
    ao = _Img((await _solid(0xFFFFFFFF)), 'ao');
  });

  Future<void> pump(
    WidgetTester tester, {
    required String tier,
    bool reduced = false,
    ProviderListenable<dynamic>? unused,
    FutureOr<ui.FragmentProgram?> Function()? program,
    ImageProvider? normalOverride,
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
          if (program != null)
            azLitProgramProvider.overrideWith((ref) async => program()),
        ],
        child: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: AzLitImage(
                albedo: albedo,
                normal: normalOverride ?? normal,
                ao: ao,
                width: 40,
                height: 40,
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

  Image imageWidget(WidgetTester tester) =>
      tester.widget<Image>(find.byType(Image));

  testWidgets('Still shows the plain albedo', (tester) async {
    await pump(tester, tier: 'still');
    final img = imageWidget(tester);
    expect(img.image, albedo);
    expect(img.color, isNull);
    expect(
      find
          .byType(CustomPaint)
          .evaluate()
          .where(
            (e) =>
                e.widget is CustomPaint &&
                (e.widget as CustomPaint).painter is AzLitPainter,
          ),
      isEmpty,
    );
  });

  testWidgets(
    'reduced motion shows the plain albedo even when Full is chosen',
    (tester) async {
      await pump(tester, tier: 'full', reduced: true);
      final img = imageWidget(tester);
      expect(img.image, albedo);
      expect(img.color, isNull);
    },
  );

  testWidgets('Lite shows the albedo with one baked multiply, no shader', (
    tester,
  ) async {
    await pump(tester, tier: 'lite');
    final img = imageWidget(tester);
    expect(img.image, albedo);
    expect(img.colorBlendMode, BlendMode.modulate);
    expect(img.color, azLiteTint(lightForTimeNoon()));
    expect(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is AzLitPainter,
      ),
      findsNothing,
    );
  });

  testWidgets(
    'Full falls back to the Lite look when the shader fails to load',
    (tester) async {
      await pump(tester, tier: 'full', program: () => null);
      final img = imageWidget(tester);
      expect(img.image, albedo);
      expect(img.colorBlendMode, BlendMode.modulate);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Full falls back when the shader loader throws', (tester) async {
    await pump(tester, tier: 'full', program: () => throw StateError('no gpu'));
    expect(imageWidget(tester).image, albedo);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a map that fails to decode leaves the Lite look, no crash', (
    tester,
  ) async {
    await pump(tester, tier: 'full', normalOverride: _Broken());
    expect(imageWidget(tester).image, albedo);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Full with the real shader paints through AzLitPainter', (
    tester,
  ) async {
    ui.FragmentProgram? program;
    try {
      program = await ui.FragmentProgram.fromAsset(azLitShaderAsset);
    } catch (_) {
      program = null;
    }
    if (program == null) {
      markTestSkipped('shader asset could not be compiled in this environment');
      return;
    }
    await pump(tester, tier: 'full', program: () => program);
    expect(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is AzLitPainter,
      ),
      findsOneWidget,
    );
    expect(find.byType(Image), findsNothing);
  });

  group('azLiteTint', () {
    test('is dimmer and bluer at night than at noon', () {
      final noon = azLiteTint(lightForTimeNoon());
      final night = azLiteTint(lightForTime(DateTime.utc(2026, 12, 13, 1)));
      expect(night.r, lessThan(noon.r));
      expect(night.b - night.r, greaterThan(noon.b - noon.r));
    });
    test('never exceeds white', () {
      final t = azLiteTint(AzLight.neutral);
      expect(t.r, lessThanOrEqualTo(1));
      expect(t.a, 1);
    });
  });
}

AzLight lightForTimeNoon() => lightForTime(DateTime.utc(2026, 12, 13, 12));
