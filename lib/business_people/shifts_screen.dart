// lib/business_people/shifts_screen.dart
// =============================================================================
// SHIFTS: one week, one day of it at a time.
//
// The week is on top with how many work each day; below is who works on the
// chosen day and how it goes. A change between two people that waits for an
// answer is one card, and is not there when nothing waits. An empty week can
// be planned like the one before.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_people/people_bits.dart';
import 'package:azaman/business_people/people_data.dart';
import 'package:azaman/business_people/shift_screen.dart';
import 'package:azaman/business_people/shift_steps.dart';
import 'package:azaman/business_people/shifts_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

final _dayWords = DateFormat('EEEE d MMMM');

class ShiftsScreen extends ConsumerStatefulWidget {
  const ShiftsScreen({super.key, required this.businessId});

  final String businessId;

  @override
  ConsumerState<ShiftsScreen> createState() => _ShiftsScreenState();
}

class _ShiftsScreenState extends ConsumerState<ShiftsScreen> {
  late DateTime _day = dayOf(ref.read(azClockProvider)().toLocal());

  String get _id => widget.businessId;
  DateTime get _monday => mondayOf(_day);

  Future<void> _refresh() async {
    ref.invalidate(shiftWeekProvider);
    ref.invalidate(swapsWaitingProvider(_id));
    ref.invalidate(handsProvider(_id));
    try {
      await ref.read(shiftWeekProvider((_id, _monday)).future);
    } catch (_) {
      // The page says it.
    }
  }

  void _show(DateTime day) {
    AzamanHaptics.toggle();
    setState(() => _day = day);
  }

  /// Another week opens on today when it holds it, else on its Monday.
  void _week(int by) {
    final monday = dayAfter(_monday, by * 7);
    final today = dayOf(ref.read(azClockProvider)().toLocal());
    _show(mondayOf(today) == monday ? today : monday);
  }

  void _go(Widget page) => pushWithHorizontalTransition<void>(context, page);

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(azClockProvider)().toLocal();
    final hands = ref.watch(handsProvider(_id)).valueOrNull;
    final week = ref.watch(shiftWeekProvider((_id, _monday)));
    final swaps = (hands?.can('shifts.approve_swap') ?? false)
        ? ref.watch(swapsWaitingProvider(_id)).valueOrNull ?? const []
        : const <ShiftSwap>[];
    final branches = branchNames(ref, _id);
    return SettingsPage(
      title: 'Shifts',
      scrollKey: const PageStorageKey('business-shifts'),
      onRefresh: _refresh,
      upper: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (swaps.isNotEmpty) ...[
            _SwapCard(
              key: ValueKey('swap-${swaps.first.id}'),
              businessId: _id,
              swap: swaps.first,
              more: swaps.length - 1,
              tone: tone,
              look: look,
            ),
            const SizedBox(height: 14),
          ],
          _WeekStrip(
            tone: tone,
            look: look,
            day: _day,
            today: dayOf(now),
            shifts: week.valueOrNull,
            onDay: _show,
            onWeek: _week,
          ),
        ],
      ),
      lower: (context, tone, look) => week.when(
        skipLoadingOnRefresh: true,
        skipError: true,
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 60),
          child: Center(child: AzTurning(size: 26)),
        ),
        error: (e, _) => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: SettingsProblem(
            tone: tone,
            text: plainError(e),
            onRetry: _refresh,
          ),
        ),
        data: (all) => _dayPart(tone, look, all, now, hands, branches),
      ),
    );
  }

  Widget _dayPart(
    AzTwoTone tone,
    SettingsLook look,
    List<Shift> all,
    DateTime now,
    Hands? hands,
    Map<String, String> branches,
  ) {
    final rows = [
      for (final s in all)
        if (s.day == _day) s,
    ];
    final today = dayOf(now);
    final past = _day.isBefore(today);
    final mayPlan = mayPlanShifts(hands);
    final weekOpen = !dayAfter(_monday, 6).isBefore(today);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroupTitle(
          _day == today ? 'Today' : _dayWords.format(_day),
          look: look,
        ),
        if (rows.isEmpty)
          SettingsNote(
            past
                ? 'Nobody was planned on this day.'
                : 'Nobody is planned on this day.',
            look: look,
          )
        else
          SettingsCard(
            tone: tone,
            children: [
              for (final s in rows)
                _ShiftRow(
                  key: ValueKey('shift-${s.id}'),
                  look: look,
                  shift: s,
                  now: now,
                  branch: branches.length > 1 ? branches[s.branchId] : null,
                  onTap: () => _go(ShiftScreen(businessId: _id, shift: s)),
                ),
            ],
          ),
        if (mayPlan && !past)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: SettingsButton(
              key: const ValueKey('shifts-add'),
              look: look,
              solid: true,
              icon: HugeIconsStroke.add01,
              label: 'Plan a shift',
              onTap: () => _go(ShiftSteps(businessId: _id, day: _day)),
            ),
          ),
        if (mayPlan && all.isEmpty && weekOpen)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: SettingsButton(
              key: const ValueKey('shifts-again'),
              look: look,
              icon: HugeIconsStroke.repeat,
              label: 'Same as the week before',
              onTap: () => _go(WeekAgain(businessId: _id, monday: _monday)),
            ),
          ),
        const SizedBox(height: 12),
      ],
    );
  }
}

