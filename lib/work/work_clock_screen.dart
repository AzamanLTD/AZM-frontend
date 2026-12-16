// =============================================================================
// WORK CLOCK SCREEN — clocking in, on shift, ending, offline, summary
//
// One full-screen page that follows the work session, so what is on screen is
// always what the server confirmed:
//
//   clock-in   Clocking in (dashed ring, "Waiting for X to confirm") ->
//              You are on shift (solid green ring, server time) or a refusal.
//   clock-out  Ending your shift -> Shift complete (hours and numbers the
//              server reported) or Clock-out not sent (waiting for the
//              network, the shift stays open, server time is what pays).
//
// Nothing here says done until the session says the server confirmed it.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/work/work_session.dart';
import 'package:azaman/work/work_ui.dart';

/// Opens the clock page. [clockOut] picks the end-of-shift wording.
Future<void> openWorkClock(BuildContext context, {bool clockOut = false}) {
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      settings: RouteSettings(
        name: clockOut ? 'work-clock-out' : 'work-clock-in',
      ),
      opaque: true,
      transitionDuration: const Duration(milliseconds: 220),
      reverseTransitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (_, __, ___) => WorkClockScreen(clockOut: clockOut),
      transitionsBuilder: (context, anim, _, child) {
        final reduce = MediaQuery.disableAnimationsOf(context);
        if (reduce) return child;
        return FadeTransition(opacity: anim, child: child);
      },
    ),
  );
}

class WorkClockScreen extends ConsumerWidget {
  const WorkClockScreen({super.key, required this.clockOut});

  final bool clockOut;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(workSessionProvider);
    final w = s.workplace;
    final tone = WorkTone.of(w);
    final colors = ref.watch(themeProvider).colors;
    final name = w?.businessName ?? 'your workplace';
    final role = w == null ? '' : '$name · ${w.roleLabel}';

    late final String title;
    late final String sub;
    late final Widget upper;
    late final List<Widget> lower;
    var done = false;

