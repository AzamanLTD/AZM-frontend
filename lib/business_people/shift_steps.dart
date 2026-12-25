// lib/business_people/shift_steps.dart
// =============================================================================
// PLANNING SHIFTS, ONE QUESTION AT A TIME
//
//   who      one person, or several with the same hours
//   days     one day, or several
//   hours    from, to and the break; hours used lately are one tap
//   where    only when the business has more than one branch
//
// Whoever has the day off or another shift then is left out and named; the
// rest is planned. The same page says it for a week planned like the last.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_people/people_bits.dart';
import 'package:azaman/business_people/people_data.dart';
import 'package:azaman/business_people/shifts_data.dart';
import 'package:azaman/business_place/place_data.dart' show branchesProvider;
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

final _short = DateFormat('EEE d');
final _long = DateFormat('EEE d MMM');

/// The server lets either right plan many at once.
bool mayPlanShifts(Hands? hands) =>
    hands != null &&
    (hands.can('shifts.create') || hands.can('shifts.publish'));

/// The branches still running, by id. Empty when there are none or they may
/// not be read: then nothing is asked about them.
Map<String, String> branchNames(WidgetRef ref, String businessId) => {
  for (final b
      in ref.watch(branchesProvider(businessId)).valueOrNull ?? const [])
    if (b.running) b.id: b.name,
};

String shiftsWords(int n) => n == 1 ? '1 shift' : '$n shifts';

/// "22:00" on [day].
DateTime clockOn(DateTime day, String time) {
  final parts = time.split(':');
  return DateTime(
    day.year,
    day.month,
    day.day,
    int.parse(parts[0]),
    int.parse(parts[1]),
  );
}

/// From and to on [day]; an end that is not later is the next day's.
(DateTime, DateTime) hoursOn(DateTime day, String from, String to) {
  final start = clockOn(day, from), end = clockOn(day, to);
  return (start, end.isAfter(start) ? end : clockOn(dayAfter(day, 1), to));
}

/// The people who can be planned: working here now, by name.
List<Person> plannable(List<Person> all) => [
  for (final p in all)
    if (p.state == PersonState.working) p,
]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

class HoursCard extends StatelessWidget {
  const HoursCard({
    super.key,
    required this.tone,
    required this.look,
    required this.from,
    required this.to,
    required this.onFrom,
    required this.onTo,
  });

  final AzTwoTone tone;
  final SettingsLook look;
  final String? from;
  final String? to;
  final ValueChanged<String> onFrom;
  final ValueChanged<String> onTo;

  @override
  Widget build(BuildContext context) {
    Future<void> ask(String start, ValueChanged<String> then) async {
      final at = await askTime(context, start);
      if (at != null && context.mounted) then(at);
    }

    final nextDay = from != null && to != null && to!.compareTo(from!) <= 0;
    return SettingsCard(
      tone: tone,
      children: [
        SettingsRow(
          key: const ValueKey('hours-from'),
          look: look,
          icon: HugeIconsStroke.clock01,
          title: 'From',
          value: from ?? 'Choose',
          onTap: () => ask(from ?? '08:00', onFrom),
        ),
        SettingsRow(
          key: const ValueKey('hours-to'),
          look: look,
          icon: HugeIconsStroke.clock05,
          title: 'To',
          subtitle: nextDay ? 'The next day' : null,
          value: to ?? 'Choose',
          onTap: () => ask(to ?? '17:00', onTo),
        ),
      ],
    );
  }
}

/// Said once some of what was asked could not be planned.
class NotPlannedView extends StatelessWidget {
  const NotPlannedView({
    super.key,
    required this.tone,
    required this.look,
    required this.result,
  });

  final AzTwoTone tone;
  final SettingsLook look;
  final PlannedShifts result;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      StepQuestion(
        result.made == 0
            ? 'Nothing was planned'
            : '${shiftsWords(result.made)} planned',
        key: const ValueKey('planned-words'),
        look: look,
        under: result.not.length == 1
            ? 'This one could not be:'
            : 'These ${result.not.length} could not be:',
      ),
      SettingsCard(
        tone: tone,
        children: [
          for (final one in result.not)
            SettingsRow(
              look: look,
              icon: HugeIconsStroke.calendarRemove01,
              title: '${one.shift.name}, ${_long.format(one.shift.start)}',
              subtitle:
                  '${timeWords(one.shift.start, one.shift.end)}: ${one.why}',
            ),
        ],
      ),
      StepButtons(
        nextKey: const ValueKey('planned-done'),
        look: look,
        label: 'Done',
        onNext: () => Navigator.of(context).pop(),
      ),
    ],
  );
}

