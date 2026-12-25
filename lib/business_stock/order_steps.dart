// lib/business_stock/order_steps.dart
// =============================================================================
// ORDERING GOODS, ONE QUESTION AT A TIME
//
//   what     each good: how many, one by one or in packs, and what one costs
//   who      somebody we buy from, or somebody new
//   when     the day it should come, which may be left open
//
// Azaman keeps the order; it does not send it. The page of the order, which
// opens next, sends it to the supplier. When the answer to the last step is
// lost, the orders are read before anything is tried again, so nothing is
// ordered twice.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_goods/goods_data.dart';
import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/picture_row.dart' show OnePicture;
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_stock/order_screen.dart';
import 'package:azaman/business_stock/stock_data.dart';
import 'package:azaman/business_stock/suppliers_screen.dart' show NewSupplier;
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart' show ApiException;
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// The good an order begins with.
typedef FirstGood = ({String id, String name, String? picture});

enum _Step { what, who, when }

class OrderSteps extends ConsumerStatefulWidget {
  const OrderSteps({super.key, required this.businessId, this.first});

  final String businessId;
  final FirstGood? first;

  @override
  ConsumerState<OrderSteps> createState() => _OrderStepsState();
}

class _OrderStepsState extends ConsumerState<OrderSteps> {
  _Step _step = _Step.what;
  final _what = <Wanted>[];
  Supplier? _who;
  DateTime? _when;
  bool _busy = false;
  String? _error;

  String get _id => widget.businessId;
  int get _total => _what.fold(0, (sum, w) => sum + w.pesewas);

