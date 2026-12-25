// lib/business_orders/problem_steps.dart
// =============================================================================
// "SOMETHING IS WRONG", ANSWERED
//
//   AnswerProblemSteps   another one, money back, or not agreed; then how much
//                        or why, in one more question
//   BookGoodsSteps       what came back on the shelf, and for an exchange what
//                        was handed out instead: the stock is counted from it
//
// Agreeing to give money back asks the person to prove who they are, and is
// only offered to those who may.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/business_api.dart' show cedis;
import 'package:azaman/business_kit/count_row.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_orders/order_words.dart';
import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/marketplace/shop/shop_order_parts.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/work/shop/pick_good.dart';

enum _Answer {
  exchange('EXCHANGE', 'Give another one', 'You swap what is wrong.'),
  money('MONEY_BACK', 'Give money back', 'All of it, or a part.'),
  no('REFUSED', 'Not agreed', 'You say why.');

  const _Answer(this.wire, this.title, this.words);
  final String wire;
  final String title;
  final String words;
}

class AnswerProblemSteps extends ConsumerStatefulWidget {
  const AnswerProblemSteps({
    super.key,
    required this.shop,
    required this.order,
    required this.problem,
    required this.mayGiveBack,
  });

  final String? shop;
  final ShopOrderView order;
  final ShopProblem problem;
  final bool mayGiveBack;

  @override
  ConsumerState<AnswerProblemSteps> createState() => _AnswerProblemStepsState();
}

class _AnswerProblemStepsState extends ConsumerState<AnswerProblemSteps>
    with SavesOnce {
  _Answer? _answer;
  bool _second = false;
  final _note = TextEditingController();
  final _amount = TextEditingController();

  ShopProblem get _p => widget.problem;

  @override
  void dispose() {
    _note.dispose();
    _amount.dispose();
    super.dispose();
  }

  bool get _ready => switch (_answer) {
    null => false,
    _ when !_second => true,
    _Answer.exchange => _note.text.length <= 500,
    _Answer.money => (double.tryParse(_amount.text) ?? 0) > 0,
    _Answer.no => _note.text.trim().isNotEmpty && _note.text.length <= 500,
  };

  Future<void> _next() async {
    if (!_second) return setState(() => _second = true);
    final answer = _answer!;
    final amount = twoPlaces(_amount.text);
    if (answer == _Answer.money) {
      if (busy) return;
      final sure = await askIfItIsYou(
        context,
        title: 'Confirm it is you',
        reason: 'You agree to give ${cedis(amount)} back.',
      );
      if (!sure || !mounted) return;
    }
    await save(
      () => ref
          .read(staffShopApiProvider(widget.shop))
          .answerProblem(
            _p.id,
            answer: answer.wire,
            note: _note.text.trim().ifSaid,
            amountGhs: answer == _Answer.money ? amount : null,
          ),
      done: 'The customer knows your answer.',
      after: () => readOrdersAgain(ref, widget.shop),
    );
  }

  void _back() => setState(() {
    error = null;
    _second = false;
  });

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy && !_second,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !busy) _back();
    },
    child: SettingsPage(
      title: _p.what.words,
      lower: (context, tone, look) => StepSlider(
        step: _second ? 1 : 0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StepQuestion(
              !_second
                  ? 'What do you answer?'
                  : switch (_answer!) {
                      _Answer.exchange => 'How do they get it?',
                      _Answer.money => 'How much goes back?',
                      _Answer.no => 'Why not?',
                    },
              look: look,
              under: !_second
                  ? [
                      _p.lines.map((l) => l.words).join(', '),
                      if (_p.note case final said?) '“$said”',
                      '${_p.wish}.',
                    ].where((s) => s.isNotEmpty).join('\n')
                  : switch (_answer!) {
                      _Answer.exchange =>
                        'For example: bring it back, or we come to you.',
                      _Answer.money =>
                        'The order was ${widget.order.moneyLabel ?? '—'}. You '
                            'send it to the customer yourself.',
                      _Answer.no => 'The customer reads this.',
                    },
              error: error,
              errorKey: const ValueKey('answer-error'),
            ),
            if (!_second)
              for (final a in _Answer.values)
                if (a != _Answer.money || widget.mayGiveBack)
                  ChoiceCard(
                    key: ValueKey('answer-${a.name}'),
                    tone: tone,
                    title: a.title,
                    words: a.words,
                    chosen: _answer == a,
                    onTap: () => setState(() {
                      if (_answer != a) _note.clear();
                      _answer = a;
                    }),
                  ),
            if (!_second && !widget.mayGiveBack && _p.wantsMoney)
              SettingsNote(
                'You may not give money back. Ask the owner to answer that.',
                look: look,
              ),
            if (_second && _answer == _Answer.money) ...[
              StepField(
                key: const ValueKey('answer-amount'),
                tone: tone,
                look: look,
                controller: _amount,
                label: 'Amount',
                prefix: 'GH₵ ',
                size: 24,
                autofocus: true,
                keyboard: const TextInputType.numberWithOptions(decimal: true),
                only: [cedisTyped],
                onChanged: () => setState(() => error = null),
                onDone: _ready ? _next : null,
              ),
              if (widget.order.amount case final all?
                  when widget.order.currency == 'GHS') ...[
                const SizedBox(height: 12),
                StepChips(
                  tone: tone,
                  all: const ['All of it'],
                  keyName: 'answer',
                  chosen: (_) => twoPlaces(_amount.text) == twoPlaces(all),
                  onTap: (_) => setState(() {
                    error = null;
                    _amount.text = twoPlaces(all) ?? '';
                  }),
                ),
              ],
            ] else if (_second)
              StepField(
                key: const ValueKey('answer-note'),
                tone: tone,
                look: look,
                controller: _note,
                label: _answer == _Answer.no
                    ? 'Your reason'
                    : 'Your words, if you like',
                lines: 4,
                autofocus: true,
                onChanged: () => setState(() => error = null),
              ),
            StepButtons(
              nextKey: const ValueKey('answer-next'),
              look: look,
              label: _second ? 'Send the answer' : 'Next',
              busy: busy,
              onBack: _second ? _back : null,
              onNext: _ready ? _next : null,
            ),
          ],
        ),
      ),
    ),
  );
}

