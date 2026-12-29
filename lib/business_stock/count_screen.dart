// lib/business_stock/count_screen.dart
// =============================================================================
// COUNTING THE SHELVES: one good after the other, each kept as it is counted,
// so two people can share a shop and a closed phone loses nothing.
//
// The shelf changes only at the end, all of it at once. Something sold or
// received since it was counted is asked again, never overwritten. What nobody
// counted stays as it is.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_goods/goods_data.dart' show goodsProvider;
import 'package:azaman/business_kit/picture_row.dart' show OnePicture;
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/business_stock/stock_data.dart';
import 'package:azaman/work/duty_handovers.dart';
import 'package:azaman/business_stock/stock_screen.dart' show manyOf;
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// "2 more", "3 fewer", "As expected".
String offWords(int off) => switch (off) {
  0 => 'As expected',
  > 0 => '$off more than Azaman had',
  _ => '${-off} fewer than Azaman had',
};

class CountScreen extends ConsumerStatefulWidget {
  const CountScreen({
    super.key,
    required this.businessId,
    required this.countId,
  });

  final String businessId;
  final String countId;

  @override
  ConsumerState<CountScreen> createState() => _CountScreenState();
}

class _CountScreenState extends ConsumerState<CountScreen> {
  /// A longer list is searched, not scrolled.
  static const _most = 60;
  final _word = TextEditingController();

  String get _id => widget.businessId;

  @override
  void dispose() {
    _word.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(stockCountsProvider(_id));
    ref.invalidate(handsProvider(_id));
    try {
      await ref.read(stockCountsProvider(_id).future);
    } catch (_) {
      // The page says it.
    }
  }

  /// [first], then everything not counted yet.
  Future<void> _count(StockCount count, CountLine first) async {
    await pushWithHorizontalTransition<Object?>(
      context,
      _CountOnePage(
        businessId: _id,
        countId: count.id,
        lines: [
          first,
          // Looking at one that is done is about that one only.
          if (!first.done)
            for (final l in count.lines)
              if (!l.done && l.id != first.id) l,
        ],
      ),
    );
    if (mounted) await _refresh();
  }

  Future<void> _finish(StockCount count) async {
    final done = await pushWithHorizontalTransition<Object?>(
      context,
      _FinishCount(businessId: _id, count: count),
    );
    if (!mounted) return;
    done == true ? Navigator.of(context).pop(true) : await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(stockCountsProvider(_id));
    final count = read.valueOrNull
        ?.where((c) => c.id == widget.countId)
        .firstOrNull;
    final access = ref.watch(handsProvider(_id));
    final may =
        !access.isLoading &&
        read.asData != null &&
        (access.asData?.value.can('retail.manage') ?? false);
    return SettingsPage(
      title: 'Count',
      scrollKey: PageStorageKey('count-${widget.countId}'),
      onRefresh: _refresh,
      upper: (context, tone, look) => _upper(tone, look, count),
      lower: (context, tone, look) => count == null
          ? Padding(
              padding: const EdgeInsets.only(top: 16),
              child: read.isLoading
                  ? const Center(child: AzTurning(size: 26))
                  : read.hasError
                  ? SettingsProblem(
                      tone: tone,
                      text: plainError(read.error),
                      onRetry: _refresh,
                    )
                  : SettingsNote(
                      'This count is not here any more.',
                      look: look,
                    ),
            )
          : _list(tone, look, count, may && count.open),
    );
  }

