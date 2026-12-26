// lib/business_goods/goods_screen.dart
// =============================================================================
// WHAT WE SELL: the products of a shop, the menu of a restaurant. A word finds
// one, a tap on the price changes the price, the switch says sold out, and a
// tap anywhere else opens it.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_goods/good_screen.dart';
import 'package:azaman/business_goods/good_steps.dart';
import 'package:azaman/business_goods/goods_data.dart';
import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/picture_row.dart' show OnePicture;
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_people/people_data.dart'
    show Hands, handsProvider;
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/az_toggle.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// Rights that may change a product's words and price.
bool mayChangeGoods(Hands? h) =>
    h != null && (h.can('retail.manage') || h.can('restaurant.menu.manage'));

/// Everything read about the goods of one business, read again.
void readGoodsAgain(WidgetRef ref, String businessId) {
  ref.invalidate(goodsProvider);
  ref.invalidate(goodProvider);
  ref.invalidate(sectionsProvider(businessId));
}

class GoodsScreen extends ConsumerStatefulWidget {
  const GoodsScreen({super.key, required this.businessId});

  final String businessId;

  @override
  ConsumerState<GoodsScreen> createState() => _GoodsScreenState();
}

class _GoodsScreenState extends ConsumerState<GoodsScreen> {
  final _word = TextEditingController();
  Timer? _typing;
  Look _look = const Look();

  /// The one whose switch is being saved.
  String? _saving;

  String get _id => widget.businessId;
  (String, Look) get _key => (_id, _look);

  @override
  void dispose() {
    _typing?.cancel();
    _word.dispose();
    super.dispose();
  }

