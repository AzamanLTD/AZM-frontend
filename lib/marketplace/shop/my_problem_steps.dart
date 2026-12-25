// lib/marketplace/shop/my_problem_steps.dart
// =============================================================================
// "SOMETHING IS WRONG": the customer says what, with which things, and what
// would put it right. One question at a time; the question about which things
// is left out when there is only one.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/count_row.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/marketplace/shop/shop_order_parts.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/widgets/security/step_slider.dart';

enum _Ask { what, which, wish, words }

class MyProblemSteps extends ConsumerStatefulWidget {
  const MyProblemSteps({super.key, required this.order});
  final ShopOrderView order;

  @override
  ConsumerState<MyProblemSteps> createState() => _MyProblemStepsState();
}

class _MyProblemStepsState extends ConsumerState<MyProblemSteps>
    with SavesOnce {
  ProblemWhat? _what;
  bool? _wantsMoney;
  final _note = TextEditingController();
  int _at = 0;

  late final _lines = {
    for (final l in widget.order.lines)
      if (l.id.isNotEmpty) l.id: 0,
  };

  late final _asks = [
    _Ask.what,
    if (_lines.length > 1 || widget.order.lines.any((l) => l.quantity > 1))
      if (_lines.isNotEmpty) _Ask.which,
    _Ask.wish,
    _Ask.words,
  ];

  _Ask get _ask => _asks[_at];

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  bool get _mustSay => _what == ProblemWhat.other;

  void _onward() => setState(() => _at++);
  void _back() => setState(() {
    error = null;
    _at--;
  });

  void _send() {
    final note = _note.text.trim();
    save(
      () => ref
          .read(shopFulfilmentApiProvider)
          .sayProblem(
            widget.order.id,
            what: _what!,
            wantsMoney: _wantsMoney!,
            note: note.isEmpty ? null : note,
            lines: {
              for (final e in _lines.entries)
                if (e.value > 0) e.key: e.value,
            },
          ),
      done: 'The shop knows. You read the answer here.',
      after: () => ref.invalidate(myShopOrderProvider(widget.order.id)),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy && _at == 0,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !busy) _back();
    },
    child: SettingsPage(
      title: 'Something is wrong',
      lower: (context, tone, look) => StepSlider(
        step: _at,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StepQuestion(
              switch (_ask) {
                _Ask.what => 'What is wrong?',
                _Ask.which => 'With which things?',
                _Ask.wish => 'What do you want?',
                _Ask.words => _mustSay ? 'What is it?' : 'Tell them more?',
              },
              look: look,
              under: _ask == _Ask.words && !_mustSay
                  ? 'You can leave this empty.'
                  : null,
              error: error,
              errorKey: const ValueKey('problem-error'),
            ),
            switch (_ask) {
              _Ask.what => Column(
                children: [
                  for (final w in ProblemWhat.values)
                    ChoiceCard(
                      key: ValueKey('problem-${w.name}'),
                      tone: tone,
                      title: w.words,
                      chosen: _what == w,
                      onTap: () {
                        _what = w;
                        _onward();
                      },
                    ),
                ],
              ),
              _Ask.which => SettingsCard(
                tone: tone,
                children: [
                  for (final l in widget.order.lines)
                    if (l.id.isNotEmpty)
                      CountRow(
                        look: look,
                        id: l.id,
                        name: l.name,
                        words: l.choicesLine,
                        picture: l.imageUrl,
                        count: _lines[l.id]!,
                        most: l.quantity,
                        onChanged: (n) => setState(() => _lines[l.id] = n),
                      ),
                ],
              ),
              _Ask.wish => Column(
                children: [
                  for (final money in const [false, true])
                    ChoiceCard(
                      key: ValueKey(money ? 'wish-money' : 'wish-another'),
                      tone: tone,
                      title: money ? 'My money back' : 'Another one',
                      chosen: _wantsMoney == money,
                      onTap: () {
                        _wantsMoney = money;
                        _onward();
                      },
                    ),
                ],
              ),
              _Ask.words => StepField(
                key: const ValueKey('problem-note'),
                tone: tone,
                look: look,
                controller: _note,
                label: 'Your words',
                lines: 5,
                autofocus: true,
                onChanged: () => setState(() => error = null),
              ),
            },
            if (_ask == _Ask.which)
              StepButtons(
                nextKey: const ValueKey('problem-next'),
                look: look,
                label: 'Next',
                onBack: _back,
                onNext: _lines.values.any((n) => n > 0) ? _onward : null,
              )
            else if (_ask == _Ask.words)
              StepButtons(
                nextKey: const ValueKey('problem-send'),
                look: look,
                label: 'Tell the shop',
                busy: busy,
                onBack: _back,
                onNext:
                    _note.text.length > 500 ||
                        (_mustSay && _note.text.trim().isEmpty)
                    ? null
                    : _send,
              ),
          ],
        ),
      ),
    ),
  );
}
