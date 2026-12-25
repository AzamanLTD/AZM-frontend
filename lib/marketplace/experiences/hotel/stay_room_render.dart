// =============================================================================
// STAY RENDERS (milestone M3b)
//
// The rendered hotel pictures, made with Blender (AZM-assets, blender/m3b):
//
//   StayRoomPreview   a swipe-to-rotate cut-away room (bed, window, key) for
//                     the room detail. One of four room renders by room type.
//   StayRoomThumb     the same room, one still, for a room-type card that has
//                     no hotel photo.
//   StayFacadeHero    the hotel facade on a painted sky that drifts (Full),
//                     for a hotel with no showcase photo.
//
// The renders are illustrations, never the hotel's own rooms: the caption says
// so and the hotel's photos always win where there are any. Nothing here is
// read from the server except the room type and the bed the server sent; an
// unknown bed shows "—". A render that fails to load falls back to the painted
// scene. Tiers: Full sways and drifts, Lite drags, Still steps with buttons.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/visual/az_render_kit.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// Stay teal (the vertical's colour).
const Color kStayTeal = Color(0xFF0E9AA7);
const Color _kStayDeep = Color(0xFF0A6E78);

enum StayRoomKind { single, twin, double, suite }

/// Which render stands for a room type. Unknown types show the double room,
/// and the caption says it is an illustration.
StayRoomKind stayRoomKindFor(String? roomType) {
  final t = (roomType ?? '').toLowerCase().replaceAll('_', ' ');
  if (RegExp(r'suite|executive|family|penthouse|apartment').hasMatch(t)) {
    return StayRoomKind.suite;
  }
  if (t.contains('twin')) return StayRoomKind.twin;
  if (RegExp(r'single|standard|budget|economy|solo|dorm').hasMatch(t)) {
    return StayRoomKind.single;
  }
  return StayRoomKind.double;
}

const int kStayRoomFrames = 12;

String stayRoomAsset(StayRoomKind kind, int i) =>
    'assets/render/stay/room_${kind.name}_${i.toString().padLeft(2, '0')}.webp';

const String kStayFacadeAsset = 'assets/render/stay/facade.webp';

List<ImageProvider> stayRoomFrames(StayRoomKind kind) => [
  for (var i = 0; i < kStayRoomFrames; i++) AssetImage(stayRoomAsset(kind, i)),
];

class _PaintedRoom extends StatelessWidget {
  const _PaintedRoom({required this.accent});
  final Color accent;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          accent.withValues(alpha: 0.85),
          accent.withValues(alpha: 0.45),
        ],
      ),
    ),
    child: const Center(
      child: Icon(HugeIconsStroke.bedDouble, size: 40, color: Colors.white),
    ),
  );
}

/// The swipe-to-rotate room.
class StayRoomPreview extends StatelessWidget {
  const StayRoomPreview({
    super.key,
    required this.roomType,
    this.bed,
    this.accent = kStayTeal,
    this.textColor,
    this.mutedColor,
    this.note = 'An illustration. The hotel\'s own photos show the real room.',
  });

  /// Says the picture is not the real room.
  final String note;

  /// The hotel's room type label (raw or tidy), or null when unknown.
  final String? roomType;

  /// The bed the server named, or null (shown as "—").
  final String? bed;
  final Color accent;
  final Color? textColor;
  final Color? mutedColor;

  @override
  Widget build(BuildContext context) {
    final kind = stayRoomKindFor(roomType);
    final bedText = (bed == null || bed!.trim().isEmpty) ? '—' : bed!.trim();
    return AzRenderTierBuilder(
      builder: (context, tier) {
        final hint = tier == AzTier.still
            ? 'Use the arrows to turn the room'
            : 'Drag to turn the room';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(AzRadius.xxl),
              child: ColoredBox(
                color: accent.withValues(alpha: 0.10),
                child: AspectRatio(
                  aspectRatio: 4 / 3,
                  child: AzRenderTurntable(
                    key: ValueKey('stay-room-turntable-${kind.name}'),
                    frames: stayRoomFrames(kind),
                    fallback: _PaintedRoom(accent: accent),
                    accent: _kStayDeep,
                    semanticLabel:
                        'Illustration of a ${kind.name} hotel room with a '
                        'bed, a window and a key',
                    overlay: const _Motes(),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '$hint · Bed: $bedText',
              key: const ValueKey('stay-room-hint'),
              style: AzText.caption.copyWith(color: mutedColor),
            ),
            Text(note, style: AzText.caption.copyWith(color: mutedColor)),
          ],
        );
      },
    );
  }
}

