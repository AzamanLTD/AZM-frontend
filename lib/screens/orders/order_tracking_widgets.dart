// =============================================================================
// ORDER TRACKING WIDGETS — the pieces of the two-tone order tracker.
//
// Nothing here is guessed. No arrival time reads as a dash, an unrecognised
// status reads as "Waiting for the store", and the drawn route shows the STAGE
// of the order (store to you), never a claimed courier location. The live map
// is used only when the courier has shared a real position.
//
// Squircle shapes, Hugeicons, tabular figures, 48dp targets, no glow. Full
// animates; Lite and Still draw the finished state ([AzMotion]).
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:azaman/screens/activity/activity_widgets.dart';
import 'package:azaman/screens/orders/order_progress.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

const String kTrackDash = '\u{2014}';

ShapeDecoration _card(AzTwoTone tone) => ShapeDecoration(
  color: tone.lowerCard,
  shape: ContinuousRectangleBorder(borderRadius: BorderRadius.circular(44)),
);

/// The upper tone: the arrival time as the one big figure and the four-stage
/// bar.
class TrackHero extends StatefulWidget {
  const TrackHero({
    super.key,
    required this.eta,
    required this.stage,
    required this.loading,
    required this.tone,
    this.orderRef = '',
  });

  final String orderRef;
  final DateTime? eta;
  final TrackStage? stage;
  final bool loading;
  final AzTwoTone tone;

  @override
  State<TrackHero> createState() => _TrackHeroState();
}

class _TrackHeroState extends State<TrackHero> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.tone.upper;
    final delivered = widget.stage == TrackStage.delivered;
    final countdown = delivered ? 'Delivered' : etaCountdown(widget.eta);
    final eta = widget.eta?.toLocal();
    final steps = stageSteps(widget.stage);
    final stage = widget.stage;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            delivered
                ? 'Your order'
                : (widget.orderRef.isEmpty
                      ? 'Arriving in'
                      : 'Order ${widget.orderRef} arriving in'),
            style: TextStyle(
              color: c.textSecondary,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 6),
          if (widget.loading)
            Container(
              width: 150,
              height: 42,
              decoration: BoxDecoration(
                color: widget.tone.chipFill,
                borderRadius: BorderRadius.circular(12),
              ),
            )
          else
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: AnimatedSwitcher(
                duration: AzMotion.duration(
                  context,
                  const Duration(milliseconds: 250),
                ),
                child: Text(
                  countdown ?? kTrackDash,
                  key: ValueKey(countdown),
                  style: AzText.money(
                    c.textPrimary,
                    size: 46,
                    weight: FontWeight.w600,
                    tracking: -1,
                    height: 1.1,
                  ),
                ),
              ),
            ),
          const SizedBox(height: 6),
          Text(
            eta == null
                ? 'The store has not shared a time yet'
                : 'Expected at ${_hhmm(eta)}',
            style: TextStyle(
              color: c.textSecondary,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              for (var i = 0; i < steps.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: _Segment(
                    filled: steps[i].done || steps[i].current,
                    current: steps[i].current && !delivered,
                    delay: i * 120,
                    tone: widget.tone,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  stage == null ? 'Waiting for the store' : stage.label,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (stage != null)
                Text(
                  'Step ${stage.index + 1} of ${TrackStage.values.length}',
                  style: TextStyle(
                    color: c.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.filled,
    required this.current,
    required this.delay,
    required this.tone,
  });

  final bool filled;
  final bool current;
  final int delay;
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) {
    final ink = tone.upper.textPrimary;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: filled ? 1 : 0),
      duration: AzMotion.duration(context, Duration(milliseconds: 500 + delay)),
      curve: Curves.easeOutCubic,
      builder: (_, t, _) => Container(
        height: 8,
        decoration: ShapeDecoration(
          color: Color.lerp(
            tone.chipFill,
            ink.withValues(alpha: current ? 0.85 : 1),
            t,
          ),
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
    );
  }
}

/// The order's route as a card. [map] is the live map, given only when the
/// courier shares a real position; otherwise a drawn route shows the stage.
class TrackRouteCard extends StatelessWidget {
  const TrackRouteCard({
    super.key,
    required this.tone,
    required this.stage,
    this.map,
  });

  final AzTwoTone tone;
  final TrackStage? stage;
  final Widget? map;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 232,
      clipBehavior: Clip.antiAlias,
      decoration: _card(tone),
      child: map ?? _DrawnRoute(tone: tone, stage: stage),
    );
  }
}

