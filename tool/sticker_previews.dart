import 'dart:io';
import 'dart:ui' as ui;
import 'package:azaman/widgets/sticker_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';

// Run with flutter test tool/sticker_previews.dart when the bundled packs change.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('render the middle frame of each approved sticker', () async {
    final folder = await Directory(
      'assets/stickers/previews',
    ).create(recursive: true);
    for (final path in chatStickers.keys) {
      final data = await rootBundle.load(path);
      final animation = await LottieComposition.decodeGZip(
        Uint8List.sublistView(data),
      );
      final recorder = ui.PictureRecorder();
      const side = 144;
      LottieDrawable(animation!)
        ..setProgress(.5)
        ..draw(
          Canvas(recorder),
          const Rect.fromLTWH(0, 0, 144, 144),
          fit: BoxFit.contain,
        );
      final picture = recorder.endRecording();
      final image = await picture.toImage(side, side);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(
        '${folder.path}/${path.split('/').last.replaceFirst('.tgs', '.png')}',
      ).writeAsBytes(Uint8List.sublistView(bytes!));
      image.dispose();
      picture.dispose();
    }
  });
}
