// =============================================================================
// WORK TABS — Today, the role's Work tab, Team, Me, and My Business
//
// Every figure that the server does not send reads "—". Nothing is zero
// because it is unknown, and nothing shows done before the server confirms.
// Money is cedi only (GH₵); staff never see USDC.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:azaman/config.dart';
import 'package:azaman/services/hotel_staff_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/employee_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/screens/worker/portal_companion_screen.dart';
import 'package:azaman/screens/worker/worker_hub_screen.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/work/eat/work_eat_tab.dart';
import 'package:azaman/work/eat/service_scene.dart';
import 'package:azaman/work/eat/kitchen_data.dart';
import 'package:azaman/screens/worker/floor/floor_controller.dart';
import 'package:azaman/work/shop/work_shop_tab.dart';
import 'package:azaman/work/fuel/work_fuel_tab.dart';
import 'package:azaman/work/ride/work_ride_tab.dart';
import 'package:azaman/work/ride/ride_live_section.dart'
    show rideStationProvider;
import 'package:azaman/work/stay/work_stay_tab.dart';
import 'package:azaman/work/work_session.dart';
import 'package:azaman/work/work_ui.dart';

// ── Today: the upper-tone hero ───────────────────────────────────────────────

/// The shift card in the upper tone: hours, progress and the vertical's three
/// numbers while on shift; the next shift when off.
class WorkTodayHero extends ConsumerWidget {
  const WorkTodayHero({super.key, required this.workplace, required this.tone});

  final Workplace workplace;
  final WorkTone tone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(workSessionProvider);
    final dash = ref.watch(workerDashboardProvider).valueOrNull;
    final today = ref.watch(workTodayProvider).valueOrNull ?? WorkToday.none;
    final current = dash?.currentShift;
    final schedule = ref.watch(workScheduleProvider);
    final planned = schedule.valueOrNull?.startableAt(
      workplace.id,
      DateTime.now(),
    );
    final start =
        current?.startTime ?? workplace.todayShift?.start ?? planned?.startTime;
    final end =
        current?.endTime ?? workplace.todayShift?.end ?? planned?.endTime;

