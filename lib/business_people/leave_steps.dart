// lib/business_people/leave_steps.dart
// =============================================================================
// PAUSE OR REMOVE
//
// First the choice, then what it does to this person, counted by the server
// (their shifts, their phone at the till, what waits), then the act. A pause is
// quick and can be taken back. A removal asks who is holding the phone.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_people/people_bits.dart';
import 'package:azaman/business_people/people_data.dart';
import 'package:azaman/business_people/proof.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

enum _Step { choose, why, confirm }

class LeaveSteps extends ConsumerStatefulWidget {
  const LeaveSteps({super.key, required this.businessId, required this.person});

  final String businessId;
  final Person person;

  @override
  ConsumerState<LeaveSteps> createState() => _LeaveStepsState();
}

class _LeaveStepsState extends ConsumerState<LeaveSteps> {
  static const _reasons = ['Left by themselves', 'Season over', 'Let go'];

  /// Somebody paused can only be removed.
  late final bool _onlyRemove = widget.person.state == PersonState.paused;
  late bool? _pause = _onlyRemove ? false : null;
  late _Step _step = _onlyRemove ? _Step.why : _Step.choose;
  String? _reason;
  LeaveEffect? _effect;
  bool _busy = false;
  String? _error;

  PeopleApi get _api => ref.read(peopleApiProvider(widget.businessId));

  Future<void> _ask() async {
    setState(() {
      _step = _Step.confirm;
      _effect = null;
      _error = null;
    });
    try {
      final effect = await _api.effect(widget.person, pause: _pause!);
      if (mounted) setState(() => _effect = effect);
    } catch (e) {
      if (mounted) setState(() => _error = plainError(e));
    }
  }

  Future<void> _do() async {
    if (_busy || _effect == null) return;
    final p = widget.person, pause = _pause!;
    if (!pause && !await proveBeforeRemoving(context, p.name)) return;
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      pause ? await _api.pause(p) : await _api.remove(p, reason: _reason);
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      // After a lost answer only the server knows: the page behind reads again.
      ref.invalidate(peopleProvider(widget.businessId));
      setState(() {
        _busy = false;
        _error = plainError(e);
      });
      return;
    }
    if (!mounted) return;
    AzamanHaptics.confirm();
    ref.invalidate(peopleProvider(widget.businessId));
    say(
      context,
      pause
          ? '${p.name} is paused. You can let them work again here.'
          : '${p.name} no longer works here. You can bring them back later.',
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: SettingsPage(
      title: widget.person.name,
      lower: (context, tone, look) => StepSlider(
        step: _step.index,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: switch (_step) {
            _Step.choose => _choose(tone, look),
            _Step.why => _why(tone, look),
            _Step.confirm => _confirm(tone, look),
          },
        ),
      ),
    ),
  );

  Widget _title(SettingsLook look, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 18, 4, 14),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: TextStyle(
          color: look.ink,
          fontSize: 21,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
      ),
    ),
  );

  List<Widget> _choose(AzTwoTone tone, SettingsLook look) => [
    _title(look, 'What do you want to do?'),
    ChoiceCard(
      key: const ValueKey('leave-pause'),
      tone: tone,
      title: 'Pause for now',
      words: 'They cannot work here until you let them.',
      chosen: _pause == true,
      onTap: () => setState(() => _pause = true),
    ),
    ChoiceCard(
      key: const ValueKey('leave-remove'),
      tone: tone,
      title: 'Remove from the team',
      words: 'They no longer work here. You can bring them back later.',
      chosen: _pause == false,
      onTap: () => setState(() => _pause = false),
    ),
    StepButtons(
      nextKey: const ValueKey('leave-next'),
      look: look,
      label: 'Next',
      onNext: _pause == null
          ? null
          : _pause!
          ? _ask
          : () => setState(() => _step = _Step.why),
    ),
  ];

  List<Widget> _why(AzTwoTone tone, SettingsLook look) => [
    _title(look, 'Why does ${widget.person.name} leave?'),
    for (final r in _reasons)
      ChoiceCard(
        key: ValueKey('leave-why-$r'),
        tone: tone,
        title: r,
        chosen: _reason == r,
        onTap: () => setState(() => _reason = r),
      ),
    SettingsNote('Only people who see the record can read this.', look: look),
    StepButtons(
      nextKey: const ValueKey('leave-next'),
      look: look,
      label: _reason == null ? 'Skip' : 'Next',
      onBack: _onlyRemove ? null : () => setState(() => _step = _Step.choose),
      onNext: _ask,
    ),
  ];

  List<Widget> _confirm(AzTwoTone tone, SettingsLook look) {
    final pause = _pause!;
    final effect = _effect;
    return [
      _title(
        look,
        pause
            ? 'Pause ${widget.person.name}?'
            : 'Remove ${widget.person.name}?',
      ),
      if (effect == null && _error == null)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 30),
          child: Center(child: AzTurning(size: 24)),
        ),
      if (effect != null)
        SettingsCard(
          tone: tone,
          dividers: false,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final s in effect.sentences(pause: pause))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Text(
                        s,
                        style: TextStyle(
                          color: look.ink,
                          fontSize: 15,
                          height: 1.35,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
          child: Semantics(
            liveRegion: true,
            child: Text(
              _error!,
              key: const ValueKey('leave-error'),
              style: TextStyle(
                color: look.danger,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                height: 1.4,
              ),
            ),
          ),
        ),
      StepButtons(
        nextKey: const ValueKey('leave-do'),
        look: look,
        label: effect == null && _error != null
            ? 'Try again'
            : pause
            ? 'Pause'
            : 'Remove',
        busy: _busy,
        onBack: () => setState(() => _step = pause ? _Step.choose : _Step.why),
        onNext: effect != null
            ? _do
            : _error != null
            ? _ask
            : null,
      ),
    ];
  }
}
