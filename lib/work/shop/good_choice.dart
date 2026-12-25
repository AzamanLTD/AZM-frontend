// lib/work/shop/good_choice.dart
// =============================================================================
// WHICH ONE: the sizes and extras of one product, a question for each. A tap
// on a size answers it and goes on; extras, which may be several or none, have
// a button. What is left of a size stands beside it.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_goods/goods_data.dart' show Choice, ChoiceGroup;
import 'package:azaman/business_kit/business_api.dart' show cedis;
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/work/shop/shop_data.dart';

/// What was chosen, by group: `{"Size": "M", "Extras": ["Card"]}`. Empty when
/// there is nothing to choose; null when the person went back.
Future<Map<String, Object>?> chooseOptions(
  BuildContext context,
  TillProduct product,
) async => product.hasChoices
    ? pushWithHorizontalTransition<Map<String, Object>>(
        context,
        GoodChoicePage(product: product),
      )
    : const {};

class GoodChoicePage extends ConsumerStatefulWidget {
  const GoodChoicePage({super.key, required this.product});
  final TillProduct product;

  @override
  ConsumerState<GoodChoicePage> createState() => _GoodChoicePageState();
}

class _GoodChoicePageState extends ConsumerState<GoodChoicePage> {
  late final _groups = [
    for (final g in widget.product.groups)
      if (g.choices.isNotEmpty) g,
  ];
  int _at = 0;
  final _chosen = <String, Set<String>>{};

  ChoiceGroup get _group => _groups[_at];
  Set<String> get _here => _chosen[_group.name] ??= {};

  void _onward() {
    if (_at < _groups.length - 1) return setState(() => _at++);
    Navigator.of(context).pop(<String, Object>{
      for (final g in _groups)
        if ((_chosen[g.name] ?? const {}).isNotEmpty)
          g.name: g.most > 1
              ? _chosen[g.name]!.toList()
              : _chosen[g.name]!.first,
    });
  }

  void _tap(Choice c) {
    final g = _group;
    if (g.must && g.most == 1) {
      _chosen[g.name] = {c.name};
      return _onward();
    }
    setState(() {
      if (_here.remove(c.name)) return;
      if (g.most == 1) _here.clear();
      if (_here.length < g.most) _here.add(c.name);
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _at == 0,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) setState(() => _at--);
    },
    child: SettingsPage(
      title: widget.product.name,
      lower: (context, tone, look) {
        final g = _group;
        final quick = g.must && g.most == 1;
        return StepSlider(
          step: _at,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StepQuestion(
                g.must ? 'Which ${g.name.toLowerCase()}?' : '${g.name}?',
                look: look,
                under: g.must
                    ? null
                    : g.most > 1
                    ? 'Up to ${g.most}, or none.'
                    : 'One, or none.',
              ),
              for (final c in g.choices)
                Builder(
                  builder: (context) {
                    final left = widget.product.leftOf(g.name, c.name);
                    final gone = left != null && left <= 0;
                    return IgnorePointer(
                      ignoring: gone,
                      child: Opacity(
                        opacity: gone ? 0.5 : 1,
                        child: ChoiceCard(
                          key: ValueKey('choice-${c.name}'),
                          tone: tone,
                          title: c.name,
                          words: gone
                              ? 'Sold out'
                              : left != null
                              ? '$left left'
                              : '',
                          note: c.adds == null ? null : '+ ${cedis(c.adds)}',
                          chosen: _here.contains(c.name),
                          onTap: () => _tap(c),
                        ),
                      ),
                    );
                  },
                ),
              if (!quick)
                StepButtons(
                  nextKey: const ValueKey('choice-next'),
                  look: look,
                  label: _at < _groups.length - 1 ? 'Next' : 'Add it',
                  onNext: g.must && _here.isEmpty ? null : _onward,
                ),
            ],
          ),
        );
      },
    ),
  );
}
