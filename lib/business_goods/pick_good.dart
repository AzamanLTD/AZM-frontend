// lib/business_goods/pick_good.dart
// =============================================================================
// CHOOSING ONE THING THIS BUSINESS SELLS, found by a word. Leaves with it.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_goods/goods_data.dart';
import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/picture_row.dart' show OnePicture;
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';

class PickGood extends ConsumerStatefulWidget {
  const PickGood({super.key, required this.businessId, this.prices = false});

  final String businessId;

  /// What a customer pays stands beside each, not how many are left.
  final bool prices;

  @override
  ConsumerState<PickGood> createState() => _PickGoodState();
}

class _PickGoodState extends ConsumerState<PickGood> {
  final _word = TextEditingController();
  Timer? _typing;
  Look _look = const Look();

  @override
  void dispose() {
    _typing?.cancel();
    _word.dispose();
    super.dispose();
  }

  String? _under(Good g) => widget.prices
      ? (g.price == null ? null : cedis(g.price))
      : !g.counted || g.left == null
      ? null
      : '${g.left} left';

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
                        subtitle: _under(g) == null
                            ? null
                            : Text(
                                _under(g)!,
                                style: TextStyle(
                                  color: look.quietInk,
                                  fontSize: 12.5,
                                ),
                              ),
                        onTap: () => Navigator.of(context).pop<Good>(g),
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
