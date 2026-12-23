// The editor's state: history, live changes, the brush, engines and their
// fallbacks.

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:azaman/photo_studio/cutout_engine.dart';
import 'package:azaman/photo_studio/studio_controller.dart';
import 'package:azaman/photo_studio/studio_models.dart';
import 'package:azaman/photo_studio/studio_renderer.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'studio_test_scenes.dart';

Future<PhotoStudioController> opened(
  List<CutoutEngine> engines, {
  bool autoCutOut = true,
  int bakeAfterStrokes = 48,
  int historyLimit = 60,
}) async {
  final scene = await redBoxScene();
  scene.mask.dispose();
  final controller = PhotoStudioController(
    engines: engines,
    bakeAfterStrokes: bakeAfterStrokes,
    historyLimit: historyLimit,
  );
  await controller.openImage(scene.photo, autoCutOut: autoCutOut);
  return controller;
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 60));

void stroke(
  PhotoStudioController c,
  List<Offset> points, {
  MaskStrokeMode mode = MaskStrokeMode.erase,
}) {
  c.strokeStart(points.first, mode: mode, radius: 0.06, hardness: 1);
  for (final p in points.skip(1)) {
    c.strokeAdd(p);
  }
  c.strokeEnd();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('opening a photo', () {
    test(
      'the best available engine cuts it out, and that is not an undo step',
      () async {
        final auto = FakeEngine('auto');
        final c = await opened([
          auto,
          FakeEngine('plain'),
          const ManualCutoutEngine(),
        ]);
        expect(c.hasPhoto, isTrue);
        expect(c.engineId, 'auto');
        expect(auto.calls, 1);
        expect(c.canUndo, isFalse);
        expect(c.isDirty, isFalse);
        expect(c.snapshot!.bounds.left, closeTo(60, 3));
        expect(c.snapshot!.bounds.bottom, closeTo(150, 3));
        expect(c.snapshot!.keepsWholePhoto, isFalse);
        expect(c.notice, isNull);
        c.dispose();
      },
    );

    test(
      'an engine this phone cannot run is skipped and not offered',
      () async {
        final auto = FakeEngine('auto', available: false);
        final plain = FakeEngine('plain');
        final c = await opened([auto, plain, const ManualCutoutEngine()]);
        expect(auto.calls, 0);
        expect(c.engineId, 'plain');
        expect(c.availableEngines.map((e) => e.id), ['plain', 'manual']);
        c.dispose();
      },
    );

    test(
      'when the preferred engine fails, the next one runs and staff are told why',
      () async {
        final auto = FakeEngine(
          'auto',
          failure: 'The cut-out tool is still downloading.',
        );
        final plain = FakeEngine('plain');
        final c = await opened([auto, plain, const ManualCutoutEngine()]);
        expect(c.engineId, 'plain');
        expect(c.notice, 'The cut-out tool is still downloading.');
        expect(c.snapshot!.isEmpty, isFalse);
        c.dispose();
      },
    );

    test('an engine that finds nothing is passed over for the next', () async {
      final auto = FakeEngine('auto', box: null);
      final plain = FakeEngine('plain');
      final c = await opened([auto, plain, const ManualCutoutEngine()]);
      expect(c.engineId, 'plain');
      expect(c.snapshot!.isEmpty, isFalse);
      c.dispose();
    });

    test(
      'when nothing finds a product, the whole photo is kept and staff are told',
      () async {
        final c = await opened([
          FakeEngine('auto', box: null),
          FakeEngine('plain', box: null),
          const ManualCutoutEngine(),
        ]);
        expect(c.engineId, 'manual');
        expect(c.snapshot!.keepsWholePhoto, isTrue);
        expect(c.notice, contains('could not be found'));
        expect(c.scene!.cover, isTrue);
        c.dispose();
      },
    );

    test(
      'a file that is not a picture is refused with a sentence, not a crash',
      () async {
        final c = PhotoStudioController(engines: [const ManualCutoutEngine()]);
        final ok = await c.openBytes(Uint8List.fromList(List.filled(64, 7)));
        expect(ok, isFalse);
        expect(c.hasPhoto, isFalse);
        expect(c.loadError, isNotNull);
        expect(c.busy, isFalse);
        c.dispose();
      },
    );
  });

  group('history', () {
    test('one change is one undo step, and redo brings it back', () async {
      final c = await opened([FakeEngine('auto'), const ManualCutoutEngine()]);
      c.apply((d) => d.copyWith(frame: StudioFrame.portrait));
      expect(c.doc.frame, StudioFrame.portrait);
      expect(c.canUndo, isTrue);
      c.undo();
      expect(c.doc.frame, StudioFrame.square);
      expect(c.canUndo, isFalse);
      expect(c.canRedo, isTrue);
      c.redo();
      expect(c.doc.frame, StudioFrame.portrait);
      c.dispose();
    });

    test(
      'a slider dragged through many values is still one undo step',
      () async {
        final c = await opened([
          FakeEngine('auto'),
          const ManualCutoutEngine(),
        ]);
        for (var i = 1; i <= 30; i++) {
          c.preview(
            (d) => d.copyWith(
              adjustments: d.adjustments.copyWith(brightness: i / 30),
            ),
          );
        }
        expect(c.doc.adjustments.brightness, 1);
        c.commitPreview();
        expect(c.canUndo, isTrue);
        c.undo();
        expect(c.doc.adjustments.brightness, 0);
        expect(c.canUndo, isFalse);
        c.dispose();
      },
    );

    test('a change that ends where it began leaves no undo step', () async {
      final c = await opened([FakeEngine('auto'), const ManualCutoutEngine()]);
      c.preview((d) => d.copyWith(shadow: d.shadow.copyWith(opacity: 0.9)));
      c.preview((d) => d.copyWith(shadow: const StudioShadow()));
      c.commitPreview();
      expect(c.canUndo, isFalse);
      c.dispose();
    });

    test('a new change after an undo drops what was undone', () async {
      final c = await opened([FakeEngine('auto'), const ManualCutoutEngine()]);
      c.apply((d) => d.copyWith(frame: StudioFrame.portrait));
      c.undo();
      c.apply((d) => d.copyWith(frame: StudioFrame.landscape));
      expect(c.canRedo, isFalse);
      expect(c.doc.frame, StudioFrame.landscape);
      c.dispose();
    });

    test('history is capped, oldest first', () async {
      final c = await opened([
        FakeEngine('auto'),
        const ManualCutoutEngine(),
      ], historyLimit: 5);
      for (var i = 0; i < 12; i++) {
        c.apply(
          (d) => d.copyWith(
            adjustments: d.adjustments.copyWith(warmth: (i + 1) / 20),
          ),
        );
      }
      var steps = 0;
      while (c.canUndo) {
        c.undo();
        steps++;
      }
      expect(steps, 5);
      c.dispose();
    });

    test(
      'a fresh cut-out is undoable and clears the strokes that fixed the old one',
      () async {
        final plain = FakeEngine(
          'plain',
          box: const ui.Rect.fromLTRB(20, 20, 180, 180),
        );
        final c = await opened([
          FakeEngine('auto'),
          plain,
          const ManualCutoutEngine(),
        ]);
        stroke(c, const [Offset(0.4, 0.4), Offset(0.6, 0.6)]);
        await settle();
        expect(c.doc.strokes, hasLength(1));
        expect(await c.cutOutWith(plain), isTrue);
        expect(c.engineId, 'plain');
        expect(c.doc.strokes, isEmpty);
        expect(c.snapshot!.bounds.left, closeTo(20, 3));
        c.undo();
        expect(c.engineId, 'auto');
        expect(c.doc.strokes, hasLength(1));
        c.undo();
        expect(c.doc.strokes, isEmpty);
        expect(c.canUndo, isFalse);
        c.dispose();
      },
    );

    test(
      'an engine that fails when asked again changes nothing and says why',
      () async {
        final plain = FakeEngine('plain');
        final c = await opened([
          FakeEngine('auto'),
          plain,
          const ManualCutoutEngine(),
        ]);
        plain.failure = 'Not this time.';
        expect(await c.cutOutWith(plain), isFalse);
        expect(c.engineId, 'auto');
        expect(c.notice, 'Not this time.');
        expect(c.canUndo, isFalse);
        c.dismissNotice();
        expect(c.notice, isNull);
        c.dispose();
      },
    );

    test('progress from an engine is shown while it works', () async {
      final slow = FakeEngine(
        'auto',
        progress: 'Getting the cut-out tool ready. This happens once.',
      );
      final labels = <String?>[];
      final scene = await redBoxScene();
      scene.mask.dispose();
      final c = PhotoStudioController(
        engines: [slow, const ManualCutoutEngine()],
      );
      c.addListener(() => labels.add(c.busyLabel));
      await c.openImage(scene.photo);
      expect(
        labels,
        contains('Getting the cut-out tool ready. This happens once.'),
      );
      expect(c.busy, isFalse);
      c.dispose();
    });
  });

  group('the brush', () {
    test(
      'a stroke shows while it is drawn and is one undo step when it ends',
      () async {
        final c = await opened([
          FakeEngine('auto'),
          const ManualCutoutEngine(),
        ]);
        c.strokeStart(
          const Offset(0.5, 0.3),
          mode: MaskStrokeMode.erase,
          radius: 0.05,
        );
        c.strokeAdd(const Offset(0.5, 0.5));
        expect(c.isBrushing, isTrue);
        expect(c.scene!.doc.strokes, hasLength(1), reason: 'drawn live');
        expect(c.doc.strokes, isEmpty, reason: 'not in the edit until it ends');
        c.strokeEnd();
        expect(c.isBrushing, isFalse);
        expect(c.doc.strokes, hasLength(1));
        c.undo();
        expect(c.doc.strokes, isEmpty);
        c.dispose();
      },
    );

    test('a cancelled stroke leaves nothing behind', () async {
      final c = await opened([FakeEngine('auto'), const ManualCutoutEngine()]);
      c.strokeStart(
        const Offset(0.5, 0.3),
        mode: MaskStrokeMode.erase,
        radius: 0.05,
      );
      c.strokeAdd(const Offset(0.5, 0.5));
      c.strokeCancel();
      expect(c.isBrushing, isFalse);
      expect(c.doc.strokes, isEmpty);
      expect(c.canUndo, isFalse);
      c.dispose();
    });

    test('points too close to change the line are not stored', () async {
      final c = await opened([FakeEngine('auto'), const ManualCutoutEngine()]);
      c.strokeStart(
        const Offset(0.5, 0.5),
        mode: MaskStrokeMode.erase,
        radius: 0.05,
      );
      for (var i = 0; i < 50; i++) {
        c.strokeAdd(Offset(0.5 + i * 0.0001, 0.5));
      }
      c.strokeEnd();
      expect(c.doc.strokes.single.points.length, lessThan(5));
      c.dispose();
    });

    test('erasing half the product moves its measured box', () async {
      final c = await opened([FakeEngine('auto'), const ManualCutoutEngine()]);
      // The product is x 60..140. Wipe out its left half.
      for (final y in [0.25, 0.35, 0.45, 0.55, 0.65, 0.75]) {
        stroke(c, [Offset(0.33, y), Offset(0.42, y)]);
      }
      await settle();
      expect(c.snapshot!.bounds.left, greaterThan(90));
      expect(c.snapshot!.bounds.right, closeTo(140, 3));
      c.dispose();
    });

    test(
      'restoring on a kept-whole photo changes nothing; erasing stops it filling the frame',
      () async {
        final c = await opened([const ManualCutoutEngine()]);
        expect(c.scene!.cover, isTrue);
        stroke(c, const [Offset(0.1, 0.1), Offset(0.9, 0.1)]);
        stroke(c, const [Offset(0.1, 0.25), Offset(0.9, 0.25)]);
        await settle();
        expect(c.snapshot!.keepsWholePhoto, isFalse);
        expect(c.scene!.cover, isFalse);
        c.dispose();
      },
    );

    test(
      'a long session is baked into the mask: same picture, no strokes, undo intact',
      () async {
        final c = await opened([
          FakeEngine('auto'),
          const ManualCutoutEngine(),
        ], bakeAfterStrokes: 3);
        stroke(c, const [Offset(0.35, 0.3), Offset(0.35, 0.7)]);
        stroke(c, const [
          Offset(0.5, 0.2),
          Offset(0.5, 0.4),
        ], mode: MaskStrokeMode.restore);
        stroke(c, const [Offset(0.65, 0.3), Offset(0.65, 0.7)]);
        await settle();
        expect(c.doc.strokes, hasLength(3));
        final before = await renderStudioImage(c.scene!, const Size(200, 200));

        stroke(c, const [Offset(0.5, 0.6), Offset(0.5, 0.72)]);
        await settle();
        await settle();
        expect(c.doc.strokes, isEmpty, reason: 'baked');
        final after = await renderStudioImage(c.scene!, const Size(200, 200));

        // The fourth stroke aside, the picture is the same: check points the
        // first three strokes decided.
        for (final (x, y) in [(70, 100), (100, 60), (130, 100), (100, 100)]) {
          final a = await pixelAt(before, x, y), b = await pixelAt(after, x, y);
          for (var ch = 0; ch < 3; ch++) {
            expect(
              (a[ch] - b[ch]).abs(),
              lessThan(40),
              reason: 'pixel $x,$y channel $ch',
            );
          }
        }
        // Undo still steps back through each stroke.
        c.undo();
        expect(c.doc.strokes, hasLength(3));
        c.undo();
        expect(c.doc.strokes, hasLength(2));
        before.dispose();
        after.dispose();
        c.dispose();
      },
    );
  });

  group('backgrounds', () {
    test('a background photo is drawn behind the product once added', () async {
      final c = await opened([FakeEngine('auto'), const ManualCutoutEngine()]);
      final blue = buildRgba(40, 40, (x, y) => (20, 40, 200));
      final image = await TestScene(40, 40, blue, (x, y) => false).toImage();
      final id = c.addBackgroundImage(image);
      c.apply(
        (d) => d.copyWith(
          background: StudioBackground.photo(id),
          shadow: const StudioShadow.none(),
        ),
      );
      final out = await renderStudioImage(c.scene!, const Size(200, 200));
      final corner = await pixelAt(out, 4, 4);
      expect(corner[2], greaterThan(180));
      expect(corner[0], lessThan(60));
      final middle = await pixelAt(out, 100, 100);
      expect(
        middle[0],
        greaterThan(180),
        reason: 'the product is still in front',
      );
      out.dispose();
      c.dispose();
    });
  });

  test(
    'disposing with shared masks in history does not dispose one twice',
    () async {
      final c = await opened([FakeEngine('auto'), const ManualCutoutEngine()]);
      c.apply((d) => d.copyWith(frame: StudioFrame.portrait));
      c.apply((d) => d.copyWith(frame: StudioFrame.landscape));
      c.undo();
      expect(c.dispose, returnsNormally);
    },
  );

  group('changes that overlap', () {
    void wipeLeftHalf(PhotoStudioController c) {
      for (final y in [0.25, 0.35, 0.45, 0.55, 0.65, 0.75]) {
        stroke(c, [Offset(0.33, y), Offset(0.42, y)]);
      }
    }

    test(
      'a change made straight after a stroke does not lose the stroke\'s measurement',
      () async {
        final c = await opened([
          FakeEngine('auto'),
          const ManualCutoutEngine(),
        ]);
        wipeLeftHalf(c);
        c.apply((d) => d.copyWith(frame: StudioFrame.portrait));
        await settle();
        expect(c.snapshot!.bounds.left, greaterThan(90));
        c.undo();
        expect(
          c.snapshot!.bounds.left,
          greaterThan(90),
          reason: 'the step before it is measured too',
        );
        c.dispose();
      },
    );

    test(
      'a photo no longer whole is known to be so even when another change came first',
      () async {
        final c = await opened([const ManualCutoutEngine()]);
        stroke(c, const [Offset(0.1, 0.1), Offset(0.9, 0.1)]);
        stroke(c, const [Offset(0.1, 0.25), Offset(0.9, 0.25)]);
        c.apply((d) => d.copyWith(frame: StudioFrame.landscape));
        await settle();
        expect(
          c.scene!.cover,
          isFalse,
          reason: 'or no cut-out would be exported',
        );
        c.dispose();
      },
    );

    test(
      'redo while a slider is still moving keeps the slider\'s change and does not crash',
      () async {
        final c = await opened([
          FakeEngine('auto'),
          const ManualCutoutEngine(),
        ]);
        c.apply((d) => d.copyWith(frame: StudioFrame.portrait));
        c.undo();
        c.preview(
          (d) => d.copyWith(adjustments: d.adjustments.copyWith(warmth: 0.5)),
        );
        expect(c.redo, returnsNormally);
        expect(c.doc.adjustments.warmth, 0.5);
        expect(c.canRedo, isFalse);
        c.undo();
        expect(c.doc.adjustments.warmth, 0);
        expect(c.canUndo, isFalse);
        c.dispose();
      },
    );

    test(
      'undo with a stroke still under the finger takes back that stroke only',
      () async {
        final c = await opened([
          FakeEngine('auto'),
          const ManualCutoutEngine(),
        ]);
        c.apply((d) => d.copyWith(frame: StudioFrame.portrait));
        c.strokeStart(
          const Offset(0.5, 0.3),
          mode: MaskStrokeMode.erase,
          radius: 0.05,
        );
        c.strokeAdd(const Offset(0.5, 0.5));
        c.undo();
        expect(c.isBrushing, isFalse);
        expect(c.scene!.doc.strokes, isEmpty);
        expect(c.doc.frame, StudioFrame.portrait);
        c.dispose();
      },
    );

    test(
      'an engine asked again after an undo still starts from its own edge',
      () async {
        const plain = PlainBackgroundEngine();
        final c = await opened([
          FakeEngine('auto'),
          plain,
          const ManualCutoutEngine(),
        ]);
        expect(await c.cutOutWith(plain), isTrue);
        expect(c.doc.edge, kPlainBackgroundEdge);
        c.undo();
        expect(c.doc.edge, const EdgeSettings());
        expect(await c.cutOutWith(plain), isTrue);
        expect(c.doc.edge, kPlainBackgroundEdge);
        c.dispose();
      },
    );

    test(
      'a slider still moving when a cut-out starts does not get into its undo steps',
      () async {
        final plain = FakeEngine('plain');
        final c = await opened([
          FakeEngine('auto'),
          plain,
          const ManualCutoutEngine(),
        ]);
        c.preview(
          (d) => d.copyWith(adjustments: d.adjustments.copyWith(warmth: 0.3)),
        );
        final cutting = c.cutOutWith(plain);
        expect(c.busy, isTrue);
        c.preview(
          (d) => d.copyWith(adjustments: d.adjustments.copyWith(warmth: 0.9)),
        );
        expect(await cutting, isTrue);
        c.commitPreview();
        expect(c.engineId, 'plain');
        expect(c.doc.adjustments.warmth, 0.3);
        c.undo();
        expect(c.engineId, 'auto');
        expect(c.doc.adjustments.warmth, 0.3);
        c.undo();
        expect(c.doc.adjustments.warmth, 0);
        expect(c.canUndo, isFalse);
        c.dispose();
      },
    );

    test(
      'quick strokes past the baking limit end up both baked and measured',
      () async {
        final c = await opened([
          FakeEngine('auto'),
          const ManualCutoutEngine(),
        ], bakeAfterStrokes: 3);
        wipeLeftHalf(c);
        await c.settle();
        expect(c.isSettling, isFalse);
        expect(c.doc.strokes, isEmpty, reason: 'baked');
        expect(c.snapshot!.bounds.left, greaterThan(90));
        c.undo();
        expect(c.doc.strokes, hasLength(5));
        c.dispose();
      },
    );

    test('choosing what is already chosen is not a step to undo', () async {
      final c = await opened([FakeEngine('auto'), const ManualCutoutEngine()]);
      c.apply((d) => d.copyWith(frame: StudioFrame.square));
      c.apply(
        (d) => d.copyWith(
          background: const StudioBackground.solid(Color(0xFFFFFFFF)),
        ),
      );
      expect(c.isDirty, isFalse);
      c.apply((d) => d.copyWith(frame: StudioFrame.portrait));
      c.undo();
      c.apply((d) => d.copyWith(frame: StudioFrame.square));
      expect(
        c.canRedo,
        isTrue,
        reason: 'nothing changed, so nothing undone is dropped',
      );
      c.dispose();
    });

    test('closing while the photo is opening starts no cut-out', () async {
      final scene = await redBoxScene();
      scene.mask.dispose();
      final auto = FakeEngine('auto');
      final c = PhotoStudioController(
        engines: [auto, const ManualCutoutEngine()],
      );
      final opening = c.openImage(scene.photo);
      c.dispose();
      await opening;
      expect(auto.calls, 0);
    });

    test(
      'the editor is busy until a chosen background is in the picture',
      () async {
        final dir = await Directory.systemTemp.createTemp(
          'studio-background-test',
        );
        addTearDown(() => dir.delete(recursive: true));
        final blue = await TestScene(
          40,
          40,
          buildRgba(40, 40, (x, y) => (20, 40, 200)),
          (x, y) => false,
        ).toImage();
        final png = await blue.toByteData(format: ui.ImageByteFormat.png);
        blue.dispose();
        final file = File('${dir.path}/counter.png')
          ..writeAsBytesSync(png!.buffer.asUint8List());

        final c = await opened([
          FakeEngine('auto'),
          const ManualCutoutEngine(),
        ]);
        final choosing = c.useBackgroundFile(file.path);
        expect(c.busy, isTrue);
        expect(await choosing, isTrue);
        expect(c.busy, isFalse);
        expect(c.doc.background.photoId, file.path);

        expect(await c.useBackgroundFile('${dir.path}/missing.png'), isFalse);
        expect(c.busy, isFalse);
        c.dispose();
      },
    );
  });
}
