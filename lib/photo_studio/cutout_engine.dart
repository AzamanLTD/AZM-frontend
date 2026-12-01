// lib/photo_studio/cutout_engine.dart
// =============================================================================
// Product Photo Studio: cut-out engines.
//
// An engine looks at a photo and answers with a mask: an image whose alpha
// says how much each pixel belongs to the product. The editor then lets staff
// correct that mask with the brush, so no engine has to be perfect, and the
// studio works on every phone:
//
//   • the on-device ML engine for the platform, where the phone has one
//     (see cutout_engine_mlkit.dart);
//   • [PlainBackgroundEngine], here, in pure Dart: for a product shot on a
//     plain surface (a table, a wall, a sheet of paper), which is how most
//     product photos are taken. No model, no download, any phone;
//   • [ManualCutoutEngine]: keeps the whole photo, for staff who only want to
//     brush, or to keep the original background.
// =============================================================================

import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'studio_models.dart';

/// What an engine is asked to cut out.
class CutoutRequest {
  const CutoutRequest({required this.photo, this.filePath, this.onProgress});

  /// The photo, decoded at the editor's working size.
  final ui.Image photo;

  /// The same photo on disk, for engines that read files.
  final String? filePath;

  /// Called with a short sentence for staff when the engine has something to
  /// say while it works (for example a one-time download).
  final void Function(String message)? onProgress;
}

/// An engine's answer.
class CutoutResult {
  const CutoutResult({
    required this.mask,
    required this.engineId,
    this.confident = true,
    this.note,
    this.suggestedEdge,
  });

  /// Alpha = how much each pixel is product. Any resolution.
  final ui.Image mask;
  final String engineId;

  /// False when the engine thinks its own answer is poor (for example a busy
  /// background handed to the plain-background engine). The editor says so
  /// and points at the brush.
  final bool confident;

  /// A short sentence for staff about this result, when there is one.
  final String? note;

  /// The edge finish that suits this engine's masks, when it has a view. The
  /// editor starts from it; staff can still move the sliders.
  final EdgeSettings? suggestedEdge;
}

/// Thrown when an engine cannot run on this phone or failed on this photo.
/// [message] is written for staff.
class CutoutUnavailable implements Exception {
  const CutoutUnavailable(this.message);
  final String message;
  @override
  String toString() => message;
}

abstract class CutoutEngine {
  /// Stable id, saved with drafts and reported with uploads.
  String get id;

  /// The name staff see.
  String get label;

  /// One line on what it is good at.
  String get hint;

  /// Whether this phone can run it right now.
  Future<bool> isAvailable();

  Future<CutoutResult> cutOut(CutoutRequest request);
}

