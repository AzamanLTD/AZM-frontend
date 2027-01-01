// =============================================================================
// EAT MENU BOOK — the restaurant's menu as a printed book, full screen.
//
// A cover with the contents, then the restaurant's own sections as pages:
// the section's photo (its own, else its first dish photo), its serving
// time and words, and its dishes printed name · · · price with their photos.
// One tap adds a dish, exactly as on the store page (a dish with choices
// opens them; at a table it goes to the bill after one confirm); holding a
// dish shows it. Sold-out and not-now dishes stay printed, dimmed, with the
// reason.
//
// Two-tone: the index and close sit on the upper panel; the pages are paper
// in the panel's tone on the lower colour. Turning a page leans it a little;
// with reduced motion the pages slide flat and jumps are instant.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/experiences/restaurant/eat_dish_photo.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_menu.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_ordering.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_renders.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_section_icons.dart';
import 'package:azaman/marketplace/menu/menu_document.dart';
import 'package:azaman/marketplace/shop/confirmed_fulfilment.dart';
import 'package:azaman/marketplace/store_price.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_control_motion.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_category_pill.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/inbox/inbox_action_pills.dart';
import 'package:azaman/widgets/marketplace/store_bag_route.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';

/// One printed page: a run of one section's dishes.
class EatBookPage {
  const EatBookPage({
    required this.section,
    required this.items,
    required this.first,
  });

  final EatSection section;
  final List<MenuItemView> items;

  /// The section's first page carries its photo, time and words.
  final bool first;

  /// Dishes on a section's first page (under the photo) and on the rest.
  static const int firstPageDishes = 3;
  static const int pageDishes = 5;

  /// The book's pages after the cover. "Most ordered" is a store-page row,
  /// not a printed section, so it is left out.
  static List<EatBookPage> of(EatMenuData data) {
    final pages = <EatBookPage>[];
    for (final s in data.sections) {
      if (s.id == eatMostOrderedId || s.items.isEmpty) continue;
      var i = 0;
      var first = true;
      while (i < s.items.length) {
        final take = first ? firstPageDishes : pageDishes;
        final end = (i + take).clamp(0, s.items.length);
        pages.add(
          EatBookPage(section: s, items: s.items.sublist(i, end), first: first),
        );
        i = end;
        first = false;
      }
    }
    return pages;
  }
}

/// The section's photo: its own, else the first dish photo in it.
String? eatSectionPhoto(EatSection s) {
  final own = s.imageUrl;
  if (own != null && own.isNotEmpty) return own;
  for (final item in s.items) {
    final url = item.product.primaryImage;
    if (url != null && url.isNotEmpty) return url;
  }
  return null;
}

class EatMenuBook extends ConsumerStatefulWidget {
  const EatMenuBook({super.key, required this.config});

  final EatPageConfig config;

  @override
  ConsumerState<EatMenuBook> createState() => _EatMenuBookState();
}

class _EatMenuBookState extends ConsumerState<EatMenuBook> {
  late final List<EatBookPage> _pages = EatBookPage.of(widget.config.data);
  final _controller = PageController(viewportFraction: 0.9);

  /// The index chips, so the current section's chip can be brought into
  /// view as the pages turn.
  final _chips = <String, GlobalKey>{};

  late AzControlMotion _motion;

