// What the studio hands over: the picture and the cut-out, as real files.

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:azaman/photo_studio/studio_export.dart';
import 'package:azaman/photo_studio/studio_models.dart';
import 'package:azaman/photo_studio/studio_renderer.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'studio_test_scenes.dart';

Future<StudioScene> sceneWith(StudioDocument doc, {bool cover = false}) async {
  final s = await redBoxScene();
  return StudioScene(
    photo: s.photo,
    mask: s.mask,
    subjectBounds: s.product,
    doc: doc,
    cover: cover,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the picture is a JPEG at the frame size: product in the middle, background around it',
    () async {
      final scene = await sceneWith(
        const StudioDocument(
          background: StudioBackground.solid(Color(0xFF1040C0)),
          shadow: StudioShadow.none(),
        ),
      );
      final out = await encodeStudio(scene, longSide: 400);
      expect(out.pictureIsPng, isFalse);
      expect(out.picture.sublist(0, 3), [
        0xFF,
        0xD8,
        0xFF,
      ], reason: 'JPEG signature');
      expect((out.width, out.height), (400, 400));

      final decoded = img.decodeJpg(out.picture)!;
      expect((decoded.width, decoded.height), (400, 400));
      final middle = decoded.getPixel(200, 200),
          corner = decoded.getPixel(8, 8);
      expect(middle.r, greaterThan(190));
      expect(middle.b, lessThan(70));
      expect(corner.b, greaterThan(170));
      expect(corner.r, lessThan(50));
    },
  );

  test('each frame exports at its own shape', () async {
    for (final (frame, w, h) in [
      (StudioFrame.square, 400, 400),
      (StudioFrame.landscape, 400, 300),
      (StudioFrame.portrait, 320, 400),
    ]) {
      final scene = await sceneWith(StudioDocument(frame: frame));
      final out = await encodeStudio(scene, longSide: 400, withCutout: false);
      expect((out.width, out.height), (w, h), reason: frame.name);
      final decoded = img.decodeJpg(out.picture)!;
      expect((decoded.width, decoded.height), (w, h), reason: frame.name);
    }
  });

  test(
    'a transparent background exports as a PNG that is really transparent',
    () async {
      final scene = await sceneWith(
        const StudioDocument(
          background: StudioBackground.transparent(),
          shadow: StudioShadow.none(),
        ),
      );
      final out = await encodeStudio(scene, longSide: 300);
      expect(out.pictureIsPng, isTrue);
      expect(out.picture.sublist(1, 4), 'PNG'.codeUnits);
      final decoded = img.decodePng(out.picture)!;
      expect(decoded.getPixel(5, 5).a, 0);
      expect(decoded.getPixel(150, 150).a, 255);
    },
  );

  test('the cut-out is the product alone, cropped to it, on nothing', () async {
    final scene = await sceneWith(const StudioDocument());
    final out = await encodeStudio(scene, longSide: 300);
    final cutout = img.decodePng(out.cutout!)!;
    // The product is 80 x 100 in the photo; the cut-out adds a small margin.
    expect(cutout.width, inInclusiveRange(84, 96));
    expect(cutout.height, inInclusiveRange(104, 116));
    expect(cutout.getPixel(1, 1).a, 0);
    final middle = cutout.getPixel(cutout.width ~/ 2, cutout.height ~/ 2);
    expect(middle.a, 255);
    expect(middle.r, greaterThan(190));
  });

  test('a photo kept whole has no cut-out, and fills the frame', () async {
    final s = await redBoxScene();
    final scene = StudioScene(
      photo: s.photo,
      mask: s.mask,
      subjectBounds: ui.Rect.fromLTWH(
        0,
        0,
        s.photo.width.toDouble(),
        s.photo.height.toDouble(),
      ),
      doc: const StudioDocument(),
      cover: true,
    );
    final out = await encodeStudio(scene, longSide: 300);
    expect(out.cutout, isNull);
  });

  test(
    'exporting writes the files and a record of the edit without the stroke points',
    () async {
      final dir = await Directory.systemTemp.createTemp('studio-export-test');
      addTearDown(() => dir.delete(recursive: true));
      final scene = await sceneWith(
        const StudioDocument(
          frame: StudioFrame.landscape,
          strokes: [
            MaskStroke(
              mode: MaskStrokeMode.erase,
              points: [Offset(0.1, 0.1), Offset(0.2, 0.2)],
              radius: 0.02,
            ),
          ],
        ),
      );
      final out = await exportStudio(
        scene,
        directory: dir,
        engineId: 'plain-background',
        longSide: 320,
      );
      expect(out.picture.path, endsWith('.jpg'));
      expect(await out.picture.length(), greaterThan(500));
      expect(out.cutout!.path, endsWith('-cutout.png'));
      expect(await out.cutout!.length(), greaterThan(100));
      expect((out.pictureWidth, out.pictureHeight), (320, 240));
      expect(out.engineId, 'plain-background');
      expect(out.edit['engine'], 'plain-background');
      expect(out.edit['frame'], 'landscape');
      expect(out.edit['brushStrokes'], 1);
      expect(out.edit.containsKey('strokes'), isFalse);
      // The default export is the documented size.
      expect(kStudioExportLongSide, 1600);
    },
  );

  test('the record of the edit does not carry a file path from this phone', () {
    const path = '/data/user/0/app/files/photo_studio/backdrops/counter.jpg';
    final record = studioEditRecord(
      const StudioDocument(
        background: StudioBackground.photo(path, blur: 0.2, dim: 0.1),
      ),
      engineId: 'manual',
    );
    expect(jsonEncode(record), isNot(contains('backdrops')));
    expect(record['background'], {'kind': 'photo', 'blur': 0.2, 'dim': 0.1});
  });
}
