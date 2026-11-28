// lib/photo_studio/studio_renderer.dart
// =============================================================================
// Product Photo Studio: drawing an edit.
//
// One painter, [paintStudio], draws the whole picture: the background, the
// shadow, and the product (the photo seen through its mask). The editor calls
// it every frame for the live preview and [renderStudioImage] calls it once at
// export size, so the uploaded picture is the one staff saw.
//
// The mask is never baked into pixels while editing. Each frame draws the
// engine's mask, then every brush stroke over it (restore adds, erase
// removes), then finishes the edge (a small blur, then alpha levels, which
// together give a smooth edge that can be pulled in or pushed out). Undo is
// therefore just "draw one stroke fewer".
// =============================================================================

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'studio_models.dart';

/// Everything [paintStudio] needs.
class StudioScene {
  const StudioScene({
    required this.photo,
    required this.mask,
    required this.subjectBounds,
    required this.doc,
    this.backgroundPhotos = const {},
    this.cover = false,
  });

  /// The photo as taken (decoded at working size).
  final ui.Image photo;

  /// The cut-out engine's mask: its alpha is "how much this pixel is product".
  /// Any resolution; it is stretched over the photo.
  final ui.Image mask;

  /// The product's bounding box in photo pixels (see [measureSubject]).
  final Rect subjectBounds;

  final StudioDocument doc;

  /// Photos the business chose as backgrounds, by id.
  final Map<String, ui.Image> backgroundPhotos;

  /// True when nothing has been cut away (the whole photo is the picture).
  /// The photo then fills the frame edge to edge instead of sitting inside
  /// it with a margin, which is what "keep my photo, just tidy it" means.
  final bool cover;

  Size get photoSize => Size(photo.width.toDouble(), photo.height.toDouble());

  StudioScene copyWith({
    StudioDocument? doc,
    Rect? subjectBounds,
    ui.Image? mask,
    bool? cover,
  }) => StudioScene(
    photo: photo,
    mask: mask ?? this.mask,
    subjectBounds: subjectBounds ?? this.subjectBounds,
    doc: doc ?? this.doc,
    backgroundPhotos: backgroundPhotos,
    cover: cover ?? this.cover,
  );

  SubjectTransform transformFor(Size frame) => SubjectTransform.of(
    frame,
    photoSize,
    subjectBounds,
    doc.placement,
    cover: cover,
  );
}

/// Above this share of the photo, the cut-out counts as "the whole photo".
const double kStudioCoverCoverage = 0.985;

/// How much of the frame the product fills when fitted automatically.
const double kStudioAutoFill = 0.82;

/// Maps photo pixels into the frame: scale and rotate about the product's
/// centre, then place that centre in the frame.
class SubjectTransform {
  SubjectTransform._(this.scale, this.rotation, this.pivot, this.anchor);

  factory SubjectTransform.of(
    Size frame,
    Size photo,
    Rect bounds,
    SubjectPlacement p, {
    bool cover = false,
  }) {
    final b = cover || bounds.isEmpty || bounds.width < 1 || bounds.height < 1
        ? Offset.zero & photo
        : bounds;
    final fit = cover
        ? math.max(frame.width / b.width, frame.height / b.height)
        : kStudioAutoFill * math.min(frame.width / b.width, frame.height / b.height);
    return SubjectTransform._(
      fit * p.scale,
      p.rotation,
      b.center,
      Offset(
        frame.width / 2 + p.offset.dx * frame.width,
        frame.height / 2 + p.offset.dy * frame.height,
      ),
    );
  }

  /// Frame pixels per photo pixel.
  final double scale;
  final double rotation;

  /// The product's centre, in photo pixels.
  final Offset pivot;

  /// Where that centre sits, in frame pixels.
  final Offset anchor;

  void apply(Canvas canvas) {
    canvas.translate(anchor.dx, anchor.dy);
    if (rotation != 0) canvas.rotate(rotation);
    canvas.scale(scale, scale);
    canvas.translate(-pivot.dx, -pivot.dy);
  }

  Offset toFrame(Offset photoPoint) {
    final d = (photoPoint - pivot) * scale;
    final c = math.cos(rotation), s = math.sin(rotation);
    return anchor + Offset(d.dx * c - d.dy * s, d.dx * s + d.dy * c);
  }

  Offset toPhoto(Offset framePoint) {
    final d = framePoint - anchor;
    final c = math.cos(-rotation), s = math.sin(-rotation);
    return pivot + Offset(d.dx * c - d.dy * s, d.dx * s + d.dy * c) / scale;
  }

