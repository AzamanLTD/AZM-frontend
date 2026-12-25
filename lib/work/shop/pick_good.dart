// lib/work/shop/pick_good.dart
// Choosing one thing the shop sells, in its size: for an exchange, and wherever
// a person says "something else".

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/picture_row.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/work/shop/good_choice.dart';
import 'package:azaman/work/shop/shop_data.dart';

@immutable
class GivenGood {
  const GivenGood({
    required this.productId,
    required this.name,
    required this.count,
    this.size,
    this.picture,
  });

  final String productId;
  final String name;
  final String? size;
  final String? picture;
  final int count;

  GivenGood times(int n) => GivenGood(
    productId: productId,
    name: name,
    size: size,
    picture: picture,
    count: n,
  );
}

Future<GivenGood?> pickGood(BuildContext context, {required String? shop}) =>
    pushWithHorizontalTransition<GivenGood>(context, PickGoodPage(shop: shop));

final pickableGoodsProvider = FutureProvider.autoDispose
    .family<List<TillProduct>, String?>(
      (ref, shop) => ref.watch(tillServiceProvider(shop)).shelf(),
    );

class PickGoodPage extends ConsumerStatefulWidget {
  const PickGoodPage({super.key, required this.shop});
  final String? shop;

  @override
  ConsumerState<PickGoodPage> createState() => _PickGoodPageState();
}

class _PickGoodPageState extends ConsumerState<PickGoodPage> {
  /// A list this long is searched, not scrolled.
  static const _most = 40;
  final _word = TextEditingController();

  @override
  void dispose() {
    _word.dispose();
    super.dispose();
  }

  Future<void> _pick(TillProduct p) async {
    final chosen = await chooseOptions(context, p);
    if (chosen == null || !mounted) return;
    final size = chosen[p.countedGroup] ?? chosen['Size'];
    Navigator.of(context).pop(
      GivenGood(
        productId: p.id,
        name: p.name,
        size: size is String ? size : null,
        picture: p.picture,
        count: 1,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(pickableGoodsProvider(widget.shop));
    final word = _word.text.trim().toLowerCase();
    return SettingsPage(
      title: 'Choose it',
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          StepField(
            key: const ValueKey('pick-search'),
            tone: tone,
            look: look,
            controller: _word,
            label: 'Search',
            onChanged: () => setState(() {}),
            onDone: () => FocusScope.of(context).unfocus(),
          ),
          const SizedBox(height: 14),
          switch (read) {
            AsyncData(:final value) => () {
              final fit = [
                for (final p in value)
                  if (p.name.toLowerCase().contains(word)) p,
              ];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (fit.isEmpty)
                    SettingsNote(
                      word.isEmpty
                          ? 'You sell nothing here yet.'
                          : 'Nothing is called “$word”.',
                      look: look,
                    )
                  else
                    SettingsCard(
                      tone: tone,
                      children: [
                        for (final p in fit.take(_most))
                          ListTile(
                            key: ValueKey('pick-${p.id}'),
                            minTileHeight: 60,
                            leading: OnePicture(
                              url: p.picture,
                              look: look,
                              side: 44,
                            ),
                            title: Text(
                              p.name,
                              style: TextStyle(
                                color: look.ink,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: p.left == null
                                ? null
                                : Text(
                                    '${p.left} left',
                                    style: TextStyle(
                                      color: look.quietInk,
                                      fontSize: 12.5,
                                    ),
                                  ),
                            onTap: () => _pick(p),
                          ),
                      ],
                    ),
                  if (fit.length > _most)
                    SettingsNote(
                      '${fit.length - _most} more. Type a word to find it.',
                      look: look,
                    ),
                ],
              );
            }(),
            AsyncError(:final error) => SettingsProblem(
              tone: tone,
              text: plainError(error),
              onRetry: () => ref.invalidate(pickableGoodsProvider(widget.shop)),
            ),
            _ => const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: AzTurning(size: 26)),
            ),
          },
        ],
      ),
    );
  }
}
