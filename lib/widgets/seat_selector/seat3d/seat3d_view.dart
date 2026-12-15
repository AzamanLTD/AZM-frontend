// =============================================================================
// AZAMAN — SEAT 3D VIEW
//
// A cutaway turntable of the vehicle with the trip's seats drawn in it.
// Swipe to turn it (with a little inertia on Full); tap a seat to select it:
// the selected seat glows. The body is a small WebP sprite sequence rendered
// in AZM-assets; the seats are drawn from the seat data over the frame, so any
// layout works and a seat's state is never baked into a picture.
//
// Tiers (plan U.4):
//   Full  all frames, inertia, one opening sweep.
//   Lite  every second frame, drag to turn, no inertia, no sweep.
//   Still one angle, no turning (reduced motion is Still). The top view is
//         the other way to look; nothing is lost.
//
// This widget never books anything. Selection goes out through [onToggle] to
// the screen's own seat controller and hold flow, and the server still decides
// whether a seat is booked.
// =============================================================================

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/seat_selector/seat_layout_models.dart';
import 'seat3d_catalogue.dart';
import 'seat3d_geometry.dart';
import 'seat3d_painter.dart';

/// Loads one frame. Tests pass a loader that returns null (no picture).
typedef Seat3dFrameLoader = Future<ui.Image?> Function(String assetPath);

Future<ui.Image?> defaultSeat3dFrameLoader(String assetPath) async {
  try {
    final data = await rootBundle.load(assetPath);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final frame = await codec.getNextFrame();
    return frame.image;
  } catch (_) {
    return null;
  }
}

class Seat3dView extends StatefulWidget {
  const Seat3dView({
    super.key,
    required this.body,
    required this.layout,
    required this.selected,
    required this.onToggle,
    required this.palette,
    this.tier = AzTier.full,
    this.frameLoader = defaultSeat3dFrameLoader,
  });

  final Seat3dBody body;
  final VehicleLayout layout;
  final Set<String> selected;

  /// A seat was tapped (the screen decides whether it can be selected).
  final void Function(String seatId) onToggle;
  final Seat3dPalette palette;
  final AzTier tier;
  final Seat3dFrameLoader frameLoader;

  @override
  State<Seat3dView> createState() => _Seat3dViewState();
}

class _Seat3dViewState extends State<Seat3dView>
    with SingleTickerProviderStateMixin {
  final Map<int, ui.Image> _frames = {};
  late final AnimationController _spin;
  double _yaw = seat3dOpeningYawDeg;
  bool _disposed = false;
  Size _size = Size.zero;

  /// Turning is allowed on Full and Lite.
  bool get _canTurn => widget.tier != AzTier.still;
  int get _stride => widget.tier == AzTier.lite ? 2 : 1;

  @override
  void initState() {
    super.initState();
    _spin = AnimationController.unbounded(vsync: this)
      ..addListener(() => setState(() => _yaw = _spin.value));
    if (widget.tier == AzTier.full) {
      // One gentle sweep into the opening angle, so it reads as turnable.
      _yaw = seat3dOpeningYawDeg - 70;
      _spin.value = _yaw;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_disposed) return;
        _spin.animateTo(
          seat3dOpeningYawDeg,
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
        );
      });
    }
    _loadFrames();
  }

  @override
  void didUpdateWidget(Seat3dView old) {
    super.didUpdateWidget(old);
    if (old.body.key != widget.body.key || old.tier != widget.tier) {
      _clearFrames();
      _loadFrames();
    }
    if (widget.tier == AzTier.still) {
      _spin.stop();
      _yaw = seat3dOpeningYawDeg;
    }
  }

  void _clearFrames() {
    for (final f in _frames.values) {
      f.dispose();
    }
    _frames.clear();
  }

  /// The opening frame first, then outwards, so turning is smooth early.
  Future<void> _loadFrames() async {
    final body = widget.body;
    final stride = _stride;
    final start = frameForYaw(seat3dOpeningYawDeg, body, stride: stride);
    final order = <int>[start];
    if (widget.tier != AzTier.still) {
      for (var k = 1; k * stride <= body.frames / 2; k++) {
        order
          ..add((start + k * stride) % body.frames)
          ..add(
            ((start - k * stride) % body.frames + body.frames) % body.frames,
          );
      }
    }
    final loader = widget.frameLoader;
    final key = body.key;
    for (final i in order.toSet()) {
      if (_disposed || widget.body.key != key) return;
      final img = await loader(body.framePath(i));
      if (_disposed || widget.body.key != key) {
        img?.dispose();
        return;
      }
      if (img != null) {
        _frames[i] = img;
        if (mounted) setState(() {});
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _spin.dispose();
    _clearFrames();
    super.dispose();
  }

  /// The loaded frame closest to the wanted one.
  int? _shownFrame(int want) {
    if (_frames.isEmpty) return null;
    if (_frames.containsKey(want)) return want;
    final n = widget.body.frames;
    int? best;
    var bestD = n;
    for (final i in _frames.keys) {
      final d = (i - want).abs();
      final circ = d > n / 2 ? n - d : d;
      if (circ < bestD) {
        bestD = circ;
        best = i;
      }
    }
    return best;
  }

  void _onDragUpdate(DragUpdateDetails d) {
    if (!_canTurn) return;
    _spin.stop();
    final width = _size.width <= 0 ? 360.0 : _size.width;
    setState(() {
      _yaw += d.delta.dx * 330 / width;
      _spin.value = _yaw;
    });
  }

  void _onDragEnd(DragEndDetails d) {
    if (widget.tier != AzTier.full) return;
    final width = _size.width <= 0 ? 360.0 : _size.width;
    final v = d.velocity.pixelsPerSecond.dx * 330 / width;
    if (v.abs() < 30) return;
    _spin.animateWith(FrictionSimulation(0.12, _yaw, v));
  }

  void _onTapUp(TapUpDetails d) {
    final p = _projector();
    final hit = hitTestSeat(
      p: d.localPosition,
      seats: placeSeats(widget.layout, widget.body),
      projector: p,
    );
    if (hit != null) widget.onToggle(hit);
  }

  /// The projector for the frame on show: seats follow the frame's own yaw,
  /// so they never drift off a body that has not caught up.
  Seat3dProjector _projector() {
    final want = frameForYaw(_yaw, widget.body, stride: _stride);
    final shown = _shownFrame(want);
    final yaw = (shown ?? want) * widget.body.degreesPerFrame;
    return Seat3dProjector(body: widget.body, yawDeg: yaw, size: _size);
  }

  @override
  Widget build(BuildContext context) {
    final want = frameForYaw(
      widget.tier == AzTier.still ? seat3dOpeningYawDeg : _yaw,
      widget.body,
      stride: widget.tier == AzTier.still ? 1 : _stride,
    );
    final shown = _shownFrame(want);
    final yaw = (shown ?? want) * widget.body.degreesPerFrame;
    return LayoutBuilder(
      builder: (context, c) {
        _size = Size(c.maxWidth, c.maxHeight);
        return GestureDetector(
          key: const ValueKey('seat3d-surface'),
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: _canTurn ? _onDragUpdate : null,
          onHorizontalDragEnd: _canTurn ? _onDragEnd : null,
          onTapUp: _onTapUp,
          child: RepaintBoundary(
            child: CustomPaint(
              size: _size,
              painter: Seat3dPainter(
                body: widget.body,
                layout: widget.layout,
                selected: widget.selected,
                palette: widget.palette,
                yawDeg: yaw,
                frame: shown == null ? null : _frames[shown],
              ),
            ),
          ),
        );
      },
    );
  }
}
