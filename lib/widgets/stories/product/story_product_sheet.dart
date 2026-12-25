// =============================================================================
// AZAMAN — WHAT YOU CAN DO WITH A PRODUCT ON A STORY
//
// One sheet over the paused story: choose the size, the colour and how many,
// then Buy; or message the shop about it, save it, or open the shop.
//
// The server says what is true now, each time the sheet opens. Sold out, being
// paid for by somebody else (with the time that is left) and closed each say
// so in their own words, and Buy waits. Buying checks once more, puts the item
// in the cart and goes to the normal checkout: nothing is ordered here.
//
// The sheet closes with what to do next, and the viewer does it, so that pages
// open above the story and the story goes on when they close.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/store_price.dart' show cediTimes;
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/product_options.dart';
import 'package:azaman/models/shared_bill_models.dart' show ghsOrDash;
import 'package:azaman/models/story_shop.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/business_profile_screen.dart';
import 'package:azaman/screens/marketplace/cart_screen.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/story_actions.dart';
import 'package:azaman/theme/az_sheet.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/marketplace/product_options_sheet.dart';
import 'package:azaman/widgets/marketplace/store_cart_actions.dart';
import 'package:azaman/widgets/stories/product/story_product_tones.dart';
import 'package:azaman/widgets/stories/viewer/story_buy.dart';
import 'package:azaman/widgets/stories/viewer/story_shop_action.dart';

/// What the person chose, for the viewer to do once the sheet has closed.
sealed class _Next {
  const _Next();
}

class _Checkout extends _Next {
  const _Checkout(this.shop, this.product, this.choice);
  final StoryShop shop;
  final BusinessProduct product;
  final ProductChoice choice;
}

class _Page extends _Next {
  const _Page(this.page);
  final Widget page;
}

/// The product itself, with its sizes and colours.
final storyProductProvider = FutureProvider.autoDispose
    .family<BusinessProduct?, String>(
      (ref, id) => ref.watch(businessServiceProvider).getProductById(id),
    );

/// The time now (pinned in tests).
final storyClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Opens the choices for [item] over the story and does what is chosen.
/// Completes when everything has closed again.
Future<void> openStoryProduct(
  BuildContext context,
  WidgetRef ref, {
  required String storyId,
  required StoryShopBrand brand,
  required StoryShopItem item,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  // What is on screen may be minutes old.
  container.invalidate(storyShopProvider(storyId));
  // Tall enough for the sizes and Buy together on a small phone too.
  final screen = MediaQuery.of(context);
  final next = await AzamanSheet.showPanel<_Next>(
    context,
    initialFraction:
        ((item.state == StoryShopState.ready ? 560 : 440) *
                screen.textScaler.scale(1) /
                screen.size.height)
            .clamp(0.5, AzSheetGeometry.panelExtendedFraction),
    builder: (_, scroll) => StoryProductSheet(
      storyId: storyId,
      brand: brand,
      item: item,
      scroll: scroll,
    ),
  );
  if (next == null || !context.mounted) return;
  switch (next) {
    case _Page(:final page):
      await Navigator.of(
        context,
      ).push<void>(MaterialPageRoute(builder: (_) => page));
    case _Checkout(:final shop, :final product, :final choice):
      final added = await addStoreProductToCart(
        context,
        ref,
        business: storyShopBusiness(shop),
        product: product,
        quantity: choice.quantity,
        choice: choice,
        announce: false,
      );
      if (!added || !context.mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => const CartScreen.external()),
      );
  }
  // Something may have been bought meanwhile.
  container.invalidate(storyShopProvider(storyId));
}

class StoryProductSheet extends ConsumerStatefulWidget {
  const StoryProductSheet({
    super.key,
    required this.storyId,
    required this.brand,
    required this.item,
    required this.scroll,
  });

  final String storyId;
  final StoryShopBrand brand;

  /// As the story showed it, until the server has answered.
  final StoryShopItem item;
  final ScrollController scroll;

  @override
  ConsumerState<StoryProductSheet> createState() => _StoryProductSheetState();
}

class _StoryProductSheetState extends ConsumerState<StoryProductSheet> {
  final OptionSelection _selection = {};
  int _quantity = 1;
  bool _checking = false;
  bool _saving = false;

