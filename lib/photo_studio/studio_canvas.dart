// lib/photo_studio/studio_canvas.dart
// =============================================================================
// Product Photo Studio: the two canvases.
//
//   • [StudioComposedView]: the finished picture in its frame. Drag to move
//     the product, pinch to resize or turn it; it snaps to the centre and to
//     upright.
//   • [StudioBrushView]: the photo itself, for the brush. One finger paints
//     (erase or restore), two fingers zoom and move. What was cut away stays
//     faintly visible so it can be painted back, and a magnifier shows what
//     is under the finger.
//
// Both draw through studio_renderer.dart, so they show what will be exported.
// =============================================================================

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;

import 'studio_controller.dart';
import 'studio_models.dart';
import 'studio_renderer.dart';

/// The studio's own dark surround. A photo editor keeps its chrome neutral
/// and dark in either app theme, so colours in the photo are judged against
/// nothing but themselves.
abstract final class StudioPalette {
  static const Color surround = Color(0xFF0D0E11);
  static const Color panel = Color(0xFF16181D);
  static const Color raised = Color(0xFF22252C);
  static const Color line = Color(0xFF2E323B);
  static const Color text = Color(0xFFF3F4F6);
  static const Color textDim = Color(0xFFA3A8B3);
  static const Color textFaint = Color(0xFF6D7380);
  static const Color checkerLight = Color(0xFFE9EAEE);
  static const Color checkerDark = Color(0xFFC9CCD3);
  static const Color erase = Color(0xFFFF6B6B);
  static const Color restore = Color(0xFF4ADE80);
}

/// A checkerboard over [area] (which stands for "nothing here"), with tiles
/// of [tile] in the canvas's current units, aligned to [origin].
void paintStudioChecker(
  Canvas canvas,
  Rect area,
  double tile, {
  Offset origin = Offset.zero,
}) {
  if (area.isEmpty || tile <= 0) return;
  canvas.drawRect(area, Paint()..color = StudioPalette.checkerLight);
  final x0 = ((area.left - origin.dx) / tile).floor();
  final x1 = ((area.right - origin.dx) / tile).ceil();
  final y0 = ((area.top - origin.dy) / tile).floor();
  final y1 = ((area.bottom - origin.dy) / tile).ceil();
  // A zoomed-out photo could ask for a very fine board; past this it reads
  // as flat grey anyway.
  if ((x1 - x0) * (y1 - y0) > 12000) return;
  final dark = Path();
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      if ((x + y).isOdd) {
        dark.addRect(
          Rect.fromLTWH(
            origin.dx + x * tile,
            origin.dy + y * tile,
            tile,
            tile,
          ).intersect(area),
        );
      }
    }
  }
  canvas.drawPath(dark, Paint()..color = StudioPalette.checkerDark);
}

/// Where a frame of [aspect] sits inside [box], with [padding] around it.
Rect studioFrameRect(Size box, double aspect, {double padding = 16}) {
  final w = math.max(1.0, box.width - padding * 2),
      h = math.max(1.0, box.height - padding * 2);
  var fw = w, fh = w / aspect;
  if (fh > h) {
    fh = h;
    fw = h * aspect;
  }
  return Rect.fromCenter(
    center: Offset(box.width / 2, box.height / 2),
    width: fw,
    height: fh,
  );
}

// ── The finished picture ────────────────────────────────────────────────────

class StudioComposedView extends StatefulWidget {
  const StudioComposedView({
    super.key,
    required this.controller,
    this.interactive = true,
    this.accent = const Color(0xFF4ADE80),
  });

  final PhotoStudioController controller;

  /// Whether the product can be moved, resized and turned here.
  final bool interactive;
  final Color accent;

  @override
  State<StudioComposedView> createState() => _StudioComposedViewState();
}

class _StudioComposedViewState extends State<StudioComposedView> {
  SubjectPlacement? _start;
  Offset _startFocal = Offset.zero;
  Rect _frame = Rect.zero;
  bool _snapX = false, _snapY = false;

  static const double _snapMove = 0.014; // of the frame
  static const double _snapTurn = 0.06; // radians, about 3.5 degrees

  void _onStart(ScaleStartDetails d) {
    if (!widget.interactive || widget.controller.busy) return;
    _start = widget.controller.doc.placement;
    _startFocal = d.localFocalPoint;
  }

