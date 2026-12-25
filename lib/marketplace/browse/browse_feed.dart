// =============================================================================
// THE PICTURE FEED OF SHOP AND EAT
//
// Things from every shop, two columns, each picture in its own shape, in the
// order the server chose. A tile says what it is, what it costs and who sells
// it; tapping opens the thing itself in its shop. The heart keeps it, a long
// press or the dots say why it is here and take it away.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/browse/browse_card.dart';
import 'package:azaman/marketplace/browse/browse_grid.dart';
import 'package:azaman/marketplace/browse/browse_providers.dart';
import 'package:azaman/marketplace/browse/tilted_carousel.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/az_skeleton.dart';
import 'package:azaman/widgets/azaman_empty_state.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/marketplace/product_banner.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';

/// How a banner between the pictures looks: the tone of the top of the page,
/// what may be read on it, and the words of its category.
typedef BrowseBannerLook = ({
  Color fill,
  Color ink,
  Color quietInk,
  String shops,
  String buyWord,
});

/// A shop whose own name fits what was searched for.
typedef BrowseShop = ({String bizId, String name, String? logoUrl});

class BrowseFeed extends ConsumerStatefulWidget {
  const BrowseFeed({
    super.key,
    required this.category,
    required this.colors,
    required this.controller,
    required this.bottomPadding,
    required this.onOpen,
    required this.onOpenShop,
    required this.look,
    this.shops = const [],
    this.leading,
  });

  final String category;
  final AzamanColors colors;
  final ScrollController controller;
  final double bottomPadding;
  final ValueChanged<BrowseCard> onOpen;
  final ValueChanged<String> onOpenShop;

  final BrowseBannerLook look;

  /// Shown above the things while searching.
  final List<BrowseShop> shops;

  /// A small control of the category itself, before the kinds of thing.
  final Widget? leading;

  @override
  ConsumerState<BrowseFeed> createState() => _BrowseFeedState();
}

