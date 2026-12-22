// lib/photo_studio/studio_export.dart
// =============================================================================
// Product Photo Studio: turning an edit into files.
//
// Two files come out of one edit:
//   • the picture: the product on its background, in the chosen frame. A JPEG
//     (small enough for a slow connection), or a PNG when the background is
//     transparent;
//   • the cut-out: the product alone on nothing, as a PNG. The app floats it
//     over cards and store pages. Only made when something was cut away.
//
// Both are drawn by the same painter the editor's preview uses.
// =============================================================================

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import 'studio_models.dart';
import 'studio_renderer.dart';

/// The picture's long side, in pixels. Large enough for a full-screen product
/// page and for the marketplaces that ask for 1500 px or more; small enough
/// to upload on a weak signal.
const int kStudioExportLongSide = 1600;

class StudioOutput {
  const StudioOutput({
    required this.picture,
    required this.pictureWidth,
    required this.pictureHeight,
    required this.cutout,
    required this.edit,
    required this.engineId,
  });

  /// The finished picture (.jpg, or .png when its background is transparent).
  final File picture;
  final int pictureWidth;
  final int pictureHeight;

  /// The product alone on a transparent background (.png), or null when the
  /// whole photo was kept.
  final File? cutout;

  /// The edit, as saved data, so it can be reopened and changed later.
  final Map<String, dynamic> edit;

  /// Which engine made the cut-out.
  final String engineId;

  /// Removes the files from this phone, once nothing needs them.
  Future<void> deleteFiles() async {
    for (final file in [picture, ?cutout]) {
      await _deleteQuietly(file);
    }
  }
}

Future<void> _deleteQuietly(File file) async {
  try {
    await file.delete();
  } catch (_) {
    // Already gone, or still held open: the system clears its temporary
    // folder in time.
  }
}

/// The encoded bytes of one edit.
class StudioEncoded {
  const StudioEncoded({
    required this.picture,
    required this.pictureIsPng,
    required this.width,
    required this.height,
    required this.cutout,
  });

  final Uint8List picture;
  final bool pictureIsPng;
  final int width;
  final int height;
  final Uint8List? cutout;
}

Uint8List _encodeJpeg(
  (Uint8List rgba, int width, int height, int quality) job,
) {
  final image = img.Image.fromBytes(
    width: job.$2,
    height: job.$3,
    bytes: job.$1.buffer,
    bytesOffset: job.$1.offsetInBytes,
    numChannels: 4,
    order: img.ChannelOrder.rgba,
  );
  return img.encodeJpg(image, quality: job.$4);
}

Future<Uint8List> _png(ui.Image image) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  if (data == null) throw StateError('The picture could not be encoded.');
  return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}

/// Draws and encodes [scene]. [withCutout] also makes the transparent
/// cut-out.
Future<StudioEncoded> encodeStudio(
  StudioScene scene, {
  int longSide = kStudioExportLongSide,
  int jpegQuality = 88,
  bool withCutout = true,
}) async {
  final size = scene.doc.frame.pixelSize(longSide);
  final picture = await renderStudioImage(scene, size);
  try {
    final Uint8List pictureBytes;
    final transparent = scene.doc.background.isTransparent;
    if (transparent) {
      pictureBytes = await _png(picture);
    } else {
      final raw = await picture.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (raw == null) throw StateError('The picture could not be read back.');
      // Encoding is plain arithmetic, so it runs off the UI thread.
      pictureBytes = await compute(_encodeJpeg, (
        raw.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes),
        picture.width,
        picture.height,
        jpegQuality,
      ), debugLabel: 'studio-jpeg');
    }
    Uint8List? cutoutBytes;
    if (withCutout && !scene.cover) {
      final cutout = await renderStudioCutout(scene);
      try {
        cutoutBytes = await _png(cutout);
      } finally {
        cutout.dispose();
      }
    }
    return StudioEncoded(
      picture: pictureBytes,
      pictureIsPng: transparent,
      width: picture.width,
      height: picture.height,
      cutout: cutoutBytes,
    );
  } finally {
    picture.dispose();
  }
}

/// Draws [scene] and writes its files into [directory].
Future<StudioOutput> exportStudio(
  StudioScene scene, {
  required Directory directory,
  required String engineId,
  int longSide = kStudioExportLongSide,
  int jpegQuality = 88,
}) async {
  final encoded = await encodeStudio(
    scene,
    longSide: longSide,
    jpegQuality: jpegQuality,
  );
  await directory.create(recursive: true);
  final stamp = DateTime.now().microsecondsSinceEpoch;
  final picture = File(
    '${directory.path}${Platform.pathSeparator}studio-$stamp.${encoded.pictureIsPng ? 'png' : 'jpg'}',
  );
  File? cutout;
  try {
    await picture.writeAsBytes(encoded.picture, flush: true);
    final cutoutBytes = encoded.cutout;
    if (cutoutBytes != null) {
      cutout = File(
        '${directory.path}${Platform.pathSeparator}studio-$stamp-cutout.png',
      );
      await cutout.writeAsBytes(cutoutBytes, flush: true);
    }
  } catch (_) {
    // A full phone must not be filled further by half an export.
    await _deleteQuietly(picture);
    if (cutout != null) await _deleteQuietly(cutout);
    rethrow;
  }
  return StudioOutput(
    picture: picture,
    pictureWidth: encoded.width,
    pictureHeight: encoded.height,
    cutout: cutout,
    edit: studioEditRecord(scene.doc, engineId: engineId),
    engineId: engineId,
  );
}

/// The edit as saved with the product: the settings, without the brush
/// strokes' points (they only mean something over the original photo, which
/// is not uploaded) and without a background photo's id, which is a file path
/// on this phone and nobody else's business.
Map<String, dynamic> studioEditRecord(
  StudioDocument doc, {
  required String engineId,
}) {
  final json = doc.toJson()..remove('strokes');
  final background = doc.background.toJson()..remove('photoId');
  return {
    ...json,
    'background': background,
    'engine': engineId,
    'brushStrokes': doc.strokes.length,
  };
}
