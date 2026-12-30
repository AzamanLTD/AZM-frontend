// lib/marketplace/shop/my_problem_steps.dart
// =============================================================================
// "SOMETHING IS WRONG": the customer says what, with which things, and what
// would put it right. One question at a time; the question about which things
// is left out when there is only one.
// =============================================================================

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/count_row.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/marketplace/shop/shop_order_parts.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/widgets/security/step_slider.dart';

enum _Ask { what, which, wish, words }

/// The choices in the form only apply to the lines the customer reviewed.
bool sameProblemPurchase(ShopOrderView order, ShopOrderView fresh) {
  if (!order.mayAskShop ||
      !fresh.mayAskShop ||
      order.id != fresh.id ||
      order.storeId != fresh.storeId ||
      order.orderRef != fresh.orderRef ||
      order.status != fresh.status ||
      order.currency != fresh.currency ||
      order.amount != fresh.amount ||
      order.paymentState != fresh.paymentState ||
      order.stage != fresh.stage ||
      order.lines.length != fresh.lines.length ||
      !listEquals(
        order.problems.map((p) => (p.id, p.status)).toList(),
        fresh.problems.map((p) => (p.id, p.status)).toList(),
      )) {
    return false;
  }
  final lines = {for (final item in fresh.lines) item.id: item};
  if (lines.length != fresh.lines.length || lines.containsKey('')) return false;
  for (final item in order.lines) {
    final current = lines.remove(item.id);
    if (current == null ||
        current.productId != item.productId ||
        current.quantity != item.quantity ||
        current.quantity <= 0 ||
        current.name != item.name ||
        current.totalGhs != item.totalGhs ||
        !listEquals(current.choices, item.choices)) {
      return false;
    }
  }
  return lines.isEmpty;
}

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
  bool _ended = false;
  bool _checkFirst = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      authProvider.select((a) => (a.user?.id, a.sessionUnconfirmed)),
      (_, _) {
        if (!mounted || _ended) return;
        _note.clear();
        setState(() => _ended = true);
      },
    );
  }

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
    if (busy || _ended) return;
    final note = _note.text.trim();
    save(
      () async {
        const changed = FormatException(
          'Reopen the order and check the latest details.',
        );
        bool current() =>
            mounted &&
            !_ended &&
            !ref.read(authProvider).sessionUnconfirmed &&
            ModalRoute.of(context)?.isCurrent == true;
        if (!current()) throw changed;
        final api = ref.read(shopFulfilmentApiProvider);
        final fresh = await api.myOrder(widget.order.id);
        if (!current()) throw changed;
        if (!sameProblemPurchase(widget.order, fresh)) {
          ref.invalidate(myShopOrderProvider(widget.order.id));
          if (fresh.id == widget.order.id &&
              fresh.storeId == widget.order.storeId &&
              fresh.openProblem != null) {
            throw const FormatException(
              'There is already a request for this order. Open the order to see it.',
            );
          }
          throw changed;
        }
        // A lost reply can follow a successful write. A check must only read.
        if (_checkFirst) {
          _checkFirst = false;
          throw const FormatException(
            'No new request was found. Review your details before sending again.',
          );
        }
        try {
          await api.sayProblem(
            fresh,
            what: _what!,
            wantsMoney: _wantsMoney!,
            note: note.isEmpty ? null : note,
            lines: {
              for (final e in _lines.entries)
                if (e.value > 0) e.key: e.value,
            },
          );
        } catch (_) {
          if (current()) {
            _checkFirst = true;
            ref.invalidate(myShopOrderProvider(widget.order.id));
          }
          throw const FormatException(
            'Your request was not confirmed. Check the order before sending again.',
          );
        }
        if (!current()) throw changed;
      },
      done: 'Request sent. Check the order for the shop’s answer.',
      after: () => ref.invalidate(myShopOrderProvider(widget.order.id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_ended) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Session changed. Reopen your order.')),
      );
    }
    return _form(context);
  }

  Widget _form(BuildContext context) => PopScope(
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
                label: _checkFirst ? 'Check order' : 'Tell the shop',
                busy: busy,
                onBack: _back,
                onNext:
                    !_checkFirst &&
                        (_note.text.length > 500 ||
                            (_mustSay && _note.text.trim().isEmpty))
                    ? null
                    : _send,
              ),
          ],
        ),
      ),
    ),
  );
}
