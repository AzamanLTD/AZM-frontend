// lib/business_invoices/invoice_steps.dart
// =============================================================================
// MAKING AN INVOICE, ONE QUESTION AT A TIME
//
//   who      somebody served before, or anybody by their AZM-ID
//   what     each thing: written by hand or taken from what is sold, how much
//   when     the day to pay by, which may be left open, and a line for them
//
// Nothing is sent here. The invoice opens next, with the tax the server added,
// and is sent from there. Every try carries the same key, so an answer that is
// lost never makes two.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import 'package:azaman/business_goods/goods_data.dart' show Good;
import 'package:azaman/business_goods/pick_good.dart';
import 'package:azaman/business_invoices/invoice_data.dart';
import 'package:azaman/business_invoices/invoice_screen.dart';
import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/count_row.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_people/people_bits.dart' show PersonPicture;
import 'package:azaman/business_people/people_data.dart'
    show Hands, handsProvider;
import 'package:azaman/business_sales/sales_data.dart' show ghanaDay;
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

enum _Step { who, what, when }

/// Days from today, as they are offered; null is no day at all.
const _days = <String, int?>{
  'Today': 0,
  'In 7 days': 7,
  'In 14 days': 14,
  'In 30 days': 30,
  'No day': null,
};
const _another = 'Another day';

/// Whether what this business sells can be put on an invoice by [hands].
bool _hasGoods(Hands? hands) => switch (hands?.kind) {
  'RETAIL' => hands!.can('retail.manage'),
  'FOOD_BEVERAGE' || 'RESTAURANT' => hands!.can('restaurant.menu.manage'),
  _ => false,
};

class InvoiceSteps extends ConsumerStatefulWidget {
  const InvoiceSteps({super.key, required this.businessId});

  final String businessId;

  @override
  ConsumerState<InvoiceSteps> createState() => _InvoiceStepsState();
}

class _InvoiceStepsState extends ConsumerState<InvoiceSteps> {
  _Step _step = _Step.who;
  Billed? _who;
  final _what = <Charge>[];

  /// What was tapped: a key of [_days], or [_another] with [_day].
  String _when = 'In 7 days';
  DateTime? _day;
  final _note = TextEditingController();

  /// The same for every try of one invoice; new when anything on it changes.
  String? _once;
  bool _busy = false;
  String? _error;

  String get _id => widget.businessId;
  int get _total => _what.fold(0, (sum, c) => sum + c.pesewas);
  DateTime get _today => ghanaDay(ref.read(azClockProvider)());
  DateTime? get _payBy => _when == _another
      ? _day
      : switch (_days[_when]) {
          null => null,
          final days => _today.add(Duration(days: days)),
        };

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _change(VoidCallback change) => setState(() {
    change();
    _once = null;
    _error = null;
  });

  void _go(_Step step) {
    FocusScope.of(context).unfocus();
    setState(() {
      _step = step;
      _error = null;
    });
  }

  /// A new line, one that begins [from] what is sold, or the one [at] a place.
  Future<void> _write({int? at, Charge? from}) async {
    final line = await pushWithHorizontalTransition<Charge>(
      context,
      _ChargeSteps(before: at == null ? from : _what[at], old: at != null),
    );
    if (line == null || !mounted) return;
    _change(() {
      if (at != null) _what.removeAt(at);
      if (line.count > 0) _what.insert(at ?? _what.length, line);
    });
  }

  Future<void> _choose() async {
    final good = await pushWithHorizontalTransition<Good>(
      context,
      PickGood(businessId: _id, prices: true),
    );
    if (good == null || !mounted) return;
    await _write(
      from: Charge(what: good.name, count: 1, each: good.price ?? ''),
    );
  }

  Future<void> _otherDay() async {
    final day = await showDatePicker(
      context: context,
      initialDate: _day ?? _today.add(const Duration(days: 7)),
      firstDate: _today,
      lastDate: _today.add(const Duration(days: 365)),
      helpText: 'The day to pay by',
    );
    if (day == null || !mounted) return;
    _change(() {
      _day = DateTime.utc(day.year, day.month, day.day);
      _when = _another;
    });
  }