  void _typed(String word) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 350), () {
      if (mounted) {
        setState(
          () => _look = Look(
            word: word.trim(),
            mark: _look.mark,
            sectionId: _look.sectionId,
          ),
        );
      }
    });
  }

  Future<void> _refresh() async {
    readGoodsAgain(ref, _id);
    ref.invalidate(handsProvider(_id));
    try {
      await ref.read(goodsProvider(_key).future);
    } catch (_) {
      // The page says it.
    }
  }

  void _go(Widget page) => pushWithHorizontalTransition<void>(context, page);

  /// A dish is often out only for today, so that is asked. Back on sale needs
  /// no question.
  Future<void> _sell(Good g, bool on, GoodsWords words) async {
    if (_saving != null) return;
    var today = false;
    if (!on) {
      final answer = await askSoldOut(context, g.name);
      if (answer == null || !mounted) return;
      today = answer;
    }
    setState(() => _saving = g.id);
    try {
      await ref
          .read(goodsApiProvider(_id))
          .soldOut(g.id, out: !on, forToday: today);
      if (mounted) AzamanHaptics.confirm();
    } catch (e) {
      if (mounted) {
        AzamanHaptics.warn();
        say(context, plainError(e), problem: true);
      }
    }
    if (!mounted) return;
    readGoodsAgain(ref, _id);
    try {
      await ref.read(goodsProvider(_key).future);
    } catch (_) {
      // The page says it.
    }
    if (mounted) setState(() => _saving = null);
  }

  @override
  Widget build(BuildContext context) {
    final hands = ref.watch(handsProvider(_id)).valueOrNull;
    final words = GoodsWords.of(hands?.kind ?? '');
    final read = ref.watch(goodsProvider(_key));
    final may = mayChangeGoods(hands);
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.axis == Axis.vertical && n.metrics.extentAfter < 600) {
          ref.read(goodsProvider(_key).notifier).more();
        }
        return false;
      },
      child: SettingsPage(
        title: words.page,
        scrollKey: const PageStorageKey('business-goods'),
        onRefresh: _refresh,
        upper: (context, tone, look) => _search(tone, look, words),
        lower: (context, tone, look) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 12),
            _chips(tone, look, read.valueOrNull?.counts ?? const {}),
            const SizedBox(height: 12),
            if (may)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: SettingsButton(
                  key: const ValueKey('good-add'),
                  look: look,
                  solid: true,
                  icon: HugeIconsStroke.add01,
                  label: 'Add a ${words.one}',
                  onTap: () => _go(GoodSteps.add(businessId: _id)),
                ),
              ),
            ...read.when(
              skipLoadingOnRefresh: true,
              skipLoadingOnReload: true,
              skipError: true,
              loading: () => const [
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 60),
                  child: Center(child: AzTurning(size: 26)),
                ),
              ],
              error: (e, _) => [
                SettingsProblem(
                  tone: tone,
                  text: plainError(e),
                  onRetry: _refresh,
                ),
              ],
              data: (list) => _rows(tone, look, words, list, may),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _search(AzTwoTone tone, SettingsLook look, GoodsWords words) =>
      TextField(
        key: const ValueKey('goods-search'),
        controller: _word,
        onChanged: _typed,
        textInputAction: TextInputAction.search,
        style: TextStyle(color: tone.upper.textPrimary, fontSize: 16),
        cursorColor: tone.upper.textPrimary,
        decoration: InputDecoration(
          hintText: 'Find a ${words.one} by name or code',
          hintStyle: TextStyle(color: look.upperQuietInk, fontSize: 15.5),
          prefixIcon: Icon(
            HugeIconsStroke.search01,
            size: 20,
            color: look.upperQuietInk,
          ),
          filled: true,
          fillColor: tone.upper.softSurface,
          contentPadding: const EdgeInsets.symmetric(vertical: 13),
          border: const OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(22)),
            borderSide: BorderSide.none,
          ),
        ),
      );

  /// Everything, then what needs somebody, then the sections. A mark nobody
  /// has is not offered.
  Widget _chips(AzTwoTone tone, SettingsLook look, Map<String, int> counts) {
    final sections =
        ref.watch(sectionsProvider(_id)).valueOrNull ?? const <Section>[];
    final all = <(String, String, Look)>[
      (
        'all',
        counts['all'] == null ? 'All' : 'All ${counts['all']}',
        Look(word: _look.word),
      ),
      for (final (mark, key, label) in const [
        ('SOLD_OUT', 'soldOut', 'Sold out'),
        ('LOW', 'low', 'Few left'),
        ('NO_PICTURE', 'noPicture', 'No picture'),
        ('HIDDEN', 'hidden', 'Hidden'),
      ])
        if ((counts[key] ?? 0) > 0 || _look.mark == mark)
          (
            mark,
            '$label ${counts[key] ?? ''}'.trim(),
            Look(word: _look.word, mark: mark),
          ),
      for (final s in sections)
        (s.id, s.name, Look(word: _look.word, sectionId: s.id)),
    ];
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: all.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final (key, label, to) = all[i];
          final on = to.mark == _look.mark && to.sectionId == _look.sectionId;
          return Semantics(
            button: true,
            selected: on,
            child: Material(
              color: on ? look.solid : tone.lowerCard,
              shape: settingsShape(18),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: ValueKey('goods-chip-$key'),
                onTap: () {
                  AzamanHaptics.selection();
                  setState(() => _look = to);
                },
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 15),
                    child: Text(
                      label,
                      style: TextStyle(
                        color: on ? look.onSolid : look.ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _rows(
    AzTwoTone tone,
    SettingsLook look,
    GoodsWords words,
    GoodsList list,
    bool may,
  ) {
    if (list.goods.isEmpty) {
      return [
        SettingsNote(
          _look == const Look()
              ? words.none
              : _look.word.isNotEmpty
              ? 'Nothing is called “${_look.word}” here.'
              : 'Nothing here now.',
          look: look,
        ),
      ];
    }
    return [
      SettingsCard(
        tone: tone,
        children: [
          for (final g in list.goods)
            _GoodRow(
              key: ValueKey('good-${g.id}'),
              look: look,
              tone: tone,
              good: g,
              saving: _saving == g.id,
              onTap: () => _go(GoodScreen(businessId: _id, goodId: g.id)),
              onPrice: may
                  ? () => _go(
                      GoodSteps.correct(
                        businessId: _id,
                        good: WholeGood(good: g),
                        only: GoodQuestion.price,
                      ),
                    )
                  : null,
              onSell: may ? (on) => _sell(g, on, words) : null,
            ),
        ],
      ),
      if (list.moreFailed)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: SettingsButton(
            look: look,
            label: 'The rest did not come. Try again',
            onTap: () => ref.read(goodsProvider(_key).notifier).more(),
          ),
        )
      else if (list.next != null)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 18),
          child: Center(child: AzTurning(size: 22)),
        ),
    ];
  }
}