class _BrowseFeedState extends ConsumerState<BrowseFeed>
    with WidgetsBindingObserver {
  List<BrowseCard>? _measured;
  List<double> _ratios = const [];
  final Map<String, BuildContext> _tiles = {};
  Timer? _look;
  List<BrowseBanner> _banners = const [];
  late final BrowseSignals _signals = ref.read(browseSignalsProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual(browseSignalsProvider, (_, _) {});
    _lookSoon();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _signals.flush();
  }

  @override
  void dispose() {
    _look?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  BrowseNotifier get _feed =>
      ref.read(browseFeedProvider(widget.category).notifier);

  /// Something is seen when most of it has stood still on the screen for a
  /// moment, not when it flew past.
  void _lookSoon() {
    _look?.cancel();
    _look = Timer(const Duration(milliseconds: 900), () {
      if (!mounted || !(ModalRoute.isCurrentOf(context) ?? true)) return;
      final page = context.findRenderObject();
      if (page is! RenderBox || !page.hasSize) return;
      for (final MapEntry(key: id, value: tile) in _tiles.entries) {
        if (!tile.mounted) continue;
        final box = tile.findRenderObject();
        if (box is! RenderBox || !box.attached || !box.hasSize) continue;
        final top = box.localToGlobal(Offset.zero, ancestor: page).dy;
        final middle = top + box.size.height / 2;
        if (middle > 0 && middle < page.size.height) _signals.seen(id);
      }
    });
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    if (n is ScrollEndNotification) _lookSoon();
    if (n is ScrollUpdateNotification && n.metrics.extentAfter < 900) {
      _feed.more();
    }
    return false;
  }

  void _open(BrowseCard card) {
    _signals.opened(card.id);
    widget.onOpen(card);
  }

  void _say(String words, {SnackBarAction? action}) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(azMessage(words, action: action));
  }

  Future<void> _save(BrowseCard card) async {
    AzamanHaptics.selection();
    final done = await _feed.setSaved(card, !card.saved);
    if (mounted && !done) _say('That was not saved. Try again.');
  }

  Future<void> _hide(BrowseCard card) async {
    final index = ref
        .read(browseFeedProvider(widget.category))
        .cards
        .indexWhere((c) => c.id == card.id);
    final done = await _feed.hide(card);
    if (!mounted) return;
    done
        ? _say(
            'You will not see it here again.',
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () => _feed.unhide(card, index),
            ),
          )
        : _say('That did not work. Try again.');
  }

  Future<void> _more(BrowseCard card) async {
    AzamanHaptics.selection();
    final act = await AzamanSheet.showWhisper<_Act>(
      context,
      builder: (context) => _MoreSheet(card: card),
    );
    if (!mounted) return;
    switch (act) {
      case _Act.save:
        await _save(card);
      case _Act.shop:
        widget.onOpenShop(card.bizId);
      case _Act.hide:
        await _hide(card);
      case null:
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(browseFeedProvider(widget.category));
    ref.listen(
      browseFeedProvider(widget.category).select((s) => s.cards.length),
      (_, _) => _lookSoon(),
    );
    if (!identical(_measured, state.cards)) {
      _measured = state.cards;
      _ratios = [for (final c in state.cards) c.picture?.ratio ?? 1];
    }
    final caption = _Caption.heightOf(context);
    // Banners that come late are kept for the next visit: nothing may move
    // under somebody who is already looking.
    final banners = ref.watch(browseBannersProvider(widget.category));
    if (!widget.controller.hasClients || widget.controller.offset <= 0) {
      _banners = banners.valueOrNull ?? const [];
    }
    const side = EdgeInsets.symmetric(horizontal: 12);
    return LayoutBuilder(
      builder: (context, box) =>
          _page(state, caption, side, box.maxWidth - side.horizontal),
    );
  }

  Widget _page(
    BrowseState state,
    double caption,
    EdgeInsets side,
    double across,
  ) {
    final banners = state.narrowed ? const <BrowseBanner>[] : _banners;
    final delegate = BrowseGridDelegate(
      ratios: _ratios,
      captionHeight: caption,
      banners: [
        for (final b in banners)
          b.ofOneShop
              ? _ShopBannerRow.heightOf(context)
              : _BannerRow.heightOf(context),
      ],
      ended: state.next == null,
    );
    final slots = delegate.layoutFor(across).slots;
    Key keyOf(int slot) => slot < 0
        ? ValueKey('banner-${banners[-1 - slot].id}')
        : ValueKey('browse-${state.cards[slot].id}');
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: CustomScrollView(
        key: const ValueKey('browse-feed'),
        controller: widget.controller,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: _Kinds(
              category: widget.category,
              state: state,
              colors: widget.colors,
              leading: widget.leading,
              onKind: _feed.showSubcategory,
              onSaved: _feed.showSaved,
            ),
          ),
          if (state.query.isNotEmpty && widget.shops.isNotEmpty)
            SliverToBoxAdapter(
              child: _Shops(
                shops: widget.shops,
                colors: widget.colors,
                onOpen: widget.onOpenShop,
              ),
            ),
          if (state.cards.isNotEmpty)
            SliverPadding(
              padding: side,
              sliver: SliverGrid(
                gridDelegate: delegate,
                delegate: SliverChildBuilderDelegate(
                  childCount: slots.length,
                  (context, i) {
                    final slot = slots[i];
                    if (slot < 0 && banners[-1 - slot].ofOneShop) {
                      return _ShopBannerRow(
                        key: keyOf(slot),
                        banner: banners[-1 - slot],
                        // Two looks, one after the other down the feed.
                        piled: banners
                            .take(-1 - slot)
                            .where((b) => b.ofOneShop)
                            .length
                            .isOdd,
                        colors: widget.colors,
                        onOpen: _open,
                      );
                    }
                    if (slot < 0) {
                      return _BannerRow(
                        key: keyOf(slot),
                        banner: banners[-1 - slot],
                        look: widget.look,
                        onOpen: _open,
                      );
                    }
                    final card = state.cards[slot];
                    return _Tile(
                      key: keyOf(slot),
                      card: card,
                      colors: widget.colors,
                      captionHeight: caption,
                      onOpen: () => _open(card),
                      onSave: () => _save(card),
                      onMore: () => _more(card),
                      onShown: (context) => _tiles[card.id] = context,
                      onGone: () => _tiles.remove(card.id),
                    );
                  },
                  findChildIndexCallback: (key) {
                    final i = slots.indexWhere((slot) => keyOf(slot) == key);
                    return i < 0 ? null : i;
                  },
                ),
              ),
            )
          else if (state.loading)
            SliverPadding(
              padding: side,
              sliver: SliverGrid(
                key: const ValueKey('browse-loading'),
                gridDelegate: BrowseGridDelegate(
                  ratios: _waitingShapes,
                  captionHeight: caption,
                ),
                delegate: SliverChildBuilderDelegate(
                  childCount: _waitingShapes.length,
                  (_, _) => _WaitingTile(captionHeight: caption),
                ),
              ),
            )
          else
            SliverToBoxAdapter(child: _nothing(state)),
          if (state.cards.isNotEmpty && state.next != null)
            SliverToBoxAdapter(
              child: SizedBox(
                height: 64,
                child: Center(
                  child: state.failed
                      ? TextButton(
                          key: const ValueKey('browse-more-retry'),
                          onPressed: _feed.more,
                          child: const Text('Could not load more. Try again'),
                        )
                      : state.loading
                      ? const AzTurning()
                      : null,
                ),
              ),
            ),
          SliverToBoxAdapter(child: SizedBox(height: widget.bottomPadding)),
        ],
      ),
    );
  }

  static const _waitingShapes = [.8, 1.0, 1.1, .7, 1.0, .8];

  Widget _nothing(BrowseState state) => Padding(
    padding: const EdgeInsets.only(top: 36),
    child: state.failed
        ? AzamanEmptyState(
            key: const ValueKey('browse-failed'),
            icon: HugeIconsStroke.wifiDisconnected01,
            title: 'Could not load this',
            subtitle: 'Check your connection and try again.',
            actionLabel: 'Try again',
            onAction: _feed.refresh,
          )
        : AzamanEmptyState(
            key: const ValueKey('browse-empty'),
            icon: state.savedOnly
                ? HugeIconsStroke.favourite
                : HugeIconsStroke.searchRemove,
            title: state.savedOnly ? 'Nothing saved yet' : 'Nothing here yet',
            subtitle: state.savedOnly
                ? 'Tap the heart on a picture to keep it here.'
                : state.query.isNotEmpty
                ? 'Nobody sells "${state.query}" here at the moment.'
                : 'Nobody has put one up at the moment.',
            actionLabel: state.query.isEmpty ? 'Show everything' : null,
            onAction: state.query.isEmpty
                ? () => _feed.showSubcategory(null)
                : null,
          ),
  );
}