/// The seven days, each with how many work on it.
class _WeekStrip extends StatelessWidget {
  const _WeekStrip({
    required this.tone,
    required this.look,
    required this.day,
    required this.today,
    required this.shifts,
    required this.onDay,
    required this.onWeek,
  });

  final AzTwoTone tone;
  final SettingsLook look;
  final DateTime day;
  final DateTime today;

  /// Null while the week is not known.
  final List<Shift>? shifts;
  final ValueChanged<DateTime> onDay;
  final ValueChanged<int> onWeek;

  static final _letter = DateFormat('EEE');
  static final _spoken = DateFormat('EEEE d MMMM');

  String get _title {
    final monday = mondayOf(day), sunday = dayAfter(monday, 6);
    final away = monday.difference(mondayOf(today)).inHours / 24 / 7;
    return switch (away.round()) {
      0 => 'This week',
      1 => 'Next week',
      -1 => 'Last week',
      _ =>
        '${monday.month == sunday.month ? monday.day : DateFormat('d MMM').format(monday)}'
            ' to ${DateFormat('d MMM').format(sunday)}',
    };
  }

  @override
  Widget build(BuildContext context) {
    final ink = tone.upper.textPrimary;
    Widget arrow(String key, String words, IconData icon, int by) => IconButton(
      key: ValueKey(key),
      tooltip: words,
      onPressed: () => onWeek(by),
      icon: Icon(icon, size: 20, color: ink),
    );
    return Column(
      children: [
        Row(
          children: [
            arrow(
              'week-before',
              'The week before',
              HugeIconsStroke.arrowLeft01,
              -1,
            ),
            Expanded(
              child: Text(
                _title,
                key: const ValueKey('week-title'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            arrow(
              'week-after',
              'The week after',
              HugeIconsStroke.arrowRight01,
              1,
            ),
          ],
        ),
        const SizedBox(height: 6),
        MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(child: _cell(dayAfter(mondayOf(day), i), ink)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _cell(DateTime d, Color ink) {
    final chosen = d == day;
    final here = shifts?.where((s) => s.day == d);
    final count = here?.length;
    final nobody = here?.any((s) => s.open) ?? false;
    final quiet = chosen ? look.onSolidQuiet : look.upperQuietInk;
    return Semantics(
      button: true,
      selected: chosen,
      label: [
        _spoken.format(d),
        if (d == today) 'today',
        if (count != null) count == 1 ? '1 shift' : '$count shifts',
        if (nobody) 'one has nobody',
      ].join(', '),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Material(
          color: chosen ? look.solid : Colors.transparent,
          shape: settingsShape(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('day-${dayOnly(d)}'),
            onTap: () => onDay(d),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                children: [
                  Text(
                    _letter.format(d),
                    maxLines: 1,
                    style: TextStyle(color: quiet, fontSize: 11.5),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${d.day}',
                    style: TextStyle(
                      color: chosen ? look.onSolid : ink,
                      fontSize: 17,
                      fontWeight: d == today
                          ? FontWeight.w800
                          : FontWeight.w600,
                      decoration: d == today ? TextDecoration.underline : null,
                      decorationColor: chosen ? look.onSolid : ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    count == null
                        ? '—'
                        : count == 0
                        ? '·'
                        : '$count${nobody ? '!' : ''}',
                    style: TextStyle(
                      color: quiet,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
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

class _ShiftRow extends StatelessWidget {
  const _ShiftRow({
    super.key,
    required this.look,
    required this.shift,
    required this.now,
    required this.branch,
    required this.onTap,
  });

  final SettingsLook look;
  final Shift shift;
  final DateTime now;
  final String? branch;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final state = shift.words(now);
    final stack = settingsStacks(context);
    final trouble =
        shift.open ||
        shift.status == 'NO_SHOW' ||
        (shift.planned && now.isAfter(shift.start)) ||
        (shift.running && now.isAfter(shift.end));
    final stateText = state == null
        ? null
        : Text(
            state,
            style: TextStyle(
              color: trouble ? look.danger : look.quietInk,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          );
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: () {
            AzamanHaptics.nav();
            onTap();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 62),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 14, 8),
              child: Row(
                children: [
                  PersonPicture(
                    name: shift.name,
                    picture: shift.picture,
                    size: 42,
                    quiet: shift.open,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          shift.open ? '${shift.name}, who left' : shift.name,
                          style: TextStyle(
                            color: look.ink,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          [
                            timeWords(shift.start, shift.end),
                            ?branch,
                          ].join(' · '),
                          style: TextStyle(
                            color: look.quietInk,
                            fontSize: 13.5,
                          ),
                        ),
                        if (stack) ?stateText,
                      ],
                    ),
                  ),
                  if (!stack && stateText != null) ...[
                    const SizedBox(width: 10),
                    stateText,
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Two people agreed to change; somebody who may says yes or no.
class _SwapCard extends ConsumerStatefulWidget {
  const _SwapCard({
    super.key,
    required this.businessId,
    required this.swap,
    required this.more,
    required this.tone,
    required this.look,
  });

  final String businessId;
  final ShiftSwap swap;
  final int more;
  final AzTwoTone tone;
  final SettingsLook look;

  @override
  ConsumerState<_SwapCard> createState() => _SwapCardState();
}

class _SwapCardState extends ConsumerState<_SwapCard> {
  bool? _sending;

  static final _day = DateFormat('EEE d MMM');
  static String _when((DateTime, DateTime) t) =>
      '${_day.format(t.$1)}, ${timeWords(t.$1, t.$2)}';

  Future<void> _answer(bool yes) async {
    if (_sending != null) return;
    setState(() => _sending = yes);
    final s = widget.swap;
    try {
      await ref.read(shiftsApiProvider(widget.businessId)).answer(s, yes: yes);
      if (mounted) {
        say(
          context,
          yes
              ? '${s.to} has the shift now. Both have been told.'
              : 'It stays as it was. Both have been told.',
        );
      }
    } catch (e) {
      if (mounted) say(context, plainError(e), problem: true);
    }
    if (!mounted) return;
    setState(() => _sending = null);
    ref.invalidate(swapsWaitingProvider(widget.businessId));
    ref.invalidate(shiftWeekProvider);
  }

  @override
  Widget build(BuildContext context) {
    final upper = widget.tone.upper;
    final s = widget.swap;
    return Material(
      color: widget.tone.chipFill,
      shape: settingsShape(28),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                PersonPicture(name: s.from, picture: s.picture, size: 42),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${s.to} wants to work for ${s.from}',
                        style: TextStyle(
                          color: upper.textPrimary,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        [
                          _when(s.shift),
                          if (s.back != null)
                            '${s.from} takes ${_when(s.back!)}',
                          ?s.reason,
                        ].join('\n'),
                        style: TextStyle(
                          color: widget.look.upperQuietInk,
                          fontSize: 13.5,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: SettingsButton(
                    key: const ValueKey('swap-yes'),
                    look: widget.look,
                    solid: true,
                    label: 'Approve',
                    busy: _sending == true,
                    onTap: _sending != null ? null : () => _answer(true),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SettingsButton(
                    key: const ValueKey('swap-no'),
                    look: widget.look,
                    fill: upper.textPrimary.withValues(alpha: 0.08),
                    ink: upper.textPrimary,
                    label: 'Not this time',
                    busy: _sending == false,
                    onTap: _sending != null ? null : () => _answer(false),
                  ),
                ),
              ],
            ),
            if (widget.more > 0)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  widget.more == 1
                      ? '1 more waits'
                      : '${widget.more} more wait',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: widget.look.upperQuietInk,
                    fontSize: 12.5,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
