// lib/business_goods/choices_screen.dart
// =============================================================================
// SIZES AND EXTRAS of one product. Sizes: the customer picks one. Extras: the
// customer may add some. Each says what it adds to the price. Nothing is saved
// until Save, and then all of it at once. When the shop counts each size and
// the sizes changed, the next question is how many there are of each.
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:uuid/uuid.dart';
import 'package:azaman/work/shop/size_guides.dart';

import 'package:azaman/business_goods/good_steps.dart';
import 'package:azaman/business_goods/goods_data.dart';
import 'package:azaman/business_goods/goods_screen.dart' show readGoodsAgain;
import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class ChoicesScreen extends ConsumerStatefulWidget {
  const ChoicesScreen({
    super.key,
    required this.businessId,
    required this.good,
    this.retail = false,
  });

  final bool retail;
  final String businessId;
  final WholeGood good;

  @override
  ConsumerState<ChoicesScreen> createState() => _ChoicesScreenState();
}

class _ChoicesScreenState extends ConsumerState<ChoicesScreen> {
  late List<ChoiceGroup> _sizes = widget.good.sizes;
  late List<ChoiceGroup> _extras = widget.good.extras;
  bool _busy = false;
  String? _error;

  static bool _same(List<ChoiceGroup> a, List<ChoiceGroup> b) =>
      a.length == b.length &&
      [
        for (final (i, g) in a.indexed)
          g.name == b[i].name &&
              g.must == b[i].must &&
              g.most == b[i].most &&
              listEquals(g.choices, b[i].choices),
      ].every((same) => same);

  bool get _changed =>
      !_same(_sizes, widget.good.sizes) || !_same(_extras, widget.good.extras);

  /// Whether the names that are counted one by one are no longer the same.
  bool get _countAgain {
    final counted = widget.good.good.countedGroup;
    if (counted == null) return false;
    Set<String> names(List<ChoiceGroup> all) => {
      for (final g in all)
        if (g.name == counted)
          for (final c in g.choices) c.name,
    };
    return !setEquals(names(_sizes), names(widget.good.sizes));
  }

  void _put(bool size, int at, ChoiceGroup? group) => setState(() {
    _error = null;
    final all = [...(size ? _sizes : _extras)];
    if (group == null || group.choices.isEmpty) {
      if (at < all.length) all.removeAt(at);
    } else if (at < all.length) {
      all[at] = group;
    } else {
      all.add(group);
    }
    size ? _sizes = all : _extras = all;
  });

  /// One choice, new or changed; asked on its own page.
  Future<void> _ask(bool size, int at, ChoiceGroup group, [int? which]) async {
    final answer = await pushWithHorizontalTransition<_Answer>(
      context,
      _ChoiceStep(
        title: group.name,
        retail: widget.retail,
        otherKinds: {
          for (final g in _sizes)
            for (final c in g.choices)
              if (!identical(c, which == null ? null : group.choices[which]) &&
                  c.bodySize != null)
                c.bodySize!['kind'].toString(),
        },
        size: size,
        group: group,
        now: which == null ? null : group.choices[which],
      ),
    );
    if (answer == null || !mounted) return;
    final all = [...group.choices];
    if (answer.choice == null) {
      all.removeAt(which!);
    } else if (which == null) {
      all.add(answer.choice!);
    } else {
      all[which] = answer.choice!;
    }
    _put(size, at, group.withChoices(all));
  }

  Future<void> _newGroup(bool size) async {
    final group = await pushWithHorizontalTransition<ChoiceGroup>(
      context,
      _GroupStep(size: size, taken: [..._sizes, ..._extras]),
    );
    if (group == null || !mounted) return;
    final at = (size ? _sizes : _extras).length;
    await _ask(size, at, group);
  }

