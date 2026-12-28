// lib/business_goods/good_screen.dart
// =============================================================================
// ONE THING WE SELL: its price, how many are left and whether it is on sale
// first; its pictures, words, sizes and codes behind one more row.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:uuid/uuid.dart';

import 'package:azaman/business_goods/choices_screen.dart';
import 'package:azaman/business_goods/good_steps.dart';
import 'package:azaman/business_goods/goods_data.dart';
import 'package:azaman/business_goods/goods_screen.dart';
import 'package:azaman/business_goods/offer_data.dart';
import 'package:azaman/business_goods/offer_steps.dart';
import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/picture_row.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_people/people_data.dart'
    show Hands, handsProvider;
import 'package:azaman/models/story_sale.dart';
import 'package:azaman/models/story_shop.dart' show StoryShopItemKind;
import 'package:azaman/photo_studio/photo_studio.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/screens/store_story_screen.dart';
import 'package:azaman/services/store_shelf.dart' show storySellerProvider;
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/offer_words.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/nav_transitions.dart';

class GoodScreen extends ConsumerStatefulWidget {
  const GoodScreen({
    super.key,
    required this.businessId,
    required this.goodId,
    this.makePhoto,
  });

  final String businessId;
  final String goodId;
  final PhotoMaker? makePhoto;

  @override
  ConsumerState<GoodScreen> createState() => _GoodScreenState();
}

class _GoodScreenState extends ConsumerState<GoodScreen> {
  bool _details = false;

  /// What is being saved: "sale", "show", "picture".
  String? _saving;

  (String, String) get _key => (widget.businessId, widget.goodId);
  void _readAgain() => readGoodsAgain(ref, widget.businessId);

  Future<bool> _act(
    String what,
    Future<void> Function(GoodsApi api) act, [
    String? done,
  ]) async {
    if (_saving != null) return false;
    setState(() => _saving = what);
    var worked = false;
    try {
      await act(ref.read(goodsApiProvider(widget.businessId)));
      worked = true;
      if (mounted) {
        AzamanHaptics.confirm();
        if (done != null) say(context, done);
      }
    } catch (e) {
      if (mounted) {
        AzamanHaptics.warn();
        say(context, plainError(e), problem: true);
      }
    }
    if (!mounted) return worked;
    _readAgain();
    try {
      await ref.read(goodProvider(_key).future);
    } catch (_) {
      // The page says it.
    }
    if (mounted) setState(() => _saving = null);
    return worked;
  }

  Future<void> _correct(Good g, Json fields, String what, [String? done]) =>
      _act(what, (api) => api.correct(g, fields, key: const Uuid().v4()), done);

  void _ask(WholeGood w, GoodQuestion q) => pushWithHorizontalTransition<void>(
    context,
    GoodSteps.correct(businessId: widget.businessId, good: w, only: q),
  );

  Future<void> _sale(Good g, bool on) async {
    var today = false;
    if (!on) {
      final answer = await askSoldOut(context, g.name);
      if (answer == null) return;
      today = answer;
    }
    await _act('sale', (api) => api.soldOut(g.id, out: !on, forToday: today));
  }

  Future<void> _endOffer(Good g, GoodOffer o) async {
    final others = o.goods.where((id) => id != g.id).length;
    final yes = await AzamanConfirmSheet.show(
      context,
      title: 'End ${o.words}?',
      message: [
        '${g.name} goes back to ${cedis(g.price)}.',
        if (others > 0)
          'It also ends for ${others == 1 ? '1 other product' : '$others other products'}.',
        'Orders already made keep their price.',
      ].join(' '),
      confirmLabel: 'End the offer',
      cancelLabel: 'Keep it',
      confirmKey: const ValueKey('offer-end-yes'),
      destructive: true,
    );
    if (yes != true || !mounted) return;
    await _act('offer', (api) => api.endOffer(o.id), 'The offer has ended.');
    if (mounted) ref.invalidate(offersProvider(widget.businessId));
  }

