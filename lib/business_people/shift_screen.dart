// lib/business_people/shift_screen.dart
// =============================================================================
// ONE SHIFT: who, when, how it goes, and only what can still be done with it.
//
//   planned, not over    other times, somebody else, taken off
//   planned, over        they did not come
//   running              they left without ending it
//
// Each act is asked once on its own page and is said only after the server
// answered.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_people/people_bits.dart';
import 'package:azaman/business_people/people_data.dart';
import 'package:azaman/business_people/shift_steps.dart';
import 'package:azaman/business_people/shifts_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

final _dayWords = DateFormat('EEEE d MMMM');

enum _Act { time, give, left, missed, off }

class ShiftScreen extends ConsumerWidget {
  const ShiftScreen({super.key, required this.businessId, required this.shift});

  final String businessId;
  final Shift shift;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(azClockProvider)().toLocal();
    final hands = ref.watch(handsProvider(businessId)).valueOrNull;
    final branches = branchNames(ref, businessId);
    final s = shift;
    final over = now.isAfter(s.end);
    final mayChange = hands?.can('shifts.update') ?? false;
    final mayRemove = hands?.can('shifts.delete') ?? false;

    Future<void> go(_Act act) async {
      final done = await pushWithHorizontalTransition<Object?>(
        context,
        _ShiftAct(businessId: businessId, shift: s, act: act),
      );
      // What is shown here is no longer true: back to the day.
      if (done == true && context.mounted) Navigator.of(context).pop();
    }

    return SettingsPage(
      title: 'Shift',
      upper: (context, tone, look) => Column(
        children: [
          PersonPicture(
            name: s.name,
            picture: s.picture,
            size: 76,
            quiet: s.open,
          ),
          const SizedBox(height: 12),
          Text(
            s.open ? '${s.name}, who left' : s.name,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: tone.upper.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            [
              _dayWords.format(s.start),
              timeWords(s.start, s.end),
              if (branches.length > 1) ?branches[s.branchId],
              ?s.words(now),
            ].join('\n'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: look.upperQuietInk,
              fontSize: 14,
              height: 1.45,
            ),
          ),
        ],
      ),
      lower: (context, tone, look) {
        final acts = [
          if (mayChange && s.planned && !over) ...[
            SettingsRow(
              key: const ValueKey('shift-time'),
              look: look,
              icon: HugeIconsStroke.clock01,
              title: 'Change the time',
              onTap: () => go(_Act.time),
            ),
            SettingsRow(
              key: const ValueKey('shift-give'),
              look: look,
              icon: HugeIconsStroke.userSwitch,
              title: s.open
                  ? 'Give it to somebody'
                  : 'Give it to somebody else',
              onTap: () => go(_Act.give),
            ),
          ],
          if (mayChange && s.planned && over && !s.open)
            SettingsRow(
              key: const ValueKey('shift-missed'),
              look: look,
              icon: HugeIconsStroke.userRemove01,
              title: 'They did not come',
              onTap: () => go(_Act.missed),
            ),
          if (mayChange && s.running)
            SettingsRow(
              key: const ValueKey('shift-left'),
              look: look,
              icon: HugeIconsStroke.logout01,
              title: 'They left without ending it',
              onTap: () => go(_Act.left),
            ),
          if (mayRemove && s.planned)
            SettingsRow(
              key: const ValueKey('shift-off'),
              look: look,
              icon: HugeIconsStroke.delete02,
              danger: true,
              title: 'Take this shift off',
              onTap: () => go(_Act.off),
            ),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 16),
            SettingsCard(
              tone: tone,
              children: [
                if (s.cameAt case final at?)
                  SettingsRow(
                    look: look,
                    icon: HugeIconsStroke.login01,
                    title: 'Started',
                    value: clockWords(at),
                  ),
                if (s.leftAt case final at?)
                  SettingsRow(
                    look: look,
                    icon: HugeIconsStroke.logout01,
                    title: 'Ended',
                    value: clockWords(at),
                  ),
                SettingsRow(
                  look: look,
                  icon: HugeIconsStroke.coffee01,
                  title: 'Break',
                  value: s.breakMinutes == 0 ? 'None' : '${s.breakMinutes} min',
                ),
              ],
            ),
            if (acts.isNotEmpty) ...[
              const SizedBox(height: 14),
              SettingsCard(tone: tone, children: acts),
            ],
            const SizedBox(height: 12),
          ],
        );
      },
    );
  }
}

class _ShiftAct extends ConsumerStatefulWidget {
  const _ShiftAct({
    required this.businessId,
    required this.shift,
    required this.act,
  });

  final String businessId;
  final Shift shift;
  final _Act act;

  @override
  ConsumerState<_ShiftAct> createState() => _ShiftActState();
}

