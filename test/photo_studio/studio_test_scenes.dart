// Synthetic product photos for the Photo Studio tests: small scenes with a
// known product shape, so a test can say exactly which pixels must be kept
// and which must go.

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:azaman/photo_studio/cutout_engine.dart';

typedef Rgb = (int r, int g, int b);

/// A deterministic 0..1 noise value per pixel.
double pixelNoise(int x, int y, [int seed = 7]) {
  var h = x * 374761393 + y * 668265263 + seed * 2147483647;
  h = (h ^ (h >> 13)) * 1274126177;
  h = h ^ (h >> 16);
  return (h & 0xFFFF) / 0xFFFF;
}

int _c(num v) => v < 0 ? 0 : (v > 255 ? 255 : v.round());

/// Builds straight RGBA pixels from a per-pixel colour function.
Uint8List buildRgba(int w, int h, Rgb Function(int x, int y) colour) {
  final out = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final (r, g, b) = colour(x, y);
      final o = (y * w + x) * 4;
      out[o] = _c(r);
      out[o + 1] = _c(g);
      out[o + 2] = _c(b);
      out[o + 3] = 255;
    }
  }
  return out;
}

/// A scene: what it looks like, and where its product is.
class TestScene {
  TestScene(this.width, this.height, this.rgba, this.isProduct);

  final int width;
  final int height;
  final Uint8List rgba;

  /// Ground truth.
  final bool Function(int x, int y) isProduct;

  Future<ui.Image> toImage() {
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(rgba, width, height, ui.PixelFormat.rgba8888, done.complete);
    return done.future;
  }

  /// Share of product pixels kept and share of background pixels removed,
  /// for an alpha mask at this scene's size. Pixels within [edge] of the
  /// product's outline are not counted: an edge may fall a pixel either way.
  ({double kept, double removed}) score(Uint8List alpha, {int edge = 2}) {
    var product = 0, productKept = 0, background = 0, backgroundRemoved = 0;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final inside = isProduct(x, y);
        var nearEdge = false;
        for (var dy = -edge; dy <= edge && !nearEdge; dy += edge) {
          for (var dx = -edge; dx <= edge; dx += edge) {
            final nx = x + dx, ny = y + dy;
            if (nx < 0 || ny < 0 || nx >= width || ny >= height) continue;
            if (isProduct(nx, ny) != inside) {
              nearEdge = true;
              break;
            }
          }
        }
        if (nearEdge) continue;
        final a = alpha[y * width + x];
        if (inside) {
          product++;
          if (a >= 128) productKept++;
        } else {
          background++;
          if (a < 128) backgroundRemoved++;
        }
      }
    }
    return (
      kept: product == 0 ? 1 : productKept / product,
      removed: background == 0 ? 1 : backgroundRemoved / background,
    );
  }
}

bool _inBottle(int x, int y, int w, int h, {double cx = 0.5, double bottom = 0.86}) {
  // A bottle: a body, shoulders and a neck with a cap.
  final fx = x / w - cx, fy = y / h;
  final bodyTop = bottom - 0.46, neckTop = bottom - 0.66;
  if (fy > bottom || fy < neckTop) return false;
  if (fy >= bodyTop) return fx.abs() <= 0.15;
  final shoulder = bodyTop - 0.08;
  if (fy >= shoulder) {
    final t = (fy - shoulder) / 0.08;
    return fx.abs() <= 0.055 + 0.095 * t;
  }
  return fx.abs() <= 0.055;
}

Rgb _bottleColour(int x, int y, int w, int h, {double bottom = 0.86}) {
  final fy = y / h;
  final bodyTop = bottom - 0.46;
  // A cap, glass, and a pale label across the body.
  if (fy < bottom - 0.60) return (190, 40, 45);
  if (fy > bodyTop + 0.12 && fy < bodyTop + 0.34) {
    final n = pixelNoise(x, y, 3) * 8;
    return (238 - n.round(), 226 - n.round(), 200 - n.round());
  }
  final shade = ((x / w - 0.5) * 220).round();
  return (30 + shade ~/ 3, 110 + shade ~/ 2, 60 + shade ~/ 4);
}

