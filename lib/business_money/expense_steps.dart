// lib/business_money/expense_steps.dart
// =============================================================================
// WRITING DOWN AN EXPENSE, ONE QUESTION AT A TIME
//
//   how much
//   what for      a short list; "Something else" asks for words
//   more          the day, a few words and a picture of the paper, all of
//                 which may be left as they are
//
// The expense is written first and the picture sent after it, so a picture
// that does not arrive never loses the expense: its page opens, where the
// picture can be tried again.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import 'package:azaman/business_kit/business_api.dart' show cedis;
import 'package:azaman/business_kit/paper_photo.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_money/money_data.dart';
import 'package:azaman/business_sales/sales_data.dart'
    show ghanaDay, salesProvider;
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/receipt_request.dart' show receiptSubtype;
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// Everything that shows what went out is read again.
void readMoneyAgain(WidgetRef ref) => ref
  ..invalidate(monthMoneyProvider)
  ..invalidate(spendingProvider)
  ..invalidate(salesProvider);

/// The bytes of a picture somebody takes or chooses. Null when they did not;
/// throws in words when the server could not take it.
Future<Uint8List?> photographExpense(
  BuildContext context,
  Photograph photograph,
) async {
  final source = await askPaperSource(context, 'A picture of the paper');
  if (source == null || !context.mounted) return null;
  final bytes = await (await photograph(context, source))?.readAsBytes();
  if (bytes != null && receiptSubtype(bytes) == null) {
    throw const FormatException('Choose a JPEG or PNG picture up to 3 MB.');
  }
  return bytes;
}

/// What the page leaves with; [look] when something about it wants a look.
typedef WrittenDown = ({Expense expense, bool look});

enum _Step { amount, kind, more }

class ExpenseSteps extends ConsumerStatefulWidget {
  const ExpenseSteps({
    super.key,
    required this.businessId,
    required this.kinds,
    this.photograph = pickPaper,
  });

  final String businessId;
  final List<SpendKind> kinds;
  final Photograph photograph;

  @override
  ConsumerState<ExpenseSteps> createState() => _ExpenseStepsState();
}

class _ExpenseStepsState extends ConsumerState<ExpenseSteps> {
  final _localId = const Uuid().v4();
  final _amount = TextEditingController(), _note = TextEditingController();
  _Step _step = _Step.amount;
  SpendKind? _kind;
  late DateTime _day = _today;
  Uint8List? _photo;
  bool _busy = false;
  String? _error;

  DateTime get _today => ghanaDay(ref.read(azClockProvider)());
  String? get _cedis => switch (twoPlaces(_amount.text)) {
    null => null,
    final a when RegExp(r'^0*\.00$').hasMatch(a) => null,
    final a => a,
  };

  /// The server asks for words with "Something else".
  bool get _needsWords => _kind?.key == 'OTHER';
  bool get _ready => !_needsWords || _note.text.trim().isNotEmpty;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _go(_Step step) {
    FocusScope.of(context).unfocus();
    setState(() {
      _step = step;
      _error = null;
    });
  }

  Future<void> _save() async {
    if (_busy || !_ready) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    final api = ref.read(moneyApiProvider(widget.businessId));
    final asked = NewExpense(
      localId: _localId,
      amount: _cedis!,
      kind: _kind!.key,
      day: _day,
      note: _note.text.trim().isEmpty ? null : _note.text.trim(),
    );
    final Expense written;
    try {
      written = await api.write(asked);
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      setState(() {
        _busy = false;
        _error = plainError(e);
      });
      return;
    }
    // A first try may have been written and only its answer lost. Then what
    // stands in the books is what was asked then, and it is shown as it is.
    final earlier =
        written.amount != asked.amount || written.name != _kind!.name;
    String? unsent;
    if (_photo case final photo? when !earlier) {
      try {
        await api.sendPhoto(written.id, photo);
      } catch (e) {
        unsent = plainError(e);
      }
    }
    if (!mounted) return;
    readMoneyAgain(ref);
    final well = !earlier && unsent == null;
    well ? AzamanHaptics.confirm() : AzamanHaptics.warn();
    say(
      context,
      well
          ? 'Written down: ${cedis(written.amount)}.'
          : earlier
          ? 'Your first try had arrived. This is what was written down.'
          : 'The expense is written down. The picture was not sent. $unsent',
      problem: !well,
    );
    Navigator.of(context).pop<WrittenDown>((expense: written, look: !well));
  }

