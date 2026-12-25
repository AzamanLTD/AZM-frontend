// lib/business_people/job_steps.dart
// =============================================================================
// A JOB, ONE QUESTION AT A TIME
//
//   who        only when adding: their Azaman name
//   job        what they do here. Only jobs that fit this kind of business,
//              and only ones the viewer may give
//   changes    what they can now do, and what they no longer can, in words
//
// Nothing is saved before the last button, and it is said only once the server
// has answered. Used to change a job, to bring somebody back and to add one.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_people/people_bits.dart';
import 'package:azaman/business_people/people_data.dart';
import 'package:azaman/business_people/proof.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

enum _Why { change, bringBack, add }

enum _Step { who, job, changes }

class JobSteps extends ConsumerStatefulWidget {
  const JobSteps.change({
    super.key,
    required this.businessId,
    required Person this.person,
  }) : _why = _Why.change;

  const JobSteps.bringBack({
    super.key,
    required this.businessId,
    required Person this.person,
  }) : _why = _Why.bringBack;

  const JobSteps.add({super.key, required this.businessId})
    : person = null,
      _why = _Why.add;

  final String businessId;
  final Person? person;
  final _Why _why;

  @override
  ConsumerState<JobSteps> createState() => _JobStepsState();
}

class _JobStepsState extends ConsumerState<JobSteps> {
  final _name = TextEditingController();
  late _Step _step = _adding ? _Step.who : _Step.job;
  late String? _role = _changing ? widget.person!.role : null;
  bool _more = false;
  bool _busy = false;
  String? _error;

  bool get _adding => widget._why == _Why.add;
  bool get _changing => widget._why == _Why.change;
  String get _who => widget.person?.name ?? _name.text.trim();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _go(_Step step) => setState(() {
    _step = step;
    _error = null;
  });

  Set<String> get _before => _changing ? widget.person!.rights : const {};

