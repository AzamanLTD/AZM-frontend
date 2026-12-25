// lib/business_payments/shop_payment_answer.dart
// =============================================================================
// What the shop says about a payment, one sheet of paper for each answer. A
// sheet only collects the answer. The page sends it and shows what the server
// made of it.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_payments/shop_payment.dart';
import 'package:azaman/business_payments/shop_payment_face.dart'
    show paymentDifference;
import 'package:azaman/pay_outside/how_to_pay_page.dart' show PaperNote;
import 'package:azaman/pay_outside/outside_payment_api.dart'
    show BillJson, BillKind;
import 'package:azaman/router/back_layers.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_leave_guard.dart';
import 'package:azaman/widgets/az_step_slides.dart';
import 'package:azaman/widgets/paper/az_paper.dart';
import 'package:azaman/widgets/paper/az_paper_page.dart';
import 'package:azaman/widgets/scale_tap.dart';

enum ShopAnswer {
  came('Did it come?'),
  notCome('It did not come'),
  amount('Wrong amount'),
  giveBack('Give money back');

  const ShopAnswer(this.title);
  final String title;
}

class ShopAnswerFace extends StatefulWidget {
  const ShopAnswerFace({
    super.key,
    required this.what,
    required this.payment,
    required this.accent,
    required this.sending,
    required this.fault,
    required this.onSend,
  });

  final ShopAnswer what;
  final ShopPayment payment;
  final String? accent;
  final bool sending;

  /// Why the server did not take it.
  final String? fault;
  final ValueChanged<BillJson> onSend;

  @override
  State<ShopAnswerFace> createState() => _ShopAnswerFaceState();
}

class _ShopAnswerFaceState extends State<ShopAnswerFace> {
  ShopPayment get _payment => widget.payment;
  MoneySentBack? get _last => _payment.refund?.sent.lastOrNull;
  bool get _correcting =>
      widget.what == ShopAnswer.giveBack && _payment.onlyCorrects;

  late final _amount = TextEditingController(
    text: widget.what != ShopAnswer.giveBack || _correcting
        ? ''
        : (_payment.refund?.owed == true
              ? _payment.refund!.left
              : _payment.canGiveBack),
  );
  final _note = TextEditingController();
  late final _reference = TextEditingController(
    text: _correcting ? _last?.reference : null,
  );
  late PayMethod? _method =
      (_correcting ? _last?.method : null) ??
      _payment.latest?.method ??
      _payment.directMethod;
  late String _day =
      (_correcting ? _last?.sentOn : null) ?? _dayOf(DateTime.now());

  /// What happens with a bill that was closed before the money came.
  String? _then;
  bool _other = false;

  /// What depends on the first answer is asked after it.
  int _step = 0;
  late final bool _twoSteps = switch (widget.what) {
    ShopAnswer.came => _payment.then.isNotEmpty,
    ShopAnswer.giveBack => !_correcting,
    _ => false,
  };
  bool get _goesOn => _twoSteps && _step == 0;

  static String _dayOf(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    _reference.dispose();
    super.dispose();
  }

  String? get _words {
    final words = _note.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return words.isEmpty ? null : words;
  }

  bool get _tooMuch {
    final typed = pesewas(typedCedis(_amount.text));
    final most = pesewas(_payment.canGiveBack);
    return typed != null && most != null && typed > most;
  }

  /// The body for the server, or null while something is still to be chosen.
  BillJson? get _said {
    switch (widget.what) {
      case ShopAnswer.came:
        if (_payment.expected == null) return null;
        if (_payment.then.isNotEmpty && _then == null) return null;
        return {
          'type': 'CONFIRM',
          'received': _payment.expected,
          'checkedExternally': true,
          'method': ?_method?.wire,
          'then': ?_then,
        };
      case ShopAnswer.notCome:
        if (_other && _words == null) return null;
        return {
          'type': 'PROBLEM',
          'reason': _other ? 'OTHER' : 'NOT_RECEIVED',
          'note': ?_words,
        };
      case ShopAnswer.amount:
        final typed = typedCedis(_amount.text);
        final came = pesewas(typed), owed = pesewas(_payment.expected);
        if (came == null || owed == null || came == owed) return null;
        return {
          'type': 'PROBLEM',
          'reason': came < owed ? 'LESS' : 'MORE',
          'received': typed,
          'note': ?_words,
        };
      case ShopAnswer.giveBack:
        final typed = typedCedis(_amount.text);
        if (_method == null) return null;
        if (!_correcting && (typed == null || _tooMuch)) return null;
        final reference = _reference.text.trim();
        return {
          if (!_correcting) 'amount': typed,
          'method': _method!.wire,
          'sentOn': _day,
          if (reference.isNotEmpty) 'reference': reference,
        };
    }
  }

