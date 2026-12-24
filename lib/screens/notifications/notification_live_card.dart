/// "Happening now": a card for each thing in progress, changed in place as
/// the server says it moved on.
///
/// A store order draws a road with the steps the store really goes through
/// and the rider's scooter (or a bag, for a pickup) at the step it is on. The
/// scooter moves only when the step does: the app does not know how far down
/// the road the rider is, so it never pretends to. The arrival time shows only
/// when the store gave one.
library;

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/screens/activity/activity_widgets.dart'
    show activitySquircle;
import 'package:azaman/screens/notifications/notification_feed.dart';
import 'package:azaman/screens/notifications/notification_picture.dart';
import 'package:azaman/screens/orders/order_progress.dart' show etaCountdown;
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/visual/az_vehicle_image.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class NotificationLiveCard extends StatelessWidget {
  const NotificationLiveCard({
    super.key,
    required this.item,
    required this.tone,
    required this.now,
    required this.onTap,
  });

  final LiveItem item;
  final AzTwoTone tone;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = tone.lower.textPrimary;
    final soft = tone.lowerSecondaryInk;
    final dark = tone.lower.isDark;
    final arrives = item.arrivesAt;
    // A time that has passed says nothing about where the rider is.
    final eta = arrives != null && arrives.isAfter(now)
        ? etaCountdown(arrives, now: now)
        : null;
    final step = item.step;
    final road = step != null && item.steps.isNotEmpty;

    final (IconData icon, Color color) = switch (item.kind) {
      LiveKind.order => (
        HugeIconsStroke.shoppingBag01,
        const Color(0xFF0369A1),
      ),
      LiveKind.trip => (HugeIconsStroke.bus01, const Color(0xFF0F766E)),
      LiveKind.table => (HugeIconsStroke.restaurant01, const Color(0xFFB45309)),
    };
    final trip = item.kind == LiveKind.trip;

    final spoken = [
      item.title,
      item.status,
      if (eta != null) '$eta away',
      if (road) 'Step ${step + 1} of ${item.steps.length}, ${item.steps[step]}',
    ].join('. ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Semantics(
        button: true,
        label: spoken,
        excludeSemantics: true,
        child: ScaleTap(
          onTap: onTap,
          scaleDown: 0.985,
          child: Container(
            padding: EdgeInsets.fromLTRB(14, 14, 16, road ? 14 : 12),
            decoration: ShapeDecoration(
              color: tone.lowerCard,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(48),
              ),
              shadows: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? 0.28 : 0.10),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    NotificationPicture(
                      icon: icon,
                      color: color,
                      ground: tone.lowerCard,
                      dark: dark,
                      photoUrl: item.photoUrl,
                      name: trip || item.photoUrl != null ? null : item.title,
                      child: trip
                          ? Padding(
                              padding: const EdgeInsets.all(5),
                              child: AzVehicleImage.generic(
                                type: item.vehicleType,
                                make: item.vehicleMake,
                                model: item.vehicleModel,
                                placeholderColor: ink,
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: ink,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                              decoration: TextDecoration.none,
                            ),
                          ),
                          const SizedBox(height: 2),
                          AnimatedSwitcher(
                            duration: AzMotion.informational(
                              context,
                              const Duration(milliseconds: 260),
                            ),
                            layoutBuilder: (current, before) => Stack(
                              alignment: Alignment.centerLeft,
                              children: [...before, ?current],
                            ),
                            child: Text(
                              item.status,
                              key: ValueKey(item.status),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: soft,
                                fontSize: 13.8,
                                height: 1.3,
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (eta != null) ...[
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            eta,
                            style: TextStyle(
                              color: ink,
                              fontSize: 19,
                              height: 1.1,
                              fontWeight: FontWeight.w800,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                              decoration: TextDecoration.none,
                            ),
                          ),
                          Text(
                            'away',
                            style: TextStyle(
                              color: soft,
                              fontSize: 12,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ],
                      ),
                    ] else if (!road) ...[
                      const SizedBox(width: 8),
                      Icon(HugeIconsStroke.arrowRight01, size: 20, color: soft),
                    ],
                  ],
                ),
                if (road) ...[
                  const SizedBox(height: 14),
                  _Road(
                    step: step,
                    steps: item.steps,
                    ink: ink,
                    soft: soft,
                    track: tone.lowerTrack,
                    ground: tone.lowerCard,
                    icon: item.delivery
                        ? HugeIconsSolid.scooter01
                        : HugeIconsSolid.shoppingBag01,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The road and the names of the steps under it.
class _Road extends StatelessWidget {
  const _Road({
    required this.step,
    required this.steps,
    required this.ink,
    required this.soft,
    required this.track,
    required this.ground,
    required this.icon,
  });

  final int step;
  final List<String> steps;
  final Color ink;
  final Color soft;
  final Color track;
  final Color ground;
  final IconData icon;

  static const double _rider = 34;

  @override
  Widget build(BuildContext context) {
    // Each step owns an equal stretch of road; the rider stands in the middle
    // of the one it is on, over its name.
    final at = (step + 0.5) / steps.length;
    return Column(
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween(end: at),
          duration: AzMotion.duration(
            context,
            const Duration(milliseconds: 900),
          ),
          curve: Curves.easeInOutCubic,
          builder: (context, t, _) => LayoutBuilder(
            builder: (context, box) {
              final x = box.maxWidth * t;
              return SizedBox(
                height: _rider,
                child: Stack(
                  children: [
                    Positioned(
                      left: 0,
                      right: 0,
                      top: _rider / 2 - 2.5,
                      child: Container(
                        height: 5,
                        decoration: BoxDecoration(
                          color: track,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      width: x,
                      top: _rider / 2 - 2.5,
                      child: Container(
                        height: 5,
                        decoration: BoxDecoration(
                          color: ink,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                    Positioned(
                      left: x - _rider / 2,
                      child: Container(
                        key: const ValueKey('notification-live-rider'),
                        width: _rider,
                        height: _rider,
                        alignment: Alignment.center,
                        decoration: ShapeDecoration(
                          color: ink,
                          shape: activitySquircle(_rider),
                        ),
                        child: Icon(icon, size: 18, color: ground),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final (i, s) in steps.indexed)
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Text(
                      s,
                      style: TextStyle(
                        color: i <= step ? ink : soft,
                        fontSize: 12,
                        fontWeight: i == step
                            ? FontWeight.w700
                            : FontWeight.w500,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
