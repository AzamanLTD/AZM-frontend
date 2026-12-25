// lib/business_ride/paper_steps.dart
// =============================================================================
// A VEHICLE'S PAPER: which one, then the day it ends. Azaman reminds the owner
// 30, 7 and 1 day before. Renewing asks only for the new day.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_ride/vehicle_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class PaperSteps extends ConsumerStatefulWidget {
  const PaperSteps.add({
    super.key,
    required this.businessId,
    required this.vehicleId,
  }) : paper = null;

  const PaperSteps.renew({
    super.key,
    required this.businessId,
    required this.vehicleId,
    required Paper this.paper,
  });

  final String businessId;
  final String vehicleId;
  final Paper? paper;

  @override
  ConsumerState<PaperSteps> createState() => _PaperStepsState();
}

class _PaperStepsState extends ConsumerState<PaperSteps> {
  static final _said = DateFormat('EEEE d MMMM yyyy');
  static final _sent = DateFormat('yyyy-MM-dd');

  late String? _kind = widget.paper?.kind;
  final _label = TextEditingController();
  late DateTime? _ends = widget.paper?.ends;
  late bool _asksDay = widget.paper != null;
  bool _busy = false;
  bool _removing = false;
  String? _error;

  bool get _adding => widget.paper == null;
  bool get _kindReady =>
      _kind != null && (_kind != 'OTHER' || _label.text.trim().isNotEmpty);

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  void _toDay() {
    if (_kindReady) setState(() => _asksDay = true);
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _ends != null && _ends!.isAfter(now)
          ? _ends!
          : DateTime(now.year + 1, now.month, now.day),
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 15),
      helpText: 'The day it ends',
    );
    if (day == null || !mounted) return;
    setState(() {
      _ends = day;
      _error = null;
    });
  }

  Future<void> _do(
    Future<void> Function(VehicleApi api) act,
    String done,
  ) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await act(ref.read(vehicleApiProvider(widget.businessId)));
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      setState(() {
        _busy = false;
        _removing = false;
        _error = plainError(e);
      });
      return;
    }
    if (!mounted) return;
    AzamanHaptics.confirm();
    say(context, done);
    Navigator.of(context).pop();
  }

  void _save() {
    final ends = _ends;
    if (_busy || ends == null) return;
    final day = _sent.format(ends);
    final label = _label.text.trim();
    _do(
      (api) => _adding
          ? api.addPaper(
              widget.vehicleId,
              kind: _kind!,
              endsOn: day,
              label: label.isEmpty ? null : label,
            )
          : api.renewPaper(widget.vehicleId, widget.paper!.id, day),
      'Saved. We remind you before it ends.',
    );
  }

  Future<void> _remove() async {
    if (_busy) return;
    final yes = await AzamanConfirmSheet.show(
      context,
      title: 'Remove ${widget.paper!.name}?',
      message: 'We stop reminding you about it.',
      confirmLabel: 'Remove',
      cancelLabel: 'Keep it',
    );
    if (yes != true || !mounted) return;
    _removing = true;
    await _do(
      (api) => api.removePaper(widget.vehicleId, widget.paper!.id),
      'The paper is removed.',
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy && (!_adding || !_asksDay),
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !_busy) setState(() => _asksDay = false);
    },
    child: SettingsPage(
      title: widget.paper?.name ?? 'Add a paper',
      lower: (context, tone, look) => StepSlider(
        step: _asksDay ? 1 : 0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _asksDay ? _day(tone, look) : _which(tone, look),
        ),
      ),
    ),
  );

  List<Widget> _which(AzTwoTone tone, SettingsLook look) => [
    StepQuestion('Which paper is it?', look: look, error: _error),
    for (final (key, label) in paperKinds)
      ChoiceCard(
        key: ValueKey('paper-kind-$key'),
        tone: tone,
        title: label,
        chosen: _kind == key,
        onTap: () => setState(() => _kind = key),
      ),
    if (_kind == 'OTHER')
      StepField(
        key: const ValueKey('paper-name'),
        tone: tone,
        look: look,
        controller: _label,
        label: 'What is it called?',
        onChanged: () => setState(() {}),
        onDone: _toDay,
      ),
    StepButtons(
      nextKey: const ValueKey('paper-next'),
      look: look,
      label: 'Next',
      onNext: _kindReady ? _toDay : null,
    ),
  ];

  List<Widget> _day(AzTwoTone tone, SettingsLook look) => [
    StepQuestion(
      _adding ? 'When does it end?' : 'When does the new one end?',
      look: look,
      error: _error,
      errorKey: const ValueKey('paper-error'),
    ),
    SettingsCard(
      tone: tone,
      children: [
        SettingsRow(
          key: const ValueKey('paper-day'),
          look: look,
          icon: HugeIconsStroke.calendar03,
          title: _ends == null ? 'Choose the day' : _said.format(_ends!),
          onTap: _pickDay,
        ),
      ],
    ),
    StepButtons(
      nextKey: const ValueKey('paper-save'),
      look: look,
      label: 'Save',
      busy: _busy && !_removing,
      onBack: _adding ? () => setState(() => _asksDay = false) : null,
      onNext: _ends == null || _ends == widget.paper?.ends ? null : _save,
    ),
    if (!_adding)
      SettingsButton(
        key: const ValueKey('paper-remove'),
        look: look,
        label: 'Remove this paper',
        busy: _removing,
        onTap: _busy ? null : _remove,
      ),
  ];
}