  @override
  void initState() {
    super.initState();
    if (widget.first case final first?) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _howMany(first));
    }
  }

  void _go(_Step step) {
    FocusScope.of(context).unfocus();
    setState(() {
      _step = step;
      _error = null;
    });
  }

  Future<void> _add() async {
    final good = await pushWithHorizontalTransition<FirstGood>(
      context,
      _PickGood(businessId: _id),
    );
    if (good != null && mounted) await _howMany(good);
  }

  /// The same good twice is one line, put right.
  Future<void> _howMany(FirstGood good) async {
    final at = _what.indexWhere((w) => w.goodId == good.id);
    final line = await pushWithHorizontalTransition<Wanted>(
      context,
      _LineSteps(
        businessId: _id,
        good: good,
        before: at < 0 ? null : _what[at],
      ),
    );
    if (line == null || !mounted) return;
    setState(() {
      if (at >= 0) _what.removeAt(at);
      if (line.count > 0) _what.insert(at < 0 ? _what.length : at, line);
    });
  }

  Future<void> _somebodyNew() async {
    final made = await pushWithHorizontalTransition<Object?>(
      context,
      NewSupplier(businessId: _id),
    );
    if (made is! Supplier || !mounted) return;
    _who = made;
    _go(_Step.when);
  }

  Future<void> _pickDay() async {
    final now = ref.read(azClockProvider)();
    final day = await showDatePicker(
      context: context,
      initialDate: _when ?? now.add(const Duration(days: 1)),
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 1, now.month, now.day),
      helpText: 'The day it should come',
    );
    if (day != null && mounted) setState(() => _when = day);
  }

  static String _sign(Iterable<(String?, int, int?, String?)> lines) =>
      (lines.map((l) => '$l').toList()..sort()).join();

  /// The order itself, when it was made and only the answer did not come.
  Future<GoodsOrder?> _madeAlready(StockApi api, Set<String> known) async {
    try {
      final asked = _sign(
        _what.map((w) => (w.goodId, w.count, w.inPack, w.cost)),
      );
      return (await api.orders())
          .where(
            (o) =>
                !known.contains(o.id) &&
                o.supplier?.id == _who!.id &&
                _sign(
                      o.lines.map((l) => (l.goodId, l.count, l.inPack, l.cost)),
                    ) ==
                    asked,
          )
          .firstOrNull;
    } catch (_) {
      return null;
    }
  }

  Future<void> _save() async {
    if (_busy || _what.isEmpty || _who == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final api = ref.read(stockApiProvider(_id));
    GoodsOrder? made;
    try {
      final known = {for (final o in await api.orders()) o.id};
      try {
        made = await api.order(_who!.id, _what, expected: _when);
      } catch (e) {
        if (e is ApiException && e.statusCode >= 400 && e.statusCode < 500) {
          rethrow;
        }
        made = await _madeAlready(api, known);
        if (made == null) rethrow;
      }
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
    readStockAgain(ref, _id);
    // The order takes the place of these questions.
    unawaited(
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<Object?>(
          builder: (_) => GoodsOrderScreen(
            businessId: _id,
            orderId: made!.id,
            justMade: true,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy && _step == _Step.what,
    onPopInvokedWithResult: (left, _) {
      if (!left && !_busy) _go(_Step.values[_step.index - 1]);
    },
    child: SettingsPage(
      title: 'Order goods',
      lower: (context, tone, look) => StepSlider(
        step: _step.index,
        child: switch (_step) {
          _Step.what => _whatStep(tone, look),
          _Step.who => _whoStep(tone, look),
          _Step.when => _whenStep(tone, look),
        },
      ),
    ),
  );

  Widget _whatStep(AzTwoTone tone, SettingsLook look) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      StepQuestion(
        _what.isEmpty ? 'What do you need?' : 'Anything else?',
        look: look,
      ),
      if (_what.isNotEmpty) ...[
        SettingsCard(
          tone: tone,
          children: [
            for (final w in _what)
              SettingsRow(
                key: ValueKey('wanted-${w.goodId}'),
                look: look,
                icon: HugeIconsStroke.package,
                title: w.name,
                subtitle: countWords(w.count, w.inPack),
                value: cedis(fromPesewas(w.pesewas)),
                onTap: () =>
                    _howMany((id: w.goodId, name: w.name, picture: w.picture)),
              ),
          ],
        ),
        const SizedBox(height: 12),
      ],
      SettingsButton(
        key: const ValueKey('order-add'),
        look: look,
        solid: _what.isEmpty,
        icon: HugeIconsStroke.add01,
        label: _what.isEmpty ? 'Choose a product' : 'Add another',
        onTap: _add,
      ),
      if (_what.isNotEmpty)
        StepButtons(
          nextKey: const ValueKey('order-next'),
          look: look,
          label: 'Next',
          onNext: () => _go(_Step.who),
        ),
    ],
  );

  Widget _whoStep(AzTwoTone tone, SettingsLook look) {
    final read = ref.watch(suppliersProvider(_id));
    final all = [
      for (final s in read.valueOrNull ?? const <Supplier>[])
        if (!s.hidden) s,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepQuestion('Who do you order from?', look: look),
        if (read.isLoading && !read.hasValue)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 30),
            child: Center(child: AzTurning(size: 24)),
          )
        else if (read.hasError && !read.hasValue)
          SettingsProblem(
            tone: tone,
            text: plainError(read.error),
            onRetry: () => ref.invalidate(suppliersProvider(_id)),
          ),
        for (final s in all)
          ChoiceCard(
            key: ValueKey('from-${s.id}'),
            tone: tone,
            title: s.name,
            words: s.phone ?? '',
            chosen: _who?.id == s.id,
            onTap: () {
              _who = s;
              _go(_Step.when);
            },
          ),
        SettingsButton(
          key: const ValueKey('from-new'),
          look: look,
          icon: HugeIconsStroke.add01,
          label: 'Somebody new',
          onTap: _somebodyNew,
        ),
        StepButtons(
          nextKey: const ValueKey('order-next'),
          look: look,
          label: 'Next',
          onBack: () => _go(_Step.what),
          onNext: _who == null ? null : () => _go(_Step.when),
        ),
      ],
    );
  }

  Widget _whenStep(AzTwoTone tone, SettingsLook look) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      StepQuestion(
        '${cedis(fromPesewas(_total))} from ${_who!.name}',
        look: look,
        under:
            'Azaman keeps the order here. On the next page you send it to '
            'them.',
        error: _error,
        errorKey: const ValueKey('order-error'),
      ),
      SettingsCard(
        tone: tone,
        children: [
          SettingsRow(
            key: const ValueKey('order-day'),
            look: look,
            icon: HugeIconsStroke.calendar03,
            title: 'When should it come?',
            value: _when == null
                ? 'Not said'
                : DateFormat('EEE d MMM').format(_when!),
            onTap: _busy ? null : _pickDay,
          ),
          for (final w in _what)
            SettingsRow(
              look: look,
              icon: HugeIconsStroke.package,
              title: w.name,
              subtitle: countWords(w.count, w.inPack),
              value: cedis(fromPesewas(w.pesewas)),
            ),
        ],
      ),
      StepButtons(
        nextKey: const ValueKey('order-save'),
        look: look,
        label: 'Make the order',
        busy: _busy,
        onBack: () => _go(_Step.who),
        onNext: _save,
      ),
    ],
  );
}