class _DrawnRoute extends StatelessWidget {
  const _DrawnRoute({required this.tone, required this.stage});

  final AzTwoTone tone;
  final TrackStage? stage;

  static double _fraction(TrackStage? s) => switch (s) {
    null => 0,
    TrackStage.confirmed => 0.06,
    TrackStage.preparing => 0.3,
    TrackStage.onTheWay => 0.66,
    TrackStage.delivered => 1,
  };

  @override
  Widget build(BuildContext context) {
    final lower = tone.lower;
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final h = box.maxHeight;
        final p0 = Offset(44, h - 60);
        final p1 = Offset(w * 0.46, h - 44);
        final p2 = Offset(w * 0.54, 60);
        final p3 = Offset(w - 44, 60);
        return TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: _fraction(stage)),
          duration: AzMotion.duration(
            context,
            const Duration(milliseconds: 900),
          ),
          curve: Curves.easeOutCubic,
          builder: (_, t, _) {
            final pin = _cubic(p0, p1, p2, p3, t);
            return Stack(
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _RoutePainter(
                      p0: p0,
                      p1: p1,
                      p2: p2,
                      p3: p3,
                      t: t,
                      track: tone.lowerTrack,
                      ink: lower.textPrimary,
                    ),
                  ),
                ),
                Positioned(
                  left: p0.dx - 20,
                  top: p0.dy + 14,
                  child: Text(
                    'Store',
                    style: TextStyle(
                      color: tone.lowerSecondaryInk,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Positioned(
                  left: p3.dx - 12,
                  top: p3.dy + 14,
                  child: Text(
                    'You',
                    style: TextStyle(
                      color: tone.lowerSecondaryInk,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Positioned(
                  left: p3.dx - 12,
                  top: p3.dy - 40,
                  child: Icon(
                    HugeIconsStroke.home01,
                    size: 24,
                    color: lower.textPrimary,
                  ),
                ),
                if (stage != null)
                  Positioned(
                    left: pin.dx - 20,
                    top: pin.dy - 20,
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: ShapeDecoration(
                        color: lower.textPrimary,
                        shape: activitySquircle(40),
                      ),
                      child: Icon(
                        stage == TrackStage.delivered
                            ? HugeIconsStroke.checkmarkCircle02
                            : stage == TrackStage.onTheWay
                            ? HugeIconsStroke.motorbike01
                            : HugeIconsStroke.store01,
                        size: 20,
                        color: tone.lowerFill,
                      ),
                    ),
                  )
                else
                  Positioned(
                    left: 24,
                    right: 24,
                    top: 18,
                    child: Text(
                      'The route appears once the store starts your order.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: tone.lowerSecondaryInk,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

Offset _cubic(Offset a, Offset b, Offset c, Offset d, double t) {
  final u = 1 - t;
  return a * (u * u * u) +
      b * (3 * u * u * t) +
      c * (3 * u * t * t) +
      d * (t * t * t);
}

class _RoutePainter extends CustomPainter {
  _RoutePainter({
    required this.p0,
    required this.p1,
    required this.p2,
    required this.p3,
    required this.t,
    required this.track,
    required this.ink,
  });

  final Offset p0, p1, p2, p3;
  final double t;
  final Color track;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Path()
      ..moveTo(p0.dx, p0.dy)
      ..cubicTo(p1.dx, p1.dy, p2.dx, p2.dy, p3.dx, p3.dy);
    final dash = Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    for (final m in full.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, d + 10), dash);
        d += 18;
      }
    }
    if (t > 0) {
      final done = Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round;
      for (final m in full.computeMetrics()) {
        canvas.drawPath(m.extractPath(0, m.length * t), done);
      }
    }
    canvas.drawCircle(p0, 7, Paint()..color = ink);
    canvas.drawCircle(p3, 7, Paint()..color = track);
  }

  @override
  bool shouldRepaint(_RoutePainter old) =>
      old.t != t || old.track != track || old.ink != ink;
}

/// The courier: a squircle face, the name and plate, and a call button.
class TrackCourierCard extends StatelessWidget {
  const TrackCourierCard({
    super.key,
    required this.name,
    required this.plate,
    required this.phone,
    required this.tone,
  });

  final String? name;
  final String? plate;
  final String? phone;
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) {
    final lower = tone.lower;
    final shown = name ?? 'Your courier';
    final initials = shown
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p[0].toUpperCase())
        .join();
    final number = phone;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      decoration: _card(tone),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: lower.textPrimary.withValues(alpha: 0.1),
              shape: activitySquircle(48),
            ),
            child: Text(
              initials.isEmpty ? '?' : initials,
              style: TextStyle(
                color: lower.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  shown,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: lower.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (plate != null)
                  Text(
                    'Plate $plate',
                    style: AzText.money(
                      tone.lowerSecondaryInk,
                      size: 14,
                      weight: FontWeight.w500,
                      tracking: 0,
                      height: 1.3,
                    ),
                  ),
              ],
            ),
          ),
          if (number != null && number.isNotEmpty)
            Semantics(
              button: true,
              label: 'Call $shown',
              excludeSemantics: true,
              child: ScaleTap(
                onTap: () => launchUrl(Uri(scheme: 'tel', path: number)),
                child: SizedBox(
                  width: 56,
                  height: 56,
                  child: Center(
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: ShapeDecoration(
                        color: lower.textPrimary,
                        shape: activitySquircle(44),
                      ),
                      child: Icon(
                        HugeIconsStroke.smartPhone01,
                        size: 20,
                        color: tone.lowerFill,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One update the store reported.
class TrackUpdate {
  const TrackUpdate({
    required this.status,
    required this.note,
    required this.at,
  });
  final String status;
  final String note;
  final DateTime at;
}

String _humanStatus(String raw) {
  final s = raw.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
  if (s.isEmpty) return 'Update';
  return s[0].toUpperCase() + s.substring(1).toLowerCase();
}

String _hhmm(DateTime t) {
  final l = t.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:'
      '${l.minute.toString().padLeft(2, '0')}';
}

/// The store's own updates, newest first. With none yet, the four stages wait,
/// greyed.
class TrackStepsCard extends StatelessWidget {
  const TrackStepsCard({super.key, required this.updates, required this.tone});

  final List<TrackUpdate> updates;
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) {
    final lower = tone.lower;
    final rows = <({String title, String? note, String? time, bool on})>[];
    if (updates.isNotEmpty) {
      final sorted = [...updates]..sort((a, b) => b.at.compareTo(a.at));
      for (final u in sorted) {
        rows.add((
          title: _humanStatus(u.status),
          note: u.note.isEmpty ? null : u.note,
          time: _hhmm(u.at),
          on: true,
        ));
      }
    } else {
      for (final s in TrackStage.values) {
        rows.add((title: s.label, note: null, time: null, on: false));
      }
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
      decoration: _card(tone),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 22,
                    child: Column(
                      children: [
                        Container(
                          width: 14,
                          height: 14,
                          margin: const EdgeInsets.only(top: 3),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: rows[i].on
                                ? lower.textPrimary.withValues(
                                    alpha: i == 0 ? 1 : 0.4,
                                  )
                                : Colors.transparent,
                            border: rows[i].on
                                ? null
                                : Border.all(color: tone.lowerTrack, width: 2),
                          ),
                        ),
                        if (i < rows.length - 1)
                          Expanded(
                            child: Container(
                              width: 2,
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              color: tone.lowerTrack,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  rows[i].title,
                                  style: TextStyle(
                                    color: rows[i].on
                                        ? lower.textPrimary
                                        : tone.lowerSecondaryInk,
                                    fontSize: 16,
                                    fontWeight: i == 0 && rows[i].on
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (rows[i].time != null)
                                Text(
                                  rows[i].time!,
                                  style: AzText.money(
                                    tone.lowerSecondaryInk,
                                    size: 14,
                                    weight: FontWeight.w500,
                                    tracking: 0,
                                    height: 1.3,
                                  ),
                                ),
                            ],
                          ),
                          if (rows[i].note != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                rows[i].note!,
                                style: TextStyle(
                                  color: tone.lowerSecondaryInk,
                                  fontSize: 14,
                                  height: 1.35,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class TrackAddressCard extends StatelessWidget {
  const TrackAddressCard({
    super.key,
    required this.address,
    required this.tone,
  });

  final String address;
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) {
    final lower = tone.lower;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _card(tone),
      child: Row(
        children: [
          Icon(HugeIconsStroke.location01, size: 22, color: lower.textPrimary),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Delivering to',
                  style: TextStyle(
                    color: tone.lowerSecondaryInk,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  address,
                  style: TextStyle(
                    color: lower.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