/// "For today" is true, "until I put it back" is false, null is not at all.
Future<bool?> askSoldOut(BuildContext context, String name) =>
    AzamanSheet.showWhisper<bool>(
      context,
      builder: (sheet) => Consumer(
        builder: (sheet, ref, _) {
          final look = SettingsLook.of(AzTwoTone.of(ref.watch(themeProvider)));
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '$name is sold out',
                  style: TextStyle(
                    color: look.ink,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                SettingsRow(
                  key: const ValueKey('sold-out-today'),
                  look: look,
                  icon: HugeIconsStroke.sun03,
                  title: 'For today',
                  subtitle: 'It comes back by itself tomorrow',
                  onTap: () => Navigator.of(sheet).pop(true),
                ),
                SettingsRow(
                  key: const ValueKey('sold-out-until'),
                  look: look,
                  icon: HugeIconsStroke.pause,
                  title: 'Until I put it back',
                  onTap: () => Navigator.of(sheet).pop(false),
                ),
              ],
            ),
          );
        },
      ),
    );

class _GoodRow extends StatelessWidget {
  const _GoodRow({
    super.key,
    required this.look,
    required this.tone,
    required this.good,
    required this.saving,
    required this.onTap,
    this.onPrice,
    this.onSell,
  });

  final SettingsLook look;
  final AzTwoTone tone;
  final Good good;
  final bool saving;
  final VoidCallback onTap;
  final VoidCallback? onPrice;
  final ValueChanged<bool>? onSell;

  @override
  Widget build(BuildContext context) {
    final g = good;
    final says = [
      if (g.hiddenByAzaman) 'Hidden by Azaman' else if (g.hidden) 'Hidden',
      if (g.soldOut)
        'Sold out'
      else if (g.counted && g.left != null)
        '${g.left} left',
      if (g.picture == null) 'No picture',
    ].join(' · ');
    return InkWell(
      onTap: () {
        AzamanHaptics.nav();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Opacity(
                opacity: g.hidden || g.soldOut ? 0.5 : 1,
                child: OnePicture(url: g.picture, look: look, side: 56),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    g.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: look.ink,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Semantics(
                    button: onPrice != null,
                    hint: onPrice == null ? null : 'Changes the price',
                    child: InkWell(
                      key: ValueKey('good-price-${g.id}'),
                      onTap: onPrice,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          g.price == null ? 'Set a price' : cedis(g.price),
                          style: TextStyle(
                            color: g.price == null ? look.danger : look.ink,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (says.isNotEmpty)
                    Text(
                      says,
                      style: TextStyle(
                        color: g.low || g.soldOut ? look.danger : look.quietInk,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
            if (saving)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 14),
                child: AzTurning(size: 20),
              )
            else if (onSell != null)
              AzToggle(
                key: ValueKey('good-sell-${g.id}'),
                value: !g.soldOut,
                semanticLabel: '${g.name} on sale',
                colors: tone.lower.copyWith(accent: look.accent),
                // Counted at nothing: it comes back when there is more.
                onChanged: g.soldOut && g.counted && (g.left ?? 0) <= 0
                    ? null
                    : onSell,
              ),
          ],
        ),
      ),
    );
  }
}
