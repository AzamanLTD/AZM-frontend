// =============================================================================
// SUSU CIRCLE HERO — the circle at a glance, on the upper tone.
//
// A progress ring counts the cycles that have REALLY paid out (a cycle
// counts only when the server says PAID_OUT; nothing is guessed from dates),
// the pool sits beside it as the one big figure, and the members stand in a
// row of overlapping squircle faces. Unknown values read as a dash. Full
// animates the ring; Lite and Still draw it finished ([AzMotion]).
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:azaman/models/susu_model.dart';
import 'package:azaman/screens/activity/activity_widgets.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/money/native_amount_display.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// Cycles whose payout the server has confirmed.
int susuPaidCycles(List<SusuCycleView> cycles) =>
    cycles.where((c) => c.status == SusuCycleStatus.paidOut).length;

class SusuCircleHero extends StatelessWidget {
  const SusuCircleHero({
    super.key,
    required this.susu,
    required this.members,
    required this.cycles,
    required this.tone,
    this.meUserId,
  });

  final SusuDetail susu;
  final List<SusuMemberView> members;
  final List<SusuCycleView> cycles;
  final AzTwoTone tone;
  final Object? meUserId;

  String get _statusWord => switch (susu.status) {
    SusuStatus.configuring => 'Pending',
    SusuStatus.active => 'Active',
    SusuStatus.completed => 'Completed',
    SusuStatus.cancelled => 'Cancelled',
    SusuStatus.frozenDispute => 'Frozen',
    SusuStatus.unknown => '—',
  };

  @override
  Widget build(BuildContext context) {
    final c = tone.upper;
    final total = susu.totalCycles;
    final known = total > 0;
    final paid = known ? susuPaidCycles(cycles).clamp(0, total) : 0;
    final fraction = known ? paid / total : 0.0;
    final pool = susu.contributionUsdc * total;
    final shown = members
        .where((m) => m.status != SusuMemberStatus.removed)
        .toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                width: 132,
                height: 132,
                child: Semantics(
                  excludeSemantics: true,
                  label: known
                      ? '$paid of $total cycles paid out'
                      : 'Cycles unknown',
                  child: TweenAnimationBuilder<double>(
                    key: const ValueKey('susu-ring'),
                    tween: Tween(begin: 0, end: fraction),
                    duration: AzMotion.duration(
                      context,
                      const Duration(milliseconds: 900),
                    ),
                    curve: Curves.easeOutCubic,
                    builder: (context, t, _) => CustomPaint(
                      painter: _RingPainter(
                        fraction: t,
                        track: tone.chipFill,
                        ink: c.textPrimary,
                      ),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              known ? '$paid' : '—',
                              style: AzText.money(
                                c.textPrimary,
                                size: 38,
                                weight: FontWeight.w600,
                                tracking: -0.8,
                                height: 1.05,
                              ),
                            ),
                            Text(
                              known ? 'of $total paid' : 'cycles',
                              style: TextStyle(
                                color: c.textSecondary,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: ShapeDecoration(
                        color: tone.chipFill,
                        shape: activitySquircle(28),
                      ),
                      child: Text(
                        '$_statusWord · ${susu.frequency.label}',
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Pool',
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (known)
                      NativeAmountDisplay(
                        key: const ValueKey('susu-pool-amount'),
                        amountUsdc: pool,
                        primaryStyle: AzText.money(
                          c.textPrimary,
                          size: 26,
                          weight: FontWeight.w600,
                          tracking: -0.5,
                          height: 1.15,
                        ),
                      )
                    else
                      Text(
                        '—',
                        key: const ValueKey('susu-pool-amount'),
                        style: AzText.money(
                          c.textPrimary,
                          size: 26,
                          weight: FontWeight.w600,
                          tracking: -0.5,
                          height: 1.15,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            known
                ? '$total cycles · ${susu.contributionUsdc.toStringAsFixed(2)} USDC each'
                : 'Cycles not set yet',
            style: TextStyle(
              color: c.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 12),
          _FaceRow(members: shown, tone: tone, meUserId: meUserId),
        ],
      ),
    );
  }
}

/// A squircle face with a ring in the tone's own colour, so overlapping faces
/// read as separate.
ShapeBorder _ringedSquircle(Color ring) => ContinuousRectangleBorder(
  borderRadius: BorderRadius.circular(_FaceRow._size * 0.62),
  side: BorderSide(color: ring, width: 3),
);

class _FaceRow extends StatelessWidget {
  const _FaceRow({
    required this.members,
    required this.tone,
    required this.meUserId,
  });

  final List<SusuMemberView> members;
  final AzTwoTone tone;
  final Object? meUserId;

  static const double _size = 40;
  static const double _step = 28;
  static const int _max = 7;

  @override
  Widget build(BuildContext context) {
    final c = tone.upper;
    if (members.isEmpty) {
      return Text(
        'Members appear once the circle is active.',
        style: TextStyle(color: c.textSecondary, fontSize: 13),
      );
    }
    final faces = members.take(_max).toList();
    final extra = members.length - faces.length;
    final width = _step * (faces.length - 1) + _size + (extra > 0 ? _step : 0);
    return Semantics(
      label: '${members.length} members',
      child: SizedBox(
        key: const ValueKey('susu-faces'),
        height: _size,
        width: width + 56,
        child: Stack(
          children: [
            for (var i = 0; i < faces.length; i++)
              Positioned(
                left: i * _step,
                child: _Face(
                  member: faces[i],
                  tone: tone,
                  isMe:
                      meUserId != null &&
                      faces[i].userId.toString() == meUserId.toString(),
                ),
              ),
            if (extra > 0)
              Positioned(
                left: faces.length * _step,
                child: Container(
                  width: _size,
                  height: _size,
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: tone.chipFill,
                    shape: _ringedSquircle(tone.upperFill),
                  ),
                  child: Text(
                    '+$extra',
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Face extends StatelessWidget {
  const _Face({required this.member, required this.tone, required this.isMe});

  final SusuMemberView member;
  final AzTwoTone tone;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    final c = tone.upper;
    final pending =
        member.status == SusuMemberStatus.pendingVouch ||
        member.status == SusuMemberStatus.pendingContract;
    return Container(
      width: _FaceRow._size,
      height: _FaceRow._size,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: isMe ? c.textPrimary : tone.chipFill,
        shape: _ringedSquircle(tone.upperFill),
      ),
      child: Opacity(
        opacity: pending ? 0.55 : 1,
        // The member's own picture when there is one; the calm initial only
        // when there is none.
        child: ChatAvatar(
          key: const ValueKey('susu-face-avatar'),
          imageUrl: member.avatar,
          name: member.displayName.trim().isEmpty ? '?' : member.displayName,
          size: _FaceRow._size - 4,
          fallbackFill: isMe ? c.textPrimary : tone.chipFill,
          fallbackInk: isMe ? tone.upperFill : c.textPrimary,
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.fraction,
    required this.track,
    required this.ink,
  });

  final double fraction;
  final Color track;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 12.0;
    final rect = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      size.width - stroke,
      size.height - stroke,
    );
    final base = Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, math.pi * 2, false, base);
    if (fraction > 0) {
      final arc = Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * fraction, false, arc);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fraction != fraction || old.track != track || old.ink != ink;
}