/// A bottle on a sheet of white paper, lit from the top left, with a soft
/// shadow under it.
TestScene bottleOnPaper({int w = 220, int h = 260}) {
  bool product(int x, int y) => _inBottle(x, y, w, h);
  final rgba = buildRgba(w, h, (x, y) {
    if (product(x, y)) return _bottleColour(x, y, w, h);
    // Paper: bright, falling off towards the bottom right.
    final fall = 28 * (x / w * 0.5 + y / h * 0.5);
    final n = pixelNoise(x, y) * 5;
    var v = 244 - fall - n;
    // A soft shadow to the right of the base.
    final dx = (x / w - 0.62) / 0.2, dy = (y / h - 0.86) / 0.035;
    final d = dx * dx + dy * dy;
    if (d < 1) v -= 34 * (1 - d);
    return (v.round(), v.round(), (v - 3).round());
  });
  return TestScene(w, h, rgba, product);
}

/// The same bottle on a wooden table in front of a painted wall: two plain
/// surfaces, each with its own grain and light.
TestScene bottleOnTable({int w = 220, int h = 260}) {
  bool product(int x, int y) => _inBottle(x, y, w, h);
  final tableTop = (h * 0.7).round();
  final rgba = buildRgba(w, h, (x, y) {
    if (product(x, y)) return _bottleColour(x, y, w, h);
    if (y >= tableTop) {
      // Wood: warm, with streaks along x.
      final streak = (math.sin(y * 0.9) * 6 + pixelNoise(x ~/ 9, y, 11) * 10).round();
      final light = (18 * (1 - x / w)).round();
      return (168 + streak + light, 118 + streak + light, 72 + streak ~/ 2 + light);
    }
    // Wall: a pale blue-grey, darker to the right.
    final n = (pixelNoise(x, y, 5) * 6).round();
    final fall = (22 * x / w).round();
    return (196 - fall - n, 208 - fall - n, 216 - fall - n);
  });
  return TestScene(w, h, rgba, product);
}

/// A bottle standing on the very bottom edge of the frame.
TestScene bottleAtEdge({int w = 220, int h = 260}) {
  bool product(int x, int y) => _inBottle(x, y, w, h, bottom: 1.0);
  final rgba = buildRgba(w, h, (x, y) {
    if (product(x, y)) return _bottleColour(x, y, w, h, bottom: 1.0);
    final n = (pixelNoise(x, y) * 6).round();
    return (228 - n, 226 - n, 220 - n);
  });
  return TestScene(w, h, rgba, product);
}

/// A ring (a bangle, a plate rim): the surface shows through the middle.
TestScene ringOnCloth({int w = 220, int h = 220}) {
  bool product(int x, int y) {
    final dx = x - w / 2, dy = y - h / 2;
    final r = math.sqrt(dx * dx + dy * dy);
    return r >= w * 0.2 && r <= w * 0.33;
  }

  final rgba = buildRgba(w, h, (x, y) {
    if (product(x, y)) {
      final n = (pixelNoise(x, y, 9) * 14).round();
      return (212 + n, 168 + n, 44);
    }
    final weave = ((x + y) % 4 == 0 ? 5 : 0) + (pixelNoise(x, y) * 5).round();
    return (52 + weave, 60 + weave, 96 + weave);
  });
  return TestScene(w, h, rgba, product);
}

/// A product in front of a busy market stall: nothing plain about it.
TestScene bottleInMarket({int w = 220, int h = 260}) {
  bool product(int x, int y) => _inBottle(x, y, w, h);
  final rgba = buildRgba(w, h, (x, y) {
    if (product(x, y)) return _bottleColour(x, y, w, h);
    // Blocks of unrelated colours, about a twelfth of the photo each.
    final bx = x ~/ 18, by = y ~/ 18;
    final a = pixelNoise(bx, by, 21), b = pixelNoise(bx, by, 22), c = pixelNoise(bx, by, 23);
    return ((40 + a * 200).round(), (40 + b * 200).round(), (40 + c * 200).round());
  });
  return TestScene(w, h, rgba, product);
}