// ── The kinds of thing ───────────────────────────────────────────────────────

class _Kinds extends ConsumerWidget {
  const _Kinds({
    required this.category,
    required this.state,
    required this.colors,
    required this.leading,
    required this.onKind,
    required this.onSaved,
  });

  final String category;
  final BrowseState state;
  final AzamanColors colors;
  final Widget? leading;
  final ValueChanged<String?> onKind;
  final VoidCallback onSaved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kinds =
        ref.watch(browseSubcategoriesProvider(category)).valueOrNull ??
        const [];
    return SingleChildScrollView(
      key: const ValueKey('browse-kinds'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      child: Row(
        children: [
          _chip('All', !state.savedOnly && state.subcategory == null, () {
            if (state.savedOnly || state.subcategory != null) onKind(null);
          }),
          _chip(
            'Saved',
            state.savedOnly,
            state.savedOnly ? () => onKind(null) : onSaved,
            icon: state.savedOnly
                ? HugeIconsSolid.favourite
                : HugeIconsStroke.favourite,
          ),
          ?leading,
          for (final kind in kinds)
            _chip(
              kind.label,
              state.subcategory == kind.id,
              () => onKind(state.subcategory == kind.id ? null : kind.id),
            ),
        ],
      ),
    );
  }

  Widget _chip(String label, bool on, VoidCallback onTap, {IconData? icon}) =>
      BrowseChip(
        label: label,
        on: on,
        colors: colors,
        icon: icon,
        onTap: () {
          AzamanHaptics.selection();
          onTap();
        },
      );
}

class BrowseChip extends StatelessWidget {
  const BrowseChip({
    super.key,
    required this.label,
    required this.colors,
    required this.onTap,
    this.on = false,
    this.icon,
  });

