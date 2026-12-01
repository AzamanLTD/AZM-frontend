import 'dart:io';
import 'dart:ui' as ui;

import 'package:azaman/experience/launch/azaman_intro.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Renders the launch frame by frame as PNGs, to review a change to it or to
/// make a preview video. Not part of the test suite (`flutter test` only runs
/// test/).
///
///   FRAMES_OUT=<dir> flutter test tool/launch_assets/render_launch_frames_test.dart
///
/// Optional: FRAMES_FPS (60), FRAMES_RATIO (pixel ratio of the PNGs, 2),
/// FRAMES_THEME (dark or light; both by default), FRAMES_W and FRAMES_H (the
/// screen in logical pixels, 390 x 844). Then, for example:
///   ffmpeg -framerate 60 -i <dir>/dark/f%04d.png -pix_fmt yuv420p dark.mp4
void main() {
  final outDir = Platform.environment['FRAMES_OUT'];
  final fps = int.tryParse(Platform.environment['FRAMES_FPS'] ?? '') ?? 60;
  final ratio =
      double.tryParse(Platform.environment['FRAMES_RATIO'] ?? '') ?? 2;
  final only = Platform.environment['FRAMES_THEME'];
  final w = double.tryParse(Platform.environment['FRAMES_W'] ?? '') ?? 390;
  final h = double.tryParse(Platform.environment['FRAMES_H'] ?? '') ?? 844;

  setUpAll(() async {
    final loader = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter-Variable.ttf'));
    await loader.load();
  });

  for (final (name, chrome) in <(String, LaunchChrome)>[
    ('dark', LaunchChrome.dark),
    ('light', LaunchChrome.light),
  ]) {
    if (only != null && only != name) continue;
    testWidgets('frames $name', (tester) async {
      // ignore: invalid_use_of_visible_for_testing_member
      resetLaunchPlayGuard();
      tester.view.physicalSize = Size(w * 3, h * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final dir = Directory('$outDir/$name')..createSync(recursive: true);
      final key = GlobalKey<AzamanLaunchState>();
      final boundary = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: RepaintBoundary(
            key: boundary,
            child: AzamanLaunch(key: key, chrome: chrome),
          ),
        ),
      );
      final step = Duration(microseconds: (1000000 / fps).round());
      final totalFrames =
          ((AzamanIntro.total.inMilliseconds +
                      200 +
                      AzamanIntro.exit.inMilliseconds +
                      200) *
                  fps /
                  1000)
              .ceil();
      final exitAt = ((AzamanIntro.total.inMilliseconds + 200) * fps / 1000)
          .round();
      for (var i = 0; i < totalFrames; i++) {
        if (i == exitAt) key.currentState!.exit();
        if (i > 0) await tester.pump(step);
        final ro =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final ui.Image img = await ro.toImage(pixelRatio: ratio);
          final data = await img.toByteData(format: ui.ImageByteFormat.png);
          File(
            '${dir.path}/f${i.toString().padLeft(4, '0')}.png',
          ).writeAsBytesSync(data!.buffer.asUint8List());
          img.dispose();
        });
      }
    }, timeout: const Timeout(Duration(minutes: 20)));
  }
}
