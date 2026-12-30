import 'dart:async';
import 'dart:math' show max, min;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _size = 32;
const _paper = Color(0xffffefda);

/// Use the closest whole percentage of the original colour that reads on cream.
Color welcomeInk(Color color) {
  final rgb = color.toARGB32();
  final paper = _paper.computeLuminance() + .05;
  for (var percent = 100; percent > 0; percent--) {
    int channel(int shift) => (((rgb >> shift) & 255) * percent / 100).round();
    final ink = Color.fromARGB(255, channel(16), channel(8), channel(0));
    if (paper / (ink.computeLuminance() + .05) >= 4.5) return ink;
  }
  return const Color(0xff000000);
}

// Match the public logo folder used by BusinessService.uploadBusinessImage.
// Never resolve arbitrary merchant links, Cloudinary fetches or transforms.
final _logo = RegExp(
  r'^https://res\.cloudinary\.com/([A-Za-z0-9_-]{1,64})/image/upload/'
  r'((?:v[0-9]{1,20}/)?azaman/business/logos/[A-Za-z0-9_-]{1,200}'
  r'\.(?:png|webp|jpe?g|gif|heic|heif))$',
);

String? welcomeLogoDisplayUrl(String? url) {
  if (url == null) return null;
  final match = _logo.firstMatch(url);
  if (match == null || match.end != url.length) return null;
  return 'https://res.cloudinary.com/${match[1]}/image/upload/'
      'c_limit,w_212,h_212,f_png/${match[2]}';
}

String? welcomeLogoSampleUrl(String url) {
  final match = _logo.firstMatch(url);
  if (match == null || match.end != url.length) return null;
  return 'https://res.cloudinary.com/${match[1]}/image/upload/'
      'c_scale,w_$_size,h_$_size,f_png/${match[2]}';
}

class _Bucket {
  int count = 0;
  int red = 0;
  int green = 0;
  int blue = 0;

  Color get average => Color.fromARGB(
    255,
    (red / count).round(),
    (green / count).round(),
    (blue / count).round(),
  );
}

/// Straight RGBA. Scan through transparent padding from each side, giving
/// the first colourful pixel one vote per direction, as in Studio.
@visibleForTesting
Color? welcomeEdgeColor(Uint8List pixels) {
  if (pixels.length != _size * _size * 4) return null;
  final buckets = <int, _Bucket>{};

  void scan(int start, int stride) {
    for (var step = 0; step < _size; step++) {
      final i = 4 * (start + step * stride);
      if (pixels[i + 3] < 192) continue;
      final r = pixels[i], g = pixels[i + 1], b = pixels[i + 2];
      final high = max(r, max(g, b));
      final low = min(r, min(g, b));
      if (high < 48 || low > 224 || high - low < 32) continue;
      final key = ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4);
      final bucket = buckets.putIfAbsent(key, _Bucket.new);
      bucket.count++;
      bucket.red += r;
      bucket.green += g;
      bucket.blue += b;
      break;
    }
  }

  for (var i = 0; i < _size; i++) {
    scan(i * _size, 1);
    scan(i * _size + _size - 1, -1);
    scan(i, _size);
    scan(i + _size * (_size - 1), -_size);
  }
  _Bucket? best;
  for (final bucket in buckets.values) {
    if (best == null || bucket.count > best.count) best = bucket;
  }
  return best?.average;
}

/// A missing sample leaves the caller's brand fallback untouched. Resolve a
/// fixed-size raster through Flutter's shared image cache, with a second
/// size bound on the local decoder even if the CDN ignores the transform.
final welcomeLogoColorProvider = FutureProvider.autoDispose
    .family<Color?, String>((ref, url) async {
      final sample = welcomeLogoSampleUrl(url);
      if (sample == null) return null;
      final stream = ResizeImage(
        NetworkImage(sample),
        width: _size,
        height: _size,
      ).resolve(ImageConfiguration.empty);
      final result = Completer<Color?>();
      void finish(Color? color) {
        if (!result.isCompleted) result.complete(color);
      }

      var reading = false;
      final listener = ImageStreamListener((info, _) async {
        try {
          if (reading || result.isCompleted) return;
          reading = true;
          final image = info.image;
          if (image.width != _size || image.height != _size) {
            finish(null);
            return;
          }
          final data = await image.toByteData(
            format: ui.ImageByteFormat.rawStraightRgba,
          );
          finish(
            data == null ? null : welcomeEdgeColor(Uint8List.sublistView(data)),
          );
        } catch (_) {
          finish(null);
        } finally {
          info.dispose();
        }
      }, onError: (_, _) => finish(null));

      ref.onDispose(() => finish(null));
      final timeout = Timer(const Duration(seconds: 3), () => finish(null));
      try {
        stream.addListener(listener);
        return await result.future;
      } finally {
        timeout.cancel();
        stream.removeListener(listener);
      }
    });