/// Sends the shifts and leaves when all were planned; else stays to say which
/// were left out.
mixin _Plans<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool busy = false;
  String? error;
  PlannedShifts? result;

  Future<void> plan(String businessId, List<NewShift> shifts) async {
    if (busy || shifts.isEmpty) return;
    setState(() {
      busy = true;
      error = null;
    });
    final PlannedShifts done;
    try {
      done = await ref.read(shiftsApiProvider(businessId)).plan(shifts);
    } catch (e) {
      if (!mounted) return;
      // They may have been planned and only the answer lost: the week is read
      // again, and a second try cannot plan the same hours twice.
      ref.invalidate(shiftWeekProvider);
      AzamanHaptics.warn();
      setState(() {
        busy = false;
        error = plainError(e);
      });
      return;
    }
    if (!mounted) return;
    ref.invalidate(shiftWeekProvider);
    if (done.not.isEmpty) {
      AzamanHaptics.confirm();
      say(context, '${shiftsWords(done.made)} planned. They have been told.');
      Navigator.of(context).pop();
      return;
    }
    AzamanHaptics.warn();
    setState(() {
      busy = false;
      result = done;
    });
  }
}

enum _Step { who, days, hours, where }

class ShiftSteps extends ConsumerStatefulWidget {
  const ShiftSteps({super.key, required this.businessId, required this.day});

  final String businessId;

  /// The day the page was opened from.
  final DateTime day;

  @override
  ConsumerState<ShiftSteps> createState() => _ShiftStepsState();
}