  /// Whether the step on the page is answered.
  bool get _answered => _goesOn
      ? widget.what == ShopAnswer.came
            ? _payment.expected != null
            : typedCedis(_amount.text) != null && !_tooMuch
      : _said != null;

  void _next() {
    FocusScope.of(context).unfocus();
    AzamanHaptics.selection();
    setState(() => _step = 1);
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(_day),
      firstDate: DateTime(now.year - 1),
      lastDate: now,
    );
    if (day != null && mounted) setState(() => _day = _dayOf(day));
  }

  void _send() {
    final said = _said;
    if (said == null || widget.sending) return;
    FocusScope.of(context).unfocus();
    AzamanHaptics.selection();
    widget.onSend(said);
  }

  @override
  Widget build(BuildContext context) => AzLeaveGuard(
    sending: widget.sending,
    child: AzBackLayer(
      active: _step > 0 && !widget.sending,
      onBack: () => setState(() => _step = 0),
      child: AzPaperPage(
        title: widget.what.title,
        accent: widget.accent,
        builder: (context, look) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AzStepSlides(
              step: _step,
              child: AzPaper(
                tone: look.tone,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_twoSteps) ...[
                      AzStepBars(step: _step, steps: 2, ink: look.print),
                      const SizedBox(height: 16),
                    ],
                    ...switch (widget.what) {
                      ShopAnswer.came =>
                        _goesOn || !_twoSteps ? _came(look) : _closed(look),
                      ShopAnswer.notCome => _notCome(look),
                      ShopAnswer.amount => _otherAmount(look),
                      ShopAnswer.giveBack =>
                        _goesOn ? _howMuch(look) : _sent(look),
                    },
                  ],
                ),
              ),
            ),
            if (widget.fault case final fault?)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    fault,
                    textAlign: TextAlign.center,
                    style: AzText.body.copyWith(
                      color: look.onGround,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 18),
            AzPaperButton(
              key: const ValueKey('answer-send'),
              label: widget.sending
                  ? 'Sending'
                  : switch (widget.what) {
                      ShopAnswer.came when _step == 1 => 'Tell the customer',
                      ShopAnswer.came => 'Yes, it came',
                      ShopAnswer.giveBack when _goesOn => 'Next',
                      ShopAnswer.giveBack when _correcting => 'Save',
                      ShopAnswer.giveBack => 'I sent it',
                      _ => 'Tell the customer',
                    },
              icon: _goesOn && widget.what == ShopAnswer.giveBack
                  ? HugeIconsStroke.arrowRight01
                  : widget.what == ShopAnswer.came && _step == 0
                  ? HugeIconsStroke.tick02
                  : HugeIconsStroke.sent,
              colour: look.onGround,
              solid: true,
              height: 54,
              busy: widget.sending,
              onTap: !_answered ? null : (_goesOn ? _next : _send),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _plain(AzPaperLook look, String text, {bool soft = true}) => Text(
    text,
    style: AzText.body.copyWith(
      color: soft ? look.tone.soft : look.tone.ink,
      height: 1.4,
    ),
  );

  Widget _label(AzPaperLook look, String text) => Text(
    text,
    style: AzText.body.copyWith(
      color: look.tone.ink,
      fontWeight: FontWeight.w600,
    ),
  );

  List<Widget> _how(AzPaperLook look, String label) => [
    const SizedBox(height: 18),
    _label(look, label),
    const SizedBox(height: 8),
    AzPaperTabs(
      labels: [for (final method in PayMethod.values) method.short],
      chosen: _method?.index ?? -1,
      look: look,
      onChoose: (i) => setState(() => _method = PayMethod.values[i]),
    ),
  ];

  Widget _field(
    AzPaperLook look,
    TextEditingController text,
    String label, {
    required Key key,
    bool money = false,
    int lines = 1,
    int? most,
    String? error,
  }) => TextField(
    key: key,
    controller: text,
    enabled: !widget.sending,
    onChanged: (_) => setState(() {}),
    keyboardType: money
        ? const TextInputType.numberWithOptions(decimal: true)
        : lines > 1
        ? TextInputType.multiline
        : TextInputType.text,
    inputFormatters: [
      if (money) FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
      if (most != null) LengthLimitingTextInputFormatter(most),
    ],
    minLines: lines,
    maxLines: lines > 1 ? lines + 3 : 1,
    style: money
        ? AzText.bodyL.copyWith(
            color: look.tone.ink,
            fontSize: 22,
            fontWeight: FontWeight.w800,
            fontFeatures: AzText.tabular,
          )
        : AzText.bodyL.copyWith(color: look.tone.ink),
    cursorColor: look.print,
    decoration: azPaperField(look, label, error: error),
  );

  List<Widget> _came(AzPaperLook look) => [
    _plain(look, 'Look in your own account first. Did this amount arrive?'),
    const SizedBox(height: 6),
    // The serif of the paper's titles has no cedi sign.
    Text(
      cedis(_payment.expected),
      style: AzText.display.copyWith(
        color: look.print,
        fontSize: 32,
        fontFeatures: AzText.tabular,
      ),
    ),
    if (paymentDifference(_payment.latest?.amount, _payment.expected)?.same ==
        false) ...[
      const SizedBox(height: 10),
      PaperNote(
        look: look,
        title:
            'The customer says ${cedis(_payment.latest?.amount)}, which is not '
            'the same',
        text:
            'Say yes only when all of ${cedis(_payment.expected)} is in your '
            'account. If not, go back and choose "Wrong amount".',
      ),
    ],
    ..._how(look, 'How it came'),
    if (!_twoSteps) ...[const SizedBox(height: 16), _after(look)],
  ];

  Widget _after(AzPaperLook look) => _plain(
    look,
    _then == ShopMay.refund
        ? '${_payment.customer} is told that you have the money and will '
              'send it back.'
        : 'The bill is marked as paid and ${_payment.customer} is told. '
              'This cannot be undone here.',
  );

  /// The bill was closed before the money came, and the money did come.
  List<Widget> _closed(AzPaperLook look) => [
    _label(
      look,
      'This ${_payment.kind == BillKind.order ? 'order' : 'bill'} was closed '
      'before the money came. What happens now?',
    ),
    const SizedBox(height: 10),
    for (final (what, words) in const [
      (ShopMay.handOver, 'I still have the item and hand it over'),
      (ShopMay.refund, 'I will send the money back'),
    ])
      if (_payment.then.contains(what))
        _Choice(
          look: look,
          label: words,
          chosen: _then == what,
          onChoose: () => setState(() => _then = what),
        ),
    if (_then != null) ...[const SizedBox(height: 8), _after(look)],
  ];

  List<Widget> _notCome(AzPaperLook look) => [
    _label(look, 'What is wrong?'),
    const SizedBox(height: 8),
    _Choice(
      look: look,
      label: 'The money is not in my account',
      chosen: !_other,
      onChoose: () => setState(() => _other = false),
    ),
    _Choice(
      look: look,
      label: 'Something else',
      chosen: _other,
      onChoose: () => setState(() => _other = true),
    ),
    const SizedBox(height: 14),
    _field(
      look,
      _note,
      _other ? 'What is wrong' : 'Add a word, if it helps',
      key: const ValueKey('answer-note'),
      lines: 3,
      most: 500,
    ),
    const SizedBox(height: 10),
    _plain(
      look,
      '${_payment.customer} reads exactly this. Say what they can do now, for '
      'example send the right picture.',
    ),
  ];

  String get _difference {
    final typed = _amount.text.trim();
    final came = pesewas(typedCedis(typed));
    final owed = pesewas(_payment.expected);
    if (typed.isNotEmpty && came == null) {
      return 'Write an amount, for example 45.50.';
    }
    if (came == null || owed == null) {
      return '${cedis(_payment.expected)} was owed.';
    }
    if (came < owed) {
      return '${cedis(fromPesewas(owed - came))} is still missing. The '
          'customer is asked to send the rest.';
    }
    if (came > owed) {
      return 'That is ${cedis(fromPesewas(came - owed))} more than was owed. '
          'The customer is told. Agree with them what happens with the extra, '
          'then answer "Yes, it came".';
    }
    return 'That is exactly what was owed. Go back and choose "Yes, it came".';
  }

  List<Widget> _otherAmount(AzPaperLook look) => [
    _field(
      look,
      _amount,
      'How much came, in cedis',
      key: const ValueKey('answer-amount'),
      money: true,
    ),
    const SizedBox(height: 10),
    Semantics(liveRegion: true, child: _plain(look, _difference, soft: false)),
    if (_said != null) ...[
      const SizedBox(height: 16),
      _field(
        look,
        _note,
        'Add a word, if it helps',
        key: const ValueKey('answer-note'),
        lines: 2,
        most: 500,
      ),
      const SizedBox(height: 10),
      _plain(look, 'The customer reads this.'),
    ],
  ];

  List<Widget> _howMuch(AzPaperLook look) {
    final most = cedis(_payment.canGiveBack), refund = _payment.refund;
    return [
      PaperNote(
        look: look,
        title: 'Azaman does not move this money',
        text:
            'Send it to the customer yourself, then write here what you '
            'sent.',
      ),
      const SizedBox(height: 16),
      _field(
        look,
        _amount,
        'How much you sent, in cedis',
        key: const ValueKey('answer-amount'),
        money: true,
        error: _tooMuch ? 'You can give back at most $most.' : null,
      ),
      const SizedBox(height: 8),
      _plain(
        look,
        refund?.owed == true
            ? '${cedis(refund!.left)} has to go back.'
            : 'All or a part of $most.',
      ),
    ];
  }

  List<Widget> _sent(AzPaperLook look) => [
    _plain(
      look,
      _correcting
          ? 'You wrote that you sent ${cedis(_last?.amount)}. Put right how, '
                'when or the reference.'
          : '${cedis(typedCedis(_amount.text))} to ${_payment.customer}.',
      soft: false,
    ),
    ..._how(look, 'How you sent it'),
    const SizedBox(height: 18),
    _label(look, 'On which day'),
    const SizedBox(height: 8),
    AzPaperButton(
      key: const ValueKey('answer-day'),
      label: MaterialLocalizations.of(
        context,
      ).formatFullDate(DateTime.parse(_day)),
      icon: HugeIconsStroke.calendar01,
      colour: look.print,
      onTap: widget.sending ? null : _pickDay,
    ),
    const SizedBox(height: 18),
    _field(
      look,
      _reference,
      'Transaction ID or reference, if any',
      key: const ValueKey('answer-reference'),
      most: 120,
    ),
    const SizedBox(height: 14),
    _plain(look, '${_payment.customer} is told, and says whether it arrived.'),
  ];
}

/// One of a few answers, only one of them chosen.
class _Choice extends StatelessWidget {
  const _Choice({
    required this.look,
    required this.label,
    required this.chosen,
    required this.onChoose,
  });

  final AzPaperLook look;
  final String label;
  final bool chosen;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Semantics(
      inMutuallyExclusiveGroup: true,
      checked: chosen,
      label: label,
      onTap: onChoose,
      excludeSemantics: true,
      child: ScaleTap(
        onTap: () {
          AzamanHaptics.selection();
          onChoose();
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 50),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: ShapeDecoration(
            color: look.print.withValues(alpha: chosen ? 0.14 : 0.06),
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(28),
              side: BorderSide(
                color: chosen ? look.print : Colors.transparent,
                width: 1.5,
              ),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: chosen ? look.print : look.tone.soft,
                    width: chosen ? 6 : 2,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: AzText.bodyL.copyWith(
                    color: look.tone.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