class _ShiftActState extends ConsumerState<_ShiftAct>
    with SavesOnce<_ShiftAct> {
  late String _from = clockWords(widget.shift.start);
  late String _to = clockWords(widget.shift.end);
  String? _left;
  Person? _new;

  Shift get _s => widget.shift;
  ShiftsApi get _api => ref.read(shiftsApiProvider(widget.businessId));
  String get _when =>
      '${_dayWords.format(_s.start)}, ${timeWords(_s.start, _s.end)}';

  Future<void> _do(Future<void> Function() act, String done) async {
    void read() => ref.invalidate(shiftWeekProvider);
    await save(act, done: done, after: read);
    // A refusal can mean that somebody else changed the week.
    if (mounted && error != null) read();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: SettingsPage(
      title: 'Shift',
      lower: (context, tone, look) => switch (widget.act) {
        _Act.time => _time(tone, look),
        _Act.give => _give(tone, look),
        _Act.left => _leftAt(tone, look),
        _Act.missed => _sure(
          look,
          '${_s.name} did not come?',
          '$_when. It is kept with their shifts.',
          'They did not come',
          () => _do(() => _api.didNotCome(_s), 'Written down.'),
        ),
        _Act.off => _sure(
          look,
          _s.open ? 'Take this shift off?' : 'Take ${_s.name} off this shift?',
          _s.open ? _when : '$_when. They are told.',
          'Take it off',
          () => _do(() => _api.takeOff(_s), 'The shift is off.'),
        ),
      },
    ),
  );

  Widget _question(SettingsLook look, String text, String under) =>
      StepQuestion(
        text,
        look: look,
        under: under,
        error: error,
        errorKey: const ValueKey('shift-error'),
      );

  Widget _button(SettingsLook look, String label, VoidCallback? onNext) =>
      StepButtons(
        nextKey: const ValueKey('shift-save'),
        look: look,
        label: label,
        busy: busy,
        onNext: onNext,
      );

  Widget _sure(
    SettingsLook look,
    String question,
    String under,
    String label,
    VoidCallback act,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [_question(look, question, under), _button(look, label, act)],
  );

  Widget _time(AzTwoTone tone, SettingsLook look) {
    final (start, end) = hoursOn(_s.day, _from, _to);
    final same = start == _s.start && end == _s.end;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _question(look, 'From when to when?', _dayWords.format(_s.start)),
        HoursCard(
          tone: tone,
          look: look,
          from: _from,
          to: _to,
          onFrom: (t) => setState(() => _from = t),
          onTo: (t) => setState(() => _to = t),
        ),
        _button(
          look,
          'Change the time',
          same
              ? null
              : () => _do(
                  () => _api.move(_s, start, end),
                  _s.open
                      ? 'The time was changed.'
                      : 'The time was changed. ${_s.name} has been told.',
                ),
        ),
      ],
    );
  }

  Widget _give(AzTwoTone tone, SettingsLook look) {
    final team = ref.watch(peopleProvider(widget.businessId));
    final words = ref.watch(teamWordsProvider(widget.businessId)).valueOrNull;
    final all = team.valueOrNull;
    if (all == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: team.hasError
            ? SettingsProblem(
                tone: tone,
                text: plainError(team.error),
                onRetry: () =>
                    ref.invalidate(peopleProvider(widget.businessId)),
              )
            : const Center(child: AzTurning(size: 26)),
      );
    }
    final people = [
      for (final p in plannable(all))
        if (p.id != _s.personId) p,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _question(
          look,
          'Who works it?',
          people.isEmpty ? 'There is nobody else to give it to.' : _when,
        ),
        for (final p in people)
          ChoiceCard(
            key: ValueKey('who-${p.id}'),
            tone: tone,
            title: p.name,
            words: words?.jobLabel(p.role) ?? '',
            chosen: _new?.id == p.id,
            onTap: () => setState(() => _new = p),
          ),
        _button(
          look,
          'Give it to them',
          _new == null
              ? null
              : () => _do(
                  () => _api.give(_s, _new!.id),
                  '${_new!.name} has the shift now, and has been told.',
                ),
        ),
      ],
    );
  }

  Widget _leftAt(AzTwoTone tone, SettingsLook look) {
    final came = _s.cameAt ?? _s.start;
    DateTime? at;
    if (_left case final time?) {
      at = clockOn(dayOf(came), time);
      if (!at.isAfter(came)) at = clockOn(dayAfter(dayOf(came), 1), time);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _question(
          look,
          'When did ${_s.name} leave?',
          'They started at ${clockWords(came)}, and were planned until '
              '${clockWords(_s.end)}. Their pay counts to the time you give.',
        ),
        SettingsCard(
          tone: tone,
          children: [
            SettingsRow(
              key: const ValueKey('left-time'),
              look: look,
              icon: HugeIconsStroke.clock01,
              title: 'They left at',
              subtitle: at != null && dayOf(at) != dayOf(came)
                  ? 'The next day'
                  : null,
              value: _left ?? 'Choose',
              onTap: () async {
                final time = await askTime(
                  context,
                  _left ?? clockWords(_s.end),
                );
                if (time != null && mounted) setState(() => _left = time);
              },
            ),
          ],
        ),
        _button(
          look,
          'End the shift',
          at == null
              ? null
              : () => _do(
                  () => _api.endedAt(_s, at!),
                  'The shift ended at $_left.',
                ),
        ),
      ],
    );
  }
}
