// lib/photo_studio/studio_controller.dart
// =============================================================================
// Product Photo Studio: the editor's state.
//
// Holds the photo, the current edit and its history. Every change makes a new
// [StudioSnapshot] (the edit, plus the mask it applies to), so undo and redo
// are just stepping between snapshots, across brush strokes, slider changes
// and even a fresh cut-out.
//
// Two kinds of change:
//   • a single step ([apply], a finished brush stroke, a cut-out);
//   • a live change while a slider or a finger is moving ([preview], then
//     [commitPreview] when it stops), which is one undo step however many
//     frames it took.
// =============================================================================

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'cutout_engine.dart';
import 'studio_models.dart';
import 'studio_renderer.dart';

/// One point in the edit's history.
@immutable
class StudioSnapshot {
  const StudioSnapshot({
    required this.doc,
    required this.mask,
    required this.engineId,
    required this.bounds,
    required this.coverage,
  });

  final StudioDocument doc;

  /// The mask the strokes in [doc] are drawn over.
  final ui.Image mask;
  final String engineId;

  /// The product's box in photo pixels, and how much of the photo it is.
  final Rect bounds;
  final double coverage;

  bool get keepsWholePhoto => coverage >= kStudioCoverCoverage;
  bool get isEmpty => coverage < 0.0005;

  StudioSnapshot copyWith({
    StudioDocument? doc,
    ui.Image? mask,
    String? engineId,
    Rect? bounds,
    double? coverage,
  }) => StudioSnapshot(
    doc: doc ?? this.doc,
    mask: mask ?? this.mask,
    engineId: engineId ?? this.engineId,
    bounds: bounds ?? this.bounds,
    coverage: coverage ?? this.coverage,
  );
}

/// Decodes [bytes] the right way up, no larger than [maxSide] on its long
/// side.
Future<ui.Image> decodeStudioPhoto(Uint8List bytes, {int maxSide = 2000}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final codec = await ui.instantiateImageCodecFromBuffer(buffer);
  final frame = await codec.getNextFrame();
  codec.dispose();
  final image = frame.image;
  final long = math.max(image.width, image.height);
  if (long <= maxSide) return image;
  final s = maxSide / long;
  final w = math.max(1, (image.width * s).round());
  final h = math.max(1, (image.height * s).round());
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder, ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
  canvas.drawImageRect(
    image,
    ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    ui.Paint()..filterQuality = ui.FilterQuality.high,
  );
  final picture = recorder.endRecording();
  final small = await picture.toImage(w, h);
  picture.dispose();
  image.dispose();
  return small;
}

class PhotoStudioController extends ChangeNotifier {
  PhotoStudioController({
    required List<CutoutEngine> engines,
    this.historyLimit = 60,
    this.bakeAfterStrokes = 48,
  }) : assert(engines.isNotEmpty),
       engines = List.unmodifiable(engines);

  /// In order of preference: the first one this phone can run is used when a
  /// photo is opened.
  final List<CutoutEngine> engines;
  final int historyLimit;

  /// Past this many brush strokes they are drawn once into the mask, so a
  /// long session stays as fast as a short one.
  final int bakeAfterStrokes;

  ui.Image? _photo;
  String? _sourcePath;
  StudioSnapshot? _current;
  StudioSnapshot? _previewFrom;
  final List<StudioSnapshot> _undo = [];
  final List<StudioSnapshot> _redo = [];
  final Map<String, ui.Image> _backgroundPhotos = {};
  final Set<String> _available = {};
  MaskStroke? _liveStroke;

  /// The edge finish the current engine suggested (see [cutOutWith]).
  EdgeSettings _engineEdge = const EdgeSettings();
  bool _busy = false;
  String? _busyLabel;
  String? _notice;
  String? _loadError;
  bool _disposed = false;
  int _measureTicket = 0;
  int _backgroundSeq = 0;

  // ── Reading ───────────────────────────────────────────────────────────────

  ui.Image? get photo => _photo;
  String? get sourcePath => _sourcePath;
  bool get hasPhoto => _photo != null && _current != null;
  StudioSnapshot? get snapshot => _current;
  StudioDocument get doc => _current?.doc ?? const StudioDocument();
  String get engineId => _current?.engineId ?? 'manual';
  bool get busy => _busy;
  String? get busyLabel => _busyLabel;

  /// A sentence for staff about the last cut-out, when there is one.
  String? get notice => _notice;
  String? get loadError => _loadError;
  bool get canUndo => _undo.isNotEmpty && !_busy;
  bool get canRedo => _redo.isNotEmpty && !_busy;
  bool get isDirty => _undo.isNotEmpty;
  bool get isBrushing => _liveStroke != null;
  Map<String, ui.Image> get backgroundPhotos => _backgroundPhotos;