  /// The offers on this product, or one row to make the first.
  List<Widget> _offers(Good g, Hands? hands, SettingsLook look) {
    if (!maySeeOffers(hands)) return const [];
    final read = ref.watch(offersProvider(widget.businessId));
    final may = mayMakeOffers(hands) && _saving == null;
    final all = read.valueOrNull;
    if (all == null) {
      return [
        SettingsRow(
          key: const ValueKey('good-offer-row'),
          look: look,
          icon: HugeIconsStroke.discount01,
          title: 'Offer',
          subtitle: read.hasError
              ? 'Could not be read. Tap to try again.'
              : null,
          value: read.hasError ? null : '—',
          onTap: read.hasError
              ? () => ref.invalidate(offersProvider(widget.businessId))
              : null,
        ),
      ];
    }
    final now = DateTime.now();
    final on = [
      for (final o in all)
        if (o.plain && o.goods.contains(g.id)) o,
    ];
    return [
      for (final (i, o) in on.indexed)
        SettingsRow(
          key: ValueKey(i == 0 ? 'good-offer-row' : 'good-offer-${o.id}'),
          look: look,
          icon: HugeIconsStroke.discount01,
          title: o.words,
          subtitle: [
            if (o.code != null) 'With the code ${o.code}',
            if (!o.startedAt(now)) 'from ${dayAndMaybeTime(o.from!)}',
            ?untilWords(o.until),
          ].join(', ').capitalised,
          value: may ? 'End it' : null,
          onTap: may ? () => _endOffer(g, o) : null,
        ),
      if (on.every((o) => o.code != null))
        SettingsRow(
          key: ValueKey(on.isEmpty ? 'good-offer-row' : 'good-offer-new'),
          look: look,
          icon: HugeIconsStroke.discount01,
          title: 'Offer',
          subtitle: may && g.price == null ? 'Set a price first' : null,
          value: 'None',
          onTap: may && g.price != null
              ? () => pushWithHorizontalTransition<void>(
                  context,
                  OfferSteps(businessId: widget.businessId, good: g),
                )
              : null,
        ),
    ];
  }

  Future<void> _photo(WholeGood w) async {
    if (_saving != null) return;
    final accent = ref.read(themeProvider).colors.accent;
    final api = ref.read(goodsApiProvider(widget.businessId));
    final photo =
        await (widget.makePhoto?.call(context) ??
            openProductPhotoStudio(
              context,
              accent: accent,
              upload: (file) => api.picture(file, folder: 'products'),
            ));
    if (photo == null || !mounted) return;
    await _correct(
      w.good,
      {
        'imageUrls': [...w.pictures, photo.imageUrl],
        if (w.pictures.isEmpty) 'media': photo.media,
      },
      'picture',
      'The picture is on.',
    );
  }