  void _onUpdate(ScaleUpdateDetails d) {
    final start = _start;
    if (start == null || _frame.isEmpty) return;
    final delta = d.localFocalPoint - _startFocal;
    var dx = start.offset.dx + delta.dx / _frame.width;
    var dy = start.offset.dy + delta.dy / _frame.height;
    final snapX = dx.abs() < _snapMove, snapY = dy.abs() < _snapMove;
    if (snapX) dx = 0;
    if (snapY) dy = 0;
    var rotation = start.rotation;
    var scale = start.scale;
    if (d.pointerCount >= 2) {
      scale = start.scale * d.scale;
      rotation = start.rotation + d.rotation;
      // Snap to upright and to the quarter turns.
      const quarter = math.pi / 2;
      final nearest = (rotation / quarter).round() * quarter;
      if ((rotation - nearest).abs() < _snapTurn) rotation = nearest;
    }
    if (snapX != _snapX || snapY != _snapY) {
      setState(() {
        _snapX = snapX;
        _snapY = snapY;
      });
    }
    widget.controller.preview(
      (doc) => doc.copyWith(
        placement: start.copyWith(
          scale: scale,
          offset: Offset(dx, dy),
          rotation: rotation,
        ),
      ),
    );
  }

  void _onEnd(ScaleEndDetails d) {
    if (_start == null) return;
    _start = null;
    widget.controller.commitPreview();
    if (_snapX || _snapY) {
      setState(() {
        _snapX = false;
        _snapY = false;
      });
    }
  }

  /// One step of moving or resizing, for staff who cannot drag or pinch.
  void _step(SubjectPlacement Function(SubjectPlacement p) change) {
    if (!widget.interactive || widget.controller.busy) return;
    widget.controller.apply((d) => d.copyWith(placement: change(d.placement)));
  }

