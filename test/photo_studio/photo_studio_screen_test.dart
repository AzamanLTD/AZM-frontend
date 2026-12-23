// The editor screen, driven the way staff drive it.

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:azaman/photo_studio/cutout_engine.dart';
import 'package:azaman/photo_studio/photo_studio_screen.dart';
import 'package:azaman/photo_studio/studio_backdrops.dart';
import 'package:azaman/photo_studio/studio_canvas.dart';
import 'package:azaman/photo_studio/studio_controller.dart';
import 'package:azaman/photo_studio/studio_export.dart';
import 'package:azaman/photo_studio/studio_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart'
    show CustomSemanticsAction, SemanticsNode;
import 'package:flutter_test/flutter_test.dart';

import 'studio_test_scenes.dart';

class Opened {
  Opened(this.controller, this.directory);
  final PhotoStudioController controller;
  final Directory directory;
  Object? result;
  bool closed = false;
}

/// Opens the editor over a photo that is already cut out (a red box on
/// white), from a page that records what the editor hands back.
Future<Opened> openStudio(
  WidgetTester tester, {
  List<CutoutEngine>? engines,
  StudioSave? onSave,
  StudioTool initialTool = StudioTool.cutOut,
  StudioPickPhoto? pickPhoto,
}) async {
  tester.view
    ..physicalSize = const Size(390, 844)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  late Opened opened;
  await tester.runAsync(() async {
    final scene = await redBoxScene();
    scene.mask.dispose();
    final controller = PhotoStudioController(
      engines:
          engines ??
          [
            FakeEngine('auto'),
            FakeEngine('plain', box: const ui.Rect.fromLTRB(20, 20, 180, 180)),
            const ManualCutoutEngine(),
          ],
    );
    await controller.openImage(scene.photo);
    opened = Opened(
      controller,
      await Directory.systemTemp.createTemp('studio-screen-test'),
    );
  });
  addTearDown(() {
    opened.controller.dispose();
    try {
      opened.directory.deleteSync(recursive: true);
    } catch (_) {
      // A file still held open on Windows; the temp folder is cleared later.
    }
  });

  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              key: const ValueKey('open'),
              onPressed: () async {
                opened.result = await Navigator.of(context).push<Object?>(
                  MaterialPageRoute(
                    builder: (_) => PhotoStudioScreen(
                      controller: opened.controller,
                      onSave: onSave,
                      initialTool: initialTool,
                      backdrops: StudioBackdropStore(
                        root: () async => opened.directory,
                      ),
                      exportDirectory: opened.directory,
                      pickPhoto: pickPhoto ?? (_) async => null,
                    ),
                  ),
                );
                opened.closed = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const ValueKey('open')));
  await tester.pumpAndSettle();
  return opened;
}

Future<void> tapTool(WidgetTester tester, StudioTool tool) async {
  await tester.tap(find.byKey(ValueKey('studio-tool-${tool.name}')));
  await tester.pumpAndSettle();
}