  Future<void> _save() async {
    if (_busy || _who == null || _what.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    final String made;
    try {
      made = await ref
          .read(invoicesApiProvider(_id))
          .make(
            customer: _who!.id,
            charges: _what,
            payBy: _payBy,
            note: _note.text.trim(),
            once: _once ??= const Uuid().v4(),
          );
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      setState(() {
        _busy = false;
        _error = plainError(e);
      });
      return;
    }
    if (!mounted) return;
    AzamanHaptics.confirm();
    readInvoicesAgain(ref, _id);
    // The invoice takes the place of these questions.
    unawaited(
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<Object?>(
          builder: (_) => InvoiceScreen(businessId: _id, invoiceId: made),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy && _step == _Step.who,
    onPopInvokedWithResult: (left, _) {
      if (!left && !_busy) _go(_Step.values[_step.index - 1]);
    },
    child: SettingsPage(
      title: 'New invoice',
      lower: (context, tone, look) => StepSlider(
        step: _step.index,
        child: switch (_step) {
          _Step.who => _WhoStep(
            businessId: _id,
            tone: tone,
            look: look,
            onChosen: (who) {
              _change(() => _who = who);
              _go(_Step.what);
            },
          ),
          _Step.what => _whatStep(tone, look),
          _Step.when => _whenStep(tone, look),
        },
      ),
    ),
  );

  Widget _whatStep(AzTwoTone tone, SettingsLook look) {
    final goods = _hasGoods(ref.watch(handsProvider(_id)).valueOrNull);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepQuestion(
          _what.isEmpty ? 'What does ${_who!.name} pay for?' : 'Anything else?',
          look: look,
          under: _what.isEmpty ? null : '${cedis(fromPesewas(_total))} so far',
        ),
        if (_what.isNotEmpty) ...[
          SettingsCard(
            tone: tone,
            children: [
              for (final (i, c) in _what.indexed)
                SettingsRow(
                  key: ValueKey('charge-$i'),
                  look: look,
                  icon: HugeIconsStroke.note01,
                  title: c.what,
                  subtitle: c.count == 1
                      ? null
                      : '${c.count} × ${cedis(c.each)}',
                  value: cedis(fromPesewas(c.pesewas)),
                  onTap: () => _write(at: i),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        // The server takes 50 lines on one invoice.
        if (_what.length < 50) ...[
          if (goods) ...[
            SettingsButton(
              key: const ValueKey('charge-choose'),
              look: look,
              solid: _what.isEmpty,
              icon: HugeIconsStroke.package,
              label: 'Choose what you sell',
              onTap: _choose,
            ),
            const SizedBox(height: 10),
          ],
          SettingsButton(
            key: const ValueKey('charge-write'),
            look: look,
            solid: _what.isEmpty && !goods,
            icon: HugeIconsStroke.pencilEdit02,
            label: 'Write it yourself',
            onTap: _write,
          ),
        ],
        StepButtons(
          nextKey: const ValueKey('invoice-next'),
          look: look,
          label: 'Next',
          onBack: () => _go(_Step.who),
          onNext: _what.isEmpty ? null : () => _go(_Step.when),
        ),
      ],
    );
  }

  Widget _whenStep(AzTwoTone tone, SettingsLook look) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      StepQuestion(
        'When should they pay?',
        look: look,
        under: switch (_payBy) {
          null => 'The invoice will not name a day.',
          final day => 'By ${DateFormat('EEEE d MMMM').format(day)}.',
        },
        error: _error,
        errorKey: const ValueKey('invoice-error'),
      ),
      StepChips(
        tone: tone,
        keyName: 'pay',
        all: [..._days.keys, _another],
        chosen: (one) => one == _when,
        onTap: (one) {
          if (_busy) return;
          if (one == _another) {
            _otherDay();
          } else {
            _change(() => _when = one);
          }
        },
      ),
      const SizedBox(height: 16),
      StepField(
        key: const ValueKey('invoice-note'),
        tone: tone,
        look: look,
        controller: _note,
        label: 'A line for them, if you like',
        lines: 4,
        onChanged: () => _once = null,
      ),
      StepButtons(
        nextKey: const ValueKey('invoice-make'),
        look: look,
        label: 'See the invoice',
        busy: _busy,
        onBack: () => _go(_Step.what),
        onNext: _save,
      ),
    ],
  );
}

/// Somebody served before, by a word; or anybody, by their AZM-ID.
class _WhoStep extends ConsumerStatefulWidget {
  const _WhoStep({
    required this.businessId,
    required this.tone,
    required this.look,
    required this.onChosen,
  });

  final String businessId;
  final AzTwoTone tone;
  final SettingsLook look;
  final ValueChanged<Billed> onChosen;

  @override
  ConsumerState<_WhoStep> createState() => _WhoStepState();
}

class _WhoStepState extends ConsumerState<_WhoStep> {
  final _word = TextEditingController();
  Timer? _typing;
  String _said = '';
  bool _finding = false;
  String? _error;

  @override
  void dispose() {
    _typing?.cancel();
    _word.dispose();
    super.dispose();
  }

  void _typed() {
    _typing?.cancel();
    setState(() => _error = null);
    _typing = Timer(const Duration(milliseconds: 350), () {
      if (mounted) setState(() => _said = _word.text.trim());
    });
  }

  Future<void> _find(String azamanId) async {
    if (_finding) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _finding = true;
      _error = null;
    });
    Billed? who;
    String? error;
    try {
      who = await ref
          .read(invoicesApiProvider(widget.businessId))
          .byId(azamanId);
      if (who == null) {
        error = 'Nobody has $azamanId. Look at the number again.';
      }
    } catch (e) {
      error = plainError(e);
    }
    if (!mounted) return;
    if (who == null) AzamanHaptics.warn();
    setState(() {
      _finding = false;
      _error = error;
    });
    if (who != null) widget.onChosen(who);
  }

  @override
  Widget build(BuildContext context) {
    final look = widget.look;
    final number = azamanIdOf(_word.text);
    final key = (widget.businessId, number == null ? _said : '');
    final read = ref.watch(billedPeopleProvider(key));
    final people = read.valueOrNull ?? const <Billed>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepQuestion(
          'Who is it for?',
          look: look,
          error: _error,
          errorKey: const ValueKey('who-error'),
        ),
        StepField(
          key: const ValueKey('who-word'),
          tone: widget.tone,
          look: look,
          controller: _word,
          label: 'Their name or AZM-ID',
          onChanged: _typed,
          onDone: () =>
              number == null ? FocusScope.of(context).unfocus() : _find(number),
        ),
        const SizedBox(height: 14),
        if (number != null)
          SettingsButton(
            key: const ValueKey('who-find'),
            look: look,
            solid: true,
            icon: HugeIconsStroke.userSearch01,
            label: 'Find $number',
            busy: _finding,
            onTap: () => _find(number),
          )
        else if (read.isLoading && !read.hasValue)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: AzTurning(size: 26)),
          )
        else if (read.hasError && !read.hasValue)
          SettingsProblem(
            tone: widget.tone,
            text: plainError(read.error),
            onRetry: () => ref.invalidate(billedPeopleProvider(key)),
          )
        else if (people.isEmpty)
          SettingsNote(
            _said.isEmpty
                ? 'Ask them for their AZM-ID. It is on their profile and '
                      'starts with AZM.'
                : 'Nobody you served is called “$_said”. Ask them for their '
                      'AZM-ID.',
            look: look,
          )
        else
          SettingsCard(
            tone: widget.tone,
            children: [
              for (final p in people)
                ListTile(
                  key: ValueKey('who-${p.id}'),
                  minTileHeight: 60,
                  leading: PersonPicture(
                    name: p.name,
                    picture: p.picture,
                    size: 40,
                  ),
                  title: Text(
                    p.name,
                    style: TextStyle(
                      color: look.ink,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () {
                    AzamanHaptics.nav();
                    widget.onChosen(p);
                  },
                ),
            ],
          ),
        const SizedBox(height: 12),
      ],
    );
  }
}