  /// The frame-space box around a photo-space rectangle.
  Rect boxInFrame(Rect photoRect) {
    final pts = [
      toFrame(photoRect.topLeft),
      toFrame(photoRect.topRight),
      toFrame(photoRect.bottomLeft),
      toFrame(photoRect.bottomRight),
    ];
    var l = pts.first.dx, r = pts.first.dx, t = pts.first.dy, b = pts.first.dy;
    for (final p in pts.skip(1)) {
      l = math.min(l, p.dx);
      r = math.max(r, p.dx);
      t = math.min(t, p.dy);
      b = math.max(b, p.dy);
    }
    return Rect.fromLTRB(l, t, r, b);
  }
}

// ── The mask ────────────────────────────────────────────────────────────────

/// The edge finish: a small blur, then alpha levels around a threshold.
///
/// With the threshold at one half the edge stays where it was, only smoother;
/// moving the threshold pulls the edge in or pushes it out. The threshold is
/// kept where fully transparent stays transparent and fully opaque stays
/// opaque, so the background can never ghost in.
ui.ImageFilter studioEdgeFilter(EdgeSettings edge, double shortestSide) {
  final sigma = math.max(
    0.35,
    shortestSide * (0.0008 + 0.0055 * edge.feather + 0.008 * edge.shift.abs()),
  );
  final gain = 3.4 - 2.0 * edge.feather; // 3.4 crisp .. 1.4 soft
  final reach = (0.5 - 0.5 / gain) * 0.92;
  final threshold = 0.5 - edge.shift * reach;
  final bias = 255 * (0.5 - gain * threshold);
  final levels = ui.ColorFilter.matrix(<double>[
    1, 0, 0, 0, 0,
    0, 1, 0, 0, 0,
    0, 0, 1, 0, 0,
    0, 0, 0, gain, bias,
  ]);
  return ui.ImageFilter.compose(
    outer: levels,
    inner: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.decal),
  );
}

void _paintStroke(Canvas canvas, Size photo, MaskStroke stroke) {
  if (stroke.points.isEmpty) return;
  final short = photo.shortestSide;
  final width = math.max(1.0, stroke.radius * 2 * short);
  final soften = (1 - stroke.hardness) * width * 0.22;
  final paint = Paint()
    ..isAntiAlias = true
    ..color = const Color(0xFFFFFFFF)
    ..blendMode = stroke.mode == MaskStrokeMode.erase
        ? BlendMode.dstOut
        : BlendMode.srcOver;
  if (soften > 0.4) paint.maskFilter = MaskFilter.blur(BlurStyle.normal, soften);

  Offset px(Offset p) => Offset(p.dx * photo.width, p.dy * photo.height);
  if (stroke.points.length == 1) {
    canvas.drawCircle(px(stroke.points.first), width / 2, paint..style = PaintingStyle.fill);
    return;
  }
  paint
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  // Through the midpoints, so a fast drag draws a curve, not corners.
  final path = Path();
  var prev = px(stroke.points.first);
  path.moveTo(prev.dx, prev.dy);
  for (var i = 1; i < stroke.points.length; i++) {
    final cur = px(stroke.points[i]);
    final mid = Offset((prev.dx + cur.dx) / 2, (prev.dy + cur.dy) / 2);
    path.quadraticBezierTo(prev.dx, prev.dy, mid.dx, mid.dy);
    prev = cur;
  }
  path.lineTo(prev.dx, prev.dy);
  canvas.drawPath(path, paint);
}

/// Draws the finished mask (engine mask, strokes, edge finish) into the
/// current layer over [photoRect], composited with [blend].
void paintStudioMask(
  Canvas canvas,
  Rect photoRect,
  ui.Image mask,
  StudioDocument doc, {
  BlendMode blend = BlendMode.srcOver,
}) {
  canvas.saveLayer(
    photoRect,
    Paint()
      ..blendMode = blend
      ..imageFilter = studioEdgeFilter(doc.edge, photoRect.shortestSide),
  );
  paintStudioMaskContent(canvas, photoRect, mask, doc);
  canvas.restore();
}

/// The mask before its edge is finished: the engine's mask with every stroke
/// over it. Draw it inside a layer of its own (erase strokes cut into what is
/// already in the layer).
void paintStudioMaskContent(Canvas canvas, Rect photoRect, ui.Image mask, StudioDocument doc) {
  canvas.drawImageRect(
    mask,
    Rect.fromLTWH(0, 0, mask.width.toDouble(), mask.height.toDouble()),
    photoRect,
    Paint()..filterQuality = FilterQuality.medium,
  );
  if (doc.strokes.isEmpty) return;
  canvas.save();
  canvas.translate(photoRect.left, photoRect.top);
  for (final stroke in doc.strokes) {
    _paintStroke(canvas, photoRect.size, stroke);
  }
  canvas.restore();
}