    if (!session.isOnShift) {
      final next = start != null
          ? 'Today ${workClock(start)} to ${workClock(end!)}'
          : (dash?.nextShift == null
                ? (schedule.valueOrNull?.known == true
                      ? 'No shift scheduled today'
                      : 'Today\'s shift: —')
                : 'Next: ${_dayLabel(dash!.nextShift!.startTime)} '
                      '${workClock(dash.nextShift!.startTime)} to ${workClock(dash.nextShift!.endTime)}');
      if (const {'eat', 'stay'}.contains(workplace.vertical.toLowerCase())) {
        return WorkHeaderArt(
          title: 'Today',
          caption: start == null
              ? next
              : MaterialLocalizations.of(
                  context,
                ).formatMediumDate(start.toLocal()),
          hotel: workplace.vertical.toLowerCase() == 'stay',
          asset: workplace.vertical.toLowerCase() == 'stay'
              ? 'facade'
              : 'dish_breakfast',
        );
      }
      return _HeroCard(
        tone: tone,
        child: Row(
          children: [
            Icon(
              HugeIconsStroke.calendar03,
              color: tone.onUpperMuted,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                next,
                style: TextStyle(
                  color: tone.onUpper,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (const {'eat', 'stay'}.contains(workplace.vertical.toLowerCase())) {
      return WorkHeaderArt(
        title: 'On shift',
        caption: start == null || end == null
            ? 'Unscheduled shift'
            : '${workClock(start)} to ${workClock(end)}',
        hotel: workplace.vertical.toLowerCase() == 'stay',
        asset: workplace.vertical.toLowerCase() == 'stay'
            ? 'facade'
            : 'dish_breakfast',
        compact: true,
      );
    }
    return _HeroCard(
      tone: tone,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  start == null || end == null
                      ? 'Unscheduled shift'
                      : 'Shift ${workClock(start)} to ${workClock(end)}'
                            '${current?.breakMinutes != null ? ' · ${current!.breakMinutes} min break' : ''}',
                  style: TextStyle(color: tone.onUpperMuted, fontSize: 12),
                ),
              ),
              Text(
                session.confirmedAt == null
                    ? 'In at —'
                    : 'In at ${workClock(session.confirmedAt!)}',
                style: TextStyle(
                  color: tone.onUpper,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          WorkTicker(
            builder: (_, now) {
              final from = session.confirmedAt;
              double? p;
              if (from != null && start != null && end != null) {
                final total = end.difference(start).inSeconds;
                if (total > 0) {
                  p = (now.difference(from).inSeconds / total).clamp(0.0, 1.0);
                }
              }
              return ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  key: const ValueKey('work-shift-progress'),
                  value: p ?? 0,
                  minHeight: 6,
                  backgroundColor: Colors.white.withValues(alpha: 0.14),
                  valueColor: const AlwaysStoppedAnimation(Colors.white),
                ),
              );
            },
          ),
          if (today.metrics.isNotEmpty) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                for (final m in today.metrics.take(3))
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          m.$2 ?? '—',
                          style: TextStyle(
                            color: m.$2 == null
                                ? tone.onUpperMuted
                                : tone.onUpper,
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        Text(
                          m.$1,
                          style: TextStyle(
                            color: tone.onUpperMuted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.tone, required this.child});
  final WorkTone tone;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tone.upperSoft,
        borderRadius: BorderRadius.circular(20),
      ),
      child: child,
    ),
  );
}

// ── Shared lower-tone parts ──────────────────────────────────────────────────

class _Page extends StatelessWidget {
  const _Page({
    required this.bottomInset,
    required this.children,
    this.onRefresh,
  });
  final double bottomInset;
  final List<Widget> children;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final list = ListView(
      physics: onRefresh == null ? null : const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, 20, 16, bottomInset),
      children: children,
    );
    if (onRefresh == null) return list;
    return RefreshIndicator(onRefresh: onRefresh!, child: list);
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, {required this.colors});
  final String title;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
    child: Text(
      title.toUpperCase(),
      style: TextStyle(
        color: colors.textTertiary,
        fontSize: 11.5,
        letterSpacing: 1.2,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _RowTile extends StatelessWidget {
  const _RowTile({
    required this.colors,
    required this.tone,
    required this.icon,
    required this.title,
    this.body,
    required this.onTap,
    this.tileKey,
  });

  final AzamanColors colors;
  final WorkTone tone;
  final IconData icon;
  final String title;
  final String? body;
  final VoidCallback onTap;
  final Key? tileKey;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: colors.border),
        ),
        child: InkWell(
          key: tileKey,
          borderRadius: BorderRadius.circular(18),
          onTap: () {
            AzamanHaptics.toggle();
            onTap();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: ShapeDecoration(
                      color: tone.seed.withValues(alpha: 0.12),
                      shape: ContinuousRectangleBorder(
                        borderRadius: BorderRadius.circular(26),
                      ),
                    ),
                    child: Icon(icon, size: 20, color: tone.seed),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (body != null)
                          Text(
                            body!,
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 12.5,
                              height: 1.25,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Icon(
                    HugeIconsStroke.arrowRight01,
                    size: 18,
                    color: colors.textTertiary,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _dayLabel(DateTime t) {
  final now = DateTime.now();
  final d = DateTime(t.year, t.month, t.day);
  final today = DateTime(now.year, now.month, now.day);
  final diff = d.difference(today).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Tomorrow';
  const days = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  return days[t.weekday - 1];
}

String _initials(String? name) {
  final n = (name ?? '').trim();
  if (n.isEmpty) return '?';
  final parts = n.split(RegExp(r'\s+'));
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return (parts.first[0] + parts.last[0]).toUpperCase();
}

Future<void> _refresh(WidgetRef ref) async {
  ref.invalidate(workerDashboardProvider);
  ref.invalidate(myShiftsProvider);
  ref.invalidate(workScheduleProvider);
  ref.invalidate(workTodayProvider);
  ref.invalidate(myWorkplacesProvider);
}

// ── Today ────────────────────────────────────────────────────────────────────

class WorkTodayTab extends ConsumerWidget {
  const WorkTodayTab({
    super.key,
    required this.workplace,
    required this.tone,
    required this.bottomInset,
    required this.onStartShift,
    required this.onEndShift,
  });

  final Workplace workplace;
  final WorkTone tone;
  final double bottomInset;
  final VoidCallback onStartShift;
  final VoidCallback onEndShift;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final session = ref.watch(workSessionProvider);
    final today = ref.watch(workTodayProvider).valueOrNull ?? WorkToday.none;
    final shifts = ref.watch(myShiftsProvider).valueOrNull ?? const <Shift>[];
    final schedule = ref.watch(workScheduleProvider);
    final otherJobs = {
      for (final w
          in ref.watch(myWorkplacesProvider).valueOrNull ?? const <Workplace>[])
        if (w.id != workplace.id) w.id,
    };
    final now = DateTime.now();
    final upcoming =
        shifts
            .where(
              (s) =>
                  // The server lists every job's shifts together.
                  !otherJobs.contains(s.businessProfileId) &&
                  s.status == ShiftStatus.scheduled &&
                  s.startTime.isAfter(now),
            )
            .toList()
          ..sort((a, b) => a.startTime.compareTo(b.startTime));

    return _Page(
      bottomInset: bottomInset,
      onRefresh: () => _refresh(ref),
      children: [
        if (!session.isOnShift)
          _offShift(colors, schedule)
        else
          _onShift(colors, session),
        if (session.isOnShift &&
            workplace.vertical.toLowerCase() == 'eat' &&
            today.metrics.isNotEmpty) ...[
          const SizedBox(height: 12),
          _Plain(
            colors: colors,
            child: Row(
              children: [
                for (final m in today.metrics.take(3))
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          m.$2 ?? '\u2014',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w800,
                            fontSize: 19,
                          ),
                        ),
                        Text(
                          m.$1,
                          style: TextStyle(color: colors.textSecondary),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (today.announcement != null) ...[
          _Section('Manager announcement', colors: colors),
          _Announcement(a: today.announcement!, colors: colors, tone: tone),
        ],
        if (today.target != null) ...[
          _Section('My target', colors: colors),
          _Target(t: today.target!, colors: colors, tone: tone),
        ],
        _Section('My schedule', colors: colors),
        if (upcoming.isEmpty)
          _Plain(
            colors: colors,
            child: Text(
              schedule.isLoading
                  ? 'Reading your schedule...'
                  : (schedule.valueOrNull?.known == true
                        ? 'Nothing scheduled yet.'
                        : 'Your schedule could not be read. Pull down to try again.'),
              style: TextStyle(color: colors.textSecondary, fontSize: 14),
            ),
          )
        else
          _Plain(
            colors: colors,
            child: Column(
              children: [
                for (var i = 0; i < upcoming.take(3).length; i++) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _dayLabel(upcoming[i].startTime),
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 14,
                        ),
                      ),
                      Text(
                        '${workClock(upcoming[i].startTime)} to ${workClock(upcoming[i].endTime)}',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  if (i < upcoming.take(3).length - 1)
                    Divider(height: 20, color: colors.divider),
                ],
              ],
            ),
          ),
        if (session.isOnShift) ...[
          const SizedBox(height: 16),
          WorkButton(
            key: const ValueKey('work-end-shift'),
            label: 'End shift',
            kind: WorkButtonKind.dangerOutline,
            icon: HugeIconsStroke.shutDown,
            onTap: onEndShift,
          ),
        ],
      ],
    );
  }

  Widget _offShift(AzamanColors colors, AsyncValue<WorkSchedule> schedule) {
    final planned = schedule.valueOrNull?.startableAt(
      workplace.id,
      DateTime.now(),
    );
    final start = workplace.todayShift?.start ?? planned?.startTime;
    final end = workplace.todayShift?.end ?? planned?.endTime;
    final String plan;
    if (start != null && end != null) {
      plan =
          'Your shift today is ${workClock(start)} to ${workClock(end)}. Clock in when you arrive.';
    } else if (schedule.isLoading) {
      plan = 'Reading your schedule...';
    } else if (schedule.valueOrNull?.known == true) {
      plan = 'Ask your manager to schedule a shift if you are working today.';
    } else {
      plan =
          'Your schedule could not be read, so today\'s shift is unknown. Pull down to try again.';
    }
    final noDevice = workplace.hasPresenceDevice == false;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: ShapeDecoration(
                  color: tone.seed.withValues(alpha: 0.12),
                  shape: ContinuousRectangleBorder(
                    borderRadius: BorderRadius.circular(28),
                  ),
                ),
                child: Icon(HugeIconsStroke.shutDown, color: tone.seed),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'You are off shift',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            plan,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 13.5,
              height: 1.35,
            ),
          ),
          if (noDevice) ...[
            const SizedBox(height: 8),
            Text(
              'There is no presence device at ${workplace.businessName}, so clock-in works without one.',
              style: TextStyle(color: colors.textTertiary, fontSize: 12.5),
            ),
          ],
          const SizedBox(height: 16),
          WorkButton(
            key: const ValueKey('work-start-shift'),
            label: 'Start shift',
            tone: tone,
            icon: HugeIconsStroke.clock01,
            onTap: onStartShift,
          ),
        ],
      ),
    );
  }

  Widget _onShift(AzamanColors colors, WorkSession session) {
    final at = session.confirmedAt;
    return Column(
      children: [
        WorkNote(
          kind: session.phase == WorkPhase.clockOutQueued
              ? WorkNoteKind.warning
              : WorkNoteKind.confirmed,
          icon: session.phase == WorkPhase.clockOutQueued
              ? HugeIconsStroke.wifiOff01
              : HugeIconsStroke.checkmarkCircle02,
          text: session.phase == WorkPhase.clockOutQueued
              ? 'Clock-out not sent. Waiting for network.'
              : (at == null
                    ? 'On shift, confirmed by ${workplace.businessName}'
                    : 'Confirmed by ${workplace.businessName} at ${workClockSeconds(at)}'),
        ),
        if (session.message != null) ...[
          const SizedBox(height: 10),
          WorkNote(
            kind: WorkNoteKind.warning,
            icon: HugeIconsStroke.alert02,
            text: session.message!,
          ),
        ],
      ],
    );
  }
}

class _Plain extends StatelessWidget {
  const _Plain({required this.colors, required this.child});
  final AzamanColors colors;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: colors.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: colors.border),
    ),
    child: child,
  );
}