/// What it is, then how much. Leaves with the [Charge]; a count of 0 takes an
/// [old] one off.
class _ChargeSteps extends StatefulWidget {
  const _ChargeSteps({this.before, this.old = false});

  final Charge? before;
  final bool old;

  @override
  State<_ChargeSteps> createState() => _ChargeStepsState();
}

class _ChargeStepsState extends State<_ChargeSteps> {
  late final _name = TextEditingController(text: widget.before?.what ?? '');
  late final _each = TextEditingController(text: widget.before?.each ?? '');
  late int _count = widget.before?.count ?? 1;

  /// Something whose name is known starts at how much.
  late bool _much = widget.before != null;

  String get _what => _name.text.trim();
  String? get _price {
    final p = twoPlaces(_each.text);
    return (pesewasOf(p) ?? 0) == 0 ? null : p;
  }

  @override
  void dispose() {
    _name.dispose();
    _each.dispose();
    super.dispose();
  }

  void _go(bool much) {
    if (much && _what.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() => _much = much);
  }

  void _done({bool off = false}) {
    if (!off && _price == null) return;
    Navigator.of(
      context,
    ).pop(Charge(what: _what, count: off ? 0 : _count, each: _price ?? '0.00'));
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_much || widget.before != null,
    onPopInvokedWithResult: (left, _) {
      if (!left) _go(false);
    },
    child: SettingsPage(
      title: 'On the invoice',
      lower: (context, tone, look) => StepSlider(
        step: _much ? 1 : 0,
        child: _much ? _muchPage(tone, look) : _namePage(tone, look),
      ),
    ),
  );