// ── The picture ─────────────────────────────────────────────────────────────

void _paintBackground(Canvas canvas, Rect frame, StudioScene scene) {
  final bg = scene.doc.background;
  switch (bg.kind) {
    case StudioBackgroundKind.transparent:
      return;
    case StudioBackgroundKind.solid:
      canvas.drawRect(frame, Paint()..color = bg.color);
    case StudioBackgroundKind.gradient:
      canvas.drawRect(
        frame,
        Paint()
          ..shader = ui.Gradient.linear(
            bg.vertical ? frame.topCenter : frame.centerLeft,
            bg.vertical ? frame.bottomCenter : frame.centerRight,
            [bg.color, bg.colorB],
          ),
      );
    case StudioBackgroundKind.photo:
      final image = scene.backgroundPhotos[bg.photoId];
      if (image == null) {
        canvas.drawRect(frame, Paint()..color = const Color(0xFFFFFFFF));
        return;
      }
      final iw = image.width.toDouble(), ih = image.height.toDouble();
      // Cover the frame, a little oversized when blurred so the blur has
      // real pixels at the frame's edge.
      final over = 1 + 0.08 * bg.blur;
      final s = math.max(frame.width / iw, frame.height / ih) * over;
      final dst = Rect.fromCenter(center: frame.center, width: iw * s, height: ih * s);
      final sigma = frame.shortestSide * 0.035 * bg.blur;
      final paint = Paint()..filterQuality = FilterQuality.medium;
      if (sigma > 0.3) {
        canvas.saveLayer(
          frame,
          Paint()
            ..imageFilter = ui.ImageFilter.blur(
              sigmaX: sigma,
              sigmaY: sigma,
              tileMode: TileMode.clamp,
            ),
        );
        canvas.drawImageRect(image, Offset.zero & Size(iw, ih), dst, paint);
        canvas.restore();
      } else {
        canvas.drawImageRect(image, Offset.zero & Size(iw, ih), dst, paint);
      }
      if (bg.dim > 0) {
        canvas.drawRect(
          frame,
          Paint()..color = Color.fromRGBO(0, 0, 0, 0.6 * bg.dim),
        );
      }
  }
}

void _paintShadow(Canvas canvas, Rect frame, StudioScene scene, SubjectTransform t) {
  final shadow = scene.doc.shadow;
  if (scene.cover || shadow.kind == StudioShadowKind.none || shadow.opacity <= 0) return;
  final photoRect = Offset.zero & scene.photoSize;
  final box = t.boxInFrame(
    scene.subjectBounds.isEmpty ? photoRect : scene.subjectBounds,
  );

  if (shadow.kind == StudioShadowKind.contact) {
    final width = box.width * (0.55 + 0.45 * shadow.distance);
    final height = math.max(2.0, width * 0.13);
    final sigma = frame.shortestSide * (0.006 + 0.03 * shadow.softness);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(box.center.dx, box.bottom - height * 0.2),
        width: width,
        height: height,
      ),
      Paint()
        ..color = Color.fromRGBO(0, 0, 0, shadow.opacity)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma),
    );
    return;
  }

  // Drop: the product's own shape, blurred, down and to the right.
  final reach = frame.shortestSide * 0.06 * shadow.distance;
  final sigmaFrame = frame.shortestSide * (0.004 + 0.035 * shadow.softness);
  canvas.save();
  canvas.translate(reach * 0.55, reach);
  t.apply(canvas);
  final pad = (sigmaFrame * 3) / t.scale;
  canvas.saveLayer(
    photoRect.inflate(pad),
    Paint()
      ..colorFilter = ui.ColorFilter.mode(
        Color.fromRGBO(0, 0, 0, shadow.opacity),
        BlendMode.srcIn,
      )
      ..imageFilter = ui.ImageFilter.blur(
        sigmaX: sigmaFrame / t.scale,
        sigmaY: sigmaFrame / t.scale,
        tileMode: TileMode.decal,
      ),
  );
  paintStudioMask(canvas, photoRect, scene.mask, scene.doc);
  canvas.restore();
  canvas.restore();
}

void _paintSubject(Canvas canvas, StudioScene scene, SubjectTransform t) {
  final photoRect = Offset.zero & scene.photoSize;
  canvas.save();
  t.apply(canvas);
  canvas.saveLayer(photoRect, Paint());
  final paint = Paint()..filterQuality = FilterQuality.medium;
  final filter = scene.doc.adjustments.filter;
  if (filter != null) paint.colorFilter = filter;
  canvas.drawImage(scene.photo, Offset.zero, paint);
  // Keep the photo only where the mask says "product".
  paintStudioMask(canvas, photoRect, scene.mask, scene.doc, blend: BlendMode.dstIn);
  canvas.restore();
  canvas.restore();
}