class BookGoodsSteps extends ConsumerStatefulWidget {
  const BookGoodsSteps({
    super.key,
    required this.shop,
    required this.order,
    required this.problem,
  });

  final String? shop;
  final ShopOrderView order;
  final ShopProblem problem;

  @override
  ConsumerState<BookGoodsSteps> createState() => _BookGoodsStepsState();
}

class _BookGoodsStepsState extends ConsumerState<BookGoodsSteps>
    with SavesOnce {
  bool _second = false;

  bool get _exchange => widget.problem.status == 'EXCHANGE';

  /// Units of each line that went back before, for another request.
  late final _before = {
    for (final l in widget.order.lines)
      l.id: widget.order.problems
          .where((p) => p.id != widget.problem.id)
          .expand((p) => p.back)
          .where((b) => b.itemId == l.id)
          .fold(0, (n, b) => n + b.quantity),
  };

  late final _back = {
    for (final l in widget.order.lines)
      if (l.id.isNotEmpty) l.id: 0,
  };

  /// The same thing again is what most exchanges hand out.
  late final _given = <GivenGood>[
    for (final p in widget.problem.lines)
      for (final l in widget.order.lines)
        if (l.id == p.itemId && l.productId != null)
          GivenGood(
            productId: l.productId!,
            name: l.name,
            size: l.choices
                .where((c) => c.$1.toLowerCase() == 'size')
                .map((c) => c.$2)
                .firstOrNull,
            picture: l.imageUrl,
            count: p.quantity,
          ),
  ];

  bool get _last => _second || !_exchange;
  bool get _any =>
      _back.values.any((n) => n > 0) ||
      (_exchange && _given.any((g) => g.count > 0));

  void _next() {
    if (!_last) return setState(() => _second = true);
    save(
      () => ref
          .read(staffShopApiProvider(widget.shop))
          .bookGoods(
            widget.problem.id,
            back: {
              for (final e in _back.entries)
                if (e.value > 0) e.key: e.value,
            },
            given: [
              if (_exchange)
                for (final g in _given)
                  if (g.count > 0)
                    {
                      'productId': g.productId,
                      'quantity': g.count,
                      'size': ?g.size,
                    },
            ],
          ),
      done: 'Written down. Your stock is right again.',
      after: () => readOrdersAgain(ref, widget.shop),
    );
  }

  void _goBack() => setState(() {
    error = null;
    _second = false;
  });

  Future<void> _another() async {
    final good = await pickGood(context, shop: widget.shop);
    if (good == null || !mounted) return;
    setState(() {
      final at = _given.indexWhere(
        (g) => g.productId == good.productId && g.size == good.size,
      );
      if (at < 0) {
        _given.add(good);
      } else {
        _given[at] = _given[at].times(_given[at].count + 1);
      }
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy && !_second,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !busy) _goBack();
    },
    child: SettingsPage(
      title: 'The goods',
      lower: (context, tone, look) => StepSlider(
        step: _second ? 1 : 0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StepQuestion(
              _second
                  ? 'What did you hand out instead?'
                  : 'What goes back on the shelf?',
              look: look,
              under: _second
                  ? 'It is taken off your stock.'
                  : 'Leave out what is broken: nobody can buy it.',
              error: error,
              errorKey: const ValueKey('goods-error'),
            ),
            SettingsCard(
              tone: tone,
              children: _second
                  ? [
                      for (final (i, g) in _given.indexed)
                        CountRow(
                          look: look,
                          id: 'given-$i',
                          name: g.name,
                          words: g.size,
                          picture: g.picture,
                          count: g.count,
                          onChanged: (n) =>
                              setState(() => _given[i] = g.times(n)),
                        ),
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: SettingsButton(
                          key: const ValueKey('goods-another'),
                          look: look,
                          label: 'Something else',
                          onTap: busy ? null : _another,
                        ),
                      ),
                    ]
                  : [
                      for (final l in widget.order.lines)
                        if (l.id.isNotEmpty)
                          CountRow(
                            look: look,
                            id: 'back-${l.id}',
                            name: l.name,
                            words: l.choicesLine,
                            picture: l.imageUrl,
                            count: _back[l.id]!,
                            most: l.quantity - _before[l.id]!,
                            onChanged: (n) => setState(() => _back[l.id] = n),
                          ),
                    ],
            ),
            StepButtons(
              nextKey: const ValueKey('goods-next'),
              look: look,
              label: _last ? 'Save' : 'Next',
              busy: busy,
              onBack: _second ? _goBack : null,
              onNext: _last && !_any ? null : _next,
            ),
            if (_last && !_any)
              SettingsNote(
                _exchange
                    ? 'Nothing came back and nothing was handed out yet? Come '
                          'back to this when it has.'
                    : 'Nothing goes back on the shelf? Then there is nothing '
                          'to write down.',
                look: look,
              ),
          ],
        ),
      ),
    ),
  );
}