class _Announcement extends StatelessWidget {
  const _Announcement({
    required this.a,
    required this.colors,
    required this.tone,
  });
  final WorkAnnouncement a;
  final AzamanColors colors;
  final WorkTone tone;

  @override
  Widget build(BuildContext context) => _Plain(
    colors: colors,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: ShapeDecoration(
            color: tone.seed,
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(26),
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            _initials(a.by),
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${a.by} · ${a.role}',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                a.text,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Target extends StatelessWidget {
  const _Target({required this.t, required this.colors, required this.tone});
  final WorkTarget t;
  final AzamanColors colors;
  final WorkTone tone;

  @override
  Widget build(BuildContext context) => _Plain(
    colors: colors,
    child: Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              t.label,
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
            Text(
              '${t.done} of ${t.of}',
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: t.of == 0 ? 0 : (t.done / t.of).clamp(0.0, 1.0),
            minHeight: 8,
            backgroundColor: colors.softSurface,
            valueColor: AlwaysStoppedAnimation(tone.seed),
          ),
        ),
      ],
    ),
  );
}

// ── Work tab ─────────────────────────────────────────────────────────────────

class WorkToolsTab extends ConsumerWidget {
  const WorkToolsTab({
    super.key,
    required this.workplace,
    required this.tone,
    required this.bottomInset,
  });