  /// The engines this phone can run, in order.
  List<CutoutEngine> get availableEngines => [
    for (final e in engines)
      if (_available.contains(e.id)) e,
  ];

  /// What to draw right now, including a stroke still under the finger.
  StudioScene? get scene {
    final photo = _photo, cur = _current;
    if (photo == null || cur == null) return null;
    final live = _liveStroke;
    return StudioScene(
      photo: photo,
      mask: cur.mask,
      subjectBounds: cur.bounds,
      doc: live == null ? cur.doc : cur.doc.copyWith(strokes: [...cur.doc.strokes, live]),
      backgroundPhotos: _backgroundPhotos,
      cover: cur.keepsWholePhoto,
    );
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  // ── Opening a photo ───────────────────────────────────────────────────────

  /// Opens the photo at [path] and cuts it out with the best engine this
  /// phone has. Returns false when the file is not a picture.
  Future<bool> open(String path, {bool autoCutOut = true}) async {
    try {
      final bytes = await File(path).readAsBytes();
      return await openBytes(bytes, sourcePath: path, autoCutOut: autoCutOut);
    } catch (_) {
      _loadError = 'This photo could not be opened. Try another one.';
      _changed();
      return false;
    }
  }

  Future<bool> openBytes(
    Uint8List bytes, {
    String? sourcePath,
    bool autoCutOut = true,
  }) async {
    _loadError = null;
    _busy = true;
    _busyLabel = 'Opening the photo';
    _changed();
    try {
      final image = await decodeStudioPhoto(bytes);
      if (_disposed) {
        image.dispose();
        return false;
      }
      await openImage(image, sourcePath: sourcePath, autoCutOut: autoCutOut);
      return true;
    } catch (_) {
      _busy = false;
      _busyLabel = null;
      _loadError = 'This photo could not be opened. Try another one.';
      _changed();
      return false;
    }
  }

  /// Opens an already decoded photo. The controller takes ownership of it.
  Future<void> openImage(
    ui.Image image, {
    String? sourcePath,
    bool autoCutOut = true,
    StudioDocument doc = const StudioDocument(),
  }) async {
    _clearHistory();
    _engineEdge = doc.edge;
    final old = _current;
    _photo?.dispose();
    _photo = image;
    _sourcePath = sourcePath;
    final whole = await const ManualCutoutEngine().cutOut(CutoutRequest(photo: image));
    _current = StudioSnapshot(
      doc: doc,
      mask: whole.mask,
      engineId: whole.engineId,
      bounds: Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      coverage: 1,
    );
    old?.mask.dispose();
    _notice = null;
    _available.clear();
    for (final e in engines) {
      try {
        if (await e.isAvailable()) _available.add(e.id);
      } catch (_) {
        // An engine that cannot even answer is not available.
      }
    }
    _busy = false;
    _busyLabel = null;
    _changed();
    if (!autoCutOut) return;
    // The first engine that finds a product wins. When a preferred engine
    // could not run, its reason is kept so staff know why Auto was not used.
    String? skipped;
    for (final engine in availableEngines) {
      if (engine is ManualCutoutEngine) break;
      final ok = await cutOutWith(engine, undoable: false);
      if (ok && !(_current?.isEmpty ?? true)) {
        if (_notice == null && skipped != null) {
          _notice = skipped;
          _changed();
        }
        return;
      }
      skipped ??= _notice;
    }
    if (_current?.isEmpty ?? false) {
      await cutOutWith(const ManualCutoutEngine(), undoable: false);
      _notice =
          'The product could not be found in this photo. Erase the background with the brush, or retake it on a plain surface.';
      _changed();
    }
  }

  // ── Cut-out engines ───────────────────────────────────────────────────────

  /// Runs [engine] on the photo and replaces the mask (and the strokes that
  /// corrected the old one). Returns false when the engine could not do it,
  /// in which case nothing changes and [notice] says why.
  Future<bool> cutOutWith(CutoutEngine engine, {bool undoable = true}) async {
    final photo = _photo, cur = _current;
    if (photo == null || cur == null || _busy) return false;
    _busy = true;
    _busyLabel = engine is ManualCutoutEngine ? 'Bringing the photo back' : 'Finding the product';
    _changed();
    try {
      final result = await engine.cutOut(
        CutoutRequest(
          photo: photo,
          filePath: _sourcePath,
          onProgress: (message) {
            _busyLabel = message;
            _changed();
          },
        ),
      );
      if (_disposed) {
        result.mask.dispose();
        return false;
      }
      // A new mask starts from the edge finish its engine suggests, unless
      // staff have already set the edge themselves.
      final suggested = result.suggestedEdge ?? const EdgeSettings();
      final untouched = cur.doc.edge == _engineEdge;
      if (untouched) _engineEdge = suggested;
      final doc = cur.doc.copyWith(
        strokes: const [],
        edge: untouched ? suggested : cur.doc.edge,
      );
      final measure = await measureSubject(photo, result.mask, doc);
      final next = StudioSnapshot(
        doc: doc,
        mask: result.mask,
        engineId: result.engineId,
        bounds: measure.bounds,
        coverage: measure.coverage,
      );
      if (undoable) {
        _push(next);
      } else {
        final old = _current;
        _current = next;
        if (old != null) _release(old.mask);
      }
      _notice = result.note;
      return true;
    } on CutoutUnavailable catch (e) {
      _notice = e.message;
      return false;
    } catch (_) {
      _notice = 'The cut-out did not finish. Try again, or use the brush.';
      return false;
    } finally {
      _busy = false;
      _busyLabel = null;
      _changed();
    }
  }

  void dismissNotice() {
    if (_notice == null) return;
    _notice = null;
    _changed();
  }

  // ── History ───────────────────────────────────────────────────────────────

  void _push(StudioSnapshot next) {
    final cur = _current;
    if (cur != null) _undo.add(cur);
    _current = next;
    final dropped = [..._redo];
    _redo.clear();
    while (_undo.length > historyLimit) {
      dropped.add(_undo.removeAt(0));
    }
    _releaseAll(dropped);
  }

  void _releaseAll(Iterable<StudioSnapshot> snapshots) {
    // By identity: snapshots share masks, and a mask is disposed once.
    final masks = Set<ui.Image>.identity()..addAll(snapshots.map((s) => s.mask));
    for (final mask in masks) {
      _release(mask);
    }
  }

  /// Disposes [mask] unless a snapshot still uses it.
  void _release(ui.Image mask) {
    if (identical(_current?.mask, mask) || identical(_previewFrom?.mask, mask)) return;
    for (final s in _undo) {
      if (identical(s.mask, mask)) return;
    }
    for (final s in _redo) {
      if (identical(s.mask, mask)) return;
    }
    mask.dispose();
  }

  void _clearHistory() {
    final all = [..._undo, ..._redo];
    _undo.clear();
    _redo.clear();
    _previewFrom = null;
    _liveStroke = null;
    _releaseAll(all);
  }

  void undo() {
    if (!canUndo) return;
    commitPreview();
    final cur = _current!;
    _redo.add(cur);
    _current = _undo.removeLast();
    _changed();
  }

  void redo() {
    if (!canRedo) return;
    commitPreview();
    final cur = _current!;
    _undo.add(cur);
    _current = _redo.removeLast();
    _changed();
  }

  /// One finished change, as its own undo step.
  void apply(StudioDocument Function(StudioDocument doc) change) {
    final cur = _current;
    if (cur == null) return;
    commitPreview();
    final next = change(cur.doc);
    if (identical(next, cur.doc)) return;
    _push(cur.copyWith(doc: next));
    _changed();
  }

  /// A change still in motion (a slider being dragged, a product being
  /// moved). Call [commitPreview] when it stops.
  void preview(StudioDocument Function(StudioDocument doc) change) {
    final cur = _current;
    if (cur == null) return;
    _previewFrom ??= cur;
    _current = cur.copyWith(doc: change(cur.doc));
    _changed();
  }

  /// Turns the change made by [preview] into one undo step. [remeasure] finds
  /// the product again afterwards, for changes that move its edge.
  void commitPreview({bool remeasure = false}) {
    final from = _previewFrom, cur = _current;
    if (from == null || cur == null) return;
    _previewFrom = null;
    if (cur.doc.sameAs(from.doc)) {
      _current = from;
      _changed();
      return;
    }
    _current = from;
    _push(cur);
    _changed();
    if (remeasure) unawaited(_remeasure());
  }

  // ── The brush ─────────────────────────────────────────────────────────────

  /// Starts a stroke at [point] (photo space, 0..1).
  void strokeStart(
    Offset point, {
    required MaskStrokeMode mode,
    required double radius,
    double hardness = 0.7,
  }) {
    if (_current == null || _busy) return;
    commitPreview();
    _liveStroke = MaskStroke(mode: mode, points: [point], radius: radius, hardness: hardness);
    _changed();
  }

  void strokeAdd(Offset point) {
    final live = _liveStroke;
    if (live == null) return;
    // Skip points that would not change the line: closer than a small share
    // of the brush's width.
    final last = live.points.last;
    final photo = _photo!;
    final short = math.min(photo.width, photo.height).toDouble();
    final dx = (point.dx - last.dx) * photo.width, dy = (point.dy - last.dy) * photo.height;
    final minStep = math.max(0.75, live.radius * short * 0.12);
    if (dx * dx + dy * dy < minStep * minStep) return;
    _liveStroke = live.withPoint(point);
    _changed();
  }

  /// Finishes the stroke as one undo step.
  void strokeEnd() {
    final live = _liveStroke, cur = _current;
    if (live == null || cur == null) return;
    _liveStroke = null;
    _push(cur.copyWith(doc: cur.doc.copyWith(strokes: [...cur.doc.strokes, live])));
    _changed();
    unawaited(_afterStroke());
  }

  /// Drops the stroke under the finger (a second finger arrived: it was the
  /// start of a zoom, not a stroke).
  void strokeCancel() {
    if (_liveStroke == null) return;
    _liveStroke = null;
    _changed();
  }

  Future<void> _afterStroke() async {
    await _remeasure();
    final cur = _current;
    if (cur != null && cur.doc.strokes.length > bakeAfterStrokes) await _bake(cur);
  }

  /// Finds the product again in the current snapshot.
  Future<void> _remeasure() async {
    final photo = _photo, cur = _current;
    if (photo == null || cur == null) return;
    final ticket = ++_measureTicket;
    final measure = await measureSubject(photo, cur.mask, cur.doc);
    if (_disposed || ticket != _measureTicket || !identical(_current, cur)) return;
    _current = cur.copyWith(bounds: measure.bounds, coverage: measure.coverage);
    _changed();
  }

  /// Draws the strokes into a new mask and starts the stroke list again. The
  /// picture is unchanged; older snapshots keep their own mask, so undo still
  /// steps back through every stroke.
  Future<void> _bake(StudioSnapshot from) async {
    final photo = _photo;
    if (photo == null) return;
    final long = math.max(photo.width, photo.height);
    final s = math.min(1.0, 1440 / long);
    final w = math.max(1, (photo.width * s).round()), h = math.max(1, (photo.height * s).round());
    final recorder = ui.PictureRecorder();
    final rect = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
    final canvas = Canvas(recorder, rect);
    canvas.saveLayer(rect, Paint());
    paintStudioMaskContent(canvas, rect, from.mask, from.doc);
    canvas.restore();
    final picture = recorder.endRecording();
    final baked = await picture.toImage(w, h);
    picture.dispose();
    if (_disposed || !identical(_current, from)) {
      baked.dispose();
      return;
    }
    // Replaces the current snapshot in place: same picture, fewer strokes.
    _current = from.copyWith(doc: from.doc.copyWith(strokes: const []), mask: baked);
    _release(from.mask);
    _changed();
  }

  // ── Backgrounds ───────────────────────────────────────────────────────────

  /// Makes [image] available as a background and returns its id. The
  /// controller takes ownership of the image.
  String addBackgroundImage(ui.Image image, {String? id}) {
    final key = id ?? 'bg-${++_backgroundSeq}';
    final old = _backgroundPhotos[key];
    _backgroundPhotos[key] = image;
    old?.dispose();
    _changed();
    return key;
  }

  /// Decodes the picture at [path] and puts it behind the product.
  Future<bool> useBackgroundFile(String path, {String? id}) async {
    try {
      final key = id ?? path;
      if (!_backgroundPhotos.containsKey(key)) {
        final bytes = await File(path).readAsBytes();
        final image = await decodeStudioPhoto(bytes, maxSide: 1600);
        if (_disposed) {
          image.dispose();
          return false;
        }
        addBackgroundImage(image, id: key);
      }
      final keep = doc.background;
      apply(
        (d) => d.copyWith(
          background: StudioBackground.photo(
            key,
            blur: keep.kind == StudioBackgroundKind.photo ? keep.blur : 0.15,
            dim: keep.kind == StudioBackgroundKind.photo ? keep.dim : 0,
          ),
        ),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final masks = Set<ui.Image>.identity()
      ..addAll([
        if (_current != null) _current!.mask,
        if (_previewFrom != null) _previewFrom!.mask,
        for (final s in _undo) s.mask,
        for (final s in _redo) s.mask,
      ]);
    for (final m in masks) {
      m.dispose();
    }
    for (final image in _backgroundPhotos.values) {
      image.dispose();
    }
    _photo?.dispose();
    super.dispose();
  }
}
