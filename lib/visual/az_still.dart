// =============================================================================
// AZAMAN — A PICTURE THAT IS DRAWN ONCE
//
// Android and iOS draw this app with Impeller, which keeps no raster cache:
// everything visible is drawn again on every frame, and a RepaintBoundary only
// saves the recording, not the drawing. A wallpaper of sixty turned words or a
// card printed with a thousand dots therefore costs its full price on every
// frame of a scroll.
//
// [AzStill] draws such a subtree into an image the size it has on screen and
// shows that image until the subtree changes. Use it around decoration that is
// costly to draw and rarely changes; never around text people read, controls,
// or anything that moves by itself.
//
//   * A change (theme, size, content) draws the picture again.
//   * While the subtree changes on every frame (a panel folding), it is drawn
//     directly; the picture is taken once it holds still.
//   * The picture starts on a whole screen pixel, so at rest it is as crisp as
//     live drawing.
//   * The image is released with the widget, drawn again when the app comes
//     back from the background, and let go when memory runs low (AzPictures).
//   * Do not put a RepaintBoundary (or another AzStill) inside: its changes
//     stop there and the picture would not hear of them.
// =============================================================================

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'package:azaman/visual/az_pictures.dart';

class AzStill extends SingleChildRenderObjectWidget {
  const AzStill({super.key, required Widget super.child, this.sharpness = 1});

  /// Pixels kept per screen pixel. Above 1 only for a picture that is shown
  /// larger than it is laid out.
  final double sharpness;

  @override
  RenderAzStill createRenderObject(BuildContext context) =>
      RenderAzStill(MediaQuery.devicePixelRatioOf(context) * sharpness);

  @override
  void updateRenderObject(BuildContext context, RenderAzStill renderObject) {
    renderObject.pixelRatio =
        MediaQuery.devicePixelRatioOf(context) * sharpness;
  }
}

class RenderAzStill extends RenderProxyBox {
  RenderAzStill(this._pixelRatio);

  /// Past this many pixels the picture is not worth the memory.
  static const double maxPixels = 12e6;

  /// The longest side every supported phone can keep in one texture.
  static const double maxSide = 4096;

  double _pixelRatio;
  set pixelRatio(double value) {
    if (value == _pixelRatio) return;
    _pixelRatio = value;
    markNeedsPaint();
  }

  ui.Image? _picture;

  /// Set while the picture is shown, so a test can tell it from live drawing.
  @visibleForTesting
  bool get showsPicture => _picture != null;

  /// How often the subtree has been drawn, for tests.
  @visibleForTesting
  int debugDrawCount = 0;

  Duration? _lastDrawn;
  bool _waiting = false;
  bool _settled = false;

  @override
  bool get isRepaintBoundary => true;

  void _release() {
    _picture?.dispose();
    _picture = null;
  }

  /// The kept picture may be empty now, or its memory is wanted: let go of it.
  /// One that is on screen is drawn again in the next frame; one on a hidden
  /// tab waits until the tab is shown.
  void _renew() {
    if (_picture == null) return;
    _release();
    // The layer still holds the old image, and a hidden one is not redrawn.
    layer?.removeAllChildren();
    _settled = true;
    markNeedsPaint();
  }

  bool get _fits {
    final w = size.width * _pixelRatio;
    final h = size.height * _pixelRatio;
    return w >= 1 &&
        h >= 1 &&
        w <= maxSide &&
        h <= maxSide &&
        w * h <= maxPixels;
  }

  /// The time of the frame being drawn. Null outside a frame.
  static Duration? get _frame {
    final scheduler = SchedulerBinding.instance;
    return scheduler.schedulerPhase == SchedulerPhase.idle
        ? null
        : scheduler.currentFrameTimeStamp;
  }

  /// How far this box starts past a whole screen pixel, in logical pixels. An
  /// image that starts between two pixels would be smoothed over both. Zero
  /// when the box is turned or scaled: it is smoothed there anyway.
  Offset get _pastPixel {
    final at = getTransformTo(null).storage;
    final onlyMoved =
        at[0] == 1 &&
        at[5] == 1 &&
        at[15] == 1 &&
        at[1] == 0 &&
        at[4] == 0 &&
        at[3] == 0 &&
        at[7] == 0 &&
        at[12].isFinite &&
        at[13].isFinite;
    if (!onlyMoved) return Offset.zero;
    double past(double logical) {
      final v = logical * _pixelRatio;
      final rest = v - v.floorToDouble();
      return rest < 1e-3 || rest > 1 - 1e-3 ? 0 : rest / _pixelRatio;
    }

    return Offset(past(at[12]), past(at[13]));
  }

  // This box is a repaint boundary, so it is only asked to paint when the
  // subtree, its size or the pixel ratio changed: the old picture is stale.
  @override
  void paint(PaintingContext context, Offset offset) {
    _release();
    if (child == null || size.isEmpty) return;
    debugDrawCount++;
    final now = _frame;
    final last = _lastDrawn;
    _lastDrawn = now;
    final moving =
        !_settled &&
        now != null &&
        last != null &&
        now - last < const Duration(milliseconds: 100);
    _settled = false;
    if (!_fits || moving) {
      super.paint(context, offset);
      if (moving && _fits) _takeWhenStill();
      return;
    }

    final past = _pastPixel;
    final frame = -past & (size + past);
    final still = OffsetLayer();
    final recording = PaintingContext(still, frame);
    super.paint(recording, Offset.zero);
    // ignore: invalid_use_of_protected_member
    recording.stopRecordingIfNeeded();
    final ui.Image picture;
    try {
      picture = still.toImageSync(frame, pixelRatio: _pixelRatio);
    } catch (error) {
      // No image could be made here: draw as usual.
      debugPrint('[AzStill] drawn live: $error');
      still.dispose();
      super.paint(context, offset);
      return;
    }
    still.dispose();
    _picture = picture;
    context.canvas.drawImageRect(
      picture,
      Rect.fromLTWH(0, 0, picture.width.toDouble(), picture.height.toDouble()),
      (offset - past) &
          Size(picture.width / _pixelRatio, picture.height / _pixelRatio),
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  /// Takes the picture after the first frame that does not draw the subtree.
  void _takeWhenStill() {
    if (_waiting) return;
    _waiting = true;
    SchedulerBinding.instance.addPostFrameCallback((_) => _watchNextFrame());
  }

  void _watchNextFrame() {
    final drawn = _lastDrawn;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!attached || _picture != null) {
          _waiting = false;
        } else if (_lastDrawn != drawn) {
          _watchNextFrame();
        } else {
          _waiting = false;
          _settled = true;
          markNeedsPaint();
        }
      });
    });
  }

  @override
  void detach() {
    AzPictures.instance.removeListener(_renew);
    _release();
    super.detach();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    AzPictures.instance.addListener(_renew);
    markNeedsPaint();
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }
}