    if (!clockOut) {
      switch (s.phase) {
        case WorkPhase.clockingIn:
          title = 'Clocking in...';
          sub = s.waitingForNetwork
              ? 'No signal. Trying again until $name confirms'
              : 'Waiting for $name to confirm';
          upper = WorkStamp(
            confirmed: false,
            time: workClock(s.sentAt ?? DateTime.now()),
            caption: 'SENT',
          );
          lower = [
            WorkNote(
              kind: WorkNoteKind.pending,
              icon: HugeIconsStroke.clock01,
              text: s.waitingForNetwork
                  ? 'Sent ${workClock(s.sentAt ?? DateTime.now())}. The network is down, so nothing reached $name. You are not clocked in.'
                  : 'Sent ${workClock(s.sentAt ?? DateTime.now())}. Not confirmed yet, so you are not clocked in.',
            ),
            const SizedBox(height: 14),
            _Card(
              colors: colors,
              children: [
                Text(
                  'Until the server confirms',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Nothing changes on this phone and your hours are not counted. If the network is down this waits and tells you so.',
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 13,
                    height: 1.35,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            WorkButton(
              key: const ValueKey('work-clock-cancel'),
              label: 'Cancel clock-in',
              kind: WorkButtonKind.quiet,
              onTap: () {
                ref.read(workSessionProvider.notifier).cancelClockIn();
                Navigator.of(context).pop();
              },
            ),
          ];
        case WorkPhase.clockInRefused:
          title = 'Not clocked in';
          sub = role;
          upper = _BigIcon(
            icon: HugeIconsStroke.alert02,
            color: const Color(0xFFE8A33D),
          );
          lower = [
            WorkNote(
              kind: WorkNoteKind.warning,
              icon: HugeIconsStroke.alert02,
              text: s.message ?? 'The server did not clock you in.',
            ),
            const SizedBox(height: 14),
            WorkButton(
              key: const ValueKey('work-clock-retry'),
              label: 'Try again',
              tone: tone,
              onTap: () {
                final wp = s.workplace;
                ref.read(workSessionProvider.notifier).dismiss();
                if (wp != null) {
                  ref.read(workSessionProvider.notifier).clockIn(wp);
                }
              },
            ),
            const SizedBox(height: 10),
            WorkButton(
              label: 'Back',
              kind: WorkButtonKind.quiet,
              onTap: () {
                ref.read(workSessionProvider.notifier).dismiss();
                Navigator.of(context).pop();
              },
            ),
          ];
        default:
          // Confirmed (or a read-back of an existing shift).
          title = 'You are on shift';
          sub = role;
          final at = s.confirmedAt;
          upper = WorkStamp(
            confirmed: true,
            time: at == null ? '--:--' : workClock(at),
            caption: 'CLOCKED IN',
          );
          lower = [
            WorkNote(
              kind: WorkNoteKind.confirmed,
              icon: HugeIconsStroke.checkmarkCircle02,
              text: at == null
                  ? 'Confirmed by $name'
                  : 'Confirmed by $name at ${workClockSeconds(at)}',
            ),
            const SizedBox(height: 12),
            _Card(
              colors: colors,
              children: [
                _Line(
                  colors: colors,
                  icon: HugeIconsStroke.sun01,
                  text: 'Work look on, calmer surfaces',
                ),
                _Line(
                  colors: colors,
                  icon: HugeIconsStroke.callIncoming04,
                  text: 'Calls still ring',
                ),
                _Line(
                  colors: colors,
                  icon: HugeIconsStroke.clock01,
                  text: 'Hours count from the server time',
                  last: true,
                ),
              ],
            ),
            const SizedBox(height: 12),
            _Card(
              colors: colors,
              children: [
                Row(
                  children: [
                    WorkBadge(
                      vertical: w?.vertical ?? '',
                      size: 44,
                      fill: tone.upper,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Work avatar',
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                          Text(
                            'Your uniform avatar comes with the character update. Until then your own picture shows.',
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 12,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 14),
            WorkButton(
              key: const ValueKey('work-clock-go-today'),
              label: 'Go to Today',
              tone: tone,
              onTap: () => Navigator.of(context).pop(),
            ),
          ];
      }
    } else {
      switch (s.phase) {
        case WorkPhase.clockOutSending:
          title = 'Ending your shift...';
          sub = 'Waiting for $name to confirm';
          upper = WorkStamp(
            confirmed: false,
            time: workClock(s.sentAt ?? DateTime.now()),
            caption: 'SENT',
          );
          lower = [
            WorkNote(
              kind: WorkNoteKind.pending,
              icon: HugeIconsStroke.clock01,
              text:
                  'Sent ${workClock(s.sentAt ?? DateTime.now())}. Your shift stays open until $name confirms.',
            ),
          ];
        case WorkPhase.clockOutQueued:
          title = 'Clock-out not sent';
          sub = 'Your shift stays open until the server confirms';
          upper = _BigIcon(
            icon: HugeIconsStroke.wifiOff01,
            color: const Color(0xFFB9C6DD),
          );
          lower = [
            WorkNote(
              kind: WorkNoteKind.info,
              icon: HugeIconsStroke.wifiOff01,
              text:
                  'Waiting for network, not sent. Queued ${workClock(s.queuedAt ?? DateTime.now())}.',
            ),
            const SizedBox(height: 12),
            _Card(
              colors: colors,
              children: [
                Text(
                  'What happens next',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'The app sends the clock-out as soon as the signal returns. Hours and pay use the server time, never this phone\'s clock, so nothing is lost and nothing is counted twice.',
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 13,
                    height: 1.35,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _Card(
              colors: colors,
              children: [
                _KeyValue(colors: colors, k: 'Queued tasks', v: '1'),
                Divider(height: 18, color: colors.divider),
                _KeyValue(
                  colors: colors,
                  k: 'Last confirmed by server',
                  v: s.lastConfirmed == null
                      ? '—'
                      : workClock(s.lastConfirmed!),
                ),
              ],
            ),
            const SizedBox(height: 14),
            WorkButton(
              key: const ValueKey('work-clock-retry-now'),
              label: 'Retry now',
              tone: tone,
              onTap: () => ref.read(workSessionProvider.notifier).endShift(),
            ),
            const SizedBox(height: 10),
            WorkButton(
              label: 'Back to work',
              kind: WorkButtonKind.quiet,
              onTap: () => Navigator.of(context).pop(),
            ),
          ];
        case WorkPhase.ended:
          done = true;
          final sum = s.summary;
          title = 'Shift complete';
          sub = role;
          upper = _SummaryUpper(summary: sum);
          lower = [
            WorkNote(
              kind: WorkNoteKind.confirmed,
              icon: HugeIconsStroke.checkmarkCircle02,
              text: s.lastConfirmed == null
                  ? 'Clock-out confirmed by $name'
                  : 'Clock-out confirmed ${workClockSeconds(s.lastConfirmed!)} by $name',
            ),
            const SizedBox(height: 12),
            if (sum != null && sum.rows.isNotEmpty)
              _Card(
                colors: colors,
                children: [
                  for (var i = 0; i < sum.rows.length; i++) ...[
                    _KeyValue(
                      colors: colors,
                      k: sum.rows[i].$1,
                      v: sum.rows[i].$2 ?? '—',
                    ),
                    if (i < sum.rows.length - 1)
                      Divider(height: 18, color: colors.divider),
                  ],
                ],
              ),
            if (sum != null && sum.rows.any((r) => r.$2 == null)) ...[
              const SizedBox(height: 8),
              Text(
                'A dash means the server has not reported that figure yet. It is never shown as zero while unknown.',
                style: TextStyle(color: colors.textTertiary, fontSize: 12),
              ),
            ],
            const SizedBox(height: 16),
            WorkButton(
              key: const ValueKey('work-summary-done'),
              label: 'Back to my Azaman',
              tone: tone,
              onTap: () {
                ref.read(workSessionProvider.notifier).dismiss();
                // Work mode closes itself behind this page.
                Navigator.of(context).pop();
              },
            ),
          ];
        default:
          // The server refused the clock-out, or it is back to on shift.
          title = 'Shift not ended';
          sub = role;
          upper = _BigIcon(
            icon: HugeIconsStroke.alert02,
            color: const Color(0xFFE8A33D),
          );
          lower = [
            WorkNote(
              kind: WorkNoteKind.warning,
              icon: HugeIconsStroke.alert02,
              text: s.message ?? 'The server did not end your shift.',
            ),
            const SizedBox(height: 14),
            WorkButton(
              label: 'Back to work',
              tone: tone,
              onTap: () => Navigator.of(context).pop(),
            ),
          ];
      }
    }

    return PopScope(
      canPop: !done && s.phase != WorkPhase.clockingIn,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (s.phase == WorkPhase.clockingIn) {
          ref.read(workSessionProvider.notifier).cancelClockIn();
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: tone.upper,
        body: Column(
          children: [
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 26),
                child: Column(
                  children: [
                    Text(
                      title,
                      key: const ValueKey('work-clock-title'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: tone.onUpper,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      sub,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: tone.onUpperMuted, fontSize: 13),
                    ),
                    const SizedBox(height: 24),
                    upper,
                  ],
                ),
              ),
            ),
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: colors.background,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(30),
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: lower,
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

class _SummaryUpper extends StatelessWidget {
  const _SummaryUpper({required this.summary});
  final WorkShiftSummary? summary;

  @override
  Widget build(BuildContext context) {
    final worked = summary?.worked;
    final a = summary?.clockedInAt;
    final b = summary?.clockedOutAt;
    return Column(
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: ShapeDecoration(
            color: const Color(0xFF1E9E5A),
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(40),
            ),
          ),
          child: const Icon(
            HugeIconsStroke.tick02,
            color: Colors.white,
            size: 32,
          ),
        ),
        const SizedBox(height: 14),
        Text(
          worked == null ? '—' : workHoursMinutes(worked),
          key: const ValueKey('work-summary-hours'),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 38,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          (a == null || b == null)
              ? 'Times not reported yet'
              : '${workClock(a)} to ${workClock(b)}',
          style: const TextStyle(color: Color(0xFFB9C6DD), fontSize: 13),
        ),
      ],
    );
  }
}

class _BigIcon extends StatelessWidget {
  const _BigIcon({required this.icon, required this.color});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 96,
    height: 96,
    decoration: ShapeDecoration(
      color: Colors.white.withValues(alpha: 0.08),
      shape: ContinuousRectangleBorder(borderRadius: BorderRadius.circular(60)),
    ),
    child: Icon(icon, size: 44, color: color),
  );
}

class _Card extends StatelessWidget {
  const _Card({required this.colors, required this.children});
  final AzamanColors colors;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: colors.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: colors.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line({
    required this.colors,
    required this.icon,
    required this.text,
    this.last = false,
  });
  final AzamanColors colors;
  final IconData icon;
  final String text;
  final bool last;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: last ? 0 : 14),
    child: Row(
      children: [
        Icon(icon, size: 20, color: colors.textSecondary),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: TextStyle(color: colors.textPrimary, fontSize: 14),
          ),
        ),
      ],
    ),
  );
}

class _KeyValue extends StatelessWidget {
  const _KeyValue({required this.colors, required this.k, required this.v});
  final AzamanColors colors;
  final String k;
  final String v;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(k, style: TextStyle(color: colors.textPrimary, fontSize: 14)),
      Text(
        v,
        style: TextStyle(
          color: v == '—' ? colors.textTertiary : colors.textPrimary,
          fontSize: 14,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );
}
