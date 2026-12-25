// lib/business_place/hours_screen.dart
// =============================================================================
// WHEN A BRANCH IS OPEN: the usual week, a line for each day, and the special
// days that differ from it. A tap on a day asks the times once, for that day
// and for any others that are the same.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_place/place_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class HoursScreen extends ConsumerWidget {
  const HoursScreen({
    super.key,
    required this.businessId,
    required this.branchId,
  });

  final String businessId;
  final String branchId;

  Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    SpecialDay s,
  ) async {
    final yes = await AzamanConfirmSheet.show(
      context,
      title: '${dayWords(s.day)} like any other day?',
      message: 'The usual hours count again on that day.',
      confirmLabel: 'Usual hours',
      cancelLabel: 'Keep it',
    );
    if (yes != true || !context.mounted) return;
    try {
      await ref
          .read(placeApiProvider(businessId))
          .removeSpecialDay(branchId, s.id);
      if (context.mounted) say(context, 'Usual hours on ${dayWords(s.day)}.');
    } catch (e) {
      if (context.mounted) say(context, plainError(e), problem: true);
    }
    readPlaceAgain(ref, businessId);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final branch = ref
        .watch(branchesProvider(businessId))
        .valueOrNull
        ?.where((b) => b.id == branchId)
        .firstOrNull;
    void go(Widget page) => pushWithHorizontalTransition<void>(context, page);
    return SettingsPage(
      title: 'Opening hours',
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          if (branch != null) ...[
            SettingsCard(
              tone: tone,
              children: [
                for (final d in weekDays)
                  SettingsRow(
                    key: ValueKey('hours-$d'),
                    look: look,
                    icon: branch.week[d] == closedDay
                        ? HugeIconsStroke.moon02
                        : HugeIconsStroke.clock01,
                    title: weekDayNames[d]!,
                    value: hoursWords(branch.week[d]),
                    onTap: () => go(
                      DayStep(businessId: businessId, branch: branch, day: d),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            SettingsGroupTitle('Special days', look: look),
            SettingsCard(
              tone: tone,
              children: [
                for (final s in branch.special)
                  SettingsRow(
                    key: ValueKey('special-${dayWire(s.day)}'),
                    look: look,
                    icon: HugeIconsStroke.calendar03,
                    title: dayWords(s.day),
                    subtitle: s.note,
                    value: hoursWords(s.hours),
                    onTap: () => _remove(context, ref, s),
                  ),
                SettingsRow(
                  key: const ValueKey('special-add'),
                  look: look,
                  icon: HugeIconsStroke.add01,
                  title: 'Add a special day',
                  subtitle: 'A holiday, or a day you close early',
                  onTap: () => go(
                    SpecialDayStep(businessId: businessId, branchId: branchId),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

enum _Kind { hours, whole, closed }

/// The three ways a day can be, and the times when it has them.
class _DayAnswer extends StatelessWidget {
  const _DayAnswer({
    required this.tone,
    required this.look,
    required this.kind,
    required this.from,
    required this.until,
    required this.onChanged,
  });

  final AzTwoTone tone;
  final SettingsLook look;
  final _Kind? kind;
  final String from;
  final String until;
  final void Function(_Kind kind, String from, String until) onChanged;

  Widget _time(
    BuildContext context,
    String key,
    String title,
    String at,
    ValueChanged<String> set,
  ) => SettingsRow(
    key: ValueKey(key),
    look: look,
    icon: HugeIconsStroke.clock01,
    title: title,
    value: at,
    onTap: () async {
      final chosen = await askTime(context, at);
      if (chosen != null) set(chosen);
    },
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (one, title, words) in const [
        (_Kind.hours, 'Open', ''),
        (_Kind.whole, 'Open all day and night', ''),
        (_Kind.closed, 'Closed', ''),
      ])
        ChoiceCard(
          key: ValueKey('day-${one.name}'),
          tone: tone,
          title: title,
          words: words,
          chosen: kind == one,
          onTap: () => onChanged(one, from, until),
        ),
      if (kind == _Kind.hours)
        SettingsCard(
          tone: tone,
          children: [
            _time(
              context,
              'day-from',
              'From',
              from,
              (t) => onChanged(_Kind.hours, t, until),
            ),
            _time(
              context,
              'day-until',
              until.compareTo(from) < 0 ? 'Until, after midnight' : 'Until',
              until,
              (t) => onChanged(_Kind.hours, from, t),
            ),
          ],
        ),
    ],
  );
}

mixin _OneDay<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  _Kind? kind;
  String from = '08:00';
  String until = '20:00';

  void startWith(String? hours) {
    if (hours == null) return;
    kind = switch (hours) {
      closedDay => _Kind.closed,
      wholeDay => _Kind.whole,
      _ => _Kind.hours,
    };
    final (a, b) = splitHours(kind == _Kind.hours ? hours : null);
    if (a != null && b != null) {
      from = a.padLeft(5, '0');
      until = b.padLeft(5, '0');
    }
  }

  void answered(_Kind k, String a, String b) => setState(() {
    kind = k;
    from = a;
    until = b;
  });

  /// Null while there is no whole answer.
  String? get hours => switch (kind) {
    null => null,
    _Kind.closed => closedDay,
    _Kind.whole => wholeDay,
    _Kind.hours => from == until ? null : '$from-$until',
  };
}

class DayStep extends ConsumerStatefulWidget {
  const DayStep({
    super.key,
    required this.businessId,
    required this.branch,
    required this.day,
  });

  final String businessId;
  final Branch branch;
  final String day;

  @override
  ConsumerState<DayStep> createState() => _DayStepState();
}

class _DayStepState extends ConsumerState<DayStep> with SavesOnce, _OneDay {
  /// With no hours yet, one answer fills the whole week.
  late final Set<String> _days = widget.branch.week.isEmpty
      ? {...weekDays}
      : {widget.day};

  @override
  void initState() {
    super.initState();
    startWith(widget.branch.week[widget.day]);
    if (widget.branch.week.isEmpty) kind = _Kind.hours;
  }

  static String _short(String day) => weekDayNames[day]!.substring(0, 3);

  void _save() {
    final said = hours;
    if (said == null || _days.isEmpty) return;
    save(
      () => ref.read(placeApiProvider(widget.businessId)).changeBranch(
        widget.branch.id,
        {
          'operatingHours': {
            ...widget.branch.week,
            for (final d in _days) d: said,
          },
        },
      ),
      after: () => readPlaceAgain(ref, widget.businessId),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: SettingsPage(
      title: widget.branch.name,
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StepQuestion(
            _days.length == 1
                ? 'When are you open on ${weekDayNames[_days.single]}?'
                : 'When are you open?',
            look: look,
            under: 'Choose every day that is the same.',
            error:
                error ??
                (kind == _Kind.hours && from == until
                    ? 'You open and close at the same time.'
                    : null),
            errorKey: const ValueKey('day-error'),
          ),
          StepChips(
            tone: tone,
            keyName: 'on',
            all: [for (final d in weekDays) _short(d)],
            chosen: (s) => _days.any((d) => _short(d) == s),
            onTap: (s) => setState(() {
              final day = weekDays.firstWhere((d) => _short(d) == s);
              if (!_days.remove(day)) _days.add(day);
            }),
          ),
          const SizedBox(height: 14),
          _DayAnswer(
            tone: tone,
            look: look,
            kind: kind,
            from: from,
            until: until,
            onChanged: answered,
          ),
          StepButtons(
            nextKey: const ValueKey('day-save'),
            look: look,
            label: 'Save',
            busy: busy,
            onNext: hours == null || _days.isEmpty ? null : _save,
          ),
        ],
      ),
    ),
  );
}

class SpecialDayStep extends ConsumerStatefulWidget {
  const SpecialDayStep({
    super.key,
    required this.businessId,
    required this.branchId,
  });

  final String businessId;
  final String branchId;

  @override
  ConsumerState<SpecialDayStep> createState() => _SpecialDayStepState();
}

class _SpecialDayStepState extends ConsumerState<SpecialDayStep>
    with SavesOnce, _OneDay {
  DateTime? _day;

  Future<void> _choose() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final day = await showDatePicker(
      context: context,
      initialDate: _day ?? today,
      firstDate: today,
      lastDate: DateTime(today.year + 1, today.month, today.day),
    );
    if (day != null && mounted) setState(() => _day = day);
  }

  void _save() {
    final said = hours;
    final day = _day;
    if (said == null || day == null) return;
    save(
      () => ref
          .read(placeApiProvider(widget.businessId))
          .addSpecialDay(widget.branchId, day, said),
      done: said == closedDay
          ? 'Closed on ${dayWords(day)}.'
          : '${hoursWords(said)} on ${dayWords(day)}.',
      after: () => readPlaceAgain(ref, widget.businessId),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: SettingsPage(
      title: 'A special day',
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StepQuestion(
            _day == null ? 'Which day?' : 'And on that day?',
            look: look,
            error: error,
            errorKey: const ValueKey('special-error'),
          ),
          SettingsCard(
            tone: tone,
            children: [
              SettingsRow(
                key: const ValueKey('special-day'),
                look: look,
                icon: HugeIconsStroke.calendar03,
                title: 'Day',
                value: _day == null ? 'Choose' : dayWords(_day!),
                onTap: busy ? null : _choose,
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (_day != null)
            _DayAnswer(
              tone: tone,
              look: look,
              kind: kind,
              from: from,
              until: until,
              onChanged: answered,
            ),
          StepButtons(
            nextKey: const ValueKey('special-save'),
            look: look,
            label: 'Save',
            busy: busy,
            onNext: _day == null || hours == null ? null : _save,
          ),
        ],
      ),
    ),
  );
}
