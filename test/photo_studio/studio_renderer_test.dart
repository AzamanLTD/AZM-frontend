// Product Photo Studio: the renderer. One painter draws the edit for both the
// preview and the export, so these tests read real pixels from it.
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/photo_studio/cutout_engine.dart';
import 'package:azaman/photo_studio/studio_models.dart';
import 'package:azaman/photo_studio/studio_renderer.dart';

const _red = Color(0xFFE02020);

Future<ui.Image> _solid(int w, int h, Color c) {
  final bytes = Uint8List(w * h * 4);
  for (var i = 0; i < bytes.length; i += 4) {
    bytes[i] = (c.r * 255).round();
    bytes[i + 1] = (c.g * 255).round();
    bytes[i + 2] = (c.b * 255).round();
    bytes[i + 3] = 255;
  }
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(bytes, w, h, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

/// A disc of product in the middle of a [size] x [size] mask.
Future<ui.Image> _discMask(int size, double radius) {
  final alpha = Uint8List(size * size);
  final c = size / 2;
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final d = math.sqrt((x + 0.5 - c) * (x + 0.5 - c) + (y + 0.5 - c) * (y + 0.5 - c));
      alpha[y * size + x] = d <= radius ? 255 : 0;
    }
  }
  return maskImageFromAlpha(alpha, size, size);
}