/// Lets real work (drawing, encoding, files) run, then repaints. The work is
/// a chain of real waits (the engine, an isolate, the disk) joined by steps
/// that only run when the test pumps, so the two are alternated.
Future<void> letWork(WidgetTester tester, [int ms = 700]) async {
  const slice = 50;
  for (var waited = 0; waited < ms; waited += slice) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: slice)),
    );
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('opens on the cut-out tool with all six tools one tap away', (
    tester,
  ) async {
    final o = await openStudio(tester);
    expect(find.text('Photo Studio'), findsOneWidget);
    for (final tool in StudioTool.values) {
      expect(find.byKey(ValueKey('studio-tool-${tool.name}')), findsOneWidget);
    }
    // The engines this phone has, with the one in use marked.
    expect(find.byKey(const ValueKey('studio-engine-auto')), findsOneWidget);
    expect(find.byKey(const ValueKey('studio-engine-plain')), findsOneWidget);
    expect(find.byKey(const ValueKey('studio-engine-manual')), findsOneWidget);
    expect(find.byKey(const ValueKey('studio-edge-feather')), findsOneWidget);
    expect(find.byType(StudioComposedView), findsOneWidget);
    // Nothing to undo yet.
    expect(
      tester
          .widget<IconButton>(find.byKey(const ValueKey('studio-undo')))
          .onPressed,
      isNull,
    );
    expect(o.controller.isDirty, isFalse);
  });

  testWidgets(
    'a background colour is one tap, and undo and redo step through it',
    (tester) async {
      final o = await openStudio(tester);
      await tapTool(tester, StudioTool.background);
      await tester.tap(find.byKey(const ValueKey('studio-bg-mint')));
      await tester.pumpAndSettle();
      expect(
        o.controller.doc.background,
        const StudioBackground.solid(Color(0xFFDDF3E4)),
      );

      await tester.tap(find.byKey(const ValueKey('studio-bg-transparent')));
      await tester.pumpAndSettle();
      expect(o.controller.doc.background.isTransparent, isTrue);

      await tester.tap(find.byKey(const ValueKey('studio-undo')));
      await tester.pumpAndSettle();
      expect(
        o.controller.doc.background,
        const StudioBackground.solid(Color(0xFFDDF3E4)),
      );
      await tester.tap(find.byKey(const ValueKey('studio-redo')));
      await tester.pumpAndSettle();
      expect(o.controller.doc.background.isTransparent, isTrue);
    },
  );

  testWidgets('a custom colour is mixed with sliders', (tester) async {
    final o = await openStudio(tester);
    await tapTool(tester, StudioTool.background);
    await tester.drag(
      find.byKey(const ValueKey('studio-bg-transparent')),
      const Offset(-1200, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('studio-bg-custom')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('studio-bg-custom-colour')),
      findsOneWidget,
    );
    final before = o.controller.doc.background.color;
    await tester.drag(
      find.byKey(const ValueKey('studio-bg-custom-colour')),
      const Offset(60, 0),
    );
    await tester.pumpAndSettle();
    expect(o.controller.doc.background.color, isNot(before));
    expect(o.controller.doc.background.kind, StudioBackgroundKind.solid);
  });

  testWidgets(
    'the brush erases with one finger, and undo takes the stroke back',
    (tester) async {
      final o = await openStudio(tester);
      await tapTool(tester, StudioTool.brush);
      expect(find.byType(StudioBrushView), findsOneWidget);
      expect(find.textContaining('One finger paints'), findsOneWidget);

      final canvas = tester.getCenter(find.byType(StudioBrushView));
      final gesture = await tester.startGesture(canvas);
      await tester.pump();
      expect(o.controller.isBrushing, isTrue);
      await gesture.moveBy(const Offset(40, 10));
      await gesture.moveBy(const Offset(40, 10));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      expect(o.controller.isBrushing, isFalse);
      expect(o.controller.doc.strokes, hasLength(1));
      expect(o.controller.doc.strokes.single.mode, MaskStrokeMode.erase);
      // The stroke began where the finger went down: the middle of the photo.
      final first = o.controller.doc.strokes.single.points.first;
      expect(first.dx, closeTo(0.5, 0.02));
      expect(first.dy, closeTo(0.5, 0.02));

      await tester.tap(find.byKey(const ValueKey('studio-brush-restore')));
      await tester.pump();
      final again = await tester.startGesture(canvas);
      await again.moveBy(const Offset(0, 50));
      await again.up();
      await tester.pump();
      expect(o.controller.doc.strokes.last.mode, MaskStrokeMode.restore);

      await tester.tap(find.byKey(const ValueKey('studio-undo')));
      await tester.pump();
      expect(o.controller.doc.strokes, hasLength(1));
    },
  );

  testWidgets(
    'two fingers zoom the photo instead of painting, and a pill brings the whole photo back',
    (tester) async {
      final o = await openStudio(tester, initialTool: StudioTool.brush);
      final centre = tester.getCenter(find.byType(StudioBrushView));
      final a = await tester.startGesture(
        centre + const Offset(-30, 0),
        pointer: 1,
      );
      final b = await tester.startGesture(
        centre + const Offset(30, 0),
        pointer: 2,
      );
      await tester.pump();
      await a.moveBy(const Offset(-60, 0));
      await b.moveBy(const Offset(60, 0));
      await tester.pump();
      await a.up();
      await b.up();
      await tester.pump();
      expect(
        o.controller.doc.strokes,
        isEmpty,
        reason: 'a pinch is not a stroke',
      );
      expect(find.byKey(const ValueKey('studio-fit-view')), findsOneWidget);
      final state = tester.state<StudioBrushViewState>(
        find.byType(StudioBrushView),
      );
      expect(state.isZoomed, isTrue);

      await tester.tap(find.byKey(const ValueKey('studio-fit-view')));
      await tester.pump();
      expect(state.isZoomed, isFalse);
      expect(find.byKey(const ValueKey('studio-fit-view')), findsNothing);
    },
  );

  testWidgets(
    'dragging the product moves it as one undo step; centre and fit puts it back',
    (tester) async {
      final o = await openStudio(tester, initialTool: StudioTool.frame);
      final centre = tester.getCenter(find.byType(StudioComposedView));
      await tester.dragFrom(centre, const Offset(70, -50));
      await tester.pumpAndSettle();
      final placed = o.controller.doc.placement;
      expect(placed.offset.dx, greaterThan(0.05));
      expect(placed.offset.dy, lessThan(-0.03));

      await tester.tap(find.byKey(const ValueKey('studio-frame-centre')));
      await tester.pumpAndSettle();
      expect(o.controller.doc.placement, const SubjectPlacement());
      await tester.tap(find.byKey(const ValueKey('studio-undo')));
      await tester.pumpAndSettle();
      expect(o.controller.doc.placement, placed);
      await tester.tap(find.byKey(const ValueKey('studio-undo')));
      await tester.pumpAndSettle();
      expect(o.controller.doc.placement, const SubjectPlacement());
      expect(o.controller.canUndo, isFalse);
    },
  );

  testWidgets('a drag that ends a hair off centre snaps to it', (tester) async {
    final o = await openStudio(tester, initialTool: StudioTool.frame);
    final centre = tester.getCenter(find.byType(StudioComposedView));
    final gesture = await tester.startGesture(centre);
    await gesture.moveBy(const Offset(60, 0));
    await tester.pump();
    expect(o.controller.doc.placement.offset.dx, greaterThan(0.05));
    await gesture.moveBy(const Offset(-58, 0));
    await tester.pump();
    expect(o.controller.doc.placement.offset.dx, 0);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('frame, shadow and adjust each change the edit', (tester) async {
    final o = await openStudio(tester);
    await tapTool(tester, StudioTool.frame);
    await tester.tap(find.byKey(const ValueKey('studio-frame-portrait')));
    await tester.pumpAndSettle();
    expect(o.controller.doc.frame, StudioFrame.portrait);
    await tester.tap(find.byKey(const ValueKey('studio-frame-turn')));
    await tester.pumpAndSettle();
    expect(o.controller.doc.placement.rotation, closeTo(1.5708, 0.001));

    await tapTool(tester, StudioTool.shadow);
    await tester.tap(find.byKey(const ValueKey('studio-shadow-drop')));
    await tester.pumpAndSettle();
    expect(o.controller.doc.shadow.kind, StudioShadowKind.drop);
    expect(find.text('Distance'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('studio-shadow-none')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('studio-shadow-strength')), findsNothing);

    await tapTool(tester, StudioTool.adjust);
    await tester.drag(
      find.byKey(const ValueKey('studio-adjust-brightness')),
      const Offset(50, 0),
    );
    await tester.pumpAndSettle();
    expect(o.controller.doc.adjustments.brightness, greaterThan(0.1));
    await tester.tap(find.byKey(const ValueKey('studio-adjust-reset')));
    await tester.pumpAndSettle();
    expect(o.controller.doc.adjustments.isNeutral, isTrue);
  });

  testWidgets('choosing another engine cuts the photo out again', (
    tester,
  ) async {
    final o = await openStudio(tester);
    await tester.tap(find.byKey(const ValueKey('studio-engine-plain')));
    await letWork(tester);
    expect(o.controller.engineId, 'plain');
    expect(o.controller.snapshot!.bounds.left, closeTo(20, 3));
    expect(o.controller.canUndo, isTrue);
  });

  testWidgets('a notice from the cut-out is shown and can be dismissed', (
    tester,
  ) async {
    final o = await openStudio(
      tester,
      engines: [
        FakeEngine('auto', failure: 'The cut-out tool is still downloading.'),
        FakeEngine('plain'),
        const ManualCutoutEngine(),
      ],
    );
    expect(find.text('The cut-out tool is still downloading.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('studio-notice-close')));
    await tester.pump();
    expect(find.byKey(const ValueKey('studio-notice')), findsNothing);
    expect(o.controller.notice, isNull);
  });

  testWidgets(
    'Done draws the picture, hands the files to be saved, and closes with what saving returned',
    (tester) async {
      StudioOutput? saved;
      final o = await openStudio(
        tester,
        onSave: (output) async {
          saved = output;
          return 'https://cdn.example/photo.jpg';
        },
      );
      await tester.tap(find.byKey(const ValueKey('studio-done')));
      await tester.pump();
      expect(find.text('Saving your photo'), findsOneWidget);
      await letWork(tester, 2500);
      await tester.pumpAndSettle();

      expect(o.closed, isTrue);
      expect(o.result, 'https://cdn.example/photo.jpg');
      expect(saved, isNotNull);
      expect(saved!.picture.existsSync(), isTrue);
      expect(saved!.picture.path, endsWith('.jpg'));
      expect((saved!.pictureWidth, saved!.pictureHeight), (1600, 1600));
      expect(saved!.cutout!.existsSync(), isTrue);
      expect(saved!.engineId, 'auto');
    },
  );

  testWidgets(
    'when saving fails the editor stays open with the edit, and Done works again',
    (tester) async {
      var attempts = 0;
      final o = await openStudio(
        tester,
        onSave: (output) async {
          attempts++;
          if (attempts == 1) {
            throw const StudioSaveFailure(
              'No connection. Your photo was not uploaded.',
            );
          }
          return 'ok';
        },
      );
      await tapTool(tester, StudioTool.background);
      await tester.tap(find.byKey(const ValueKey('studio-bg-mint')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('studio-done')));
      await tester.pump();
      await letWork(tester, 2500);
      expect(o.closed, isFalse);
      expect(
        find.text('No connection. Your photo was not uploaded.'),
        findsOneWidget,
      );
      expect(
        o.controller.doc.background,
        const StudioBackground.solid(Color(0xFFDDF3E4)),
      );

      await tester.tap(find.byKey(const ValueKey('studio-done')));
      await tester.pump();
      await letWork(tester, 2500);
      await tester.pumpAndSettle();
      expect(o.closed, isTrue);
      expect(o.result, 'ok');
      expect(attempts, 2);
    },
  );

  testWidgets('a product erased to nothing cannot be saved', (tester) async {
    var saves = 0;
    final o = await openStudio(
      tester,
      engines: [FakeEngine('auto'), const ManualCutoutEngine()],
      onSave: (output) async => saves++,
    );
    await tester.runAsync(() async {
      // Wipe the whole product out.
      for (var y = 0.2; y < 0.85; y += 0.08) {
        o.controller.strokeStart(
          Offset(0.2, y),
          mode: MaskStrokeMode.erase,
          radius: 0.08,
          hardness: 1,
        );
        o.controller.strokeAdd(Offset(0.8, y));
        o.controller.strokeEnd();
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    expect(o.controller.snapshot!.isEmpty, isTrue);
    await tester.tap(find.byKey(const ValueKey('studio-done')));
    await tester.pump();
    expect(
      find.textContaining('Nothing is left of the product'),
      findsOneWidget,
    );
    expect(saves, 0);
    expect(o.closed, isFalse);
  });

  testWidgets('closing with changes asks first', (tester) async {
    final o = await openStudio(tester);
    await tapTool(tester, StudioTool.background);
    await tester.tap(find.byKey(const ValueKey('studio-bg-mint')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('studio-close')));
    await tester.pumpAndSettle();
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(o.closed, isFalse);

    await tester.tap(find.byKey(const ValueKey('studio-close')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    expect(o.closed, isTrue);
    expect(o.result, isNull);
  });

  testWidgets(
    'a background that cannot be opened says why and keeps the edit',
    (tester) async {
      final o = await openStudio(
        tester,
        pickPhoto: (_) async => throw Exception('denied'),
      );
      await tapTool(tester, StudioTool.background);
      await tester.tap(find.byKey(const ValueKey('studio-bg-mint')));
      await tester.pumpAndSettle();
      final gallery = find.byKey(const ValueKey('studio-bg-gallery'));
      await tester.ensureVisible(gallery);
      await tester.pumpAndSettle();
      await tester.tap(gallery);
      await tester.pumpAndSettle();
      expect(find.textContaining('Allow photo access'), findsOneWidget);
      expect(
        o.controller.doc.background,
        const StudioBackground.solid(Color(0xFFDDF3E4)),
      );
    },
  );

  testWidgets('with nothing changed, close just closes', (tester) async {
    final o = await openStudio(tester);
    await tester.tap(find.byKey(const ValueKey('studio-close')));
    await tester.pumpAndSettle();
    expect(find.text('Leave without saving?'), findsNothing);
    expect(o.closed, isTrue);
  });

  testWidgets('holding the eye shows the photo as taken', (tester) async {
    await openStudio(tester);
    final eye = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('studio-compare'))),
    );
    await tester.pump();
    expect(find.byType(StudioOriginalView), findsOneWidget);
    expect(find.text('As taken'), findsOneWidget);
    await eye.up();
    await tester.pump();
    expect(find.byType(StudioOriginalView), findsNothing);
    expect(find.byType(StudioComposedView), findsOneWidget);
  });

  testWidgets('fits a small phone without overflowing', (tester) async {
    await openStudio(tester);
    tester.view.physicalSize = const Size(320, 568);
    await tester.pumpAndSettle();
    for (final tool in StudioTool.values) {
      await tapTool(tester, tool);
      expect(tester.takeException(), isNull, reason: tool.name);
    }
  });

  testWidgets(
    'Done straight after the stroke that erased the last of it does not save',
    (tester) async {
      var saves = 0;
      final o = await openStudio(tester, onSave: (output) async => saves++);
      for (var y = 0.2; y < 0.85; y += 0.08) {
        o.controller.strokeStart(
          Offset(0.2, y),
          mode: MaskStrokeMode.erase,
          radius: 0.08,
          hardness: 1,
        );
        o.controller.strokeAdd(Offset(0.8, y));
        o.controller.strokeEnd();
      }
      await tester.tap(find.byKey(const ValueKey('studio-done')));
      await tester.pump();
      await letWork(tester, 2500);
      expect(
        find.textContaining('Nothing is left of the product'),
        findsOneWidget,
      );
      expect(saves, 0);
      expect(o.closed, isFalse);
    },
  );

  testWidgets(
    'a save that hangs can be stopped, and its late answer changes nothing',
    (tester) async {
      final answers = <Completer<Object?>>[];
      final o = await openStudio(
        tester,
        onSave: (output) {
          answers.add(Completer<Object?>());
          return answers.last.future;
        },
      );
      await tester.tap(find.byKey(const ValueKey('studio-done')));
      await tester.pump();
      await letWork(tester, 2500);
      expect(answers, hasLength(1));

      await tester.tap(find.byKey(const ValueKey('studio-stop-saving')));
      await tester.pump();
      expect(find.textContaining('Saving was stopped'), findsOneWidget);
      expect(find.text('Saving your photo'), findsNothing);

      answers.first.complete('late');
      await tester.pumpAndSettle();
      expect(o.closed, isFalse);

      // The phone's back button stops a save too, rather than doing nothing.
      await tester.tap(find.byKey(const ValueKey('studio-done')));
      await tester.pump();
      await letWork(tester, 2500);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.textContaining('Saving was stopped'), findsOneWidget);
      expect(o.closed, isFalse);

      await tester.tap(find.byKey(const ValueKey('studio-done')));
      await tester.pump();
      await letWork(tester, 2500);
      answers.last.complete('saved');
      await tester.pumpAndSettle();
      expect(o.closed, isTrue);
      expect(o.result, 'saved');
    },
  );

  testWidgets(
    'a picture this phone cannot write is not blamed on the connection',
    (tester) async {
      var saves = 0;
      final o = await openStudio(tester, onSave: (output) async => saves++);
      // A file where the export folder should be.
      o.directory.deleteSync(recursive: true);
      final blocker = File(o.directory.path)..writeAsStringSync('');
      addTearDown(blocker.deleteSync);
      await tester.tap(find.byKey(const ValueKey('studio-done')));
      await tester.pump();
      await letWork(tester, 2500);
      expect(
        find.textContaining('could not be made on this phone'),
        findsOneWidget,
      );
      expect(saves, 0);
      expect(o.closed, isFalse);
    },
  );

  testWidgets(
    'changing tool with a finger still painting finishes the stroke',
    (tester) async {
      final o = await openStudio(tester, initialTool: StudioTool.brush);
      final finger = await tester.startGesture(
        tester.getCenter(find.byType(StudioBrushView)),
        pointer: 11,
      );
      await finger.moveBy(const Offset(40, 10));
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey('studio-tool-frame')),
        pointer: 12,
      );
      await tester.pumpAndSettle();
      expect(o.controller.isBrushing, isFalse);
      expect(o.controller.doc.strokes, hasLength(1));
      await finger.moveBy(const Offset(10, 0));
      await finger.up();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(o.controller.doc.strokes, hasLength(1));
    },
  );

  testWidgets('looking at the photo as taken keeps the brush\'s zoom', (
    tester,
  ) async {
    await openStudio(tester, initialTool: StudioTool.brush);
    final centre = tester.getCenter(find.byType(StudioBrushView));
    final a = await tester.startGesture(
      centre + const Offset(-30, 0),
      pointer: 1,
    );
    final b = await tester.startGesture(
      centre + const Offset(30, 0),
      pointer: 2,
    );
    await a.moveBy(const Offset(-60, 0));
    await b.moveBy(const Offset(60, 0));
    await a.up();
    await b.up();
    await tester.pump();

    final eye = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('studio-compare'))),
    );
    await tester.pump();
    expect(find.byType(StudioOriginalView), findsOneWidget);
    await eye.up();
    await tester.pump();
    final state = tester.state<StudioBrushViewState>(
      find.byType(StudioBrushView),
    );
    expect(state.isZoomed, isTrue);
    expect(find.byKey(const ValueKey('studio-fit-view')), findsOneWidget);
  });

  testWidgets('a screen reader can compare, and hears what is chosen', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final o = await openStudio(
      tester,
      engines: [
        FakeEngine('auto', failure: 'The cut-out tool is still downloading.'),
        FakeEngine('plain'),
        const ManualCutoutEngine(),
      ],
    );
    final eye = find.semantics.byLabel('Show the photo as taken');
    tester.semantics.tap(eye);
    await tester.pump();
    expect(find.byType(StudioOriginalView), findsOneWidget);
    tester.semantics.tap(eye);
    await tester.pump();
    expect(find.byType(StudioOriginalView), findsNothing);

    expect(
      tester.getSemantics(find.byKey(const ValueKey('studio-tool-cutOut'))),
      isSemantics(label: 'Cut out', isButton: true, isSelected: true),
    );
    expect(
      tester.getSemantics(find.byKey(const ValueKey('studio-tool-brush'))),
      isSemantics(label: 'Brush', isButton: true, isSelected: false),
    );
    expect(
      tester.getSemantics(find.byKey(const ValueKey('studio-engine-plain'))),
      isSemantics(isButton: true, isSelected: true),
    );
    expect(
      tester.getSemantics(find.byKey(const ValueKey('studio-notice'))),
      isSemantics(isLiveRegion: true),
    );
    expect(find.byTooltip('Dismiss'), findsOneWidget);

    await tapTool(tester, StudioTool.adjust);
    // What a screen reader is given: the slider's name and value sit on
    // different widgets, merged into one node.
    SemanticsNode slider() => tester.getSemantics(
      find.byKey(const ValueKey('studio-adjust-brightness')),
    );
    expect(
      slider(),
      isSemantics(
        label: 'Brightness',
        value: '0',
        isSlider: true,
        hasIncreaseAction: true,
        hasDecreaseAction: true,
      ),
    );
    expect(o.controller.isDirty, isFalse);

    // Turning it up by one step is one change, and one undo.
    final id = slider().id;
    tester.semantics.increase(
      find.semantics.byPredicate((node) => node.id == id),
    );
    await tester.pumpAndSettle();
    final raised = o.controller.doc.adjustments.brightness;
    expect(raised, greaterThan(0));
    expect(
      slider(),
      isSemantics(label: 'Brightness', value: '+${(raised * 100).round()}'),
    );
    o.controller.undo();
    await tester.pumpAndSettle();
    expect(o.controller.doc.adjustments.brightness, 0);
    expect(o.controller.canUndo, isFalse);
    semantics.dispose();
  });

  testWidgets(
    'redo tapped while another finger holds a slider does not crash',
    (tester) async {
      final o = await openStudio(tester, initialTool: StudioTool.frame);
      await tester.tap(find.byKey(const ValueKey('studio-frame-portrait')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('studio-undo')));
      await tester.pumpAndSettle();
      await tapTool(tester, StudioTool.adjust);

      final finger = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('studio-adjust-warmth'))),
        pointer: 21,
      );
      await finger.moveBy(const Offset(30, 0));
      await finger.moveBy(const Offset(20, 0));
      await tester.pump();
      final held = o.controller.doc.adjustments.warmth;
      expect(held, greaterThan(0));
      await tester.tap(find.byKey(const ValueKey('studio-redo')), pointer: 22);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(o.controller.doc.adjustments.warmth, held);
      expect(o.controller.canRedo, isFalse);

      await finger.up();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('studio-undo')));
      await tester.pumpAndSettle();
      expect(o.controller.doc.adjustments.warmth, 0);
      expect(o.controller.canUndo, isFalse);
    },
  );

  testWidgets('Done waits for a background that was just picked', (
    tester,
  ) async {
    late String picked;
    final o = await openStudio(tester, pickPhoto: (_) async => picked);
    await tester.runAsync(() async {
      final scene = await redBoxScene();
      final png = await scene.photo.toByteData(format: ui.ImageByteFormat.png);
      scene.photo.dispose();
      scene.mask.dispose();
      final camera = Directory('${o.directory.path}/camera')..createSync();
      picked = '${camera.path}/counter.png';
      File(picked).writeAsBytesSync(png!.buffer.asUint8List());
    });
    VoidCallback? done() => tester
        .widget<FilledButton>(find.byKey(const ValueKey('studio-done')))
        .onPressed;

    await tapTool(tester, StudioTool.background);
    final gallery = find.byKey(const ValueKey('studio-bg-gallery'));
    await tester.ensureVisible(gallery);
    await tester.pumpAndSettle();
    expect(done(), isNotNull);
    await tester.tap(gallery);
    await tester.pump();
    expect(done(), isNull, reason: 'or the picture is saved without it');

    await letWork(tester, 1500);
    expect(o.controller.doc.background.kind, StudioBackgroundKind.photo);
    expect(done(), isNotNull);
  });

  testWidgets('the product can be moved and resized without dragging', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final o = await openStudio(tester, initialTool: StudioTool.frame);
    final picture = find.semantics.byLabel('The finished picture');
    void act(String label) => tester.semantics.customAction(
      picture,
      CustomSemanticsAction(label: label),
    );
    act('Move right');
    await tester.pumpAndSettle();
    expect(o.controller.doc.placement.offset.dx, closeTo(0.05, 0.0001));
    act('Make larger');
    await tester.pumpAndSettle();
    expect(o.controller.doc.placement.scale, closeTo(1.1, 0.0001));
    await tester.tap(find.byKey(const ValueKey('studio-undo')));
    await tester.pumpAndSettle();
    expect(o.controller.doc.placement.scale, 1);
    expect(o.controller.doc.placement.offset.dx, closeTo(0.05, 0.0001));

    await tapTool(tester, StudioTool.background);
    expect(
      find.semantics.byLabel('Take a photo for a background'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('shirt alignment can be reversed with one undo', (tester) async {
    final opened = await openStudio(tester, initialTool: StudioTool.frame);
    opened.controller.apply(
      (d) =>
          d.copyWith(placement: const SubjectPlacement(offset: Offset(.1, .1))),
    );
    await tester.pumpAndSettle();
    final button = find.byKey(const ValueKey('studio-align-shirt'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pumpAndSettle();
    expect(opened.controller.doc.placement.offset, Offset.zero);
    await tester.tap(find.byKey(const ValueKey('studio-undo')));
    await tester.pumpAndSettle();
    expect(opened.controller.doc.placement.offset, const Offset(.1, .1));
  });

  testWidgets('controls are at least 48 dp to touch', (tester) async {
    await openStudio(tester);
    void big(String key) {
      final size = tester.getSize(find.byKey(ValueKey(key)));
      expect(size.height, greaterThanOrEqualTo(48), reason: key);
      expect(size.width, greaterThanOrEqualTo(48), reason: key);
    }

    big('studio-close');
    big('studio-undo');
    big('studio-compare');
    big('studio-engine-auto');
    big('studio-edge-feather');
    await tapTool(tester, StudioTool.background);
    big('studio-bg-mint');
    await tapTool(tester, StudioTool.brush);
    big('studio-brush-restore');
  });
}