  Future<void> _takeAway(Good g, GoodsWords words) async {
    final yes = await AzamanConfirmSheet.show(
      context,
      title: 'Take ${g.name} away?',
      message:
          'Customers no longer see it. Orders already made are not changed. '
          'To stop selling it for a while, hide it instead.',
      confirmLabel: 'Take it away',
      cancelLabel: 'Keep it',
      destructive: true,
    );
    if (yes != true || !mounted) return;
    final api = ref.read(goodsApiProvider(widget.businessId));
    setState(() => _saving = 'away');
    try {
      await api.takeAway(g.id);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = null);
        say(context, plainError(e), problem: true);
      }
      return;
    }
    if (!mounted) return;
    _readAgain();
    say(context, '${g.name} is taken away.');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(goodProvider(_key));
    final hands = ref.watch(handsProvider(widget.businessId)).valueOrNull;
    final words = GoodsWords.of(hands?.kind ?? '');
    final w = read.valueOrNull;
    if (w == null) {
      return SettingsPage(
        title: words.page,
        lower: (context, tone, look) => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: read.hasError
              ? SettingsProblem(
                  tone: tone,
                  text: plainError(read.error),
                  onRetry: _readAgain,
                )
              : const Center(child: AzTurning(size: 26)),
        ),
      );
    }
    final g = w.good;
    final may = mayChangeGoods(hands);
    final mayStock = hands?.can('retail.manage') ?? false;
    final mayPicture = may || (hands?.can('products.photos.manage') ?? false);
    VoidCallback? ask(GoodQuestion q, {bool? when}) =>
        when ?? may ? () => _ask(w, q) : null;
    final gone = g.counted && (g.left ?? 0) <= 0;
    final seller = ref.watch(storySellerProvider);
    return SettingsPage(
      title: g.name,
      onRefresh: () async {
        _readAgain();
        try {
          await ref.read(goodProvider(_key).future);
        } catch (_) {
          // What was read before stays on the page.
        }
      },
      upper: (context, tone, look) => Center(
        child: ExcludeSemantics(
          child: Opacity(
            opacity: g.hidden || g.soldOut ? 0.55 : 1,
            child: OnePicture(url: g.picture, look: look, side: 148),
          ),
        ),
      ),
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          SettingsCard(
            tone: tone,
            children: [
              SettingsRow(
                key: const ValueKey('good-price-row'),
                look: look,
                icon: HugeIconsStroke.tag01,
                title: 'Price',
                value: g.price == null ? 'Not set' : cedis(g.price),
                danger: g.price == null,
                onTap: ask(GoodQuestion.price),
              ),
              ..._offers(g, hands, look),
              SettingsRow(
                key: const ValueKey('good-stock-row'),
                look: look,
                icon: HugeIconsStroke.package,
                title: 'How many are left',
                subtitle: g.leftBySize.isEmpty
                    ? null
                    : [
                        for (final s in g.leftBySize) '${s.name}: ${s.left}',
                      ].join(', '),
                value: g.counted ? '${g.left ?? '—'}' : 'Not counted',
                onTap: ask(GoodQuestion.stock, when: mayStock),
              ),
              if (may)
                SettingsSwitchRow(
                  key: const ValueKey('good-sale'),
                  look: look,
                  tone: tone,
                  icon: HugeIconsStroke.shoppingBag01,
                  title: 'On sale',
                  subtitle: gone
                      ? 'None are left. It comes back when you add some.'
                      : g.soldOut
                      ? 'Customers see that it is sold out'
                      : null,
                  value: !g.soldOut,
                  saving: _saving == 'sale',
                  onChanged: gone ? null : (on) => _sale(g, on),
                ),
              if (g.hiddenByAzaman)
                SettingsRow(
                  key: const ValueKey('good-hidden-by-azaman'),
                  look: look,
                  icon: HugeIconsStroke.viewOffSlash,
                  title: 'Azaman hid this ${words.one}',
                  subtitle:
                      'Customers cannot see it. Write to us if you think it '
                      'is a mistake.',
                  onTap: () => context.push(AzRoutes.support),
                )
              else if (may)
                SettingsSwitchRow(
                  key: const ValueKey('good-show'),
                  look: look,
                  tone: tone,
                  icon: HugeIconsStroke.view,
                  title: 'Customers can see it',
                  value: !g.hidden,
                  saving: _saving == 'show',
                  onChanged: (on) => _correct(g, {'isActive': on}, 'show'),
                ),
            ],
          ),
          const SizedBox(height: 14),
          SettingsCard(
            tone: tone,
            children: [
              SettingsRow(
                key: const ValueKey('good-details'),
                look: look,
                icon: HugeIconsStroke.settings02,
                title: 'Pictures and details',
                trailing: Icon(
                  _details
                      ? HugeIconsStroke.arrowUp01
                      : HugeIconsStroke.arrowDown01,
                  size: 16,
                  color: look.quietInk,
                ),
                onTap: () => setState(() => _details = !_details),
              ),
              if (_details) ...[
                if (mayPicture || w.pictures.isNotEmpty)
                  PictureRow(
                    look: look,
                    pictures: w.pictures,
                    keyName: 'good-picture',
                    busy: _saving == 'picture',
                    onAdd: mayPicture ? () => _photo(w) : null,
                    onChanged: mayPicture
                        ? (all) => _correct(
                            g,
                            {'imageUrls': all},
                            'picture',
                            'Saved.',
                          )
                        : null,
                  ),
                SettingsRow(
                  key: const ValueKey('good-name-row'),
                  look: look,
                  icon: HugeIconsStroke.text,
                  title: 'Name',
                  value: g.name,
                  onTap: ask(GoodQuestion.name),
                ),
                SettingsRow(
                  key: const ValueKey('good-words-row'),
                  look: look,
                  icon: HugeIconsStroke.note01,
                  title: 'About it',
                  subtitle: w.words,
                  value: w.words == null ? 'Nothing yet' : null,
                  onTap: ask(GoodQuestion.words),
                ),
                SettingsRow(
                  key: const ValueKey('good-section-row'),
                  look: look,
                  icon: HugeIconsStroke.folder01,
                  title: 'Section',
                  value: g.section ?? 'None',
                  onTap: ask(GoodQuestion.section),
                ),
                SettingsRow(
                  key: const ValueKey('good-choices-row'),
                  look: look,
                  icon: HugeIconsStroke.layers01,
                  title: 'Sizes and extras',
                  subtitle: [
                    for (final c in [...w.sizes, ...w.extras])
                      '${c.name}: ${c.choices.map((o) => o.name).join(', ')}',
                  ].join('\n').trim().nullIfEmpty,
                  value: w.sizes.isEmpty && w.extras.isEmpty ? 'None' : null,
                  onTap: may
                      ? () => pushWithHorizontalTransition<void>(
                          context,
                          ChoicesScreen(
                            businessId: widget.businessId,
                            good: w,
                            retail: hands?.kind == 'RETAIL',
                          ),
                        )
                      : null,
                ),
                SettingsRow(
                  key: const ValueKey('good-arrives-row'),
                  look: look,
                  icon: HugeIconsStroke.clock01,
                  title: 'Time to the customer',
                  value: w.arrives ?? 'Not said',
                  onTap: ask(GoodQuestion.arrives),
                ),
                if (mayStock) ...[
                  SettingsRow(
                    key: const ValueKey('good-low-row'),
                    look: look,
                    icon: HugeIconsStroke.alert02,
                    title: 'Warn me when few are left',
                    value: w.lowAt == null ? 'At 5' : 'At ${w.lowAt}',
                    onTap: ask(GoodQuestion.lowAt, when: true),
                  ),
                  SettingsRow(
                    key: const ValueKey('good-cost-row'),
                    look: look,
                    icon: HugeIconsStroke.money01,
                    title: 'What you paid for it',
                    value: w.cost == null ? 'Not said' : cedis(w.cost),
                    onTap: ask(GoodQuestion.cost, when: true),
                  ),
                  SettingsRow(
                    key: const ValueKey('good-codes-row'),
                    look: look,
                    icon: HugeIconsStroke.qrCode,
                    title: 'Codes',
                    value: w.sku ?? w.barcode ?? 'None',
                    onTap: ask(GoodQuestion.codes, when: true),
                  ),
                ],
                if (seller != null && seller.id == widget.businessId)
                  SettingsRow(
                    key: const ValueKey('good-story'),
                    look: look,
                    icon: HugeIconsStroke.megaphone01,
                    title: 'Sell it from a story',
                    onTap: () => pushWithHorizontalTransition<void>(
                      context,
                      StoreStoryScreen(
                        business: seller,
                        items: [
                          StorySaleItem(
                            kind: StoryShopItemKind.product,
                            id: g.id,
                            name: g.name,
                            pictures: w.pictures,
                            priceGhs: g.price,
                            stockLeft: g.left,
                            about: w.words,
                            soldOut: g.soldOut,
                          ),
                        ],
                      ),
                    ),
                  ),
                if (may)
                  SettingsRow(
                    key: const ValueKey('good-away'),
                    look: look,
                    icon: HugeIconsStroke.delete02,
                    title: 'Take it away',
                    danger: true,
                    onTap: _saving == null ? () => _takeAway(g, words) : null,
                  ),
              ],
            ],
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

extension on String {
  String? get nullIfEmpty => isEmpty ? null : this;
  String get capitalised =>
      isEmpty ? this : '${this[0].toUpperCase()}${substring(1)}';
}