/// Draws the whole picture into [size].
void paintStudio(Canvas canvas, Size size, StudioScene scene) {
  final frame = Offset.zero & size;
  final t = scene.transformFor(size);
  canvas.save();
  canvas.clipRect(frame);
  _paintBackground(canvas, frame, scene);
  _paintShadow(canvas, frame, scene, t);
  _paintSubject(canvas, scene, t);
  canvas.restore();
}

/// The picture at [pixelSize], as an image.
Future<ui.Image> renderStudioImage(StudioScene scene, Size pixelSize) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, Offset.zero & pixelSize);
  paintStudio(canvas, pixelSize, scene);
  final picture = recorder.endRecording();
  return picture
      .toImage(pixelSize.width.round(), pixelSize.height.round())
      .whenComplete(picture.dispose);
}

/// The product alone on a transparent background, cropped to its bounds with
/// a little margin, at the photo's own resolution up to [maxSide]. This is
/// the cut-out the app floats over cards.
Future<ui.Image> renderStudioCutout(
  StudioScene scene, {
  int maxSide = 1200,
  double margin = 0.05,
}) {
  final photoRect = Offset.zero & scene.photoSize;
  final b = scene.subjectBounds.isEmpty ? photoRect : scene.subjectBounds;
  final box = b.inflate(b.longestSide * margin).intersect(photoRect);
  final scale = math.min(1.0, maxSide / box.longestSide);
  final w = math.max(1, (box.width * scale).round());
  final h = math.max(1, (box.height * scale).round());
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
  canvas.scale(scale, scale);
  canvas.translate(-box.left, -box.top);
  canvas.saveLayer(photoRect, Paint());
  final paint = Paint()..filterQuality = FilterQuality.medium;
  final filter = scene.doc.adjustments.filter;
  if (filter != null) paint.colorFilter = filter;
  canvas.drawImage(scene.photo, Offset.zero, paint);
  paintStudioMask(canvas, photoRect, scene.mask, scene.doc, blend: BlendMode.dstIn);
  canvas.restore();
  final picture = recorder.endRecording();
  return picture.toImage(w, h).whenComplete(picture.dispose);
}

// ── Measuring the product ───────────────────────────────────────────────────

/// What [measureSubject] found.
class SubjectMeasure {
  const SubjectMeasure(this.bounds, this.coverage);

  /// The product's bounding box in photo pixels; the whole photo when the
  /// mask is empty.
  final Rect bounds;

  /// The share of the photo that is product, 0..1.
  final double coverage;

  /// True when there is effectively nothing left of the product.
  bool get isEmpty => coverage < 0.0005;
}

/// Finds the product: draws the finished mask small, reads it back and takes
/// the box around everything that is at least faintly product.
Future<SubjectMeasure> measureSubject(
  ui.Image photo,
  ui.Image mask,
  StudioDocument doc, {
  int probe = 192,
}) async {
  final pw = photo.width.toDouble(), ph = photo.height.toDouble();
  final s = probe / math.max(pw, ph);
  final w = math.max(1, (pw * s).round()), h = math.max(1, (ph * s).round());
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
  canvas.scale(w / pw, h / ph);
  paintStudioMask(canvas, Rect.fromLTWH(0, 0, pw, ph), mask, doc);
  final picture = recorder.endRecording();
  final image = await picture.toImage(w, h);
  picture.dispose();
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  image.dispose();
  if (data == null) return SubjectMeasure(Rect.fromLTWH(0, 0, pw, ph), 1);
  return measureAlpha(data.buffer.asUint8List(), w, h, Size(pw, ph));
}

/// The box around alpha above a small threshold in an RGBA buffer, scaled to
/// [photo] pixels. Pure, for tests.
SubjectMeasure measureAlpha(Uint8List rgba, int w, int h, Size photo, {int threshold = 40}) {
  var minX = w, minY = h, maxX = -1, maxY = -1, count = 0;
  for (var y = 0; y < h; y++) {
    final row = y * w * 4;
    for (var x = 0; x < w; x++) {
      if (rgba[row + x * 4 + 3] > threshold) {
        count++;
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  if (maxX < 0) return SubjectMeasure(Offset.zero & photo, 0);
  final sx = photo.width / w, sy = photo.height / h;
  return SubjectMeasure(
    Rect.fromLTRB(minX * sx, minY * sy, (maxX + 1) * sx, (maxY + 1) * sy),
    count / (w * h),
  );
}