  final String label;
  final AzamanColors colors;
  final VoidCallback onTap;
  final bool on;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final ink = on ? colors.background : colors.textPrimary;
    return Semantics(
      button: true,
      selected: on,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 4, 8, 4),
          child: Container(
            constraints: const BoxConstraints(minHeight: 40),
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
            decoration: BoxDecoration(
              color: on ? colors.textPrimary : colors.softSurface,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 17, color: ink),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: AzText.body.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Shops extends StatelessWidget {
  const _Shops({
    required this.shops,
    required this.colors,
    required this.onOpen,
  });
  final List<BrowseShop> shops;
  final AzamanColors colors;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    key: const ValueKey('browse-shops'),
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
    child: Row(
      children: [
        for (final shop in shops)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Semantics(
              button: true,
              label: 'Open ${shop.name}',
              excludeSemantics: true,
              child: ScaleTap(
                onTap: () => onOpen(shop.bizId),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.fromLTRB(6, 6, 16, 6),
                  decoration: BoxDecoration(
                    color: colors.card,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    children: [
                      _Logo(url: shop.logoUrl, size: 36, colors: colors),
                      const SizedBox(width: 10),
                      Text(
                        shop.name,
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
      ],
    ),
  );
}

// ── A banner between the pictures ────────────────────────────────────────────

/// A piece of the top of the page inside the feed: the same tone and the same
/// leaning pictures, with the reason they are together in words above them.
class _BannerRow extends ConsumerWidget {
  const _BannerRow({
    super.key,
    required this.banner,
    required this.look,
    required this.onOpen,
  });

  final BrowseBanner banner;
  final BrowseBannerLook look;
  final ValueChanged<BrowseCard> onOpen;

  static const _titleSize = 19.0;
  static const _shopsSize = 13.0;
  static const _line = 1.25;
  static const _above = 16.0;
  static const _under = 6.0;

  /// What the next pictures stay away from it.
  static const _gap = 16.0;

  static double heightOf(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context);
    return _above +
        (scale.scale(_titleSize) + scale.scale(_shopsSize)) * _line +
        2 +
        _under +
        kTiltedCarouselHeight +
        _gap;
  }

  Widget _text(String words, double size, Color color, FontWeight weight) =>
      Text(
        words,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AzText.body.copyWith(
          fontSize: size,
          height: _line,
          color: color,
          fontWeight: weight,
        ),
        strutStyle: StrutStyle(
          fontSize: size,
          height: _line,
          forceStrutHeight: true,
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.only(bottom: _gap),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: ColoredBox(
        color: look.fill,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: _above),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Semantics(
                container: true,
                header: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _text(banner.title!, _titleSize, look.ink, FontWeight.w800),
                    const SizedBox(height: 2),
                    _text(
                      'From ${banner.shops} ${look.shops}',
                      _shopsSize,
                      look.quietInk,
                      FontWeight.w500,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: _under),
            TiltedCarousel(
              cards: banner.cards,
              tier: azTierOf(context, ref),
              buyWord: look.buyWord,
              turns: false,
              saysShop: true,
              onOpen: onOpen,
            ),
          ],
        ),
      ),
    ),
  );
}

/// Some of what one shop sells: the shop's banner of the Mix page, inside the
/// feed.
class _ShopBannerRow extends StatelessWidget {
  const _ShopBannerRow({
    super.key,
    required this.banner,
    required this.piled,
    required this.colors,
    required this.onOpen,
  });

  final BrowseBanner banner;

  /// Its pictures lie on each other, rather than one tall and two small.
  final bool piled;
  final AzamanColors colors;
  final ValueChanged<BrowseCard> onOpen;

  static double heightOf(BuildContext context) =>
      ProductBanner.heightFor(context) + _BannerRow._gap;

  @override
  Widget build(BuildContext context) {
    final fill = Color.alphaBlend(
      colors.accent.withValues(alpha: .1),
      colors.card,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: _BannerRow._gap),
      child: ProductBanner(
        store: banner.isTesting ? 'Testing · ${banner.title}' : banner.title!,
        mosaic: !piled,
        height: ProductBanner.heightFor(context),
        fill: fill,
        ink: fill.computeLuminance() > .18 ? Colors.black : Colors.white,
        items: [
          for (final card in banner.cards)
            BannerProduct(
              card.id,
              card.name,
              AzMoney.ghsExact(card.amount) ?? '—',
              _photo(card),
              () => onOpen(card),
              status: card.stateWords,
            ),
        ],
      ),
    );
  }

  Widget _photo(BrowseCard card) {
    final ground = ColoredBox(color: card.picture?.color ?? colors.softSurface);
    return AzamanNetworkImage(
      imageUrl: card.picture?.url,
      placeholder: (_, _) => ground,
      errorWidget: (_, _, _) => ground,
    );
  }
}

// ── One thing ────────────────────────────────────────────────────────────────

class _Tile extends StatefulWidget {
  const _Tile({
    super.key,
    required this.card,
    required this.colors,
    required this.captionHeight,
    required this.onOpen,
    required this.onSave,
    required this.onMore,
    required this.onShown,
    required this.onGone,
  });

  final BrowseCard card;
  final AzamanColors colors;
  final double captionHeight;
  final VoidCallback onOpen;
  final VoidCallback onSave;
  final VoidCallback onMore;
  final ValueChanged<BuildContext> onShown;
  final VoidCallback onGone;

  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  @override
  void initState() {
    super.initState();
    widget.onShown(context);
  }

  @override
  void dispose() {
    widget.onGone();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final colors = widget.colors;
    final ground = card.picture?.color ?? colors.softSurface;
    final words = card.markWords;
    final price = AzMoney.ghsExact(card.amount);
    return Stack(
      children: [
        Positioned.fill(
          child: Semantics(
            button: true,
            excludeSemantics: true,
            label: [
              card.name,
              price ?? 'Price not known',
              'from ${card.businessName}',
              if (card.isTesting) kTestingBusinessLabel,
              ?card.stateWords,
            ].join(', '),
            onTap: widget.onOpen,
            onLongPress: widget.onMore,
            child: ScaleTap(
              onTap: widget.onOpen,
              onLongPress: widget.onMore,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ColoredBox(color: ground),
                          if (card.picture case final picture?)
                            AzamanNetworkImage(
                              imageUrl: picture.url,
                              placeholder: (_, _) => ColoredBox(color: ground),
                              errorWidget: (_, _, _) => _NoPicture(colors),
                            )
                          else
                            _NoPicture(colors),
                          if (words != null)
                            Positioned(
                              left: 8,
                              top: 8,
                              child: _StateWords(words, quiet: !card.canBuy),
                            ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(
                    height: widget.captionHeight,
                    child: _Caption(card: card, price: price, colors: colors),
                  ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          right: 0,
          bottom: widget.captionHeight,
          child: _RoundButton(
            key: ValueKey('save-${card.id}'),
            label: card.saved ? 'Saved ${card.name}' : 'Save ${card.name}',
            on: card.saved,
            onTap: widget.onSave,
          ),
        ),
        Positioned(
          right: -8,
          bottom: widget.captionHeight - 46,
          child: Semantics(
            button: true,
            label: 'More about ${card.name}',
            excludeSemantics: true,
            onTap: widget.onMore,
            child: GestureDetector(
              key: ValueKey('more-${card.id}'),
              behavior: HitTestBehavior.opaque,
              onTap: widget.onMore,
              child: SizedBox.square(
                dimension: 44,
                child: Icon(
                  HugeIconsStroke.moreHorizontal,
                  size: 20,
                  color: colors.textSecondary,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Caption extends StatelessWidget {
  const _Caption({
    required this.card,
    required this.price,
    required this.colors,
  });
  final BrowseCard card;
  final String? price;
  final AzamanColors colors;

  static const _nameSize = 14.0;
  static const _priceSize = 14.0;
  static const _shopSize = 12.0;
  static const _line = 1.3;

  /// The same three lines in every tile, however long the words are.
  static double heightOf(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context);
    return 7 +
        (scale.scale(_nameSize) +
                scale.scale(_priceSize) +
                scale.scale(_shopSize)) *
            _line +
        2 +
        16;
  }

  Text _text(String words, TextStyle style, double size) => Text(
    words,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: style.copyWith(fontSize: size, height: _line),
    strutStyle: StrutStyle(
      fontSize: size,
      height: _line,
      forceStrutHeight: true,
    ),
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 7, 4, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(right: 30),
          child: _text(
            card.name,
            AzText.body.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
            _nameSize,
          ),
        ),
        _text(
          price ?? '—',
          AzText.money(colors.textPrimary).copyWith(letterSpacing: -.2),
          _priceSize,
        ),
        const SizedBox(height: 2),
        _text(
          card.businessName,
          AzText.bodyS.copyWith(color: colors.textSecondary),
          _shopSize,
        ),
      ],
    ),
  );
}

class _StateWords extends StatelessWidget {
  const _StateWords(this.words, {required this.quiet});
  final String words;
  final bool quiet;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: quiet ? const Color(0xe617181c) : Colors.white,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      words,
      style: AzText.label.copyWith(
        color: quiet ? Colors.white : const Color(0xff17181c),
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    super.key,
    required this.label,
    required this.on,
    required this.onTap,
  });
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    toggled: on,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox.square(
        dimension: 48,
        child: Center(
          child: Container(
            width: 34,
            height: 34,
            decoration: const BoxDecoration(
              color: Color(0xf2ffffff),
              shape: BoxShape.circle,
            ),
            child: Icon(
              on ? HugeIconsSolid.favourite : HugeIconsStroke.favourite,
              size: 19,
              color: on ? const Color(0xffd6304a) : const Color(0xff17181c),
            ),
          ),
        ),
      ),
    ),
  );
}

class _NoPicture extends StatelessWidget {
  const _NoPicture(this.colors);
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: colors.softSurface,
    child: Icon(HugeIconsStroke.image01, size: 28, color: colors.textTertiary),
  );
}

class _Logo extends StatelessWidget {
  const _Logo({required this.url, required this.size, required this.colors});
  final String? url;
  final double size;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    final blank = ColoredBox(
      color: colors.softSurface,
      child: Icon(
        HugeIconsStroke.store01,
        size: size * .5,
        color: colors.textSecondary,
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * .32),
      child: SizedBox.square(
        dimension: size,
        child: url == null
            ? blank
            : AzamanNetworkImage(
                imageUrl: url,
                width: size,
                height: size,
                placeholder: (_, _) => blank,
                errorWidget: (_, _, _) => blank,
              ),
      ),
    );
  }
}

class _WaitingTile extends StatelessWidget {
  const _WaitingTile({required this.captionHeight});
  final double captionHeight;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Expanded(
        child: AzSkeleton(
          width: double.infinity,
          height: double.infinity,
          borderRadius: 20,
        ),
      ),
      SizedBox(
        height: captionHeight,
        child: const Padding(
          padding: EdgeInsets.fromLTRB(4, 10, 4, 0),
          child: AzSkeleton(width: 96, height: 12),
        ),
      ),
    ],
  );
}

// ── The dots ─────────────────────────────────────────────────────────────────

enum _Act { save, shop, hide }

class _MoreSheet extends ConsumerWidget {
  const _MoreSheet({required this.card});
  final BrowseCard card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final why = card.reasonWords;
    Widget row(_Act act, IconData icon, String words) => ListTile(
      key: ValueKey('browse-act-${act.name}'),
      minTileHeight: 56,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: Icon(icon, color: colors.textPrimary, size: 22),
      title: Text(
        words,
        style: AzText.bodyL.copyWith(
          color: colors.textPrimary,
          fontWeight: FontWeight.w600,
        ),
      ),
      onTap: () => Navigator.of(context).pop(act),
    );
    return Material(
      type: MaterialType.transparency,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  card.name,
                  style: AzText.titleL.copyWith(color: colors.textPrimary),
                ),
                if (why != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Why it is here: $why',
                    style: AzText.body.copyWith(color: colors.textSecondary),
                  ),
                ],
                if (card.isTesting) ...[
                  const SizedBox(height: 4),
                  Text(
                    kTestingBusinessLabel,
                    style: AzText.body.copyWith(color: colors.textSecondary),
                  ),
                ],
              ],
            ),
          ),
          row(
            _Act.save,
            card.saved ? HugeIconsSolid.favourite : HugeIconsStroke.favourite,
            card.saved ? 'Take out of Saved' : 'Save',
          ),
          row(_Act.shop, HugeIconsStroke.store01, 'Visit ${card.businessName}'),
          row(_Act.hide, HugeIconsStroke.viewOff, 'Do not show me this'),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