  Widget _upper(AzTwoTone tone, SettingsLook look, StockCount? c) {
    final ink = tone.upper.textPrimary;
    final all = c?.lines.length ?? 0, done = c?.counted ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            c == null ? '—' : '$done of $all',
            key: const ValueKey('count-done'),
            semanticsLabel: c == null ? 'Not known' : '$done of $all counted',
            style: TextStyle(
              color: ink,
              fontSize: 36,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: 12),
        ExcludeSemantics(
          child: ClipRSuperellipse(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: all == 0 ? 0 : done / all,
              minHeight: 10,
              color: ink,
              backgroundColor: tone.chipFill,
            ),
          ),
        ),
      ],
    );
  }

  Widget _list(AzTwoTone tone, SettingsLook look, StockCount c, bool may) {
    final word = _word.text.trim().toLowerCase();
    bool fits(CountLine l) => l.name.toLowerCase().contains(word);
    final again = [
      for (final l in c.lines)
        if (l.again && fits(l)) l,
    ];
    final left = [
      for (final l in c.lines)
        if (l.counted == null && fits(l)) l,
    ];
    final done = [
      for (final l in c.lines)
        if (l.done && fits(l)) l,
    ];
    final next =
        c.lines.where((l) => l.again).firstOrNull ??
        c.lines.where((l) => l.counted == null).firstOrNull;

    List<Widget> group(String title, List<CountLine> all) => [
      if (all.isNotEmpty) ...[
        SettingsGroupTitle(title, look: look),
        SettingsCard(
          tone: tone,
          children: [
            for (final l in all.take(_most))
              SettingsRow(
                key: ValueKey('line-${l.id}'),
                look: look,
                icon: l.done
                    ? HugeIconsStroke.tick02
                    : l.again
                    ? HugeIconsStroke.refresh
                    : HugeIconsStroke.package,
                title: l.name,
                subtitle: l.again
                    ? 'It moved after you counted ${l.counted}'
                    : l.done
                    ? offWords(l.off)
                    : null,
                value: l.done ? '${l.counted}' : null,
                onTap: may ? () => _count(c, l) : null,
              ),
          ],
        ),
        if (all.length > _most)
          SettingsNote(
            '${all.length - _most} more. Type a word to find one.',
            look: look,
          ),
      ],
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        if (may) ...[
          if (next != null) ...[
            SettingsButton(
              key: const ValueKey('count-next'),
              look: look,
              solid: true,
              icon: HugeIconsStroke.taskDaily01,
              label: c.counted == 0 ? 'Start counting' : 'Go on counting',
              onTap: () => _count(c, next),
            ),
            const SizedBox(height: 10),
          ],
          SettingsButton(
            key: const ValueKey('count-finish'),
            look: look,
            solid: next == null,
            label: c.counted == 0 ? 'Close it without counting' : 'Finish',
            onTap: () => _finish(c),
          ),
          const SizedBox(height: 14),
          DutyHandovers(
            key: ValueKey(('STOCK', _id, c.id)),
            businessId: _id,
            kind: 'STOCK',
            jobId: c.id,
            onChanged: () {
              if (mounted && widget.countId == c.id) {
                ref.invalidate(stockCountsProvider(_id));
              }
            },
          ),
        ],
        if (c.lines.length > 8)
          StepField(
            key: const ValueKey('count-word'),
            tone: tone,
            look: look,
            controller: _word,
            label: 'Find one',
            onChanged: () => setState(() {}),
            onDone: () => FocusScope.of(context).unfocus(),
          ),
        ...group('Count these again', again),
        ...group('Not counted yet', left),
        ...group('Counted', done),
        if (word.isNotEmpty && again.isEmpty && left.isEmpty && done.isEmpty)
          SettingsNote('Nothing is called “${_word.text.trim()}”.', look: look),
        SettingsNote(
          'Products counted by size are counted on their own page, under '
          'Products.',
          look: look,
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}

/// One good after the other: how many are there?
class _CountOnePage extends ConsumerStatefulWidget {
  const _CountOnePage({
    required this.businessId,
    required this.countId,
    required this.lines,
  });

  final String businessId;
  final String countId;
  final List<CountLine> lines;

  @override
  ConsumerState<_CountOnePage> createState() => _CountOnePageState();
}

class _CountOnePageState extends ConsumerState<_CountOnePage> {
  final _text = TextEditingController();
  late final List<CountLine> _lines = [...widget.lines];
  int _at = 0;
  bool _busy = false;
  String? _error;

  CountLine get _l => _lines[_at];

  /// The figure the person is shown, and the count is against.
  int get _shown => _l.now ?? _l.had;
  int? get _n => int.tryParse(_text.text);

  @override
  void initState() {
    super.initState();
    if (_l.done) _text.text = '${_l.counted}';
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _on() {
    if (_at + 1 == _lines.length) return Navigator.of(context).pop(true);
    setState(() {
      _at++;
      _text.clear();
      _error = null;
      _busy = false;
    });
  }

  Future<void> _keep() async {
    final n = _n;
    if (_busy || n == null || !_canCount) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final api = ref.read(stockApiProvider(widget.businessId));
    try {
      await api.count(
        widget.countId,
        _l.id,
        n,
        shown: _shown,
        previous: _l.counted,
      );
    } catch (e) {
      // It may have been sold meanwhile: the figure to count against is new.
      if (!mounted ||
          !_canCount ||
          !identical(api, ref.read(stockApiProvider(widget.businessId)))) {
        if (mounted) Navigator.of(context).pop();
        return;
      }
      final fresh = await _readAgain(api);
      if (!mounted) return;
      if (!_canCount ||
          !identical(api, ref.read(stockApiProvider(widget.businessId)))) {
        Navigator.of(context).pop();
        return;
      }
      if (StockApi.mayHaveReachedServer(e) &&
          _l.counted != n &&
          fresh != null &&
          fresh.done &&
          fresh.counted == n &&
          fresh.had == _shown &&
          fresh.now == _shown) {
        _on();
        return;
      }
      AzamanHaptics.warn();
      setState(() {
        _busy = false;
        if (fresh != null &&
            (fresh.now != _shown || fresh.counted != _l.counted)) {
          _lines[_at] = fresh;
          _text.clear();
        }
        _error = plainError(e);
      });
      return;
    }
    if (!mounted) return;
    AzamanHaptics.confirm();
    _on();
  }

  Future<CountLine?> _readAgain(StockApi api) async {
    try {
      return (await api.counts())
          .where((c) => c.id == widget.countId && c.open)
          .firstOrNull
          ?.lines
          .where((l) => l.id == _l.id)
          .firstOrNull;
    } catch (_) {
      return null;
    }
  }

  bool get _canCount {
    final access = ref.read(handsProvider(widget.businessId));
    return !access.isLoading &&
        (access.asData?.value.can('retail.manage') ?? false);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(stockApiProvider(widget.businessId));
    ref.watch(handsProvider(widget.businessId));
    return PopScope(
      canPop: !_busy,
      child: SettingsPage(
        title: _lines.length == 1 ? 'Count' : '${_at + 1} of ${_lines.length}',
        lower: (context, tone, look) => StepSlider(
          step: _at,
          child: Column(
            key: ValueKey('counting-${_l.id}'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 18),
                child: Center(
                  child: ExcludeSemantics(
                    child: OnePicture(url: _l.picture, look: look, side: 112),
                  ),
                ),
              ),
              StepQuestion(
                '${_l.name}: how many are there?',
                look: look,
                under: [
                  'Azaman has $_shown.',
                  if ((_l.aside ?? 0) > 0)
                    '${_l.aside} more ${_l.aside == 1 ? 'is' : 'are'} set aside '
                        'for orders: do not count those.',
                ].join(' '),
                error: _error,
                errorKey: const ValueKey('count-error'),
              ),
              StepField(
                key: const ValueKey('count-field'),
                tone: tone,
                look: look,
                controller: _text,
                label: 'On the shelf',
                size: 26,
                autofocus: true,
                keyboard: TextInputType.number,
                only: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(7),
                ],
                onChanged: () => setState(() {}),
                onDone: _keep,
              ),
              StepButtons(
                nextKey: const ValueKey('count-keep'),
                look: look,
                label: _at + 1 == _lines.length ? 'Keep it' : 'Next',
                busy: _busy,
                onNext: !_canCount || _n == null ? null : _keep,
              ),
              if (_lines.length > 1)
                SettingsButton(
                  key: const ValueKey('count-skip'),
                  look: look,
                  label: 'Skip this one',
                  onTap: _busy ? null : _on,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What will change, before it does.
class _FinishCount extends ConsumerStatefulWidget {
  const _FinishCount({required this.businessId, required this.count});

  final String businessId;
  final StockCount count;

  @override
  ConsumerState<_FinishCount> createState() => _FinishCountState();
}

class _FinishCountState extends ConsumerState<_FinishCount>
    with SavesOnce<_FinishCount> {
  @override
  Widget build(BuildContext context) {
    final c = widget.count;
    final mayApply =
        ref
            .watch(handsProvider(widget.businessId))
            .asData
            ?.value
            .can('retail.manage') ??
        false;
    final off = [
      for (final l in c.lines)
        if (l.done && l.off != 0) l,
    ];
    final again = c.lines.where((l) => l.again).length;
    final rest = c.lines.length - c.counted - again;
    return PopScope(
      canPop: !busy,
      child: SettingsPage(
        title: 'Finish',
        lower: (context, tone, look) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StepQuestion(
              c.counted == 0
                  ? 'Close this count?'
                  : off.isEmpty
                  ? 'Everything is as Azaman had it'
                  : '${manyOf(off.length, 'product')} will change',
              look: look,
              under: again > 0
                  ? '${manyOf(again, 'product')} moved after you counted. Count '
                        '${again == 1 ? 'it' : 'them'} again first.'
                  : c.counted == 0
                  ? 'Nothing changes on the shelf.'
                  : rest > 0
                  ? '${manyOf(rest, 'product')} you did not count '
                        '${rest == 1 ? 'stays' : 'stay'} as '
                        '${rest == 1 ? 'it is' : 'they are'}.'
                  : null,
              error: error,
              errorKey: const ValueKey('finish-error'),
            ),
            if (off.isNotEmpty)
              SettingsCard(
                tone: tone,
                children: [
                  for (final l in off)
                    SettingsRow(
                      look: look,
                      icon: HugeIconsStroke.package,
                      title: l.name,
                      subtitle: offWords(l.off),
                      value: '${l.had} to ${l.counted}',
                      valueSpoken: 'from ${l.had} to ${l.counted}',
                    ),
                ],
              ),
            StepButtons(
              nextKey: const ValueKey('finish-save'),
              look: look,
              label: c.counted == 0 ? 'Close it' : 'Finish the count',
              busy: busy,
              onNext: !mayApply || again > 0
                  ? null
                  : () => save(
                      () => ref
                          .read(stockApiProvider(widget.businessId))
                          .putInPlace(c),
                      done: c.counted == 0
                          ? 'Closed. Nothing changed.'
                          : 'Your stock is as you counted it.',
                      after: () {
                        readStockAgain(ref, widget.businessId);
                        ref.invalidate(goodsProvider);
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