class _ShiftStepsState extends ConsumerState<ShiftSteps>
    with _Plans<ShiftSteps> {
  _Step _step = _Step.who;
  final _people = <String>{};
  late final _days = <DateTime>{widget.day};
  String? _from, _to, _branch;
  int _break = 30;

  String get _id => widget.businessId;
  int get _count => _people.length * _days.length;

  static const _breaks = {
    'No break': 0,
    '15 min': 15,
    '30 min': 30,
    '45 min': 45,
    '1 hour': 60,
  };

  void _go(_Step step) => setState(() {
    _step = step;
    error = null;
  });

  void _toggle<E>(Set<E> set, E one) => setState(() {
    if (!set.remove(one)) set.add(one);
  });

  @override
  Widget build(BuildContext context) {
    final people = ref.watch(peopleProvider(_id));
    final words = ref.watch(teamWordsProvider(_id)).valueOrNull;
    final branches = branchNames(ref, _id);
    return PopScope(
      canPop: !busy && (_step == _Step.who || result != null),
      onPopInvokedWithResult: (left, _) {
        if (!left && !busy) _go(_Step.values[_step.index - 1]);
      },
      child: SettingsPage(
        title: 'Plan a shift',
        lower: (context, tone, look) {
          final all = people.valueOrNull;
          if (all == null) {
            return Padding(
              padding: const EdgeInsets.only(top: 16),
              child: people.hasError
                  ? SettingsProblem(
                      tone: tone,
                      text: plainError(people.error),
                      onRetry: () => ref.invalidate(peopleProvider(_id)),
                    )
                  : const Center(child: AzTurning(size: 26)),
            );
          }
          if (result case final done?) {
            return NotPlannedView(tone: tone, look: look, result: done);
          }
          return StepSlider(
            step: _step.index,
            child: switch (_step) {
              _Step.who => _whoStep(tone, look, plannable(all), words),
              _Step.days => _daysStep(tone, look),
              _Step.hours => _hoursStep(tone, look, all, branches),
              _Step.where => _whereStep(tone, look, all, branches),
            },
          );
        },
      ),
    );
  }

  Widget _whoStep(
    AzTwoTone tone,
    SettingsLook look,
    List<Person> people,
    TeamWords? words,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      StepQuestion(
        'Who works?',
        look: look,
        under: people.isEmpty
            ? 'Nobody works here yet. Add people first.'
            : 'Choose everybody who works the same hours.',
      ),
      for (final p in people)
        ChoiceCard(
          key: ValueKey('who-${p.id}'),
          tone: tone,
          title: p.name,
          words: words?.jobLabel(p.role) ?? '',
          chosen: _people.contains(p.id),
          onTap: () => _toggle(_people, p.id),
        ),
      StepButtons(
        nextKey: const ValueKey('shift-next'),
        look: look,
        label: 'Next',
        onNext: _people.isEmpty ? null : () => _go(_Step.days),
      ),
    ],
  );

  Widget _daysStep(AzTwoTone tone, SettingsLook look) {
    final today = dayOf(ref.read(azClockProvider)().toLocal());
    final monday = mondayOf(widget.day);
    Widget chips(int from) {
      final days = {
        for (var i = from; i < from + 7; i++)
          if (dayAfter(monday, i) case final d when !d.isBefore(today))
            _short.format(d): d,
      };
      return StepChips(
        tone: tone,
        keyName: 'on',
        all: days.keys.toList(),
        chosen: (w) => _days.contains(days[w]),
        onTap: (w) => _toggle(_days, days[w]!),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepQuestion('On which days?', look: look),
        chips(0),
        SettingsGroupTitle('The week after', look: look),
        chips(7),
        StepButtons(
          nextKey: const ValueKey('shift-next'),
          look: look,
          label: 'Next',
          onBack: () => _go(_Step.who),
          onNext: _days.isEmpty ? null : () => _go(_Step.hours),
        ),
      ],
    );
  }

  /// "Ama, Kojo · Fri 26, Sat 27".
  String _sofar(List<Person> all) {
    final names = [
      for (final p in all)
        if (_people.contains(p.id)) p.name,
    ];
    final days = _days.toList()..sort();
    final who = names.length > 3 ? '${names.length} people' : names.join(', ');
    final when = days.length > 4
        ? '${days.length} days'
        : days.map(_short.format).join(', ');
    return '$who · $when';
  }

  /// Hours used this week and the one before, the most used first.
  List<(String, String)> _lately() {
    final monday = mondayOf(widget.day);
    final count = <(String, String), int>{};
    for (final from in [monday, dayAfter(monday, -7)]) {
      final week = ref.watch(shiftWeekProvider((_id, from))).valueOrNull;
      for (final s in week ?? const <Shift>[]) {
        final hours = (clockWords(s.start), clockWords(s.end));
        count[hours] = (count[hours] ?? 0) + 1;
      }
    }
    final all = count.keys.toList()
      ..sort((a, b) {
        final by = count[b]!.compareTo(count[a]!);
        return by != 0 ? by : a.$1.compareTo(b.$1);
      });
    return all.take(4).toList();
  }

  List<NewShift> _shifts(List<Person> all, String? branch) {
    final days = _days.toList()..sort();
    return [
      for (final day in days)
        for (final p in all)
          if (_people.contains(p.id))
            if (hoursOn(day, _from!, _to!) case (final start, final end))
              NewShift(
                personId: p.id,
                name: p.name,
                start: start,
                end: end,
                branchId: branch,
                breakMinutes: _break,
              ),
    ];
  }

  Widget _hoursStep(
    AzTwoTone tone,
    SettingsLook look,
    List<Person> all,
    Map<String, String> branches,
  ) {
    String words((String, String) h) => '${h.$1} to ${h.$2}';
    final lately = {for (final h in _lately()) words(h): h};
    final ready = _from != null && _to != null;
    final asksWhere = branches.length > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepQuestion(
          'From when to when?',
          look: look,
          under: _sofar(all),
          error: error,
          errorKey: const ValueKey('shift-error'),
        ),
        if (lately.isNotEmpty) ...[
          StepChips(
            tone: tone,
            keyName: 'lately',
            all: lately.keys.toList(),
            chosen: (w) => ready && lately[w] == (_from!, _to!),
            onTap: (w) => setState(() {
              _from = lately[w]!.$1;
              _to = lately[w]!.$2;
            }),
          ),
          const SizedBox(height: 14),
        ],
        HoursCard(
          tone: tone,
          look: look,
          from: _from,
          to: _to,
          onFrom: (t) => setState(() => _from = t),
          onTo: (t) => setState(() => _to = t),
        ),
        SettingsGroupTitle('Break', look: look),
        StepChips(
          tone: tone,
          keyName: 'break',
          all: _breaks.keys.toList(),
          chosen: (w) => _breaks[w] == _break,
          onTap: (w) => setState(() => _break = _breaks[w]!),
        ),
        StepButtons(
          nextKey: const ValueKey('shift-next'),
          look: look,
          label: asksWhere ? 'Next' : 'Plan ${shiftsWords(_count)}',
          busy: busy,
          onBack: () => _go(_Step.days),
          onNext: !ready
              ? null
              : asksWhere
              ? () => _go(_Step.where)
              : () => plan(_id, _shifts(all, branches.keys.firstOrNull)),
        ),
      ],
    );
  }

  Widget _whereStep(
    AzTwoTone tone,
    SettingsLook look,
    List<Person> all,
    Map<String, String> branches,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      StepQuestion(
        'At which branch?',
        look: look,
        under: '${_sofar(all)} · $_from to $_to',
        error: error,
        errorKey: const ValueKey('shift-error'),
      ),
      for (final MapEntry(:key, :value) in branches.entries)
        ChoiceCard(
          key: ValueKey('where-$key'),
          tone: tone,
          title: value,
          chosen: _branch == key,
          onTap: () => setState(() => _branch = key),
        ),
      StepButtons(
        nextKey: const ValueKey('shift-next'),
        look: look,
        label: 'Plan ${shiftsWords(_count)}',
        busy: busy,
        onBack: () => _go(_Step.hours),
        onNext: _branch == null ? null : () => plan(_id, _shifts(all, _branch)),
      ),
    ],
  );
}