/// Something we sell, found by a word.
class _PickGood extends ConsumerStatefulWidget {
  const _PickGood({required this.businessId});

  final String businessId;

  @override
  ConsumerState<_PickGood> createState() => _PickGoodState();
}

class _PickGoodState extends ConsumerState<_PickGood> {
  final _word = TextEditingController();
  Timer? _typing;
  Look _look = const Look();

  @override
  void dispose() {
    _typing?.cancel();
    _word.dispose();
    super.dispose();
  }

  void _typed() {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 350), () {
      if (mounted) setState(() => _look = Look(word: _word.text.trim()));
    });
  }

  @override
  Widget build(BuildContext context) {
    final key = (widget.businessId, _look);
    final read = ref.watch(goodsProvider(key));
    return SettingsPage(
      title: 'Choose a product',
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          StepField(
            key: const ValueKey('good-word'),
            tone: tone,
            look: look,
            controller: _word,
            label: 'Its name or code',
            onChanged: _typed,
            onDone: () => FocusScope.of(context).unfocus(),
          ),
          const SizedBox(height: 14),
          ...read.when(
            skipLoadingOnReload: true,
            loading: () => const [
              Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: AzTurning(size: 26)),
              ),
            ],
            error: (e, _) => [
              SettingsProblem(
                tone: tone,
                text: plainError(e),
                onRetry: () => ref.invalidate(goodsProvider(key)),
              ),
            ],
            data: (list) => [
              if (list.goods.isEmpty)
                SettingsNote(
                  _look.word.isEmpty
                      ? 'You sell nothing here yet. Add it under Products '
                            'first.'
                      : 'Nothing is called “${_look.word}”.',
                  look: look,
                )
              else
                SettingsCard(
                  tone: tone,
                  children: [
                    for (final g in list.goods)
                      ListTile(
                        key: ValueKey('pick-${g.id}'),
                        minTileHeight: 60,
                        leading: OnePicture(
                          url: g.picture,
                          look: look,
                          side: 44,
                        ),
                        title: Text(
                          g.name,
                          style: TextStyle(
                            color: look.ink,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: !g.counted || g.left == null
                            ? null
                            : Text(
                                '${g.left} left',
                                style: TextStyle(
                                  color: look.quietInk,
                                  fontSize: 12.5,
                                ),
                              ),
                        onTap: () => Navigator.of(context).pop<FirstGood>((
                          id: g.id,
                          name: g.name,
                          picture: g.picture,
                        )),
                      ),
                  ],
                ),
              if (list.next != null)
                SettingsNote(
                  'There are more. Type a word to find it.',
                  look: look,
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

/// How many of one good, and what one costs. Leaves with the [Wanted]; a
/// count of 0 takes the line off.
class _LineSteps extends ConsumerStatefulWidget {
  const _LineSteps({required this.businessId, required this.good, this.before});

  final String businessId;
  final FirstGood good;
  final Wanted? before;

  @override
  ConsumerState<_LineSteps> createState() => _LineStepsState();
}

class _LineStepsState extends ConsumerState<_LineSteps> {
  static const _single = 'One by one', _packs = 'In packs';

  /// What the server takes on one line.
  static const _mostUnits = 1000000;

  late final _count = TextEditingController(
    text: widget.before == null ? '' : '${widget.before!.count}',
  );
  late final _pack = TextEditingController(
    text: widget.before?.inPack?.toString() ?? '',
  );
  late final _cost = TextEditingController(text: widget.before?.cost ?? '');
  late bool _inPacks = widget.before?.inPack != null;
  bool _costStep = false;

  int? get _n => int.tryParse(_count.text);
  int? get _size => _inPacks ? int.tryParse(_pack.text) : null;
  bool get _many =>
      (_n ?? 0) > 0 &&
      (!_inPacks || (_size ?? 0) >= 2) &&
      _n! * (_size ?? 1) <= _mostUnits;
  String? get _price => twoPlaces(_cost.text);

  @override
  void dispose() {
    _count.dispose();
    _pack.dispose();
    _cost.dispose();
    super.dispose();
  }

  void _go(bool cost) {
    if (cost && !_many) return;
    FocusScope.of(context).unfocus();
    // What was paid last time, for one: a pack of them is asked fresh.
    if (cost && _cost.text.isEmpty && !_inPacks) {
      final last = ref
          .read(goodProvider((widget.businessId, widget.good.id)))
          .valueOrNull
          ?.cost;
      if (last != null) _cost.text = last;
    }
    setState(() => _costStep = cost);
  }

  void _done({bool off = false}) {
    if (!off && _price == null) return;
    Navigator.of(context).pop(
      Wanted(
        goodId: widget.good.id,
        name: widget.good.name,
        picture: widget.good.picture,
        count: off ? 0 : _n!,
        inPack: _size,
        cost: _price ?? '0.00',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(goodProvider((widget.businessId, widget.good.id)));
    return PopScope(
      canPop: !_costStep,
      onPopInvokedWithResult: (left, _) {
        if (!left) _go(false);
      },
      child: SettingsPage(
        title: widget.good.name,
        lower: (context, tone, look) => StepSlider(
          step: _costStep ? 1 : 0,
          child: _costStep ? _costPage(tone, look) : _countPage(tone, look),
        ),
      ),
    );
  }

  Widget _number(
    AzTwoTone tone,
    SettingsLook look,
    String key,
    TextEditingController c,
    String label, {
    bool first = false,
  }) => StepField(
    key: ValueKey(key),
    tone: tone,
    look: look,
    controller: c,
    label: label,
    size: 22,
    autofocus: first,
    keyboard: TextInputType.number,
    only: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(6),
    ],
    onChanged: () => setState(() {}),
    onDone: () => _go(true),
  );

  Widget _countPage(AzTwoTone tone, SettingsLook look) => Column(
    key: const ValueKey('line-count'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      StepQuestion(
        'How many do you order?',
        look: look,
        under: _inPacks && _many ? '${_n! * _size!} in all' : null,
        error: (_n ?? 0) * (_size ?? 1) > _mostUnits
            ? 'That is more than one order can hold.'
            : null,
      ),
      StepChips(
        tone: tone,
        all: const [_single, _packs],
        chosen: (one) => (one == _packs) == _inPacks,
        onTap: (one) => setState(() => _inPacks = one == _packs),
      ),
      const SizedBox(height: 12),
      _number(
        tone,
        look,
        'line-many',
        _count,
        _inPacks ? 'How many packs' : 'How many',
        first: true,
      ),
      if (_inPacks) ...[
        const SizedBox(height: 10),
        _number(tone, look, 'line-pack', _pack, 'How many in one pack'),
      ],
      StepButtons(
        nextKey: const ValueKey('line-next'),
        look: look,
        label: 'Next',
        onNext: _many ? () => _go(true) : null,
      ),
      if (widget.before != null)
        SettingsButton(
          key: const ValueKey('line-off'),
          look: look,
          label: 'Take it off the order',
          onTap: () => _done(off: true),
        ),
    ],
  );

  Widget _costPage(AzTwoTone tone, SettingsLook look) {
    final price = pesewasOf(_price);
    return Column(
      key: const ValueKey('line-cost-page'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepQuestion(
          _inPacks ? 'What does one pack cost?' : 'What does one cost?',
          look: look,
          under: price == null
              ? 'What you pay the supplier, not your own price.'
              : '${cedis(fromPesewas(price * _n!))} for '
                    '${countWords(_n!, _size)}',
        ),
        StepField(
          key: const ValueKey('line-cost'),
          tone: tone,
          look: look,
          controller: _cost,
          label: 'Cost',
          prefix: 'GH₵ ',
          size: 24,
          autofocus: true,
          keyboard: const TextInputType.numberWithOptions(decimal: true),
          only: [cedisTyped],
          onChanged: () => setState(() {}),
          onDone: _done,
        ),
        StepButtons(
          nextKey: const ValueKey('line-save'),
          look: look,
          label: 'Put it on the order',
          onBack: () => _go(false),
          onNext: _price == null ? null : _done,
        ),
      ],
    );
  }
}