  Map<CustomSemanticsAction, VoidCallback> get _steps {
    VoidCallback move(double dx, double dy) =>
        () => _step((p) => p.copyWith(offset: p.offset + Offset(dx, dy)));
    VoidCallback resize(double by) =>
        () => _step((p) => p.copyWith(scale: p.scale * by));
    return {
      const CustomSemanticsAction(label: 'Move left'): move(-0.05, 0),
      const CustomSemanticsAction(label: 'Move right'): move(0.05, 0),
      const CustomSemanticsAction(label: 'Move up'): move(0, -0.05),
      const CustomSemanticsAction(label: 'Move down'): move(0, 0.05),
      const CustomSemanticsAction(label: 'Make larger'): resize(1.1),
      const CustomSemanticsAction(label: 'Make smaller'): resize(1 / 1.1),
    };
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final box = constraints.biggest;
        return ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final scene = widget.controller.scene;
            if (scene == null) return const SizedBox.expand();
            _frame = studioFrameRect(box, scene.doc.frame.aspect);
            return Semantics(
              container: true,
              image: true,
              label: 'The finished picture',
              customSemanticsActions:
                  widget.interactive && !widget.controller.busy ? _steps : null,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onScaleStart: _onStart,
                onScaleUpdate: _onUpdate,
                onScaleEnd: _onEnd,
                child: CustomPaint(
                  size: box,
                  painter: _ComposedPainter(
                    scene: scene,
                    frame: _frame,
                    guideX: _snapX,
                    guideY: _snapY,
                    accent: widget.accent,
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _ComposedPainter extends CustomPainter {
  _ComposedPainter({
    required this.scene,
    required this.frame,
    required this.guideX,
    required this.guideY,
    required this.accent,
  });

  final StudioScene scene;
  final Rect frame;
  final bool guideX;
  final bool guideY;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    // The frame lifted off the surround.
    canvas.drawRect(
      frame.shift(const Offset(0, 6)),
      Paint()
        ..color = const Color(0x66000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );
    canvas.save();
    canvas.clipRect(frame);
    if (scene.doc.background.isTransparent) {
      paintStudioChecker(canvas, frame, 10, origin: frame.topLeft);
    }
    canvas.translate(frame.left, frame.top);
    paintStudio(canvas, frame.size, scene);
    canvas.restore();

    final guide = Paint()
      ..color = accent
      ..strokeWidth = 1;
    if (guideX) {
      canvas.drawLine(
        Offset(frame.center.dx, frame.top),
        Offset(frame.center.dx, frame.bottom),
        guide,
      );
    }
    if (guideY) {
      canvas.drawLine(
        Offset(frame.left, frame.center.dy),
        Offset(frame.right, frame.center.dy),
        guide,
      );
    }
  }

  @override
  bool shouldRepaint(_ComposedPainter old) =>
      !identical(old.scene.doc, scene.doc) ||
      !identical(old.scene.mask, scene.mask) ||
      old.scene.subjectBounds != scene.subjectBounds ||
      old.scene.cover != scene.cover ||
      old.scene.backgroundPhotos.length != scene.backgroundPhotos.length ||
      old.frame != frame ||
      old.guideX != guideX ||
      old.guideY != guideY;
}

/// The photo as it was taken, for "hold to compare".
class StudioOriginalView extends StatelessWidget {
  const StudioOriginalView({super.key, required this.photo});

  final ui.Image photo;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Center(
      child: AspectRatio(
        aspectRatio: photo.width / photo.height,
        child: RawImage(
          image: photo,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
        ),
      ),
    ),
  );
}

// ── The brush ───────────────────────────────────────────────────────────────

/// Where the photo sits on the brush canvas.
@immutable
class StudioViewport {
  const StudioViewport({required this.origin, required this.scale});

  /// The fitted view: the photo centred in [box] with [padding], then zoomed
  /// by [zoom] and moved by [pan] (canvas pixels).
  factory StudioViewport.fit(
    Size box,
    Size photo, {
    double zoom = 1,
    Offset pan = Offset.zero,
    double padding = 16,
  }) {
    final w = math.max(1.0, box.width - padding * 2),
        h = math.max(1.0, box.height - padding * 2);
    final scale = math.min(w / photo.width, h / photo.height) * zoom;
    return StudioViewport(
      origin:
          Offset(box.width / 2, box.height / 2) +
          pan -
          Offset(photo.width * scale / 2, photo.height * scale / 2),
      scale: scale,
    );
  }

  /// The canvas position of the photo's top-left corner.
  final Offset origin;

  /// Canvas pixels per photo pixel.
  final double scale;

  Offset toCanvas(Offset photoPoint) => origin + photoPoint * scale;
  Offset toPhoto(Offset canvasPoint) => (canvasPoint - origin) / scale;
}

class StudioBrushView extends StatefulWidget {
  const StudioBrushView({
    super.key,
    required this.controller,
    required this.mode,
    required this.brushDiameter,
    this.hardness = 0.7,
    this.onZoomChanged,
  });

  final PhotoStudioController controller;
  final MaskStrokeMode mode;

  /// The brush's width on screen, in logical pixels. Zooming in therefore
  /// makes the same brush finer on the photo.
  final double brushDiameter;
  final double hardness;

  /// Told whether the view is zoomed or moved away from the fitted view.
  final ValueChanged<bool>? onZoomChanged;

  @override
  State<StudioBrushView> createState() => StudioBrushViewState();
}

class StudioBrushViewState extends State<StudioBrushView> {
  static const double _maxZoom = 12;

  final Map<int, Offset> _pointers = {};
  Size _box = Size.zero;
  double _zoom = 1;
  Offset _pan = Offset.zero;
  bool _painting = false;
  bool _multi = false;
  int _strokePoints = 0;
  DateTime _strokeStarted = DateTime.fromMillisecondsSinceEpoch(0);
  Offset? _cursor;

  // The pinch in progress.
  double _pinchDistance = 1;
  double _pinchZoom = 1;
  Offset _pinchPhotoPoint = Offset.zero;
  Offset? _dragLast;

  Size get _photoSize {
    final photo = widget.controller.photo;
    return photo == null
        ? const Size(1, 1)
        : Size(photo.width.toDouble(), photo.height.toDouble());
  }

  StudioViewport get _viewport =>
      StudioViewport.fit(_box, _photoSize, zoom: _zoom, pan: _pan);

  bool get isZoomed => _zoom != 1 || _pan != Offset.zero;

  /// Back to the whole photo.
  void resetView() {
    if (!isZoomed) return;
    setState(() {
      _zoom = 1;
      _pan = Offset.zero;
    });
    widget.onZoomChanged?.call(false);
  }

  Offset _photoFraction(Offset canvasPoint) {
    final p = _viewport.toPhoto(canvasPoint);
    final s = _photoSize;
    return Offset(p.dx / s.width, p.dy / s.height);
  }

  Offset _clampPan(Offset pan, double zoom) {
    final fitted = StudioViewport.fit(_box, _photoSize, zoom: zoom);
    final s = _photoSize;
    // The photo may leave the canvas, but never entirely.
    final maxX = math.max(
      0.0,
      s.width * fitted.scale / 2 + _box.width / 2 - 72,
    );
    final maxY = math.max(
      0.0,
      s.height * fitted.scale / 2 + _box.height / 2 - 72,
    );
    return Offset(
      pan.dx.clamp(-maxX, maxX).toDouble(),
      pan.dy.clamp(-maxY, maxY).toDouble(),
    );
  }

  void _setView(double zoom, Offset pan) {
    final was = isZoomed;
    setState(() {
      _zoom = zoom;
      _pan = _clampPan(pan, zoom);
    });
    if (was != isZoomed) widget.onZoomChanged?.call(isZoomed);
  }

  (Offset focal, double distance) _pinchNow() {
    final pts = _pointers.values.toList();
    final a = pts[0], b = pts[1];
    return (
      Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2),
      math.max(1.0, (a - b).distance),
    );
  }

  void _down(PointerDownEvent e) {
    if (widget.controller.busy) return;
    _pointers[e.pointer] = e.localPosition;
    if (_pointers.length == 1 && !_multi) {
      final v = _viewport;
      final short = _photoSize.shortestSide;
      widget.controller.strokeStart(
        _photoFraction(e.localPosition),
        mode: widget.mode,
        radius: ((widget.brushDiameter / 2) / v.scale / short)
            .clamp(0.002, 0.5)
            .toDouble(),
        hardness: widget.hardness,
      );
      _painting = widget.controller.isBrushing;
      _strokePoints = 1;
      _strokeStarted = DateTime.now();
      setState(() => _cursor = e.localPosition);
    } else if (_pointers.length == 2) {
      if (_painting) {
        // A second finger straight after the first was the start of a zoom,
        // not a stroke. A stroke already well under way is kept.
        final young =
            _strokePoints < 10 &&
            DateTime.now().difference(_strokeStarted) <
                const Duration(milliseconds: 260);
        if (young) {
          widget.controller.strokeCancel();
        } else {
          widget.controller.strokeEnd();
        }
        _painting = false;
      }
      _multi = true;
      final (focal, distance) = _pinchNow();
      _pinchDistance = distance;
      _pinchZoom = _zoom;
      _pinchPhotoPoint = _viewport.toPhoto(focal);
      setState(() => _cursor = null);
    }
  }

  void _move(PointerMoveEvent e) {
    // A finger can outlive this view (another finger changed the tool).
    if (!mounted || !_pointers.containsKey(e.pointer)) return;
    final previous = _pointers[e.pointer]!;
    _pointers[e.pointer] = e.localPosition;
    if (_pointers.length >= 2) {
      final (focal, distance) = _pinchNow();
      final zoom = (_pinchZoom * distance / _pinchDistance)
          .clamp(1.0, _maxZoom)
          .toDouble();
      // Keep the photo point that was between the fingers between them.
      final fitted = StudioViewport.fit(_box, _photoSize, zoom: zoom);
      final wanted = focal - _pinchPhotoPoint * fitted.scale;
      _setView(zoom, wanted - fitted.origin);
      _dragLast = null;
    } else if (_multi) {
      // One finger left down after a pinch keeps moving the view.
      _setView(_zoom, _pan + (e.localPosition - (_dragLast ?? previous)));
      _dragLast = e.localPosition;
    } else if (_painting) {
      widget.controller.strokeAdd(_photoFraction(e.localPosition));
      _strokePoints++;
      setState(() => _cursor = e.localPosition);
    }
  }

  void _up(PointerEvent e) {
    if (_pointers.remove(e.pointer) == null || !mounted) return;
    _dragLast = null;
    if (_pointers.isEmpty) {
      if (_painting) widget.controller.strokeEnd();
      _painting = false;
      _multi = false;
      if (_cursor != null) setState(() => _cursor = null);
    }
  }

  void _signal(PointerSignalEvent e) {
    // A mouse wheel or trackpad zooms about the pointer.
    if (e is! PointerScrollEvent) return;
    final photoPoint = _viewport.toPhoto(e.localPosition);
    final zoom = (_zoom * math.exp(-e.scrollDelta.dy / 400))
        .clamp(1.0, _maxZoom)
        .toDouble();
    final fitted = StudioViewport.fit(_box, _photoSize, zoom: zoom);
    _setView(zoom, e.localPosition - photoPoint * fitted.scale - fitted.origin);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _box = constraints.biggest;
        return ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final scene = widget.controller.scene;
            if (scene == null) return const SizedBox.expand();
            return Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _down,
              onPointerMove: _move,
              onPointerUp: _up,
              onPointerCancel: _up,
              onPointerSignal: _signal,
              child: ClipRect(
                child: CustomPaint(
                  size: _box,
                  painter: _BrushPainter(
                    scene: scene,
                    viewport: _viewport,
                    cursor: _cursor,
                    brushRadius: widget.brushDiameter / 2,
                    mode: widget.mode,
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _BrushPainter extends CustomPainter {
  _BrushPainter({
    required this.scene,
    required this.viewport,
    required this.cursor,
    required this.brushRadius,
    required this.mode,
  });

  final StudioScene scene;
  final StudioViewport viewport;
  final Offset? cursor;
  final double brushRadius;
  final MaskStrokeMode mode;

  static const double _loupeRadius = 56;
  static const double _loupeZoom = 2.2;

  /// The photo view: nothing (a checkerboard), a ghost of the whole photo so
  /// what was cut away can be found again, and the cut-out at full strength.
  /// [visible] is the part of the canvas being drawn into.
  void _photoView(Canvas canvas, Rect visible) {
    final photoRect = Offset.zero & scene.photoSize;
    final onCanvas = Rect.fromLTWH(
      viewport.origin.dx,
      viewport.origin.dy,
      photoRect.width * viewport.scale,
      photoRect.height * viewport.scale,
    );
    paintStudioChecker(
      canvas,
      onCanvas.intersect(visible),
      9,
      origin: onCanvas.topLeft,
    );

    canvas.save();
    canvas.translate(viewport.origin.dx, viewport.origin.dy);
    canvas.scale(viewport.scale);
    canvas.drawImage(
      scene.photo,
      Offset.zero,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = const Color(0x40FFFFFF),
    );
    canvas.saveLayer(photoRect, Paint());
    final paint = Paint()..filterQuality = FilterQuality.medium;
    final filter = scene.doc.adjustments.filter;
    if (filter != null) paint.colorFilter = filter;
    canvas.drawImage(scene.photo, Offset.zero, paint);
    paintStudioMask(
      canvas,
      photoRect,
      scene.mask,
      scene.doc,
      blend: BlendMode.dstIn,
    );
    canvas.restore();
    canvas.restore();
  }

  void _ring(Canvas canvas, Offset centre, double radius) {
    canvas.drawCircle(
      centre,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = const Color(0x99000000),
    );
    canvas.drawCircle(
      centre,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = const Color(0xFFFFFFFF),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    _photoView(canvas, box);

    final at = cursor;
    if (at == null) return;
    _ring(canvas, at, brushRadius);

    // The magnifier sits in the top corner away from the finger.
    final left = at.dx > size.width / 2 || at.dy > _loupeRadius * 2 + 40;
    final centre = Offset(
      left ? _loupeRadius + 14 : size.width - _loupeRadius - 14,
      _loupeRadius + 14,
    );
    final lens = Rect.fromCircle(center: centre, radius: _loupeRadius);
    canvas.drawCircle(
      centre.translate(0, 3),
      _loupeRadius,
      Paint()
        ..color = const Color(0x80000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
    canvas.save();
    canvas.clipPath(Path()..addOval(lens));
    canvas.drawRect(lens, Paint()..color = StudioPalette.surround);
    canvas.translate(centre.dx, centre.dy);
    canvas.scale(_loupeZoom);
    canvas.translate(-at.dx, -at.dy);
    _photoView(
      canvas,
      Rect.fromCircle(center: at, radius: _loupeRadius / _loupeZoom + 2),
    );
    canvas.restore();
    final magnified = brushRadius * _loupeZoom;
    if (magnified <= _loupeRadius - 8) {
      _ring(canvas, centre, magnified);
    } else {
      // The brush is wider than the lens: mark its middle instead.
      final cross = Paint()
        ..color = const Color(0xFFFFFFFF)
        ..strokeWidth = 1.5;
      canvas.drawLine(centre.translate(-7, 0), centre.translate(7, 0), cross);
      canvas.drawLine(centre.translate(0, -7), centre.translate(0, 7), cross);
    }
    canvas.drawCircle(
      centre,
      _loupeRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = mode == MaskStrokeMode.erase
            ? StudioPalette.erase
            : StudioPalette.restore,
    );
  }

  @override
  bool shouldRepaint(_BrushPainter old) =>
      !identical(old.scene.doc, scene.doc) ||
      !identical(old.scene.mask, scene.mask) ||
      old.viewport.origin != viewport.origin ||
      old.viewport.scale != viewport.scale ||
      old.cursor != cursor ||
      old.brushRadius != brushRadius ||
      old.mode != mode;
}