  Future<void> _save() async {
    if (_busy) return;
    if (_countAgain && _sizes.any((g) => g.must)) {
      if (!_same(_extras, widget.good.extras)) {
        setState(
          () => _error =
              'Save the extras first, then change the sizes: they '
              'need a new count.',
        );
        return;
      }
      final saved = await pushWithHorizontalTransition<bool>(
        context,
        GoodSteps.correct(
          businessId: widget.businessId,
          good: widget.good,
          only: GoodQuestion.stock,
          sizes: _sizes,
        ),
      );
      if (saved == true && mounted) Navigator.of(context).pop();
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final Json fields = {
      if (!_same(_sizes, widget.good.sizes)) ...{
        'variants': [for (final g in _sizes) g.sentAsSize],
        // No sizes left to count: one figure again.
        if (_countAgain) 'stockBySize': null,
      },
      if (!_same(_extras, widget.good.extras))
        'modifierGroups': [for (final g in _extras) g.sentAsExtra],
    };
    try {
      await ref
          .read(goodsApiProvider(widget.businessId))
          .correct(widget.good.good, fields, key: const Uuid().v4());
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
    readGoodsAgain(ref, widget.businessId);
    say(context, 'Saved.');
    Navigator.of(context).pop();
  }

  Future<void> _leave() async {
    final yes = await AzamanConfirmSheet.show(
      context,
      title: 'Leave without saving?',
      message: 'The sizes and extras stay as they were.',
      confirmLabel: 'Leave',
      cancelLabel: 'Stay here',
    );
    if (yes == true && mounted) {
      setState(() {
        _sizes = widget.good.sizes;
        _extras = widget.good.extras;
      });
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy && !_changed,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !_busy) _leave();
    },
    child: SettingsPage(
      title: widget.good.good.name,
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StepQuestion(
            'Sizes and extras',
            look: look,
            under: _sizes.isEmpty && _extras.isEmpty
                ? 'Does it come in sizes, or can a customer add something?'
                : null,
            error: _error,
            errorKey: const ValueKey('choices-error'),
          ),
          for (final (i, g) in _sizes.indexed)
            ..._group(tone, look, true, i, g),
          for (final (i, g) in _extras.indexed)
            ..._group(tone, look, false, i, g),
          SettingsCard(
            tone: tone,
            children: [
              SettingsRow(
                key: const ValueKey('choices-size'),
                look: look,
                icon: HugeIconsStroke.add01,
                title: _sizes.isEmpty ? 'Add sizes' : 'Add another kind',
                subtitle: 'The customer picks one: size, colour',
                onTap: _busy ? null : () => _newGroup(true),
              ),
              SettingsRow(
                key: const ValueKey('choices-extra'),
                look: look,
                icon: HugeIconsStroke.add01,
                title: 'Add extras',
                subtitle: 'The customer may add some: egg, gift wrap',
                onTap: _busy ? null : () => _newGroup(false),
              ),
            ],
          ),
          StepButtons(
            nextKey: const ValueKey('choices-save'),
            look: look,
            label: _countAgain ? 'Next: how many of each' : 'Save',
            busy: _busy,
            onNext: _changed ? _save : null,
          ),
        ],
      ),
    ),
  );

  List<Widget> _group(
    AzTwoTone tone,
    SettingsLook look,
    bool size,
    int at,
    ChoiceGroup g,
  ) => [
    SettingsGroupTitle(
      size
          ? g.must
                ? '${g.name}: the customer picks one'
                : '${g.name}: the customer may pick one'
          : g.most == 1
          ? '${g.name}: up to one'
          : '${g.name}: up to ${g.most}',
      look: look,
    ),
    SettingsCard(
      tone: tone,
      children: [
        for (final (i, c) in g.choices.indexed)
          SettingsRow(
            key: ValueKey('choice-${g.name}-${c.name}'),
            look: look,
            icon: HugeIconsStroke.checkmarkCircle02,
            title: c.name,
            value: addsWords(c.adds),
            onTap: _busy ? null : () => _ask(size, at, g, i),
          ),
        SettingsRow(
          key: ValueKey('choice-add-${g.name}'),
          look: look,
          icon: HugeIconsStroke.add01,
          title: 'Add one more',
          onTap: _busy ? null : () => _ask(size, at, g),
        ),
      ],
    ),
    const SizedBox(height: 14),
  ];
}

/// "+GH₵ 10.00", "−GH₵ 5.00" or "The same price".
String addsWords(String? adds) {
  if (adds == null) return 'The same price';
  final less = adds.startsWith('-');
  return '${less ? '−' : '+'}${cedis(less ? adds.substring(1) : adds)}';
}

typedef _Answer = ({Choice? choice});

/// One size or extra: its name and what it adds.
class _ChoiceStep extends StatefulWidget {
  const _ChoiceStep({
    required this.title,
    required this.size,
    required this.group,
    required this.retail,
    required this.otherKinds,
    this.now,
  });

  final String title;
  final bool size;
  final ChoiceGroup group;
  final bool retail;
  final Set<String> otherKinds;
  final Choice? now;

  @override
  State<_ChoiceStep> createState() => _ChoiceStepState();
}

class _ChoiceStepState extends State<_ChoiceStep> {
  late final _name = TextEditingController(text: widget.now?.name);
  late Json? chart = widget.now?.bodySize;
  late bool _less = widget.now?.adds?.startsWith('-') ?? false;
  late final _adds = TextEditingController(
    text: widget.now?.adds?.replaceFirst('-', ''),
  );

  @override
  void dispose() {
    _name.dispose();
    _adds.dispose();
    super.dispose();
  }

  String? get _wrong {
    final name = _name.text.trim().toLowerCase();
    final twice = widget.group.choices.any(
      (c) => !identical(c, widget.now) && c.name.toLowerCase() == name,
    );
    return twice ? 'There is already one with this name.' : null;
  }