  Widget _namePage(AzTwoTone tone, SettingsLook look) => Column(
    key: const ValueKey('charge-name-page'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      StepQuestion(
        'What is it for?',
        look: look,
        under: 'For example: delivery, or three days of work.',
      ),
      StepField(
        key: const ValueKey('charge-name'),
        tone: tone,
        look: look,
        controller: _name,
        label: 'What they pay for',
        autofocus: true,
        only: [LengthLimitingTextInputFormatter(200)],
        onChanged: () => setState(() {}),
        onDone: () => _go(true),
      ),
      StepButtons(
        nextKey: const ValueKey('charge-next'),
        look: look,
        label: 'Next',
        onNext: _what.isEmpty ? null : () => _go(true),
      ),
    ],
  );

  Widget _muchPage(AzTwoTone tone, SettingsLook look) {
    final price = pesewasOf(_price);
    return Column(
      key: const ValueKey('charge-much-page'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepQuestion(
          'How much?',
          look: look,
          under: price == null || _count == 1
              ? null
              : '${cedis(fromPesewas(price * _count))} in all',
        ),
        StepField(
          key: const ValueKey('charge-each'),
          tone: tone,
          look: look,
          controller: _each,
          label: _count == 1 ? 'Amount' : 'For one',
          prefix: 'GH₵ ',
          size: 24,
          autofocus: true,
          keyboard: const TextInputType.numberWithOptions(decimal: true),
          only: [cedisTyped],
          onChanged: () => setState(() {}),
          onDone: _done,
        ),
        const SizedBox(height: 12),
        SettingsCard(
          tone: tone,
          children: [
            CountRow(
              look: look,
              id: 'charge',
              name: _what,
              words: 'How many',
              count: _count,
              onChanged: (n) {
                if (n >= 1) setState(() => _count = n);
              },
            ),
          ],
        ),
        StepButtons(
          nextKey: const ValueKey('charge-save'),
          look: look,
          label: 'Put it on the invoice',
          onBack: () => _go(false),
          onNext: _price == null ? null : _done,
        ),
        if (widget.old)
          SettingsButton(
            key: const ValueKey('charge-off'),
            look: look,
            label: 'Take it off the invoice',
            onTap: () => _done(off: true),
          ),
      ],
    );
  }
}
