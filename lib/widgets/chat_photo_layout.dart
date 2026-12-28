// How a photo sits in a chat thread (owner, 23 Dec 2026).
//
// A photo is shown at its own shape, edge to edge in its bubble with no
// frame, the way current messaging apps show full-size pictures:
//
//   • a portrait photo up to a phone's shape (9:16) shows whole;
//   • a shorter photo keeps its own aspect ratio;
//   • a photo taller than a phone is cropped to the phone shape, centred,
//     so a very long picture cannot take over the thread (the viewer still
//     opens it whole);
//   • a very wide panorama is cropped to 2:1 so it never becomes a sliver.
//
// The size comes from the message (metadata.media, measured by the sender's
// app or the upload). An older message without one is measured once its
// picture loads; until then it holds a 4:5 box.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// Tallest shape shown whole: a phone held upright (height / width).
const double kChatPhotoTallest = 16 / 9;

/// Widest shape shown whole (height / width).
const double kChatPhotoWidest = 1 / 2;

/// The box an unmeasured photo holds while it loads (height / width).
const double kChatPhotoUnknown = 5 / 4;

/// Stable request size shared with the full-screen viewer.
const double kChatPhotoMaxWidth = 300;

/// Leave room for the conversation around a preview. The viewer still gets
/// the same cached image, independent of screen size and orientation.
Size chatPreviewBox({
  required Size screen,
  double? maxWidth,
  int? width,
  int? height,
  bool video = false,
}) {
  final limit = (screen.width * 0.64).clamp(0.0, 248.0).toDouble();
  final film =
      video && (width == null || height == null || width <= 0 || height <= 0);
  return chatPhotoBox(
    maxWidth: maxWidth == null || maxWidth > limit ? limit : maxWidth,
    maxHeight: screen.height * 0.46,
    width: film ? 16 : width,
    height: film ? 9 : height,
  );
}

/// The on-screen box for a photo of [width] x [height] pixels in a bubble at
/// most [maxWidth] wide, never taller than [maxHeight]. Unknown sizes get the
/// 4:5 loading box. The photo is drawn with BoxFit.cover in this box, so only
/// pictures beyond the tallest or widest shape lose an edge.
Size chatPhotoBox({
  required double maxWidth,
  required double maxHeight,
  int? width,
  int? height,
}) {
  final w = maxWidth.clamp(0.0, kChatPhotoMaxWidth).toDouble();
  final known = width != null && height != null && width > 0 && height > 0;
  final ratio = known
      ? (height / width).clamp(kChatPhotoWidest, kChatPhotoTallest).toDouble()
      : kChatPhotoUnknown;
  var boxW = w;
  var boxH = w * ratio;
  if (boxH > maxHeight && maxHeight > 0) {
    // A short screen (landscape, split view): shrink the whole box so the
    // photo keeps its shape instead of being cropped harder.
    boxH = maxHeight;
    boxW = maxHeight / ratio;
  }
  return Size(boxW, boxH);
}

/// The pixel size of an encoded photo, or null when it cannot be decoded.
Future<({int width, int height})?> measureChatPhoto(Uint8List bytes) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final size = (width: descriptor.width, height: descriptor.height);
    descriptor.dispose();
    buffer.dispose();
    return size.width > 0 && size.height > 0 ? size : null;
  } catch (_) {
    return null;
  }
}

/// Reads a loaded picture's pixel size once, for messages sent before sizes
/// were recorded. [onSize] runs at most once, and never after [cancel].
class ChatPhotoSizeProbe {
  ChatPhotoSizeProbe(ImageProvider provider, this.onSize) {
    _stream = provider.resolve(ImageConfiguration.empty);
    _listener = ImageStreamListener((info, _) {
      final img = info.image;
      if (!_done) {
        _done = true;
        onSize(img.width, img.height);
      }
      cancel();
    }, onError: (_, __) => cancel());
    _stream!.addListener(_listener!);
  }

  final void Function(int width, int height) onSize;
  ImageStream? _stream;
  ImageStreamListener? _listener;
  bool _done = false;

  void cancel() {
    _done = true;
    final s = _stream, l = _listener;
    _stream = null;
    _listener = null;
    if (s != null && l != null) s.removeListener(l);
  }
}