  /// What this person's own tap made of it, before the story is read again.
  bool? _saved;
  String? _problem;
  Timer? _tick;

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _close(_Next next) => Navigator.of(context).pop(next);

  /// The clock runs only while somebody else is paying, and the server is
  /// asked again when their time is up.
  void _watchHold(StoryShopItem item) {
    final until = item.state == StoryShopState.held ? item.heldUntil : null;
    if (until == null) {
      _tick?.cancel();
      _tick = null;
      return;
    }
    _tick ??= Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      if (!until.isAfter(ref.read(storyClockProvider)())) {
        timer.cancel();
        _tick = null;
        ref.invalidate(storyShopProvider(widget.storyId));
      }
      setState(() {});
    });
  }

  Future<void> _buy(
    BusinessProduct product,
    double? unit,
    String? unitGhs,
  ) async {
    if (_checking) return;
    AzamanHaptics.selection();
    setState(() {
      _checking = true;
      _problem = null;
    });
    String? problem;
    try {
      final now = await ref.read(storyActionsProvider).shop(widget.storyId);
      problem = storyItemLost(now, widget.item);
      if (problem == null && mounted) {
        return _close(
          _Checkout(
            now!,
            product,
            ProductChoice(
              unitPrice: unit,
              unitPriceGhs: unitGhs,
              variants: selectionAsVariants(_selection),
              quantity: _quantity,
            ),
          ),
        );
      }
    } catch (_) {
      problem = 'We could not check this item. Try again.';
    }
    if (!mounted) return;
    ref.invalidate(storyShopProvider(widget.storyId));
    setState(() {
      _checking = false;
      _problem = problem;
    });
  }

  Future<void> _save(bool want) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _problem = null;
    });
    try {
      await ref
          .read(storyActionsProvider)
          .saveProduct(widget.item.id, save: want);
      AzamanHaptics.confirm();
      if (mounted) setState(() => _saved = want);
    } on StoryActionFailure catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final answer = ref.watch(storyShopProvider(widget.storyId));
    final shop = answer.valueOrNull;
    final fresh = shop?.items
        .where((i) => i.kind == widget.item.kind && i.id == widget.item.id)
        .firstOrNull;
    // Settled and not among the items any more: it was taken off sale.
    final gone = !answer.isLoading && answer.hasValue && fresh == null;
    final item = fresh ?? widget.item;
    _watchHold(item);
    final notice = gone
        ? 'No longer on offer'
        : shop?.noticeFor(item) ?? storyItemNotice(item);
    final ready = !gone && item.state == StoryShopState.ready;
    final words = AzText.body.copyWith(color: colors.textSecondary);

    final tones = StoryProductTones.of(
      accent: widget.brand.accent ?? shop?.accent,
      vertical: widget.brand.vertical ?? shop?.vertical,
      dark: colors.isDark,
    );
    // In large letters three tiles side by side would break their words.
    final rows = MediaQuery.textScalerOf(context).scale(1) > 1.2;
    final others = _others(shop, item, colors, rows);
    final buy = shop != null && !shop.isOwner && ready
        ? _buyRow(shop, item, tones)
        : null;
    final details = ListView(
      controller: widget.scroll,
      padding: const EdgeInsets.fromLTRB(
        AzSpace.xl,
        AzSpace.sm,
        AzSpace.xl,
        AzSpace.md,
      ),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ChatAvatar(imageUrl: item.imageUrl, name: item.name, size: 72),
            const SizedBox(width: AzSpace.lg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      item.name,
                      style: AzText.titleL.copyWith(color: colors.textPrimary),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        storyPriceWords(item),
                        style: AzText.title.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (item.wasGhs != null)
                        Text(
                          ghsOrDash(item.wasGhs),
                          semanticsLabel: 'was ${ghsOrDash(item.wasGhs)}',
                          style: words.copyWith(
                            decoration: TextDecoration.lineThrough,
                          ),
                        ),
                    ],
                  ),
                  if (ready && storyStockWords(item) != null)
                    Text(
                      storyStockWords(item)!,
                      style: words.copyWith(color: colors.textPrimary),
                    ),
                  if (item.about != null)
                    Text(
                      item.about!,
                      key: const ValueKey('story-product-about'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: words,
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AzSpace.lg),
        if (notice != null) _state(item, notice, colors),
        if (answer.hasError && !answer.isLoading)
          _again(
            'We could not check this item.',
            () => ref.invalidate(storyShopProvider(widget.storyId)),
            words,
          )
        else if (shop != null && !shop.isOwner)
          ?_options(item, ready, colors, words, tones),
        if (_problem != null)
          Padding(
            padding: const EdgeInsets.only(top: AzSpace.md),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _problem!,
                key: const ValueKey('story-product-problem'),
                style: AzText.body.copyWith(color: colors.danger),
              ),
            ),
          ),
        if (rows) ...[const SizedBox(height: AzSpace.lg), others],
      ],
    );
    // Buy and the three others stay in sight; sizes and colours scroll.
    return Column(
      children: [
        Expanded(child: details),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AzSpace.xl,
              AzSpace.sm,
              AzSpace.xl,
              AzSpace.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [?buy, if (!rows) others],
            ),
          ),
        ),
      ],
    );
  }

  Widget _again(String text, VoidCallback again, TextStyle style) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(text, style: style),
      TextButton(onPressed: again, child: const Text('Try again')),
    ],
  );

  /// Sold out, held, closed: what it is, and what may change it.
  Widget _state(StoryShopItem item, String notice, AzamanColors colors) {
    final left = item.state == StoryShopState.held
        ? item.heldUntil?.difference(ref.read(storyClockProvider)())
        : null;
    final (icon, more) = switch (item.state) {
      StoryShopState.held => (
        HugeIconsStroke.clock01,
        left != null && !left.isNegative
            ? 'Their time ends in ${left.inMinutes}:'
                  '${(left.inSeconds % 60).toString().padLeft(2, '0')}. If '
                  'they do not pay, you can buy it.'
            : 'If they do not pay, you can buy it.',
      ),
      StoryShopState.closed => (
        HugeIconsStroke.store01,
        'You can save it, or look around the shop.',
      ),
      StoryShopState.paused => (
        HugeIconsStroke.store01,
        'You can save it for later.',
      ),
      _ => (
        HugeIconsStroke.packageOutOfStock,
        'You can save it, or see what else the shop has.',
      ),
    };
    return Container(
      key: ValueKey('story-product-state-${item.state.name}'),
      margin: const EdgeInsets.only(bottom: AzSpace.lg),
      padding: const EdgeInsets.all(AzSpace.lg),
      decoration: BoxDecoration(
        color: colors.softSurface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: colors.textPrimary, size: 22),
          const SizedBox(width: AzSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  notice,
                  style: AzText.title.copyWith(color: colors.textPrimary),
                ),
                Text(
                  more,
                  style: AzText.body.copyWith(color: colors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Its sizes and colours, and how many. A room or a trip has none: it needs
  /// dates or a seat, and goes to its own page.
  Widget? _options(
    StoryShopItem item,
    bool ready,
    AzamanColors colors,
    TextStyle words,
    StoryProductTones tones,
  ) {
    if (!ready || item.kind != StoryShopItemKind.product) return null;
    final read = ref.watch(storyProductProvider(item.id));
    if (read.hasError && !read.isLoading) {
      return _again(
        'We could not load its sizes and options.',
        () => ref.invalidate(storyProductProvider(item.id)),
        words,
      );
    }
    final product = read.valueOrNull;
    if (product == null) {
      return read.isLoading
          ? const Padding(
              padding: EdgeInsets.all(AzSpace.lg),
              child: Center(child: AzTurning(size: 28)),
            )
          : Text('No longer on offer', style: words);
    }
    final most = item.stockLeft ?? 99;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ProductOptionPicker(
          groups: product.optionGroups,
          selection: _selection,
          showCedis: product.priceGhs != null,
          fill: tones.shop,
          onChanged: () => setState(() {}),
        ),
        // With one left there is nothing to count.
        if (most > 1)
          Row(
            children: [
              Expanded(
                child: Text(
                  'How many',
                  style: AzText.bodyL.copyWith(color: colors.textPrimary),
                ),
              ),
              IconButton(
                key: const ValueKey('story-product-fewer'),
                tooltip: 'One fewer',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: _quantity > 1
                    ? () => setState(() => _quantity--)
                    : null,
                icon: const Icon(HugeIconsStroke.minusSign),
              ),
              Text(
                '$_quantity',
                style: AzText.title.copyWith(color: colors.textPrimary),
              ),
              IconButton(
                key: const ValueKey('story-product-more'),
                tooltip: 'One more',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: _quantity < most
                    ? () => setState(() => _quantity++)
                    : null,
                icon: const Icon(HugeIconsStroke.add01),
              ),
            ],
          ),
      ],
    );
  }

  /// Buy with the total, or what is still to be chosen.
  Widget? _buyRow(StoryShop shop, StoryShopItem item, StoryProductTones tones) {
    if (item.kind != StoryShopItemKind.product) {
      return _main(
        shop.actionLabelFor(item),
        tones,
        () => _close(_Page(storyShopPage(shop, item))),
      );
    }
    final product = ref.watch(storyProductProvider(item.id)).valueOrNull;
    if (product == null) return null;
    final groups = product.optionGroups;
    final unit = configuredUnitPrice(product.priceUsdc, groups, _selection);
    final unitGhs = configuredUnitPriceGhs(
      product.priceGhs,
      groups,
      _selection,
    );
    final total = AzMoney.ghsExact(cediTimes(unitGhs, _quantity));
    final wanting =
        optionSelectionProblem(groups, _selection) ??
        (total == null ? 'Price unavailable' : null);
    return _main(
      wanting ?? '${shop.actionLabelFor(item)} · $total',
      tones,
      wanting == null ? () => _buy(product, unit, unitGhs) : null,
    );
  }

  Widget _main(
    String label,
    StoryProductTones tones,
    VoidCallback? onPressed,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: AzSpace.sm),
    child: FilledButton(
      key: const ValueKey('story-product-buy'),
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(54),
        backgroundColor: tones.shop,
        foregroundColor: tones.shopInk,
        disabledBackgroundColor: tones.paperInk.withValues(alpha: 0.12),
        disabledForegroundColor: tones.paperInk.withValues(alpha: 0.75),
        textStyle: Theme.of(
          context,
        ).textTheme.labelLarge?.merge(AzText.button.copyWith(fontSize: 16)),
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(36),
        ),
      ),
      onPressed: _checking ? null : onPressed,
      child: _checking
          ? AzTurning(color: tones.paperInk, label: 'Checking with the shop')
          : Text(label, textAlign: TextAlign.center),
    ),
  );

  Widget _others(
    StoryShop? shop,
    StoryShopItem item,
    AzamanColors colors,
    bool rows,
  ) {
    final conversation = shop == null || shop.isOwner
        ? null
        : storyShopConversation(shop, item);
    final saved = _saved ?? item.saved;
    final tiles = [
      if (conversation != null)
        _Tile(
          key: const ValueKey('story-product-message'),
          icon: HugeIconsStroke.message01,
          label: 'Message the shop',
          colors: colors,
          onTap: () => _close(_Page(conversation)),
        ),
      if (saved != null && shop?.isOwner != true)
        _Tile(
          key: const ValueKey('story-product-save'),
          icon: saved ? HugeIconsSolid.bookmark02 : HugeIconsStroke.bookmark02,
          label: saved ? 'Saved' : 'Save',
          colors: colors,
          onTap: _saving ? null : () => _save(!saved),
        ),
      _Tile(
        key: const ValueKey('story-product-shop'),
        icon: HugeIconsStroke.store01,
        label: 'Open shop',
        colors: colors,
        onTap: () => _close(
          _Page(
            BusinessProfileScreen(bizId: shop?.bizId ?? widget.brand.bizId),
          ),
        ),
      ),
    ];
    if (rows) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AzSpace.sm,
        children: tiles,
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, tile) in tiles.indexed) ...[
            if (i > 0) const SizedBox(width: AzSpace.sm),
            Expanded(child: tile),
          ],
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.icon,
    required this.label,
    required this.colors,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final AzamanColors colors;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    child: Material(
      color: colors.softSurface,
      shape: ContinuousRectangleBorder(borderRadius: BorderRadius.circular(40)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 68),
          child: Padding(
            padding: const EdgeInsets.all(AzSpace.sm),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: colors.textPrimary, size: 24),
                const SizedBox(height: 6),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: AzText.body.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