/// An image whose alpha is [alpha] (one byte per pixel).
Future<ui.Image> maskImageFromAlpha(Uint8List alpha, int width, int height) {
  assert(alpha.length == width * height);
  final rgba = Uint8List(width * height * 4);
  for (var i = 0, o = 0; i < alpha.length; i++, o += 4) {
    final a = alpha[i];
    // Premultiplied white.
    rgba[o] = a;
    rgba[o + 1] = a;
    rgba[o + 2] = a;
    rgba[o + 3] = a;
  }
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, width, height, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

/// [photo] scaled so its longer side is at most [maxSide], as straight RGBA.
Future<({Uint8List rgba, int width, int height})> readPhotoPixels(
  ui.Image photo, {
  int maxSide = 640,
}) async {
  final s = math.min(1.0, maxSide / math.max(photo.width, photo.height));
  final w = math.max(1, (photo.width * s).round());
  final h = math.max(1, (photo.height * s).round());
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder, ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
  canvas.drawImageRect(
    photo,
    ui.Rect.fromLTWH(0, 0, photo.width.toDouble(), photo.height.toDouble()),
    ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    ui.Paint()..filterQuality = ui.FilterQuality.medium,
  );
  final picture = recorder.endRecording();
  final small = await picture.toImage(w, h);
  picture.dispose();
  final data = await small.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
  small.dispose();
  if (data == null) throw const CutoutUnavailable('This photo could not be read.');
  return (rgba: data.buffer.asUint8List(), width: w, height: h);
}

/// Keeps the whole photo. Staff remove what they do not want with the brush.
class ManualCutoutEngine implements CutoutEngine {
  const ManualCutoutEngine();

  @override
  String get id => 'manual';
  @override
  String get label => 'Keep everything';
  @override
  String get hint => 'Start from the whole photo and erase with the brush.';

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<CutoutResult> cutOut(CutoutRequest request) async {
    final alpha = Uint8List(16)..fillRange(0, 16, 255);
    return CutoutResult(mask: await maskImageFromAlpha(alpha, 4, 4), engineId: id);
  }
}

/// The edge finish the plain-background engine's masks start with.
const EdgeSettings kPlainBackgroundEdge = EdgeSettings(feather: 0.25, shift: -0.35);

/// For a product on a plain surface: finds the surface from the photo's
/// border and removes everything connected to the border that looks like it.
class PlainBackgroundEngine implements CutoutEngine {
  const PlainBackgroundEngine({this.maxSide = 640});

  /// The size the photo is analysed at. The edge finish smooths the result
  /// up to export size.
  final int maxSide;

  @override
  String get id => 'plain-background';
  @override
  String get label => 'Plain background';
  @override
  String get hint => 'Best when the product sits on a table, wall or sheet of one colour.';

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<CutoutResult> cutOut(CutoutRequest request) async {
    final px = await readPhotoPixels(request.photo, maxSide: maxSide);
    final out = await compute(
      _plainBackgroundJob,
      (px.rgba, px.width, px.height),
      debugLabel: 'plain-background-cutout',
    );
    final mask = await maskImageFromAlpha(out.alpha, px.width, px.height);
    return CutoutResult(
      mask: mask,
      engineId: id,
      confident: out.confident,
      // Cutting out by colour keeps the rim of pixels where product and
      // surface mix; a slight trim takes that rim off.
      suggestedEdge: kPlainBackgroundEdge,
      note: out.confident
          ? null
          : out.coverage > 0.92
          ? 'The background here is busy, so little could be removed. Use the brush, or retake the photo on a plain surface.'
          : out.coverage < 0.02
          ? 'Almost everything looked like background. Use Restore to bring the product back, or retake with more contrast.'
          : 'This background is uneven, so check the edge and tidy it with the brush.',
    );
  }
}

PlainBackgroundAnalysis _plainBackgroundJob((Uint8List, int, int) job) =>
    analysePlainBackground(job.$1, job.$2, job.$3);

class PlainBackgroundAnalysis {
  const PlainBackgroundAnalysis(
    this.alpha,
    this.confident,
    this.coverage,
    this.borderPlainness,
    this.borderReached,
  );

  /// 255 = product, 0 = background.
  final Uint8List alpha;
  final bool confident;

  /// Share of the photo kept as product.
  final double coverage;

  /// Share of the photo's border explained by its few dominant colours.
  final double borderPlainness;

  /// Share of the photo's border the removed background reached.
  final double borderReached;
}

/// The pure algorithm behind [PlainBackgroundEngine], on straight RGBA.
///
/// 1. Model the surface: the dominant colours along the photo's border.
/// 2. Grow the background inward from the border: a pixel joins when it is
///    close to the model, or a little further but nearly the same as the
///    background pixel next to it (which follows soft shadows and lighting
///    falling off across a table, without leaking through a real edge).
/// 3. Tidy: drop product specks, and fill pinholes in the product.
///
/// Colour distance is measured with brightness counted less than hue, since
/// a plain surface varies mostly in brightness.
PlainBackgroundAnalysis analysePlainBackground(
  Uint8List rgba,
  int w,
  int h, {
  double tolerance = 1.0,
}) {
  final n = w * h;
  // Luma and chroma per pixel, as small ints.
  final yy = Int16List(n), cb = Int16List(n), cr = Int16List(n);
  for (var i = 0, o = 0; i < n; i++, o += 4) {
    final r = rgba[o], g = rgba[o + 1], b = rgba[o + 2];
    yy[i] = (0.299 * r + 0.587 * g + 0.114 * b).round();
    cb[i] = (128 - 0.168736 * r - 0.331264 * g + 0.5 * b).round();
    cr[i] = (128 + 0.5 * r - 0.418688 * g - 0.081312 * b).round();
  }
  int dist2(int y1, int b1, int r1, int y2, int b2, int r2) {
    final dy = y1 - y2, db = b1 - b2, dr = r1 - r2;
    // Brightness at about a third of the weight of colour.
    return (dy * dy * 11 >> 5) + db * db + dr * dr;
  }

  // 1. The border's dominant colours (coarse bins of luma and chroma), with
  // how much of each lies on each side of the photo.
  final ring = math.max(2, (math.min(w, h) * 0.035).round());
  // key -> [count, sumY, sumCb, sumCr, top, bottom, left, right]
  final bins = HashMap<int, List<int>>();
  var borderCount = 0;
  void sample(int i, int side) {
    final key = ((yy[i] >> 4) << 10) | ((cb[i] >> 3) << 5) | (cr[i] >> 3);
    final bin = bins.putIfAbsent(key, () => [0, 0, 0, 0, 0, 0, 0, 0]);
    bin[0]++;
    bin[1] += yy[i];
    bin[2] += cb[i];
    bin[3] += cr[i];
    bin[4 + side]++;
    borderCount++;
  }

  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (y < ring) {
        sample(y * w + x, 0);
      } else if (y >= h - ring) {
        sample(y * w + x, 1);
      } else if (x < ring) {
        sample(y * w + x, 2);
      } else if (x >= w - ring) {
        sample(y * w + x, 3);
      }
    }
  }
  // A surface runs along more than one side of the photo. A colour found on
  // one side only is more likely the product itself reaching the edge (a
  // bottle standing on the bottom of the frame), so it is not taken for
  // background unless nothing else is.
  final sideFloor = math.max(3, (borderCount * 0.012).round());
  int sides(List<int> bin) {
    var n = 0;
    for (var s = 4; s < 8; s++) {
      if (bin[s] >= sideFloor) n++;
    }
    return n;
  }

  final ranked = bins.values.toList()..sort((a, b) => b[0].compareTo(a[0]));
  final model = <List<int>>[];
  var explained = 0;
  for (final bin in ranked) {
    if (model.length >= 4) break;
    if (bin[0] < borderCount * 0.04 && model.isNotEmpty) break;
    if (sides(bin) < 2) continue;
    model.add([bin[1] ~/ bin[0], bin[2] ~/ bin[0], bin[3] ~/ bin[0]]);
    explained += bin[0];
  }
  if (model.isEmpty && ranked.isNotEmpty) {
    final bin = ranked.first;
    model.add([bin[1] ~/ bin[0], bin[2] ~/ bin[0], bin[3] ~/ bin[0]]);
    explained += bin[0];
  }
  final plainness = borderCount == 0 ? 0.0 : explained / borderCount;

  // 2. Grow the background in from the border.
  int modelDist(int i) {
    var best = 1 << 30;
    for (final m in model) {
      final d = dist2(yy[i], cb[i], cr[i], m[0], m[1], m[2]);
      if (d < best) best = d;
    }
    return best;
  }

  int modelChroma(int i) {
    var best = 1 << 30;
    for (final m in model) {
      final db = cb[i] - m[1], dr = cr[i] - m[2];
      final d = db * db + dr * dr;
      if (d < best) best = d;
    }
    return best;
  }

  // How closely the surface hugs its own model sets how strict to be: clean
  // paper is held to a tight tolerance (so a pale label on it survives),
  // grainy wood to a looser one. Measured on the border, ignoring its
  // furthest tenth-and-a-half, which may be the product reaching the edge.
  final spread = <int>[], chromaSpread = <int>[], roughness = <int>[];
  for (var y = 0; y < h; y++) {
    final edgeRow = y < ring || y >= h - ring;
    for (var x = 0; x < w; x++) {
      if (!(edgeRow || x < ring || x >= w - ring)) continue;
      final i = y * w + x;
      spread.add(modelDist(i));
      chromaSpread.add(modelChroma(i));
      if (x + 1 < w) {
        roughness.add(dist2(yy[i], cb[i], cr[i], yy[i + 1], cb[i + 1], cr[i + 1]));
      }
    }
  }
  int p85(List<int> values) {
    if (values.isEmpty) return 0;
    values.sort();
    return values[(values.length * 0.85).floor().clamp(0, values.length - 1)];
  }

  final t2 = tolerance * tolerance;
  // Close to the surface's colour: joins outright.
  final near = ((p85(spread) * 2.5).clamp(8 * 8, 30 * 30) * t2).round();
  // Same hue as the surface but lighter or darker (a shadow, light falling
  // off): joins when it also changes gently from the pixel before it.
  final far = (58 * 58 * t2).round();
  final chromaNear = ((p85(chromaSpread) * 3.0).clamp(30, 400) * t2).round();
  final step = ((p85(roughness) * 2.5).clamp(9 * 9, 20 * 20) * t2).round();

  final background = Uint8List(n);
  final queue = Int32List(n);
  var head = 0, tail = 0;
  void seed(int i) {
    if (background[i] == 0 && modelDist(i) <= near) {
      background[i] = 1;
      queue[tail++] = i;
    }
  }

  for (var x = 0; x < w; x++) {
    seed(x);
    seed((h - 1) * w + x);
  }
  for (var y = 0; y < h; y++) {
    seed(y * w);
    seed(y * w + w - 1);
  }
  while (head < tail) {
    final i = queue[head++];
    final x = i % w, y = i ~/ w;
    void visit(int j) {
      if (background[j] != 0) return;
      final d = modelDist(j);
      if (d <= near ||
          (d <= far &&
              modelChroma(j) <= chromaNear &&
              dist2(yy[i], cb[i], cr[i], yy[j], cb[j], cr[j]) <= step)) {
        background[j] = 1;
        queue[tail++] = j;
      }
    }

    if (x > 0) visit(i - 1);
    if (x < w - 1) visit(i + 1);
    if (y > 0) visit(i - w);
    if (y < h - 1) visit(i + w);
  }

  // 2b. Seams. Where two surfaces meet (a table against a wall) the pixels
  // along the join are a mix of both and close to neither, so the fill stops
  // on either side of it and a thin line is left across the photo. What is
  // left counts as such a seam when it is thin (background close by on both
  // sides of it) and its colour lies between two of the surface's colours. A
  // product's own edge has background on one side only, so it is untouched.
  if (model.length >= 2) {
    const lumaScale = 0.586; // sqrt(11/32), the weight dist2 gives brightness
    final reach = math.max(2, (math.min(w, h) * 0.008).round());
    final blendNear = near * 2.0;
    bool betweenSurfaces(int i) {
      final py = yy[i] * lumaScale, pb = cb[i].toDouble(), pr = cr[i].toDouble();
      for (var a = 0; a < model.length; a++) {
        final ay = model[a][0] * lumaScale, ab = model[a][1].toDouble(), ar = model[a][2].toDouble();
        for (var b = a + 1; b < model.length; b++) {
          final vy = model[b][0] * lumaScale - ay, vb = model[b][1] - ab, vr = model[b][2] - ar;
          final len2 = vy * vy + vb * vb + vr * vr;
          if (len2 < 1) continue;
          final t = (((py - ay) * vy + (pb - ab) * vb + (pr - ar) * vr) / len2).clamp(0.0, 1.0);
          final dy = py - (ay + t * vy), db = pb - (ab + t * vb), dr = pr - (ar + t * vr);
          if (dy * dy + db * db + dr * dr <= blendNear) return true;
        }
      }
      return false;
    }

    bool backgroundWithin(int x, int y, int dx, int dy) {
      for (var k = 1; k <= reach; k++) {
        final nx = x + dx * k, ny = y + dy * k;
        if (nx < 0 || ny < 0 || nx >= w || ny >= h) return false;
        if (background[ny * w + nx] != 0) return true;
      }
      return false;
    }

    final seam = <int>[];
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = y * w + x;
        if (background[i] != 0) continue;
        final thin =
            (backgroundWithin(x, y, 1, 0) && backgroundWithin(x, y, -1, 0)) ||
            (backgroundWithin(x, y, 0, 1) && backgroundWithin(x, y, 0, -1)) ||
            (backgroundWithin(x, y, 1, 1) && backgroundWithin(x, y, -1, -1)) ||
            (backgroundWithin(x, y, 1, -1) && backgroundWithin(x, y, -1, 1));
        if (thin && betweenSurfaces(i)) seam.add(i);
      }
    }
    for (final i in seam) {
      background[i] = 1;
    }
  }

  // 3a. Product specks: keep only product regions of a real size.
  final alpha = Uint8List(n);
  final label = Int32List(n);
  final minRegion = math.max(12, (n * 0.0015).round());
  var kept = 0;
  var current = 0;
  for (var start = 0; start < n; start++) {
    if (background[start] != 0 || label[start] != 0) continue;
    current++;
    head = 0;
    tail = 0;
    queue[tail++] = start;
    label[start] = current;
    while (head < tail) {
      final i = queue[head++];
      final x = i % w, y = i ~/ w;
      void visit(int j) {
        if (background[j] == 0 && label[j] == 0) {
          label[j] = current;
          queue[tail++] = j;
        }
      }

      if (x > 0) visit(i - 1);
      if (x < w - 1) visit(i + 1);
      if (y > 0) visit(i - w);
      if (y < h - 1) visit(i + w);
    }
    if (tail >= minRegion) {
      for (var k = 0; k < tail; k++) {
        alpha[queue[k]] = 255;
      }
      kept += tail;
    }
  }
  // 3b. Pinholes are already product: background only grows from the border,
  // so anything enclosed by the product was never marked.

  final coverage = n == 0 ? 0.0 : kept / n;
  // How much of the photo's border the background reached. A plain surface
  // is reached almost everywhere; a busy one only in patches.
  var borderReached = 0;
  for (var y = 0; y < h; y++) {
    final edgeRow = y < ring || y >= h - ring;
    for (var x = 0; x < w; x++) {
      if ((edgeRow || x < ring || x >= w - ring) && background[y * w + x] != 0) borderReached++;
    }
  }
  final reached = borderCount == 0 ? 0.0 : borderReached / borderCount;
  final confident = reached >= 0.7 && coverage >= 0.02 && coverage <= 0.92;
  return PlainBackgroundAnalysis(alpha, confident, coverage, plainness, reached);
}