  final Workplace workplace;
  final WorkTone tone;
  final double bottomInset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final rights = ref.watch(staffAccessProvider);
    if (rights.isLoading || rights.hasError) {
      return _Page(
        bottomInset: bottomInset,
        children: [
          if (rights.isLoading)
            const LinearProgressIndicator(
              semanticsLabel: 'Checking work permissions',
            )
          else
            _Plain(
              colors: colors,
              child: Column(
                children: [
                  const Text(
                    'Could not check your permissions for this workplace.',
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: () => ref.invalidate(staffAccessProvider),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
        ],
      );
    }
    final access = rights.asData?.value;
    final eatTools =
        workplace.vertical.toLowerCase() == 'eat' &&
        access != null &&
        (access.canWaitTables || access.canViewKitchen);
    final shopTools =
        workplace.vertical.toLowerCase() == 'shop' &&
        access != null &&
        shopViewsFor(access).isNotEmpty;
    final fuelTools =
        workplace.vertical.toLowerCase() == 'fuel' &&
        access != null &&
        fuelViewsFor(access).isNotEmpty;
    final rideTools =
        workplace.vertical.toLowerCase() == 'ride' &&
        access != null &&
        rideViewsFor(access).isNotEmpty;
    final stayTools =
        workplace.vertical.toLowerCase() == 'stay' &&
        access != null &&
        (AppConfig.demoMode ? stayViewsFor(access) : liveStayViewsFor(access))
            .isNotEmpty;
    final hasTask =
        eatTools || shopTools || rideTools || stayTools || fuelTools;
    final inlineRooms = stayTools && access.canKeepRooms;
    final showingRooms =
        stayTools && stayStation(access, ref) == StayView.rooms;
    final hasExtras =
        access?.hasWorkShortcuts(
          hideRooms: inlineRooms,
          hideFloor: eatTools,
          hideDesk: stayTools,
        ) ??
        false;
    return _Page(
      bottomInset: bottomInset,
      onRefresh: shopTools
          ? () => refreshShopWork(context, access)
          : stayTools
          ? () async {
              final now = DateTime.now();
              final day = frontDeskDayProvider(
                DateTime(now.year, now.month, now.day),
              );
              // Refresh only the station currently mounted by this worker.
              try {
                if (showingRooms) {
                  ref.invalidate(myRoomsProvider);
                  await ref.read(myRoomsProvider.future);
                } else if (access.canRunFrontDesk) {
                  ref.invalidate(day);
                  await ref.read(day.future);
                }
              } catch (_) {
                // Each station renders its own retry state.
              }
            }
          : null,
      children: [
        if (eatTools) ...[
          WorkEatSection(access: access, tone: tone),
        ] else if (fuelTools) ...[
          WorkFuelSection(access: access, tone: tone),
        ] else if (rideTools) ...[
          WorkRideSection(access: access, tone: tone),
        ] else if (stayTools) ...[
          WorkStaySection(
            inShell: true,
            demo: AppConfig.demoMode,
            access: access,
            tone: tone,
          ),
        ] else if (shopTools) ...[
          WorkShopSection(access: access, tone: tone),
        ] else
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 4),
            child: Text(
              workTabLabel(workplace, access: access),
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        if (!hasTask && !hasExtras)
          _Plain(
            colors: colors,
            child: Text(
              'No tools for your role are in the app yet. Your manager can use the business portal for the rest.',
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 14,
                height: 1.35,
              ),
            ),
          )
        else if (hasExtras) ...[
          if (hasTask) _Section('More tools', colors: colors),
          WorkToolsSection(
            colors: colors,
            hideRooms: inlineRooms,
            hideFloor: eatTools,
            hideDesk: stayTools,
          ),
        ],
      ],
    );
  }
}

// ── Team ─────────────────────────────────────────────────────────────────────

class WorkTeamTab extends ConsumerWidget {
  const WorkTeamTab({
    super.key,
    required this.workplace,
    required this.tone,
    required this.bottomInset,
  });

  final Workplace workplace;
  final WorkTone tone;
  final double bottomInset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final dash = ref.watch(workerDashboardProvider).valueOrNull;
    final team = dash?.teamOnDuty ?? const <TeamMember>[];
    return _Page(
      bottomInset: bottomInset,
      onRefresh: () => _refresh(ref),
      children: [
        if (const {'eat', 'stay'}.contains(workplace.vertical.toLowerCase()))
          _ServiceLinks(
            tone: tone,
            links: const [
              (
                'On duty',
                HugeIconsStroke.userMultiple,
                '/worker/team',
                'work-open-team',
              ),
              (
                'Shift swaps',
                HugeIconsStroke.arrowDataTransferHorizontal,
                '/worker/swaps',
                'work-open-swaps',
              ),
            ],
          ),
        _Section('On duty now', colors: colors),
        if (team.isEmpty)
          _Plain(
            colors: colors,
            child: Text(
              dash == null
                  ? 'The team could not be loaded.'
                  : 'Nobody else is on duty right now.',
              style: TextStyle(color: colors.textSecondary, fontSize: 14),
            ),
          )
        else
          _Plain(
            colors: colors,
            child: Column(
              children: [
                for (var i = 0; i < team.length; i++) ...[
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: ShapeDecoration(
                          color: tone.seed.withValues(alpha: 0.14),
                          shape: ContinuousRectangleBorder(
                            borderRadius: BorderRadius.circular(26),
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          _initials(team[i].name),
                          style: TextStyle(
                            color: tone.seed,
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          team[i].name,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w600,
                            fontSize: 14.5,
                          ),
                        ),
                      ),
                      if (team[i].shiftLabel != null)
                        Text(
                          team[i].shiftLabel!,
                          style: TextStyle(
                            color: colors.textTertiary,
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                  if (i < team.length - 1)
                    Divider(height: 22, color: colors.divider),
                ],
              ],
            ),
          ),
        if (dash?.upcomingTeam != null) ...[
          _Section('Coming on next', colors: colors),
          _Plain(
            colors: colors,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    dash!.upcomingTeam!.name,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (dash.upcomingTeam!.shiftLabel != null)
                  Text(
                    dash.upcomingTeam!.shiftLabel!,
                    style: TextStyle(color: colors.textTertiary, fontSize: 12),
                  ),
              ],
            ),
          ),
        ],
        if (!const {
          'eat',
          'stay',
        }.contains(workplace.vertical.toLowerCase())) ...[
          const SizedBox(height: 16),
          _RowTile(
            colors: colors,
            tone: tone,
            icon: HugeIconsStroke.userMultiple,
            title: 'Full team',
            body: 'Everyone at ${workplace.businessName}',
            tileKey: const ValueKey('work-open-team'),
            onTap: () => context.push('/worker/team'),
          ),
          _RowTile(
            colors: colors,
            tone: tone,
            icon: HugeIconsStroke.arrowDataTransferHorizontal,
            title: 'Open shift swaps',
            body: 'Take a shift a teammate is giving up',
            onTap: () => context.push('/worker/swaps'),
          ),
        ],
      ],
    );
  }
}

// ── Me ───────────────────────────────────────────────────────────────────────

class WorkMeTab extends ConsumerWidget {
  const WorkMeTab({
    super.key,
    required this.workplace,
    required this.tone,
    required this.bottomInset,
  });