/// One still of the room for a type card with no photo.
class StayRoomThumb extends StatelessWidget {
  const StayRoomThumb({
    super.key,
    required this.roomType,
    this.accent = kStayTeal,
  });

  final String? roomType;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final kind = stayRoomKindFor(roomType);
    return ColoredBox(
      color: accent.withValues(alpha: 0.12),
      child: AzRenderImage(
        key: ValueKey('stay-room-thumb-${kind.name}'),
        image: AssetImage(stayRoomAsset(kind, kStayRoomFrames ~/ 2)),
        fallback: _PaintedRoom(accent: accent),
        fit: BoxFit.cover,
        semanticLabel: 'Illustration of a ${kind.name} hotel room',
      ),
    );
  }
}

/// A painted sky with a drifting cloud, the hotel facade in front.
class StayFacadeHero extends StatefulWidget {
  const StayFacadeHero({super.key, this.height = 220, this.accent = kStayTeal});

  final double height;
  final Color accent;

  @override
  State<StayFacadeHero> createState() => _StayFacadeHeroState();
}

class _StayFacadeHeroState extends State<StayFacadeHero>
    with SingleTickerProviderStateMixin {
  late final AnimationController _drift = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 40),
  );
  bool _driftPlayed = false;

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AzRenderTierBuilder(
      builder: (context, tier) {
        if (tier == AzTier.full && !_driftPlayed) {
          _driftPlayed = true;
          _drift.repeat(count: 1);
        } else if (tier != AzTier.full && _drift.isAnimating) {
          _drift.stop();
        }
        return SizedBox(
          height: widget.height,
          width: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedBuilder(
                animation: _drift,
                builder: (_, __) => CustomPaint(
                  painter: _SkyPainter(widget.accent, _drift.value),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(24, 36, 24, 0),
                child: AzRenderImage(
                  key: ValueKey('stay-facade'),
                  image: AssetImage(kStayFacadeAsset),
                  alignment: Alignment.bottomCenter,
                  semanticLabel: 'Illustration of the hotel building',
                  fallback: Center(
                    child: Icon(
                      HugeIconsStroke.hotel01,
                      size: 52,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SkyPainter extends CustomPainter {
  _SkyPainter(this.accent, this.t);
  final Color accent;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [accent, Color.lerp(accent, Colors.white, 0.72)!],
        ).createShader(rect),
    );
    canvas.drawCircle(
      Offset(size.width * 0.82, size.height * 0.24),
      size.shortestSide * 0.09,
      Paint()..color = const Color(0xFFFFF1C9),
    );
    final cloud = Paint()..color = Colors.white.withValues(alpha: 0.85);
    for (var i = 0; i < 3; i++) {
      final x = ((t + i / 3) % 1.0) * (size.width + 120) - 60;
      final y = size.height * (0.16 + 0.17 * i);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, y), width: 64, height: 16),
          const Radius.circular(8),
        ),
        cloud,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x + 12, y - 8), width: 34, height: 16),
          const Radius.circular(8),
        ),
        cloud,
      );
    }
  }

  @override
  bool shouldRepaint(_SkyPainter old) => old.t != t || old.accent != accent;
}

/// Soft light motes drifting up through the room (Full only).
class _Motes extends StatefulWidget {
  const _Motes();

  @override
  State<_Motes> createState() => _MotesState();
}

class _MotesState extends State<_Motes> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 14),
  )..repeat(count: 2);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, __) => CustomPaint(painter: _MotesPainter(_c.value)),
  );
}

class _MotesPainter extends CustomPainter {
  _MotesPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = Colors.white.withValues(alpha: 0.55);
    for (var i = 0; i < 9; i++) {
      final seed = (i * 0.618034) % 1.0;
      final ph = (t + seed) % 1.0;
      final x = size.width * (0.12 + 0.5 * seed) + math.sin(ph * 6.28 + i) * 8;
      final y = size.height * (0.8 - 0.6 * ph);
      canvas.drawCircle(Offset(x, y), 1.4 + (i % 3) * 0.5, p);
    }
  }

  @override
  bool shouldRepaint(_MotesPainter old) => old.t != t;
}