  Future<void> _save(TeamWords words) async {
    final role = _role;
    if (_busy || role == null) return;
    final job = words.job(role)!;
    final gained = job.rights.difference(_before);
    if (reachesFar(gained) &&
        !await proveBeforeGiving(
          context,
          name: _who,
          job: '${article(job.label)} ${job.label}',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final api = ref.read(peopleApiProvider(widget.businessId));
    try {
      switch (widget._why) {
        case _Why.change:
          await api.setJob(widget.person!, role);
        case _Why.bringBack:
          await api.bringBack(widget.person!, role);
        case _Why.add:
          await api.add(_who, role);
      }
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      ref.invalidate(peopleProvider(widget.businessId));
      setState(() {
        _busy = false;
        _error = plainError(e);
        // The name was the trouble: ask for it again.
        if (_adding &&
            e is ApiException &&
            e.statusCode < 500 &&
            e.code == null) {
          _step = _Step.who;
        }
      });
      return;
    }
    if (!mounted) return;
    AzamanHaptics.confirm();
    ref.invalidate(peopleProvider(widget.businessId));
    final label = '${article(job.label)} ${job.label}';
    say(context, switch (widget._why) {
      _Why.change => '$_who is $label now. They have been told.',
      _Why.bringBack => '$_who is back, as $label. They have been told.',
      _Why.add => '$_who joined as $label. They have been told.',
    });
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final hands = ref.watch(handsProvider(widget.businessId));
    final words = ref.watch(teamWordsProvider(widget.businessId));
    final ready = hands.valueOrNull != null && words.valueOrNull != null;
    return PopScope(
      canPop: !_busy,
      child: SettingsPage(
        title: _adding ? 'Add a person' : widget.person!.name,
        lower: (context, tone, look) => !ready
            ? Padding(
                padding: const EdgeInsets.only(top: 16),
                child: hands.hasError || words.hasError
                    ? SettingsProblem(
                        tone: tone,
                        text: plainError(hands.error ?? words.error),
                        onRetry: () {
                          ref.invalidate(handsProvider(widget.businessId));
                          ref.invalidate(teamWordsProvider(widget.businessId));
                        },
                      )
                    : const Center(child: AzTurning(size: 26)),
              )
            : StepSlider(
                step: _step.index,
                child: switch (_step) {
                  _Step.who => _whoStep(tone, look),
                  _Step.job => _jobStep(
                    tone,
                    look,
                    hands.requireValue,
                    words.requireValue,
                  ),
                  _Step.changes => _changesStep(tone, look, words.requireValue),
                },
              ),
      ),
    );
  }

  Widget _question(SettingsLook look, String text, [String? under]) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 18, 4, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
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
        if (under != null)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(
              under,
              style: TextStyle(
                color: look.groundInk,
                fontSize: 14,
                height: 1.4,
              ),
            ),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                key: const ValueKey('job-error'),
                style: TextStyle(
                  color: look.danger,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _whoStep(AzTwoTone tone, SettingsLook look) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _question(
        look,
        'Who is it?',
        'Their Azaman name, the one after the @. They need an account first.',
      ),
      TextField(
        key: const ValueKey('job-name'),
        controller: _name,
        autofocus: true,
        autocorrect: false,
        textInputAction: TextInputAction.next,
        onChanged: (_) => setState(() {}),
        onSubmitted: (v) {
          if (v.trim().isNotEmpty) _go(_Step.job);
        },
        style: TextStyle(color: look.ink, fontSize: 17),
        cursorColor: look.ink,
        decoration: InputDecoration(
          prefixText: '@ ',
          prefixStyle: TextStyle(color: look.quietInk, fontSize: 17),
          labelText: 'Azaman name',
          labelStyle: TextStyle(color: look.quietInk),
          filled: true,
          fillColor: tone.lowerCard,
          border: const OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(24)),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      StepButtons(
        nextKey: const ValueKey('job-next'),
        look: look,
        label: 'Next',
        onNext: _name.text.trim().isEmpty ? null : () => _go(_Step.job),
      ),
    ],
  );

  Widget _jobStep(
    AzTwoTone tone,
    SettingsLook look,
    Hands hands,
    TeamWords words,
  ) {
    final mine = [
      for (final j in words.jobs)
        if (hands.holdsAll(j.rights)) j,
    ];
    final fit = [
      for (final j in mine)
        if (j.fits(hands.kind)) j,
    ];
    final rest = [
      for (final j in mine)
        if (!j.fits(hands.kind)) j,
    ];
    // Jobs made for this kind of business come before the ones for all.
    fit.sort(
      (a, b) => (a.suits == null ? 1 : 0).compareTo(b.suits == null ? 1 : 0),
    );
    final before = _changing ? widget.person!.role : null;
    Widget card(JobWords j) => ChoiceCard(
      key: ValueKey('job-${j.role}'),
      tone: tone,
      title: j.label,
      words: j.sentence,
      note: j.role == before ? 'Now' : null,
      chosen: j.role == _role,
      onTap: () => setState(() => _role = j.role),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _question(look, switch (widget._why) {
          _Why.bringBack => 'What will $_who do now?',
          _ => 'What is $_who’s job?',
        }),
        for (final j in fit) card(j),
        if (_more)
          for (final j in rest) card(j)
        else if (rest.isNotEmpty)
          SettingsButton(
            key: const ValueKey('job-more'),
            look: look,
            label: 'More jobs',
            icon: HugeIconsStroke.arrowDown01,
            onTap: () => setState(() => _more = true),
          ),
        StepButtons(
          nextKey: const ValueKey('job-next'),
          look: look,
          label: 'Next',
          onBack: _adding ? () => _go(_Step.who) : null,
          onNext: _role == null || _role == before
              ? null
              : () => _go(_Step.changes),
        ),
      ],
    );
  }

  Widget _changesStep(AzTwoTone tone, SettingsLook look, TeamWords words) {
    final job = words.job(_role!)!;
    final changes = words.changesBetween(_before, job.rights);
    final byHand =
        _changing &&
        !words
            .changesBetween(
              words.job(widget.person!.role)?.rights ?? _before,
              _before,
            )
            .isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _question(
          look,
          _changing
              ? '$_who becomes ${article(job.label)} ${job.label}'
              : '$_who as ${article(job.label)} ${job.label}',
          byHand
              ? 'What you changed for them by hand is replaced by the usual '
                    'for this job.'
              : null,
        ),
        if (changes.isEmpty)
          SettingsNote('What they can do stays the same.', look: look)
        else
          ChangesView(
            tone: tone,
            changes: changes,
            gainTitle: _changing ? 'They can now' : 'They can',
          ),
        StepButtons(
          nextKey: const ValueKey('job-save'),
          look: look,
          label: switch (widget._why) {
            _Why.change => 'Make the change',
            _Why.bringBack => 'Bring back',
            _Why.add => 'Add',
          },
          busy: _busy,
          onBack: () => _go(_Step.job),
          onNext: () => _save(words),
        ),
      ],
    );
  }
}