  final Workplace workplace;
  final WorkTone tone;
  final double bottomInset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final dash = ref.watch(workerDashboardProvider).valueOrNull;
    final emp = dash?.employee;
    final salary = dash?.salaryInfo;
    final access = ref.watch(staffAccessProvider).valueOrNull;
    return _Page(
      bottomInset: bottomInset,
      onRefresh: () => _refresh(ref),
      children: [
        if (const {'eat', 'stay'}.contains(workplace.vertical.toLowerCase()))
          _ServiceLinks(
            tone: tone,
            links: const [
              (
                'My shifts',
                HugeIconsStroke.calendar03,
                '/worker/shifts',
                'work-me-shifts',
              ),
              (
                'Payroll',
                HugeIconsStroke.wallet01,
                '/worker/payroll',
                'work-me-payroll',
              ),
              (
                'Time off',
                HugeIconsStroke.sun03,
                '/worker/time-off',
                'work-me-time-off',
              ),
            ],
          )
        else
          _Plain(
            colors: colors,
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: ShapeDecoration(
                    color: tone.seed,
                    shape: ContinuousRectangleBorder(
                      borderRadius: BorderRadius.circular(36),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    _initials(emp?.username),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        emp?.username == null ? '—' : '@${emp!.username}',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                        ),
                      ),
                      Text(
                        '${workplace.roleLabel} · ${workplace.businessName}',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        _Section('Pay', colors: colors),
        _Plain(
          colors: colors,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Accrued this month',
                style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
              ),
              const SizedBox(height: 4),
              Text(
                salary == null ? 'GH₵ —' : AzMoney.ghs(salary.netAccrued),
                key: const ValueKey('work-me-accrued'),
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (salary != null)
                Text(
                  '${salary.daysUntilPayday} days until payday'
                  '${salary.monthlySalary == null ? '' : ' · of ${AzMoney.ghs(salary.monthlySalary!, decimals: 0)} a month'}',
                  style: TextStyle(color: colors.textSecondary, fontSize: 13),
                ),
            ],
          ),
        ),
        if (!const {
          'eat',
          'stay',
        }.contains(workplace.vertical.toLowerCase())) ...[
          _Section('My work', colors: colors),
          _RowTile(
            colors: colors,
            tone: tone,
            icon: HugeIconsStroke.calendar03,
            title: 'My shifts',
            body: 'Your week and past shifts',
            tileKey: const ValueKey('work-me-shifts'),
            onTap: () => context.push('/worker/shifts'),
          ),
          _RowTile(
            colors: colors,
            tone: tone,
            icon: HugeIconsStroke.wallet01,
            title: 'Payroll',
            body: 'Pay slips and deductions',
            tileKey: const ValueKey('work-me-payroll'),
            onTap: () => context.push('/worker/payroll'),
          ),
          _RowTile(
            colors: colors,
            tone: tone,
            icon: HugeIconsStroke.sun03,
            title: 'Time off',
            body: 'Ask for leave and see answers',
            tileKey: const ValueKey('work-me-time-off'),
            onTap: () => context.push('/worker/time-off'),
          ),
        ] else
          const SizedBox(height: 14),
        _RowTile(
          colors: colors,
          tone: tone,
          icon: HugeIconsStroke.starCircle,
          title: 'Feedback',
          body: 'What your team said about you',
          tileKey: const ValueKey('work-me-feedback'),
          onTap: () => context.push('/worker/feedback'),
        ),
        if (access?.canPairWithPortal ?? false)
          _RowTile(
            colors: colors,
            tone: tone,
            icon: HugeIconsStroke.smartPhone01,
            title: 'Pair with the portal',
            body: 'Use this phone as the portal\'s scanner',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const PortalCompanionScreen(),
              ),
            ),
          ),
        if (dash != null && dash.recentFeedback.isNotEmpty) ...[
          _Section('Recent feedback', colors: colors),
          _Plain(
            colors: colors,
            child: Column(
              children: [
                for (final f in dash.recentFeedback.take(3))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        for (var i = 0; i < 5; i++)
                          Icon(
                            i < f.rating
                                ? HugeIconsSolid.star
                                : HugeIconsStroke.star,
                            size: 14,
                            color: const Color(0xFFE8A33D),
                          ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            f.comment ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

// ── My Business (highest role) ───────────────────────────────────────────────

enum WorkStation { floor, kitchen, desk, rooms, tools }

class WorkMyBusinessTab extends ConsumerWidget {
  const WorkMyBusinessTab({
    super.key,
    required this.workplace,
    required this.tone,
    required this.bottomInset,
    required this.onStartShift,
    required this.openStation,
  });

  final Workplace workplace;
  final WorkTone tone;
  final double bottomInset;
  final VoidCallback onStartShift;
  final ValueChanged<WorkStation> openStation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final dash = ref.watch(workerDashboardProvider).valueOrNull;
    final session = ref.watch(workSessionProvider);
    final schedule = ref.watch(workScheduleProvider);
    final shift = schedule.valueOrNull?.startableAt(
      workplace.id,
      DateTime.now(),
    );
    final team = dash?.teamOnDuty ?? const <TeamMember>[];
    final eat = workplace.vertical.toLowerCase() == 'eat';
    final access = ref.watch(staffAccessProvider).asData?.value;
    final stay = workplace.vertical.toLowerCase() == 'stay';
    final shop = workplace.vertical.toLowerCase() == 'shop';
    final ride = workplace.vertical.toLowerCase() == 'ride';
    final day = stay && access?.canRunFrontDesk == true
        ? ref
              .watch(frontDeskDayProvider(DateUtils.dateOnly(DateTime.now())))
              .valueOrNull
        : null;
    final rooms = stay && access?.canKeepRooms == true
        ? ref.watch(myRoomsProvider).valueOrNull
        : null;
    final ready = eat && access?.canWaitTables == true
        ? ref.watch(floorControllerProvider).asData?.value.readyForMe
        : null;
    final board = eat && access?.canViewKitchen == true
        ? ref.watch(kitchenBoardProvider)
        : null;
    return _Page(
      bottomInset: bottomInset,
      onRefresh: () => _refresh(ref),
      children: [
        if (shop && access != null) ...[
          for (final view in shopViewsFor(access))
            _RowTile(
              colors: colors,
              tone: tone,
              tileKey: ValueKey('manage-shop-${view.name}'),
              icon: switch (view) {
                ShopView.till => HugeIconsStroke.store01,
                ShopView.stock => HugeIconsStroke.package,
                ShopView.pickups => HugeIconsStroke.shoppingBag01,
              },
              title: switch (view) {
                ShopView.till => 'Till',
                ShopView.stock => 'Stock',
                ShopView.pickups => 'Pickups',
              },
              body: switch (view) {
                ShopView.till => 'Record a counter sale',
                ShopView.stock =>
                  access.canCountStock
                      ? 'Check stock and update counts'
                      : 'Review low stock',
                ShopView.pickups =>
                  access.canWorkOrders
                      ? 'Pack and hand over orders'
                      : 'View pickup orders',
              },
              onTap: () {
                ref
                        .read(shopStationProvider(access.business.id).notifier)
                        .state =
                    view;
                openStation(WorkStation.tools);
              },
            ),
        ] else if (ride && access != null) ...[
          for (final view in rideViewsFor(access))
            _RowTile(
              colors: colors,
              tone: tone,
              tileKey: ValueKey('manage-ride-${view.name}'),
              icon: switch (view) {
                RideView.trip => HugeIconsStroke.bus01,
                RideView.seats => HugeIconsStroke.ticket01,
                RideView.counter => HugeIconsStroke.store01,
                RideView.vehicle => HugeIconsStroke.bus01,
              },
              title: switch (view) {
                RideView.trip => 'Boarding',
                RideView.seats => 'Seats',
                RideView.counter => 'Trip summary',
                RideView.vehicle => 'Fleet',
              },
              body: switch (view) {
                RideView.trip => 'Open the passenger list',
                RideView.seats => 'Choose a departure and seat',
                RideView.counter => 'Check passenger and counter totals',
                RideView.vehicle => 'View vehicles',
              },
              onTap: () {
                ref
                    .read(rideStationProvider(access.business.id).notifier)
                    .state = rideStationFor(
                  view,
                );
                openStation(WorkStation.tools);
              },
            ),
        ] else if (stay) ...[
          if (access?.canRunFrontDesk == true)
            _RowTile(
              colors: colors,
              tone: tone,
              icon: HugeIconsStroke.key01,
              title: 'Front desk',
              body: day == null
                  ? 'Open arrivals and departures'
                  : '${day.arrivals.length} arriving  /  ${day.departures.length} leaving',
              onTap: () => openStation(WorkStation.desk),
            ),
          if (access?.canKeepRooms == true)
            _RowTile(
              colors: colors,
              tone: tone,
              icon: HugeIconsStroke.bedSingle01,
              title: 'My rooms',
              body: rooms == null
                  ? 'Open housekeeping'
                  : '${rooms.mine.length} assigned to you  /  ${rooms.open.length} to take',
              onTap: () => openStation(WorkStation.rooms),
            ),
        ] else if (eat) ...[
          if (access?.canWaitTables == true)
            _RowTile(
              colors: colors,
              tone: tone,
              icon: HugeIconsStroke.diningTable,
              title: 'Floor',
              body: ready == null
                  ? 'Open the table map'
                  : ready == 0
                  ? 'No dishes waiting'
                  : '$ready ready to serve',
              onTap: () => openStation(WorkStation.floor),
            ),
          if (board != null)
            _RowTile(
              colors: colors,
              tone: tone,
              icon: HugeIconsStroke.chefHat,
              title: 'Kitchen',
              body: !board.tickets.hasValue
                  ? 'Open tickets'
                  : '${board.inStatus("NEW").length} new  /  ${board.inStatus("PREPARING").length} cooking',
              onTap: () => openStation(WorkStation.kitchen),
            ),
        ] else
          _Plain(
            colors: colors,
            child: Row(
              children: [
                WorkBadge(
                  vertical: workplace.vertical,
                  size: 52,
                  fill: tone.upper,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        workplace.businessName,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        '${workplace.vertical} · ${workplace.roleLabel}',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        _RowTile(
          colors: colors,
          tone: tone,
          icon: HugeIconsStroke.clock01,
          title: session.isOnShift ? 'You are on shift' : 'Start a shift',
          body: session.isOnShift
              ? 'Open Today and the tools'
              : shift != null
              ? '${workClock(shift.startTime)} to ${workClock(shift.endTime)}'
              : schedule.isLoading
              ? 'Reading your schedule...'
              : schedule.valueOrNull?.known == true
              ? 'No shift scheduled for the rest of today'
              : 'Schedule unavailable',
          tileKey: const ValueKey('work-business-start-shift'),
          onTap: onStartShift,
        ),
        if (!eat && !stay && !shop && !ride)
          _Section('Run the business', colors: colors),
        _RowTile(
          colors: colors,
          tone: tone,
          icon: HugeIconsStroke.userMultiple,
          title: 'Team and shifts',
          body: team.isEmpty
              ? 'Who is on duty and who is next'
              : '${team.length} on duty now',
          onTap: () => context.push('/worker/team'),
        ),
        if (!eat && !stay && !shop && !ride) ...[
          _RowTile(
            colors: colors,
            tone: tone,
            icon: HugeIconsStroke.calendar03,
            title: 'My shifts',
            body: 'Your own week',
            onTap: () => context.push('/worker/shifts'),
          ),
          _RowTile(
            colors: colors,
            tone: tone,
            icon: HugeIconsStroke.sun03,
            title: 'Time off',
            body: 'Your leave requests',
            onTap: () => context.push('/worker/time-off'),
          ),
          _RowTile(
            colors: colors,
            tone: tone,
            icon: HugeIconsStroke.wallet01,
            title: 'My pay',
            body: 'Pay slips and deductions',
            onTap: () => context.push('/worker/payroll'),
          ),
        ],
        if (access?.hasWorkShortcuts(
              hideFloor: eat,
              hideRooms: stay,
              hideDesk: stay,
            ) ==
            true)
          _Section('Tools', colors: colors),
        WorkToolsSection(
          colors: colors,
          hideFloor: eat,
          hideRooms: stay,
          hideDesk: stay,
        ),
      ],
    );
  }
}

class _ServiceLinks extends ConsumerWidget {
  const _ServiceLinks({required this.tone, required this.links});
  final WorkTone tone;
  final List<(String, IconData, String, String)> links;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(26),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final link in links)
            Expanded(
              child: InkWell(
                key: ValueKey(link.$4),
                onTap: () => context.push(link.$3),
                borderRadius: BorderRadius.circular(24),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 14,
                    horizontal: 3,
                  ),
                  child: Column(
                    children: [
                      CircleAvatar(
                        backgroundColor: tone.seed.withValues(alpha: .14),
                        foregroundColor: colors.textPrimary,
                        radius: 23,
                        child: Icon(link.$2, size: 23),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        link.$1,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
