/// The parts of the Notification Center that are not rows: the day headings,
/// the loading stand-in, the empty and error messages, and the "couldn't
/// refresh" banner. Shared by the Home panel and the full screen so both
/// tell the same truth in the same words.
///
/// Honesty rules: an empty list says "nothing here" only when the server
/// answered; while it is still answering the list shows a stand-in, and when
/// it could not answer the list says so and offers a retry. The stand-in
/// pulses only when motion is allowed; under Still it is flat.
library;

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/theme/az_motion.dart';

/// Today, Yesterday, This week or Earlier.
String notificationDayLabel(DateTime dt, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final date = DateTime(dt.year, dt.month, dt.day);
  final days = today.difference(date).inDays;
  if (days <= 0) return 'Today';
  if (days == 1) return 'Yesterday';
  if (days < 7) return 'This week';
  return 'Earlier';
}

/// The order the day headings come in.
const List<String> notificationDayOrder = [
  'Today',
  'Yesterday',
  'This week',
  'Earlier',
];

/// A heading for one day's rows.
class NotificationDayHeading extends StatelessWidget {
  const NotificationDayHeading({
    super.key,
    required this.label,
    required this.color,
  });

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
      child: Semantics(
        header: true,
        child: Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 13,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.2,
            decoration: TextDecoration.none,
          ),
        ),
      ),
    );
  }
}

/// Grey rows shaped like notification rows, shown while the first fetch is
/// in flight. Under reduced motion they stay flat.
class NotificationSkeleton extends StatefulWidget {
  const NotificationSkeleton({super.key, required this.color, this.rows = 4});

  final Color color;
  final int rows;

  @override
  State<NotificationSkeleton> createState() => _NotificationSkeletonState();
}

class _NotificationSkeletonState extends State<NotificationSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final travel = AzMotion.of(context).travel;
    if (travel && !_started) {
      _started = true;
      _pulse.repeat(reverse: true);
    } else if (!travel && _started) {
      _started = false;
      _pulse.stop();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget bone(double w, double h, {double r = 6}) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: widget.color,
        borderRadius: BorderRadius.circular(r),
      ),
    );
    return Semantics(
      label: 'Loading notifications',
      liveRegion: true,
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (context, child) =>
              Opacity(opacity: 1 - 0.45 * _pulse.value, child: child),
          child: Column(
            key: const ValueKey('notification-skeleton'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < widget.rows; i++)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: ShapeDecoration(
                          color: widget.color,
                          shape: ContinuousRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            bone(150, 14),
                            const SizedBox(height: 9),
                            bone(double.infinity, 11),
                            const SizedBox(height: 6),
                            bone(110, 11),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A centred message with a tonal squircle icon, used for "nothing here" and
/// "couldn't load", with an optional 48dp retry button.
class NotificationMessage extends StatelessWidget {
  const NotificationMessage({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    required this.ink,
    required this.inkSecondary,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String body;
  final Color ink;
  final Color inkSecondary;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 36, 32, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: ink.withValues(alpha: 0.10),
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
            ),
            child: Icon(icon, size: 28, color: ink),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: ink,
              fontSize: 17,
              fontWeight: FontWeight.w700,
              decoration: TextDecoration.none,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            body,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: inkSecondary,
              fontSize: 14,
              height: 1.4,
              decoration: TextDecoration.none,
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 16),
            Semantics(
              button: true,
              label: actionLabel,
              excludeSemantics: true,
              child: GestureDetector(
                key: const ValueKey('notification-retry'),
                behavior: HitTestBehavior.opaque,
                onTap: onAction,
                child: Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: ink.withValues(alpha: 0.10),
                    shape: ContinuousRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  child: Text(
                    actionLabel!,
                    style: TextStyle(
                      color: ink,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// "Couldn't refresh" above a list that is still showing what it had.
class NotificationStaleBanner extends StatelessWidget {
  const NotificationStaleBanner({
    super.key,
    required this.ink,
    required this.inkSecondary,
    required this.onRetry,
  });

  final Color ink;
  final Color inkSecondary;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
      child: Container(
        key: const ValueKey('notification-stale-banner'),
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.only(left: 14),
        decoration: ShapeDecoration(
          color: ink.withValues(alpha: 0.08),
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
        child: Row(
          children: [
            Icon(HugeIconsStroke.wifiDisconnected01, size: 18, color: ink),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                "Couldn't refresh. Showing what we had.",
                style: TextStyle(
                  color: inkSecondary,
                  fontSize: 13,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
            Semantics(
              button: true,
              label: 'Try again',
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onRetry,
                child: Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  alignment: Alignment.center,
                  child: Text(
                    'Try again',
                    style: TextStyle(
                      color: ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      decoration: TextDecoration.none,
                    ),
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