/// An empty week, planned like the one before it.
class WeekAgain extends ConsumerStatefulWidget {
  const WeekAgain({super.key, required this.businessId, required this.monday});

  final String businessId;
  final DateTime monday;

  @override
  ConsumerState<WeekAgain> createState() => _WeekAgainState();
}

class _WeekAgainState extends ConsumerState<WeekAgain> with _Plans<WeekAgain> {
  static final _weekday = DateFormat('EEE');

  @override
  Widget build(BuildContext context) {
    final before = (widget.businessId, dayAfter(widget.monday, -7));
    final week = ref.watch(shiftWeekProvider(before));
    final now = ref.watch(azClockProvider)().toLocal();
    return PopScope(
      canPop: !busy,
      child: SettingsPage(
        title: 'The same again',
        lower: (context, tone, look) {
          if (result case final done?) {
            return NotPlannedView(tone: tone, look: look, result: done);
          }
          final all = week.valueOrNull;
          if (all == null) {
            return Padding(
              padding: const EdgeInsets.only(top: 16),
              child: week.hasError
                  ? SettingsProblem(
                      tone: tone,
                      text: plainError(week.error),
                      onRetry: () => ref.invalidate(shiftWeekProvider(before)),
                    )
                  : const Center(child: AzTurning(size: 26)),
            );
          }
          // Somebody who left gets none, and hours already begun are over.
          final next = [
            for (final s in all)
              if (!s.open)
                if (NewShift.again(s, days: 7) case final n
                    when n.start.isAfter(now))
                  n,
          ];
          final each = <String, List<NewShift>>{};
          for (final n in next) {
            each.putIfAbsent(n.personId, () => []).add(n);
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StepQuestion(
                next.isEmpty
                    ? 'Nothing to plan again'
                    : 'Plan ${shiftsWords(next.length)} like the week before?',
                look: look,
                under: next.isEmpty
                    ? 'The week before has no shifts that can still be '
                          'worked in this one.'
                    : 'The same people, days and hours.',
                error: error,
                errorKey: const ValueKey('shift-error'),
              ),
              if (next.isNotEmpty)
                SettingsCard(
                  tone: tone,
                  children: [
                    for (final one in each.values)
                      SettingsRow(
                        look: look,
                        icon: HugeIconsStroke.user,
                        title: one.first.name,
                        subtitle: one
                            .map((n) => _weekday.format(n.start))
                            .join(', '),
                        value: shiftsWords(one.length),
                      ),
                  ],
                ),
              StepButtons(
                nextKey: const ValueKey('again-save'),
                look: look,
                label: next.isEmpty ? 'Back' : 'Plan them',
                busy: busy,
                onNext: next.isEmpty
                    ? () => Navigator.of(context).pop()
                    : () => plan(widget.businessId, next),
              ),
            ],
          );
        },
      ),
    );
  }
}