Future<Uint8List> _pixels(ui.Image image) async =>
    (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List();

List<int> _at(Uint8List rgba, int w, int x, int y) {
  final o = (y * w + x) * 4;
  return [rgba[o], rgba[o + 1], rgba[o + 2], rgba[o + 3]];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ui.Image photo;
  late ui.Image mask;
  // The disc: centre (100,100), radius 60, so its box is 40..160.
  const disc = Rect.fromLTRB(40, 40, 160, 160);

  setUpAll(() async {
    photo = await _solid(200, 200, _red);
    mask = await _discMask(200, 60);
  });

  StudioScene scene(StudioDocument doc, {Rect bounds = disc}) =>
      StudioScene(photo: photo, mask: mask, subjectBounds: bounds, doc: doc);

  // The product drawn 1:1 in a 200 px frame (the auto fit undone), so photo
  // pixels and frame pixels line up for the assertions.
  const oneToOne = SubjectPlacement(scale: 120 / (kStudioAutoFill * 200));

  test('the product is kept and the background replaces everything else', () async {
    final doc = StudioDocument(
      shadow: const StudioShadow.none(),
      edge: const EdgeSettings(feather: 0),
      placement: oneToOne,
    );
    final image = await renderStudioImage(scene(doc), const Size(200, 200));
    final px = await _pixels(image);
    expect(_at(px, 200, 100, 100), [224, 32, 32, 255], reason: 'centre: the product');
    expect(_at(px, 200, 5, 5), [255, 255, 255, 255], reason: 'corner: the white background');
    expect(_at(px, 200, 100, 30), [255, 255, 255, 255], reason: 'above the disc');
  });

  test('the cut-out is transparent outside the product, with no ghost of the photo', () async {
    for (final shift in [-1.0, 0.0, 1.0]) {
      for (final feather in [0.0, 1.0]) {
        final doc = StudioDocument(edge: EdgeSettings(feather: feather, shift: shift));
        final image = await renderStudioCutout(scene(doc), margin: 0.3);
        final px = await _pixels(image);
        expect(_at(px, image.width, 0, 0)[3], 0, reason: 'far corner, shift $shift feather $feather');
        expect(
          _at(px, image.width, image.width ~/ 2, image.height ~/ 2),
          [224, 32, 32, 255],
          reason: 'centre stays solid, shift $shift feather $feather',
        );
      }
    }
  });

  test('pulling the edge in trims it; pushing it out grows it', () async {
    Future<int> alphaAt(double shift, int x) async {
      final doc = StudioDocument(
        shadow: const StudioShadow.none(),
        background: const StudioBackground.transparent(),
        edge: EdgeSettings(feather: 0.5, shift: shift),
        placement: oneToOne,
      );
      final px = await _pixels(await renderStudioImage(scene(doc), const Size(200, 200)));
      return _at(px, 200, x, 100)[3];
    }

    // The disc's right edge is at x = 160. The edge moves by a little under
    // 1% of the photo's shorter side each way (about 1.7 px here).
    expect(await alphaAt(-1, 159), lessThan(40), reason: 'just inside, pulled in');
    expect(await alphaAt(1, 159), greaterThan(215), reason: 'just inside, pushed out');
    expect(await alphaAt(-1, 150), 255, reason: 'well inside stays solid when pulled in');
    expect(await alphaAt(1, 161), greaterThan(await alphaAt(-1, 161)));
    expect(await alphaAt(1, 175), 0, reason: 'well outside stays clear');
  });

  test('erase removes product; restore brings the photo back', () async {
    const erase = MaskStroke(
      mode: MaskStrokeMode.erase,
      points: [Offset(0.5, 0.5)],
      radius: 0.1,
      hardness: 1,
    );
    const restore = MaskStroke(
      mode: MaskStrokeMode.restore,
      points: [Offset(0.1, 0.1), Offset(0.15, 0.1)],
      radius: 0.05,
      hardness: 1,
    );
    StudioDocument doc(List<MaskStroke> strokes) => StudioDocument(
      strokes: strokes,
      shadow: const StudioShadow.none(),
      edge: const EdgeSettings(feather: 0),
      placement: oneToOne,
    );
    var px = await _pixels(await renderStudioImage(scene(doc([erase])), const Size(200, 200)));
    expect(_at(px, 200, 100, 100), [255, 255, 255, 255], reason: 'erased centre shows the background');
    expect(_at(px, 200, 140, 100), [224, 32, 32, 255], reason: 'the rest of the product stays');

    px = await _pixels(await renderStudioImage(scene(doc([restore])), const Size(200, 200)));
    expect(_at(px, 200, 25, 20), [224, 32, 32, 255], reason: 'restored corner shows the photo');

    // Order matters: erase after restore removes it again.
    const eraseCorner = MaskStroke(
      mode: MaskStrokeMode.erase,
      points: [Offset(0.125, 0.1)],
      radius: 0.1,
      hardness: 1,
    );
    px = await _pixels(
      await renderStudioImage(scene(doc([restore, eraseCorner])), const Size(200, 200)),
    );
    expect(_at(px, 200, 25, 20), [255, 255, 255, 255]);
  });

  test('the product is measured from the finished mask', () async {
    final m = await measureSubject(photo, mask, const StudioDocument());
    expect(m.bounds.left, closeTo(40, 6));
    expect(m.bounds.right, closeTo(160, 6));
    expect(m.bounds.top, closeTo(40, 6));
    expect(m.coverage, closeTo(math.pi * 60 * 60 / (200 * 200), 0.03));

    const wipe = MaskStroke(
      mode: MaskStrokeMode.erase,
      points: [Offset(0.5, 0.5)],
      radius: 0.9,
      hardness: 1,
    );
    final empty = await measureSubject(photo, mask, const StudioDocument(strokes: [wipe]));
    expect(empty.isEmpty, isTrue);
    expect(empty.bounds, const Rect.fromLTWH(0, 0, 200, 200));
  });

  test('automatic fit centres the product and fills most of the frame', () async {
    const doc = StudioDocument(
      shadow: StudioShadow.none(),
      edge: EdgeSettings(feather: 0),
      frame: StudioFrame.landscape,
    );
    final size = StudioFrame.landscape.pixelSize(400);
    expect(size, const Size(400, 300));
    final px = await _pixels(await renderStudioImage(scene(doc), size));
    // Fitted to the height: diameter = 0.82 * 300 = 246, so the disc spans
    // x 77..323 and y 27..273.
    expect(_at(px, 400, 200, 150), [224, 32, 32, 255]);
    expect(_at(px, 400, 200, 40), [224, 32, 32, 255]);
    expect(_at(px, 400, 200, 15), [255, 255, 255, 255]);
    expect(_at(px, 400, 60, 150), [255, 255, 255, 255]);
  });

  test('a contact shadow darkens the surface under the product only', () async {
    final base = StudioDocument(
      edge: const EdgeSettings(feather: 0),
      shadow: const StudioShadow.none(),
      placement: oneToOne,
    );
    final lit = await _pixels(await renderStudioImage(scene(base), const Size(200, 200)));
    final shaded = await _pixels(
      await renderStudioImage(
        scene(base.copyWith(shadow: const StudioShadow(opacity: 0.5, softness: 0.3))),
        const Size(200, 200),
      ),
    );
    // Just below the disc (its bottom is y = 160).
    expect(_at(shaded, 200, 100, 164)[0], lessThan(_at(lit, 200, 100, 164)[0] - 20));
    expect(_at(shaded, 200, 100, 20), [255, 255, 255, 255], reason: 'nothing above the product');
    expect(_at(shaded, 200, 100, 100), [224, 32, 32, 255], reason: 'the product is on top');
  });

  test('a background photo covers the frame; colours and gradients fill it', () async {
    final green = await _solid(50, 80, const Color(0xFF10A040));
    final withPhoto = StudioScene(
      photo: photo,
      mask: mask,
      subjectBounds: disc,
      backgroundPhotos: {'bg': green},
      doc: StudioDocument(
        background: const StudioBackground.photo('bg', blur: 0.6),
        shadow: const StudioShadow.none(),
        placement: oneToOne,
      ),
    );
    var px = await _pixels(await renderStudioImage(withPhoto, const Size(200, 200)));
    expect(_at(px, 200, 3, 3), [16, 160, 64, 255], reason: 'covered edge to edge, blur included');
    expect(_at(px, 200, 197, 197), [16, 160, 64, 255]);

    final gradient = scene(
      StudioDocument(
        background: const StudioBackground.gradient(Color(0xFF000000), Color(0xFFFFFFFF)),
        shadow: const StudioShadow.none(),
        placement: oneToOne,
      ),
    );
    px = await _pixels(await renderStudioImage(gradient, const Size(200, 200)));
    expect(_at(px, 200, 5, 2)[0], lessThan(20));
    expect(_at(px, 200, 5, 197)[0], greaterThan(235));
  });

  test('light and colour change the product, and neutral changes nothing', () async {
    expect(const StudioAdjustments().filter, isNull);
    final brighter = scene(
      StudioDocument(
        adjustments: const StudioAdjustments(brightness: 0.5),
        shadow: const StudioShadow.none(),
        placement: oneToOne,
      ),
    );
    final px = await _pixels(await renderStudioImage(brighter, const Size(200, 200)));
    expect(_at(px, 200, 100, 100)[1], greaterThan(32 + 20));
    expect(_at(px, 200, 5, 5), [255, 255, 255, 255], reason: 'the background is not adjusted');

    final grey = scene(
      StudioDocument(
        adjustments: const StudioAdjustments(saturation: -1),
        shadow: const StudioShadow.none(),
        placement: oneToOne,
      ),
    );
    final g = _at(await _pixels(await renderStudioImage(grey, const Size(200, 200))), 200, 100, 100);
    expect((g[0] - g[1]).abs(), lessThan(3));
    expect((g[1] - g[2]).abs(), lessThan(3));
  });

  test('frame points map to the photo and back, through scale and rotation', () {
    const frame = Size(300, 300);
    final t = SubjectTransform.of(
      frame,
      const Size(200, 200),
      disc,
      const SubjectPlacement(scale: 1.4, offset: Offset(0.1, -0.05), rotation: 0.6),
    );
    for (final p in const [Offset(100, 100), Offset(40, 160), Offset(0, 0)]) {
      final back = t.toPhoto(t.toFrame(p));
      expect(back.dx, closeTo(p.dx, 1e-6));
      expect(back.dy, closeTo(p.dy, 1e-6));
    }
    expect(t.toFrame(disc.center), const Offset(180, 135));
  });

  test('an edit survives a save and a load', () {
    const doc = StudioDocument(
      strokes: [
        MaskStroke(mode: MaskStrokeMode.restore, points: [Offset(0.25, 0.5), Offset(0.3, 0.55)], radius: 0.04, hardness: 0.3),
      ],
      edge: EdgeSettings(feather: 0.6, shift: -0.4),
      background: StudioBackground.photo('mine', blur: 0.5, dim: 0.2),
      shadow: StudioShadow(kind: StudioShadowKind.drop, opacity: 0.4, softness: 0.7, distance: 0.2),
      adjustments: StudioAdjustments(brightness: 0.1, contrast: -0.2, saturation: 0.3, warmth: 0.4),
      frame: StudioFrame.portrait,
      placement: SubjectPlacement(scale: 1.2, offset: Offset(0.05, -0.1), rotation: 0.3),
    );
    final back = StudioDocument.fromJson(doc.toJson());
    expect(back.strokes.single.mode, MaskStrokeMode.restore);
    expect(back.strokes.single.points, const [Offset(0.25, 0.5), Offset(0.3, 0.55)]);
    expect(back.edge, doc.edge);
    expect(back.background, doc.background);
    expect(back.shadow, doc.shadow);
    expect(back.adjustments, doc.adjustments);
    expect(back.frame, StudioFrame.portrait);
    expect(back.placement, doc.placement);
    // Rubbish in, defaults out.
    expect(StudioDocument.fromJson('nope').frame, StudioFrame.square);
    expect(StudioDocument.fromJson({'strokes': [{'points': [1]}]}).strokes, isEmpty);
  });
}
