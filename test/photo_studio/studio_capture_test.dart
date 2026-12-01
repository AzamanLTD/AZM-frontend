// Pictures of the Photo Studio, for looking at.
//
// This is not a golden test: it compares nothing, so it cannot fail on a
// different machine's text rendering. It draws the real editor over a
// synthetic product photo, cut out by the real plain-background engine, and
// writes PNGs for a person to review.
//
//   STUDIO_CAPTURE_DIR=/some/folder flutter test test/photo_studio/studio_capture_test.dart
//
// Without STUDIO_CAPTURE_DIR it does nothing.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:azaman/photo_studio/cutout_engine.dart';
import 'package:azaman/photo_studio/photo_studio_screen.dart';
import 'package:azaman/photo_studio/studio_backdrops.dart';
import 'package:azaman/photo_studio/studio_canvas.dart';
import 'package:azaman/photo_studio/studio_controller.dart';
import 'package:azaman/photo_studio/studio_export.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'studio_test_scenes.dart';

const _shot = ValueKey('studio-capture-boundary');

Future<void> _loadFonts() async {
  for (final (family, path) in const [
    ('Inter', 'assets/fonts/Inter-Variable.ttf'),
    ('MaterialIcons', 'test/goldens/fonts/MaterialIcons-Regular.otf'),
  ]) {
    final bytes = await File(path).readAsBytes();
    final loader = FontLoader(family)
      ..addFont(Future<ByteData>.value(ByteData.view(Uint8List.fromList(bytes).buffer)));
    await loader.load();
  }
}

/// A shelf of jars: a stand-in for "a picture of your own shop".
TestScene _shelf() => TestScene(
  360,
  360,
  buildRgba(360, 360, (x, y) {
    final plank = y % 120 > 104;
    if (plank) return (96, 62, 38);
    final jar = (x ~/ 45).isEven && y % 120 > 30;
    final n = (pixelNoise(x, y, 31) * 10).round();
    if (jar) {
      final hue = (x ~/ 45) % 4;
      return switch (hue) {
        0 => (196 + n, 120 + n, 60),
        1 => (120 + n, 150 + n, 90),
        2 => (170 + n, 80 + n, 70),
        _ => (210 + n, 180 + n, 110),
      };
    }
    return (226 - n, 214 - n, 196 - n);
  }),
  (x, y) => false,
);

void main() {
  final target = Platform.environment['STUDIO_CAPTURE_DIR'];

  testWidgets('captures the editor', (tester) async {
    tester.view
      ..physicalSize = const Size(390 * 2, 844 * 2)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final out = Directory(target!);
    late PhotoStudioController controller;
    late Directory work;
    late String shelfPath;
    await tester.runAsync(() async {
      await _loadFonts();
      await out.create(recursive: true);
      work = await Directory.systemTemp.createTemp('studio-capture');
      final photo = await softFocus(bottleOnTable(w: 480, h: 600), radius: 2).toImage();
      controller = PhotoStudioController(
        engines: [const PlainBackgroundEngine(), const ManualCutoutEngine()],
      );
      await controller.openImage(photo);
      // A background photo, as a file, the way staff would add one.
      final shelf = await _shelf().toImage();
      final png = await shelf.toByteData(format: ui.ImageByteFormat.png);
      shelf.dispose();
      shelfPath = '${work.path}${Platform.pathSeparator}shelf.png';
      await File(shelfPath).writeAsBytes(png!.buffer.asUint8List());
    });
    addTearDown(() {
      controller.dispose();
      try {
        work.deleteSync(recursive: true);
      } catch (_) {
        // Held open on Windows; the temp folder is cleared later.
      }
    });

    StudioOutput? saved;
    await tester.pumpWidget(
      RepaintBoundary(
        key: _shot,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(brightness: Brightness.dark, useMaterial3: true, fontFamily: 'Inter'),
          home: PhotoStudioScreen(
            controller: controller,
            backdrops: StudioBackdropStore(root: () async => Directory('${work.path}/backdrops')),
            exportDirectory: Directory('${work.path}/export'),
            pickPhoto: (_) async => shelfPath,
            onSave: (output) async {
              saved = output;
              return null;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> work_([int ms = 500]) async {
      for (var waited = 0; waited < ms; waited += 50) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<void> shoot(String name) async {
      await tester.pump();
      final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_shot));
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        await File('${out.path}${Platform.pathSeparator}$name.png').writeAsBytes(png!.buffer.asUint8List());
      });
    }

    Future<void> tool(StudioTool t) async {
      await tester.tap(find.byKey(ValueKey('studio-tool-${t.name}')));
      await tester.pumpAndSettle();
    }

    await shoot('01-cut-out');

    await tool(StudioTool.brush);
    final canvas = tester.getCenter(find.byType(StudioBrushView));
    final finger = await tester.startGesture(canvas + const Offset(-40, 60));
    await finger.moveBy(const Offset(30, -40));
    await finger.moveBy(const Offset(30, -30));
    await tester.pump();
    await shoot('02-brush-erasing');
    await finger.up();
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('studio-undo')));
    await tester.pump();

    await tool(StudioTool.background);
    await tester.tap(find.byKey(const ValueKey('studio-bg-mint')));
    await tester.pumpAndSettle();
    await shoot('03-background-colour');

    await tester.tap(find.byKey(const ValueKey('studio-bg-gallery')));
    await work_(900);
    await tester.pumpAndSettle();
    await shoot('04-background-own-photo');

    await tool(StudioTool.shadow);
    await tester.tap(find.byKey(const ValueKey('studio-shadow-drop')));
    await tester.pumpAndSettle();
    await shoot('05-shadow-lifted');
    await tester.tap(find.byKey(const ValueKey('studio-shadow-contact')));
    await tester.pumpAndSettle();

    await tool(StudioTool.adjust);
    await tester.drag(find.byKey(const ValueKey('studio-adjust-saturation')), const Offset(40, 0));
    await tester.pumpAndSettle();
    await shoot('06-adjust');

    await tool(StudioTool.background);
    await work_(400);
    await shoot('06b-background-list');

    await tool(StudioTool.frame);
    await tester.tap(find.byKey(const ValueKey('studio-frame-portrait')));
    await tester.pumpAndSettle();
    await shoot('07-frame-portrait');

    await tester.tap(find.byKey(const ValueKey('studio-frame-square')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('studio-done')));
    await tester.pump();
    await shoot('08-saving');
    await work_(3000);

    expect(saved, isNotNull, reason: 'the export ran');
    await tester.runAsync(() async {
      await saved!.picture.copy('${out.path}${Platform.pathSeparator}09-exported-picture.jpg');
      await saved!.cutout?.copy('${out.path}${Platform.pathSeparator}10-exported-cutout.png');
    });
  }, skip: target == null || target.isEmpty);
}