  void _turned(int i) {
    setState(() => _page = i);
    final id = i == 0 ? '' : _pages[i - 1].section.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chip = _chips[id]?.currentContext;
      if (!mounted || _page != i || chip == null || !chip.mounted) return;
      Scrollable.ensureVisible(
        chip,
        alignment: 0.5,
        duration: _motion.selection,
      );
    });
  }

  int _page = 0;

  int get _count => _pages.length + 1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// The page a section starts on (the cover is page 0).
  int _startOf(String sectionId) =>
      _pages.indexWhere((p) => p.section.id == sectionId && p.first) + 1;

  void _go(int page) {
    if (page < 0 || page >= _count) return;
    AzamanHaptics.nav();
    if (!_motion.moving) {
      _controller.jumpToPage(page);
    } else {
      _controller.animateToPage(
        page,
        duration: _motion.full
            ? const Duration(milliseconds: 380)
            : _motion.selection,
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    _motion = AzControlMotion.of(context, ref);
    final theme = ref.watch(themeProvider);
    final dark = theme.colors.isDark;
    final panel = homePanelColors(theme);
    final lower = homeLowerColors(theme);
    final paper = homePanelFill(dark);
    final current = _page == 0 ? null : _pages[_page - 1].section.id;
    return Scaffold(
      key: const Key('eat-menu-book'),
      backgroundColor: homeLowerFill(dark, theme.cardVariant),
      body: Column(
        children: [
          _top(context, panel, paper, current),
          Expanded(
            child: PageView.builder(
              key: const Key('eat-book-pages'),
              controller: _controller,
              itemCount: _count,
              onPageChanged: _turned,
              itemBuilder: (context, i) => _Leaf(
                tilt: _motion.full,
                controller: _controller,
                index: i,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(5, 16, 5, 8),
                  child: Container(
                    key: Key('eat-book-page-$i'),
                    decoration: BoxDecoration(
                      color: paper,
                      borderRadius: BorderRadius.circular(28),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: i == 0
                        ? _Cover(
                            config: widget.config,
                            pages: _pages,
                            colors: panel,
                            onOpen: (id) => _go(_startOf(id)),
                          )
                        : _SectionPage(
                            page: _pages[i - 1],
                            number: i,
                            of: _count - 1,
                            config: widget.config,
                            colors: panel,
                          ),
                  ),
                ),
              ),
            ),
          ),
          _bottom(context, lower),
        ],
      ),
    );
  }

  Widget _top(
    BuildContext context,
    AzamanColors c,
    Color fill,
    String? current,
  ) {
    final sections = [
      for (final p in _pages)
        if (p.first) p.section,
    ];
    return Container(
      padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(26)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                key: const Key('eat-book-close'),
                tooltip: 'Close the menu',
                icon: Icon(HugeIconsStroke.cancel01, color: c.textPrimary),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.config.business.businessName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'Menu',
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
            ],
          ),
          // Keep every index anchor mounted. A contents jump can skip many
          // pages, landing beyond the previous horizontal viewport.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 10),
            child: Row(
              children: [
                AzCategoryPill(
                  key: _chips.putIfAbsent('', GlobalKey.new),
                  tapKey: const Key('eat-book-tab-cover'),
                  label: 'Contents',
                  semantics: 'Menu contents',
                  selected: current == null,
                  icon: HugeIconsStroke.book02,
                  discColor: InboxAction.scan.color,
                  paper: c.card,
                  ink: c.textPrimary,
                  solid: c.textPrimary,
                  onSolid: fill,
                  onTap: () => _go(0),
                ),
                for (final section in sections)
                  Padding(
                    key: _chips.putIfAbsent(section.id, GlobalKey.new),
                    padding: const EdgeInsets.only(left: 6),
                    child: EatSectionPill(
                      key: Key('eat-book-tab-${section.id}'),
                      section: section,
                      selected: section.id == current,
                      colors: c,
                      onTap: () => _go(_startOf(section.id)),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottom(BuildContext context, AzamanColors c) {
    final id = widget.config.business.id;
    final cart = ref.watch(cartProvider);
    final mine = cart.businessProfileId == id && !cart.isEmpty;
    final ghs = cart.subtotalGhs;
    final total = ghs != null ? 'GH₵ $ghs' : cart.totalLabel;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Row(
          children: [
            _round(
              c,
              HugeIconsStroke.arrowLeft01,
              'eat-book-prev',
              'Previous page',
              _page > 0 ? () => _go(_page - 1) : null,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: mine
                  ? FilledButton(
                      key: const Key('eat-book-basket'),
                      style: FilledButton.styleFrom(
                        backgroundColor: c.textPrimary,
                        foregroundColor: c.isDark ? Colors.black : Colors.white,
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      onPressed: () => openStoreBag(context),
                      child: Text(
                        '${cart.itemCount} in basket · ${total ?? '—'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    )
                  : Text(
                      _page == 0 ? 'Contents' : 'Page $_page of ${_count - 1}',
                      key: const Key('eat-book-where'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
            ),
            const SizedBox(width: 10),
            _round(
              c,
              HugeIconsStroke.arrowRight01,
              'eat-book-next',
              'Next page',
              _page < _count - 1 ? () => _go(_page + 1) : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _round(
    AzamanColors c,
    IconData icon,
    String key,
    String label,
    VoidCallback? onTap,
  ) => Material(
    color: c.softSurface,
    shape: const CircleBorder(),
    child: IconButton(
      key: Key(key),
      tooltip: label,
      icon: Icon(icon, size: 20),
      color: c.textPrimary,
      disabledColor: c.textTertiary.withValues(alpha: 0.4),
      onPressed: onTap,
    ),
  );
}

/// Leans a page as it turns: a small, bounded tilt around its spine edge.
/// Lite and Still use flat pages, including when the system reduces motion.
class _Leaf extends StatelessWidget {
  final bool tilt;
  const _Leaf({
    required this.tilt,
    required this.controller,
    required this.index,
    required this.child,
  });

  final PageController controller;
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!tilt) return child;
    return AnimatedBuilder(
      animation: controller,
      child: child,
      builder: (context, child) {
        var delta = 0.0;
        if (controller.hasClients && controller.position.haveDimensions) {
          delta =
              (controller.page ?? controller.initialPage.toDouble()) - index;
        }
        final d = delta.clamp(-1.0, 1.0);
        return Transform(
          key: const Key('eat-book-leaf-tilt'),
          alignment: d > 0 ? Alignment.centerRight : Alignment.centerLeft,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateY(d * 0.28),
          child: child,
        );
      },
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({
    required this.config,
    required this.pages,
    required this.colors,
    required this.onOpen,
  });

  final EatPageConfig config;
  final List<EatBookPage> pages;
  final AzamanColors colors;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final business = config.business;
    final logo = business.logoUrl;
    final starts = <EatSection, int>{};
    for (var i = 0; i < pages.length; i++) {
      if (pages[i].first) starts[pages[i].section] = i + 1;
    }
    final serving = config.serving;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
      children: [
        if (logo != null && logo.isNotEmpty)
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: AzamanNetworkImage(
                imageUrl: logo,
                width: 76,
                height: 76,
                fit: BoxFit.cover,
              ),
            ),
          ),
        const SizedBox(height: 14),
        Text(
          business.businessName,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: c.textPrimary,
            fontSize: 26,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.4,
            height: 1.1,
          ),
        ),
        if (business.isTesting) ...[
          const SizedBox(height: 8),
          Center(child: TestingTag(ink: c.textPrimary)),
        ],
        const SizedBox(height: 6),
        Text(
          'M E N U',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: c.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w800,
            letterSpacing: 2,
          ),
        ),
        if (serving.detail != null || serving.headline != 'Menu') ...[
          const SizedBox(height: 8),
          Text(
            serving.detail == null
                ? serving.headline
                : '${serving.headline} · ${serving.detail}',
            textAlign: TextAlign.center,
            style: TextStyle(color: c.textSecondary, fontSize: 12.5),
          ),
        ],
        const SizedBox(height: 22),
        Divider(color: c.divider, height: 1),
        const SizedBox(height: 10),
        if (starts.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 18),
            child: Text(
              'The menu is not ready yet.',
              textAlign: TextAlign.center,
              style: TextStyle(color: c.textSecondary, fontSize: 14),
            ),
          ),
        for (final e in starts.entries)
          InkWell(
            key: Key('eat-book-contents-${e.key.id}'),
            borderRadius: BorderRadius.circular(12),
            onTap: () => onOpen(e.key.id),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Row(
                children: [
                  Icon(e.key.icon, size: 18, color: c.textPrimary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          e.key.title,
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          e.key.caption,
                          style: TextStyle(
                            color: e.key.live && e.key.hasWindow
                                ? c.success
                                : c.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${e.value}',
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _SectionPage extends StatelessWidget {
  const _SectionPage({
    required this.page,
    required this.number,
    required this.of,
    required this.config,
    required this.colors,
  });

  final EatBookPage page;
  final int number;
  final int of;
  final EatPageConfig config;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final s = page.section;
    final photo = page.first ? eatSectionPhoto(s) : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (photo != null)
          SizedBox(
            height: 150,
            child: AzamanNetworkImage(imageUrl: photo, fit: BoxFit.cover),
          ),
        if (photo == null && page.first && eatDishKindFor(s.title) != null)
          EatDishHero(kind: eatDishKindFor(s.title)!, height: 120),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      page.first ? s.title : '${s.title}, continued',
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: page.first ? 22 : 15,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  if (page.first && s.hasWindow)
                    Text(
                      s.caption,
                      style: TextStyle(
                        color: s.live ? c.success : c.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
              if (page.first &&
                  s.description != null &&
                  s.description!.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    s.description!.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 12.5,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(22, 6, 18, 6),
            itemCount: page.items.length,
            separatorBuilder: (_, _) => Divider(color: c.divider, height: 14),
            itemBuilder: (context, i) => _PrintedDish(
              item: page.items[i],
              section: s,
              config: config,
              colors: c,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            '$number',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: c.textTertiary,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
        ),
      ],
    );
  }
}

/// A dish as printed: name · · · price, its words, its photo, and the add
/// button with how many are in the basket.
class _PrintedDish extends ConsumerWidget {
  const _PrintedDish({
    required this.item,
    required this.section,
    required this.config,
    required this.colors,
  });

  final MenuItemView item;
  final EatSection section;
  final EatPageConfig config;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = colors;
    final product = item.product;
    final count = ref.watch(
      cartProvider.select(
        (cart) => config.ordering.countInBasket(cart, product.id),
      ),
    );
    if (config.ordering.checkServices) {
      ref.watch(eatOptionsFor(config.business));
    }
    final reason =
        section.unavailableReason(item) ?? config.ordering.serviceIssue;
    final price = StorePrice.of(product);
    final priceText = cataloguePriceLabel(product);
    final strong = MediaQuery.highContrastOf(context);
    final paper = homePanelFill(c.isDark);
    return Semantics(
      button: reason == null,
      label:
          '${product.name}, ${price.isKnown ? priceText : 'no price'}'
          '${reason == null ? '' : ', $reason'}'
          '${count > 0 ? ', $count in basket' : ''}',
      hint: reason == null ? 'Tap to add, hold for details' : null,
      excludeSemantics: true,
      child: InkWell(
        key: Key('eat-book-dish-${product.id}'),
        borderRadius: BorderRadius.circular(14),
        onTap: reason == null
            ? () => eatTap(config.ordering, context, product)
            : () => AzamanHaptics.warn(),
        onLongPress: () {
          AzamanHaptics.nav();
          showEatDish(context, item, section, config, c);
        },
        child: Opacity(
          opacity: reason == null ? 1 : 0.5,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Printed: the dots run under the line and the name
                      // and price sit on paper over them.
                      Stack(
                        children: [
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 3,
                            child: _Leader(color: c.textPrimary),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Flexible(
                                child: ColoredBox(
                                  color: paper,
                                  child: Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: Text(
                                      product.name,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: c.textPrimary,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        height: 1.2,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              ColoredBox(
                                color: paper,
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 6),
                                  child: Text(
                                    price.isKnown ? priceText : '—',
                                    style: TextStyle(
                                      color: c.textPrimary,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      if (product.description != null &&
                          product.description!.trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            product.description!.trim(),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: strong ? c.textPrimary : c.textSecondary,
                              fontSize: 12.5,
                              height: 1.3,
                            ),
                          ),
                        ),
                      if (reason != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            section.tileTag(item) ?? reason,
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 64,
                  height: 64,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      EatDishPhoto(
                        product: product,
                        icon: section.icon,
                        colors: c,
                        width: 64,
                        height: 64,
                        radius: 18,
                        greyed: reason != null,
                      ),
                      if (reason == null)
                        Positioned(
                          right: -6,
                          bottom: -6,
                          child: _AddBadge(count: count, colors: c),
                        ),
                    ],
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

/// The dotted line between a dish and its price.
class _Leader extends StatelessWidget {
  const _Leader({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.zero,
      child: LayoutBuilder(
        builder: (context, box) {
          final dots = (box.maxWidth / 6).floor().clamp(0, 200);
          return Text(
            List.filled(dots, '·').join(),
            maxLines: 1,
            overflow: TextOverflow.clip,
            style: TextStyle(
              color: color.withValues(alpha: 0.35),
              fontSize: 11,
              letterSpacing: 2.6,
            ),
          );
        },
      ),
    );
  }
}

class _AddBadge extends StatelessWidget {
  const _AddBadge({required this.count, required this.colors});

  final int count;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    final ink = colors.isDark ? Colors.black : Colors.white;
    return Container(
      constraints: const BoxConstraints(minWidth: 28),
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: colors.textPrimary,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: homePanelFill(colors.isDark), width: 2),
      ),
      alignment: Alignment.center,
      child: count > 0
          ? Text(
              '$count',
              style: TextStyle(
                color: ink,
                fontSize: 12,
                fontWeight: FontWeight.w900,
              ),
            )
          : Icon(HugeIconsStroke.plusSign, size: 14, color: ink),
    );
  }
}