  Future<void> _pickDay() async {
    final day = await showDatePicker(
      context: context,
      initialDate: DateTime(_day.year, _day.month, _day.day),
      firstDate: DateTime(_today.year - 1),
      lastDate: DateTime(_today.year, _today.month, _today.day),
      helpText: 'The day it was paid',
    );
    if (day == null || !mounted) return;
    setState(() => _day = DateTime.utc(day.year, day.month, day.day));
  }

  Future<void> _pickPhoto() async {
    try {
      final bytes = await photographExpense(context, widget.photograph);
      if (bytes != null && mounted) {
        setState(() {
          _photo = bytes;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = plainError(e));
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy && _step == _Step.amount,
    onPopInvokedWithResult: (left, _) {
      if (!left && !_busy) _go(_Step.values[_step.index - 1]);
    },
    child: SettingsPage(
      title: 'Expense',
      lower: (context, tone, look) => StepSlider(
        step: _step.index,
        child: switch (_step) {
          _Step.amount => _amountStep(tone, look),
          _Step.kind => _kindStep(tone, look),
          _Step.more => _moreStep(tone, look),
        },
      ),
    ),
  );

  Widget _amountStep(AzTwoTone tone, SettingsLook look) {
    void next() {
      if (_cedis != null) _go(_Step.kind);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepQuestion('How much did you pay?', look: look),
        StepField(
          key: const ValueKey('expense-amount'),
          tone: tone,
          look: look,
          controller: _amount,
          label: 'Amount',
          prefix: 'GH₵ ',
          size: 24,
          autofocus: true,
          keyboard: const TextInputType.numberWithOptions(decimal: true),
          only: [cedisTyped],
          onChanged: () => setState(() {}),
          onDone: next,
        ),
        StepButtons(
          nextKey: const ValueKey('expense-next'),
          look: look,
          label: 'Next',
          onNext: _cedis == null ? null : next,
        ),
      ],
    );
  }

  Widget _kindStep(AzTwoTone tone, SettingsLook look) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      StepQuestion('What was it for?', look: look),
      for (final k in widget.kinds)
        ChoiceCard(
          key: ValueKey('kind-${k.key}'),
          tone: tone,
          title: k.name,
          words: k.key == 'GOODS'
              ? 'A restock is already written down by itself'
              : '',
          chosen: _kind == k,
          onTap: () {
            _kind = k;
            _go(_Step.more);
          },
        ),
      // A tap answers and goes on; the button is for whoever came back.
      if (_kind != null)
        StepButtons(
          nextKey: const ValueKey('expense-next'),
          look: look,
          label: 'Next',
          onBack: () => _go(_Step.amount),
          onNext: () => _go(_Step.more),
        ),
    ],
  );

  Widget _moreStep(AzTwoTone tone, SettingsLook look) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      StepQuestion(
        '${cedis(_cedis)} for ${_kind!.name.toLowerCase()}',
        look: look,
        error: _error,
        errorKey: const ValueKey('expense-error'),
      ),
      StepField(
        key: const ValueKey('expense-note'),
        tone: tone,
        look: look,
        controller: _note,
        label: _needsWords ? 'What was it?' : 'A few words, if you like',
        only: [LengthLimitingTextInputFormatter(200)],
        onChanged: () => setState(() {}),
        onDone: () {},
      ),
      const SizedBox(height: 12),
      SettingsCard(
        tone: tone,
        children: [
          SettingsRow(
            key: const ValueKey('expense-day'),
            look: look,
            icon: HugeIconsStroke.calendar03,
            title: 'Day',
            value: switch (_today.difference(_day).inDays) {
              0 => 'Today',
              1 => 'Yesterday',
              _ => DateFormat('EEE d MMM').format(_day),
            },
            onTap: _busy ? null : _pickDay,
          ),
          SettingsRow(
            key: const ValueKey('expense-photo'),
            look: look,
            icon: HugeIconsStroke.camera01,
            title: _photo == null
                ? 'Add a picture of the paper'
                : 'Picture of the paper',
            subtitle: _photo == null
                ? 'Only people here who may see the money can open it'
                : 'Tap to take another one',
            trailing: _photo == null
                ? null
                : ClipRSuperellipse(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.memory(
                      _photo!,
                      width: 44,
                      height: 44,
                      fit: BoxFit.cover,
                      cacheWidth: 132,
                      errorBuilder: (_, _, _) =>
                          const Icon(HugeIconsStroke.image01),
                    ),
                  ),
            onTap: _busy ? null : _pickPhoto,
          ),
        ],
      ),
      StepButtons(
        nextKey: const ValueKey('expense-save'),
        look: look,
        label: 'Write it down',
        busy: _busy,
        onBack: () => _go(_Step.kind),
        onNext: _ready ? _save : null,
      ),
    ],
  );
}