/// [scene] as a phone would really capture it: slightly out of focus, so
/// every edge is a ramp a few pixels wide rather than a step. The product's
/// ground truth is unchanged.
TestScene softFocus(TestScene scene, {int radius = 2}) {
  final w = scene.width, h = scene.height;
  var src = scene.rgba;
  // Two box blurs, across then down, twice: close to a Gaussian.
  for (var pass = 0; pass < 2; pass++) {
    final across = Uint8List(src.length);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        for (var c = 0; c < 3; c++) {
          var sum = 0, n = 0;
          for (var k = -radius; k <= radius; k++) {
            final xx = x + k;
            if (xx < 0 || xx >= w) continue;
            sum += src[(y * w + xx) * 4 + c];
            n++;
          }
          across[(y * w + x) * 4 + c] = sum ~/ n;
        }
        across[(y * w + x) * 4 + 3] = 255;
      }
    }
    final down = Uint8List(src.length);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        for (var c = 0; c < 3; c++) {
          var sum = 0, n = 0;
          for (var k = -radius; k <= radius; k++) {
            final yy = y + k;
            if (yy < 0 || yy >= h) continue;
            sum += across[(yy * w + x) * 4 + c];
            n++;
          }
          down[(y * w + x) * 4 + c] = sum ~/ n;
        }
        down[(y * w + x) * 4 + 3] = 255;
      }
    }
    src = down;
  }
  return TestScene(w, h, src, scene.isProduct);
}

/// A white tub with a pale lid on a white counter under a hard light: the
/// hardest plain-background case, where product and surface nearly match.
TestScene whiteTubOnWhite({int w = 220, int h = 220}) {
  bool product(int x, int y) {
    final fx = x / w - 0.5, fy = y / h;
    return fx.abs() <= 0.2 && fy >= 0.35 && fy <= 0.8;
  }

  final rgba = buildRgba(w, h, (x, y) {
    final n = (pixelNoise(x, y) * 4).round();
    if (product(x, y)) {
      final fy = y / h;
      // A band of print round the middle; the rest is as white as the counter.
      if (fy > 0.5 && fy < 0.66) return (40, 90, 170);
      return (246 - n, 246 - n, 244 - n);
    }
    return (240 - n, 240 - n, 238 - n);
  });
  return TestScene(w, h, rgba, product);
}

/// A simple scene for editor tests: a solid red product on white, as an
/// image, with a mask image that matches it exactly.
Future<({ui.Image photo, ui.Image mask, ui.Rect product})> redBoxScene({
  int w = 200,
  int h = 200,
  ui.Rect? product,
}) async {
  final box = product ?? const ui.Rect.fromLTRB(60, 50, 140, 150);
  bool inside(int x, int y) => x >= box.left && x < box.right && y >= box.top && y < box.bottom;
  final rgba = buildRgba(w, h, (x, y) => inside(x, y) ? (220, 30, 30) : (255, 255, 255));
  final photo = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, photo.complete);
  final alpha = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (inside(x, y)) {
        final o = (y * w + x) * 4;
        alpha[o] = 255;
        alpha[o + 1] = 255;
        alpha[o + 2] = 255;
        alpha[o + 3] = 255;
      }
    }
  }
  final mask = Completer<ui.Image>();
  ui.decodeImageFromPixels(alpha, w, h, ui.PixelFormat.rgba8888, mask.complete);
  return (photo: await photo.future, mask: await mask.future, product: box);
}

/// Reads one pixel of [image] as straight RGBA.
Future<List<int>> pixelAt(ui.Image image, int x, int y) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
  final o = (y * image.width + x) * 4;
  return [data!.getUint8(o), data.getUint8(o + 1), data.getUint8(o + 2), data.getUint8(o + 3)];
}

/// An engine that answers with a fixed box, or fails, as the test asks.
class FakeEngine implements CutoutEngine {
  FakeEngine(
    this.id, {
    this.box = const ui.Rect.fromLTRB(60, 50, 140, 150),
    this.available = true,
    this.failure,
    this.note,
    this.progress,
  });

  @override
  final String id;
  final ui.Rect? box;
  bool available;
  String? failure;
  final String? note;
  final String? progress;
  int calls = 0;

  @override
  String get label => id;
  @override
  String get hint => 'A test engine.';
  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<CutoutResult> cutOut(CutoutRequest request) async {
    calls++;
    if (progress != null) request.onProgress?.call(progress!);
    if (failure != null) throw CutoutUnavailable(failure!);
    final w = request.photo.width, h = request.photo.height;
    final alpha = Uint8List(w * h);
    final b = box;
    if (b != null) {
      for (var y = b.top.toInt(); y < b.bottom; y++) {
        for (var x = b.left.toInt(); x < b.right; x++) {
          alpha[y * w + x] = 255;
        }
      }
    }
    return CutoutResult(mask: await maskImageFromAlpha(alpha, w, h), engineId: id, note: note);
  }
}