  bool get _ready =>
      _name.text.trim().isNotEmpty &&
      _wrong == null &&
      (_adds.text.trim().isEmpty || twoPlaces(_adds.text) != null);

  void _done() {
    if (!_ready) return;
    final adds = twoPlaces(_adds.text);
    final costs = adds != null && double.parse(adds) > 0;
    Navigator.of(context).pop((
      choice: Choice(
        _name.text.trim(),
        costs ? '${_less ? '-' : ''}$adds' : null,
        chart,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: widget.title,
    lower: (context, tone, look) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepQuestion(
          widget.size ? 'Which one?' : 'What can they add?',
          look: look,
          error: _wrong,
          errorKey: const ValueKey('choice-error'),
        ),
        StepField(
          key: const ValueKey('choice-name'),
          tone: tone,
          look: look,
          controller: _name,
          label: widget.size ? 'For example Large' : 'For example Egg',
          autofocus: widget.now == null,
          onChanged: () => setState(() {}),
        ),
        const SizedBox(height: 10),
        StepField(
          key: const ValueKey('choice-adds'),
          tone: tone,
          look: look,
          controller: _adds,
          label: _less ? 'It costs less by' : 'It costs more by',
          prefix: 'GH₵ ',
          keyboard: const TextInputType.numberWithOptions(decimal: true),
          only: [cedisTyped],
          onChanged: () => setState(() {}),
          onDone: _done,
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (widget.size)
              SettingsButton(
                key: const ValueKey('choice-less'),
                look: look,
                label: _less ? 'It costs more' : 'It costs less',
                onTap: () => setState(() => _less = !_less),
              ),
            if (widget.now != null)
              SettingsButton(
                key: const ValueKey('choice-remove'),
                look: look,
                label: 'Remove it',
                onTap: () => Navigator.of(context).pop((choice: null)),
              ),
          ],
        ),
        if (widget.size && (widget.retail || chart != null))
          SettingsButton(
            key: const ValueKey('choice-guide'),
            look: look,
            label: chart == null
                ? 'Add a body size guide'
                : 'Edit body size guide',
            onTap: () async {
              final result =
                  await pushWithHorizontalTransition<({Json? chart})>(
                    context,
                    SizeGuide(
                      name: _name.text,
                      initial: chart,
                      otherKinds: widget.otherKinds,
                    ),
                  );
              if (mounted && result != null) {
                setState(() => chart = result.chart);
              }
            },
          ),
        StepButtons(
          nextKey: const ValueKey('choice-done'),
          look: look,
          label: 'Done',
          onNext: _ready ? _done : null,
        ),
      ],
    ),
  );
}

/// What a new group is called, and for extras how many may be picked.
class _GroupStep extends StatefulWidget {
  const _GroupStep({required this.size, required this.taken});

  final bool size;
  final List<ChoiceGroup> taken;

  @override
  State<_GroupStep> createState() => _GroupStepState();
}

class _GroupStepState extends State<_GroupStep> {
  static const _kinds = ['Size', 'Colour', 'Spice'];
  static const _extras = ['Extras', 'Drinks', 'Sides', 'Gift wrap'];

  late final _name = TextEditingController();
  int _most = 3;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool _isTaken(String name) => widget.taken.any(
    (g) => g.name.toLowerCase() == name.trim().toLowerCase(),
  );

  @override
  Widget build(BuildContext context) {
    final name = _name.text.trim();
    return SettingsPage(
      title: widget.size ? 'Sizes' : 'Extras',
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StepQuestion(
            widget.size ? 'What do they choose by?' : 'What do you call them?',
            look: look,
            error: _isTaken(name) ? 'You have that one already.' : null,
          ),
          StepChips(
            tone: tone,
            keyName: 'group',
            all: [
              for (final one in widget.size ? _kinds : _extras)
                if (!_isTaken(one)) one,
            ],
            chosen: (one) => one == name,
            onTap: (one) => setState(() => _name.text = one),
          ),
          const SizedBox(height: 12),
          StepField(
            key: const ValueKey('group-name'),
            tone: tone,
            look: look,
            controller: _name,
            label: 'Or your own word',
            onChanged: () => setState(() {}),
          ),
          if (!widget.size && name.isNotEmpty) ...[
            StepQuestion('How many may one customer add?', look: look),
            StepChips(
              tone: tone,
              keyName: 'group-most',
              all: const ['1', '2', '3', '5', '10'],
              chosen: (n) => n == '$_most',
              onTap: (n) => setState(() => _most = int.parse(n)),
            ),
          ],
          StepButtons(
            nextKey: const ValueKey('group-next'),
            look: look,
            label: 'Next',
            onNext: name.isEmpty || _isTaken(name)
                ? null
                : () => Navigator.of(context).pop(
                    ChoiceGroup(
                      name: name,
                      choices: const [],
                      must: widget.size,
                      most: widget.size ? 1 : _most,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
