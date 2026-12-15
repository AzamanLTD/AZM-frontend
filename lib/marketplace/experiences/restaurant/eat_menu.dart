// =============================================================================
// EAT MENU — a restaurant's store page below the cover.
//
// The whole menu is visible with a little scrolling: each section is one row
// of dish previews (photo, name, price) under its icon and serving time.
// One tap adds a dish; holding it shows the dish. Tapping a section opens
// its full list. The section rail pins under the store's bar and follows
// the page. How the order leaves (delivery, pickup, at a table) is one small
// switch above the menu. A basket kept for later comes back from here.
//
// Facts come from what the restaurant set in its portal. A dish that is
// sold out or outside its serving time stays on the page, dimmed, and says
// so; nothing unknown is shown as 0.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/experiences/restaurant/eat_dish_photo.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_menu_controller.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_ordering.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_section_icons.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_serving_state.dart';
import 'package:azaman/marketplace/experiences/restaurant/restaurant_order_mode.dart';
import 'package:azaman/marketplace/menu/menu_document.dart';
import 'package:azaman/marketplace/store_price.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/saved_carts_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/azaman_sheet.dart';

// ── Model ───────────────────────────────────────────────────────────────────

/// One row of the Eat page: a menu section, or the "Most ordered" row.
class EatSection {
  const EatSection({
    required this.id,
    required this.title,
    required this.icon,
    required this.items,
    this.live = false,
    this.hasWindow = false,
    this.servingFrom,
    this.servingUntil,
    this.description,
    this.imageUrl,
  });

  final String id;
  final String title;
  final IconData icon;

  /// The section's own words and photo from the portal, when it set them
  /// (the menu book prints them).
  final String? description;
  final String? imageUrl;
  final List<MenuItemView> items;
  final bool live;
  final bool hasWindow;
  final String? servingFrom;
  final String? servingUntil;

  /// "Now · until 16:00", "From 17:00", "6 dishes".
  String get caption {
    if (id == eatMostOrderedId) return 'Available now';
    if (hasWindow && live) return 'Now · until $servingUntil';
    if (hasWindow) return 'From $servingFrom';
    return '${items.length} ${items.length == 1 ? 'dish' : 'dishes'}';
  }

  String? unavailableReason(MenuItemView item) =>
      item.unavailableReason(hasWindow ? '$servingFrom – $servingUntil' : null);

  /// The same reason, short enough for a dish tile ("From 07:00").
  String? tileTag(MenuItemView item) {
    final reason = unavailableReason(item);
    if (reason == null) return null;
    if (hasWindow && reason.startsWith('Served ')) return 'From $servingFrom';
    if (reason == 'Sold out today') return 'Sold out';
    return reason;
  }
}

/// The menu as the Eat page lays it out.
class EatMenuData {
  const EatMenuData(this.sections);

  final List<EatSection> sections;

  bool get isEmpty => sections.isEmpty;

  /// A row of the most-ordered dishes leads when at least three dishes have
  /// real orders behind them (never a guess).
  static const int mostOrderedMinimum = 3;

  factory EatMenuData.of(MenuDocument menu) {
    final sections = <EatSection>[];
    final ordered = [
      for (final item in menu.items)
        if (item.product.totalOrders > 0 && item.availableNow) item,
    ]..sort((a, b) => b.product.totalOrders.compareTo(a.product.totalOrders));
    if (ordered.length >= mostOrderedMinimum) {
      sections.add(
        EatSection(
          id: eatMostOrderedId,
          title: 'Most ordered',
          icon: eatSectionIcon('', id: eatMostOrderedId),
          items: ordered.take(8).toList(growable: false),
        ),
      );
    }
    for (final c in menu.chapters) {
      if (c.items.isEmpty) continue;
      sections.add(
        EatSection(
          id: c.id,
          title: c.title,
          icon: eatSectionIcon(c.title, id: c.id),
          items: c.items,
          live: c.servingNow,
          hasWindow: c.hasWindow,
          servingFrom: c.servingFrom,
          servingUntil: c.servingUntil,
          description: c.description,
          imageUrl: c.imageUrl,
        ),
      );
    }
    return EatMenuData(sections);
  }
}

/// What the page needs from its host to order and to show the table.
class EatPageConfig {
  const EatPageConfig({
    required this.business,
    required this.data,
    required this.serving,
    required this.ordering,
    required this.mode,
    required this.onMode,
    this.tab,
    this.canScanTable = false,
    this.onScanTable,
    this.onOpenTab,
    this.onOpenMenuBook,
    this.canBookTable = false,
    this.onBookTable,
  });

  final BusinessProfile business;
  final EatMenuData data;
  final EatServingState serving;
  final EatOrdering ordering;
  final RestaurantOrderMode mode;
  final ValueChanged<RestaurantOrderMode> onMode;
  final DineInTab? tab;

  /// Whether the restaurant lets customers open a table by scanning it.
  final bool canScanTable;
  final VoidCallback? onScanTable;
  final ValueChanged<DineInTab>? onOpenTab;
  final VoidCallback? onOpenMenuBook;

  /// Whether the restaurant takes table bookings from the app.
  final bool canBookTable;
  final VoidCallback? onBookTable;
}

// ── Pinned rail ─────────────────────────────────────────────────────────────

/// The section rail that pins under the store's bar.
class EatSectionRail extends StatelessWidget {
  const EatSectionRail({
    super.key,
    required this.sections,
    required this.controller,
    required this.colors,
    required this.fill,
    required this.backdrop,
    this.onOpenMenuBook,
  });

  static const double height = 52;

  final List<EatSection> sections;
  final EatMenuController controller;
  final AzamanColors colors;
  final Color fill;

  /// The upper panel's colour, behind the rail's rounded top.
  final Color backdrop;
  final VoidCallback? onOpenMenuBook;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('eat-section-rail'),
      height: height,
      // The upper panel's colour behind the rounded top: at rest it is the
      // banner's, and once pinned nothing scrolling under shows through.
      color: backdrop,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AzRadius.xxl),
          ),
        ),
        child: _railRow(),
      ),
    );
  }

  Widget _railRow() {
    return Padding(
      padding: const EdgeInsets.only(top: AzSpace.md, bottom: AzSpace.xs),
      child: Row(
        children: [
          Expanded(
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) => ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
                itemCount: sections.length,
                separatorBuilder: (_, __) => const SizedBox(width: AzSpace.xs),
                itemBuilder: (context, i) {
                  final s = sections[i];
                  final on = controller.activeSectionId == s.id;
                  return _RailChip(
                    key: Key('eat-rail-${s.id}'),
                    section: s,
                    selected: on,
                    colors: colors,
                    onTap: () {
                      AzamanHaptics.selection();
                      controller.jumpTo(s.id);
                    },
                  );
                },
              ),
            ),
          ),
          if (onOpenMenuBook != null)
            Padding(
              padding: const EdgeInsets.only(right: AzSpace.sm),
              child: IconButton(
                key: const Key('eat-open-menu-book'),
                tooltip: 'Menu book',
                visualDensity: VisualDensity.compact,
                onPressed: () {
                  AzamanHaptics.nav();
                  onOpenMenuBook!();
                },
                icon: Icon(
                  HugeIconsStroke.book02,
                  size: 20,
                  color: colors.textPrimary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RailChip extends StatelessWidget {
  const _RailChip({
    super.key,
    required this.section,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final EatSection section;
  final bool selected;
  final AzamanColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = selected ? colors.background : colors.textPrimary;
    return Semantics(
      button: true,
      selected: selected,
      label: section.title,
      child: Material(
        color: selected ? colors.textPrimary : Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? colors.textPrimary : colors.divider,
          ),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AzSpace.md),
            child: Row(
              children: [
                Icon(section.icon, size: 15, color: ink),
                const SizedBox(width: 6),
                Text(
                  section.title,
                  style: AzText.label.copyWith(
                    color: ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (section.live && section.hasWindow) ...[
                  const SizedBox(width: 6),
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: colors.success,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Slivers ─────────────────────────────────────────────────────────────────

/// The page below the rail: the serving line, the order switch, the table
/// or saved basket when there is one, then every section.
List<Widget> eatMenuSlivers({
  required EatPageConfig config,
  required EatMenuController controller,
  required AzamanColors colors,
}) {
  controller.setSections([for (final s in config.data.sections) s.id]);
  return [
    SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AzSpace.lg,
          AzSpace.sm,
          AzSpace.lg,
          0,
        ),
        child: _TopBlock(config: config, colors: colors),
      ),
    ),
    for (final section in config.data.sections)
      SliverToBoxAdapter(
        child: EatSectionBlock(
          key: controller.keyFor(section.id),
          section: section,
          config: config,
          colors: colors,
        ),
      ),
  ];
}

class _TopBlock extends ConsumerWidget {
  const _TopBlock({required this.config, required this.colors});

  final EatPageConfig config;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final serving = config.serving;
    final saved = ref.watch(
      savedBasketsProvider.select((list) {
        for (final b in list) {
          if (b.businessProfileId == config.business.id) return b;
        }
        return null;
      }),
    );
    final cart = ref.watch(cartProvider);
    final showSaved =
        saved != null &&
        (cart.businessProfileId != config.business.id || cart.isEmpty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          key: const Key('eat-serving-line'),
          children: [
            Icon(
              HugeIconsStroke.clock01,
              size: 15,
              color: serving.headline == 'Closed'
                  ? colors.warning
                  : colors.success,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: serving.headline,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (serving.detail != null)
                      TextSpan(text: ' · ${serving.detail}'),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AzText.caption.copyWith(
                  color: colors.textSecondary,
                  fontSize: 12.5,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AzSpace.md),
        EatModeSwitch(
          mode: config.mode,
          colors: colors,
          onChanged: config.onMode,
        ),
        if (config.mode == RestaurantOrderMode.dineIn) ...[
          const SizedBox(height: AzSpace.sm),
          config.tab != null
              ? EatTableCard(
                  tab: config.tab!,
                  colors: colors,
                  onOpen: config.onOpenTab == null
                      ? null
                      : () => config.onOpenTab!(config.tab!),
                )
              : _ScanRow(
                  colors: colors,
                  canScan: config.canScanTable && config.onScanTable != null,
                  onScan: config.onScanTable,
                ),
        ],
        if (config.tab == null &&
            config.canBookTable &&
            config.onBookTable != null) ...[
          const SizedBox(height: AzSpace.sm),
          _Row(
            key: const Key('eat-book-row'),
            colors: colors,
            icon: HugeIconsStroke.calendarAdd01,
            title: 'Book a table',
            subtitle: 'Choose a time for your party, or join the waitlist',
            action: 'Book',
            onTap: config.onBookTable,
          ),
        ],
        if (showSaved) ...[
          const SizedBox(height: AzSpace.sm),
          _SavedBasketRow(basket: saved, colors: colors),
        ],
      ],
    );
  }
}

/// Delivery · Pickup · At a table — small, one line.
class EatModeSwitch extends StatelessWidget {
  const EatModeSwitch({
    super.key,
    required this.mode,
    required this.colors,
    required this.onChanged,
  });

  final RestaurantOrderMode mode;
  final AzamanColors colors;
  final ValueChanged<RestaurantOrderMode> onChanged;

  static const _order = [
    (RestaurantOrderMode.delivery, 'Delivery', HugeIconsStroke.scooter02),
    (RestaurantOrderMode.takeaway, 'Pickup', HugeIconsStroke.shoppingBag01),
    (RestaurantOrderMode.dineIn, 'At a table', HugeIconsStroke.restaurantTable),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('eat-mode-switch'),
      height: 36,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.textPrimary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(AzRadius.pill),
      ),
      child: Row(
        children: [
          for (final (m, label, icon) in _order)
            Expanded(
              child: Semantics(
                button: true,
                selected: m == mode,
                label: label,
                child: GestureDetector(
                  key: Key('eat-mode-${m.name}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (m == mode) return;
                    AzamanHaptics.selection();
                    onChanged(m);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      color: m == mode
                          ? colors.textPrimary.withValues(alpha: 0.12)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(AzRadius.pill),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          icon,
                          size: 14,
                          color: m == mode
                              ? colors.textPrimary
                              : colors.textSecondary,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AzText.caption.copyWith(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: m == mode
                                  ? colors.textPrimary
                                  : colors.textSecondary,
                            ),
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
}

/// The customer's table and running bill, in one row.
class EatTableCard extends StatelessWidget {
  const EatTableCard({
    super.key,
    required this.tab,
    required this.colors,
    this.onOpen,
  });

  final DineInTab tab;
  final AzamanColors colors;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final ready = tab.status.toUpperCase() == 'FINALIZED';
    final where = tab.tableLabel == null || tab.tableLabel!.isEmpty
        ? 'Your table'
        : 'Table ${tab.tableLabel}';
    final total = tab.isGhs
        ? AzMoney.ghs(tab.grandTotal)
        : '${AzMoney.amount(tab.grandTotal)} USDC';
    return _Row(
      key: const Key('eat-table-card'),
      colors: colors,
      icon: HugeIconsStroke.restaurantTable,
      title: where,
      subtitle: ready ? 'Bill ready · $total' : 'Bill so far · $total',
      action: ready ? 'Pay' : 'View bill',
      onTap: onOpen,
    );
  }
}

class _ScanRow extends StatelessWidget {
  const _ScanRow({required this.colors, required this.canScan, this.onScan});

  final AzamanColors colors;
  final bool canScan;
  final VoidCallback? onScan;

  @override
  Widget build(BuildContext context) {
    return _Row(
      key: const Key('eat-scan-row'),
      colors: colors,
      icon: HugeIconsStroke.qrCodeScan,
      title: canScan ? 'Sitting here?' : 'Eating in?',
      subtitle: canScan
          ? 'Scan the code on your table to order to it'
          : 'Staff open your table and your bill shows here',
      action: canScan ? 'Scan' : null,
      onTap: canScan ? onScan : null,
    );
  }
}

class _SavedBasketRow extends ConsumerWidget {
  const _SavedBasketRow({required this.basket, required this.colors});

  final SavedBasket basket;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = basket.cart;
    final ghs = cart.subtotalGhs;
    final count = cart.itemCount;
    final money = ghs == null ? null : AzMoney.ghsExact(ghs);
    return _Row(
      key: const Key('eat-saved-basket'),
      colors: colors,
      icon: HugeIconsStroke.shoppingBasket01,
      title: 'Your saved basket',
      subtitle: [
        '$count ${count == 1 ? 'item' : 'items'}',
        if (money != null) money,
      ].join(' · '),
      action: 'Bring back',
      onTap: () {
        if (restoreSavedBasket(ref, basket.businessProfileId)) {
          AzamanHaptics.confirm();
        }
      },
    );
  }
}

/// A one-line row with an icon, two lines of text and an action word.
class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.colors,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.action,
    this.onTap,
  });

  final AzamanColors colors;
  final IconData icon;
  final String title;
  final String subtitle;
  final String? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AzRadius.lg),
        side: BorderSide(color: colors.divider),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AzRadius.lg),
        onTap: onTap == null
            ? null
            : () {
                AzamanHaptics.nav();
                onTap!();
              },
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AzSpace.md,
            vertical: 10,
          ),
          child: Row(
            children: [
              Icon(icon, size: 20, color: colors.textPrimary),
              const SizedBox(width: AzSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AzText.label.copyWith(
                        color: colors.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.caption.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (action != null)
                Text(
                  action!,
                  style: AzText.label.copyWith(
                    color: colors.accent,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Section ────────────────────────────────────────────────────────────────

/// A section: its icon, name and serving time, then a row of dishes.
class EatSectionBlock extends StatelessWidget {
  const EatSectionBlock({
    super.key,
    required this.section,
    required this.config,
    required this.colors,
  });

  final EatSection section;
  final EatPageConfig config;
  final AzamanColors colors;

  static const double tileWidth = 156;
  static const double photoHeight = 124;
  // Photo 124, gap 8, two-line name, price.
  static const double rowHeight = 192;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AzSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: Key('eat-section-${section.id}'),
            onTap: () => showEatSection(context, section, config, colors),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AzSpace.lg,
                AzSpace.xs,
                AzSpace.md,
                AzSpace.sm,
              ),
              child: Row(
                children: [
                  Icon(section.icon, size: 20, color: colors.textPrimary),
                  const SizedBox(width: AzSpace.sm),
                  Text(
                    section.title,
                    style: AzText.title.copyWith(
                      color: colors.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(width: AzSpace.sm),
                  Expanded(
                    child: Text(
                      section.caption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.caption.copyWith(
                        color: section.live && section.hasWindow
                            ? colors.success
                            : colors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Icon(
                    HugeIconsStroke.arrowRight01,
                    size: 18,
                    color: colors.textSecondary,
                    semanticLabel: 'See all ${section.title}',
                  ),
                ],
              ),
            ),
          ),
          // The menu is a vertical list (a sideways rail per section hides
          // most of a long menu): text on the left, a 96dp square picture
          // on the right with the add button on its corner.
          for (var i = 0; i < section.items.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
                child: Divider(
                  height: 1,
                  thickness: 1,
                  color: colors.textPrimary.withValues(alpha: 0.08),
                ),
              ),
            EatDishListRow(
              item: section.items[i],
              section: section,
              config: config,
              colors: colors,
            ),
          ],
        ],
      ),
    );
  }
}

/// One dish in the section's vertical list: name, two lines of description,
/// price and badges on the left, a 96dp square picture on the right with the
/// round add button on its corner. Tap adds it; hold shows it.
class EatDishListRow extends ConsumerWidget {
  const EatDishListRow({
    super.key,
    required this.item,
    required this.section,
    required this.config,
    required this.colors,
  });

  final MenuItemView item;
  final EatSection section;
  final EatPageConfig config;
  final AzamanColors colors;

  static const double thumb = 96;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final product = item.product;
    final count = ref.watch(
      cartProvider.select(
        (cart) => config.ordering.countInBasket(cart, product.id),
      ),
    );
    final reason = section.unavailableReason(item);
    final price = StorePrice.of(product);
    final configurable = config.ordering.hasOptions(product);
    final description = product.description?.trim();
    return Semantics(
      button: reason == null,
      label:
          '${product.name}, ${price.label(from: configurable)}'
          '${reason == null ? '' : ', $reason'}'
          '${count > 0 ? ', $count in basket' : ''}',
      hint: reason == null ? 'Tap to add, hold for details' : null,
      child: GestureDetector(
        key: Key('eat-dish-${product.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: reason == null
            ? () => eatTap(config.ordering, context, product)
            : () => AzamanHaptics.warn(),
        onLongPress: () {
          AzamanHaptics.nav();
          showEatDish(context, item, section, config, colors);
        },
        child: Opacity(
          opacity: reason == null ? 1 : 0.5,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AzSpace.lg,
              AzSpace.md,
              AzSpace.lg,
              AzSpace.md,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: AzSpace.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          product.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AzText.title.copyWith(
                            color: colors.textPrimary,
                            fontSize: 16,
                            height: 1.25,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (description != null && description.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AzText.label.copyWith(
                              color: colors.textSecondary,
                              height: 1.35,
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        Text(
                          reason ?? price.label(from: configurable),
                          style: AzText.label.copyWith(
                            color: reason == null
                                ? colors.textPrimary
                                : colors.warning,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (product.tags.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              for (final tag in product.tags.take(2))
                                _TagChip(tag: tag, colors: colors),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                SizedBox(
                  width: thumb + 6,
                  height: thumb + 6,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      EatDishPhoto(
                        product: product,
                        icon: section.icon,
                        colors: colors,
                        width: thumb,
                        height: thumb,
                        radius: AzRadius.lg,
                        greyed: reason != null,
                      ),
                      if (reason == null)
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: _AddDot(count: count, colors: colors),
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

/// A small dish label ("spicy", "veg").
class _TagChip extends StatelessWidget {
  const _TagChip({required this.tag, required this.colors});

  final String tag;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    final label = tag.isEmpty ? tag : tag[0].toUpperCase() + tag.substring(1);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colors.textPrimary.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: AzText.caption.copyWith(
          color: colors.textSecondary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// A dish preview: photo, name, price. Tap adds it; hold shows it.
class EatDishTile extends ConsumerWidget {
  const EatDishTile({
    super.key,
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
    final product = item.product;
    final count = ref.watch(
      cartProvider.select(
        (cart) => config.ordering.countInBasket(cart, product.id),
      ),
    );
    final reason = section.unavailableReason(item);
    final price = StorePrice.of(product);
    final configurable = config.ordering.hasOptions(product);
    return Semantics(
      button: reason == null,
      label:
          '${product.name}, ${price.label(from: configurable)}'
          '${reason == null ? '' : ', $reason'}'
          '${count > 0 ? ', $count in basket' : ''}',
      hint: reason == null ? 'Tap to add, hold for details' : null,
      child: GestureDetector(
        key: Key('eat-dish-${product.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: reason == null
            ? () => eatTap(config.ordering, context, product)
            : () => AzamanHaptics.warn(),
        onLongPress: () {
          AzamanHaptics.nav();
          showEatDish(context, item, section, config, colors);
        },
        child: SizedBox(
          width: EatSectionBlock.tileWidth,
          child: Opacity(
            opacity: reason == null ? 1 : 0.5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Stack(
                  children: [
                    EatDishPhoto(
                      product: product,
                      icon: section.icon,
                      colors: colors,
                      width: EatSectionBlock.tileWidth,
                      height: EatSectionBlock.photoHeight,
                      unavailableLabel: reason == null
                          ? null
                          : (section.tileTag(item) ?? reason),
                    ),
                    // The add button sits on the photo's corner, as on the
                    // leading delivery apps: one clear thing to tap. It
                    // shows the count once the dish is in the basket.
                    if (reason == null)
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: _AddDot(count: count, colors: colors),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AzText.label.copyWith(
                    color: colors.textPrimary,
                    fontSize: 13,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  price.label(from: configurable),
                  maxLines: 1,
                  style: AzText.caption.copyWith(
                    color: colors.textSecondary,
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

/// The round add button on a dish photo; a count once it is in the basket.
class _AddDot extends StatelessWidget {
  const _AddDot({required this.count, required this.colors});

  final int count;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    final inBasket = count > 0;
    return Container(
      key: const Key('eat-dish-add'),
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        // Always the strong ink, so it reads on a dark or a light page.
        color: colors.textPrimary,
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: inBasket
          ? Text(
              '$count',
              style: AzText.label.copyWith(
                color: colors.background,
                fontWeight: FontWeight.w900,
              ),
            )
          : Icon(HugeIconsStroke.plusSign, size: 20, color: colors.background),
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count, required this.colors});

  final int count;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 24),
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(
        color: colors.textPrimary,
        borderRadius: BorderRadius.circular(AzRadius.pill),
      ),
      alignment: Alignment.center,
      child: Text(
        '$count',
        style: AzText.caption.copyWith(
          color: colors.background,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

/// A section's full list: every dish as a compact row. Tap adds.
void showEatSection(
  BuildContext context,
  EatSection section,
  EatPageConfig config,
  AzamanColors colors,
) {
  AzamanHaptics.nav();
  AzamanSheet.showPanel<void>(
    context,
    builder: (sheetContext, scrollController) => ListView(
      key: Key('eat-section-sheet-${section.id}'),
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(
        AzSpace.lg,
        AzSpace.sm,
        AzSpace.lg,
        AzSpace.huge,
      ),
      children: [
        Row(
          children: [
            Icon(section.icon, size: 22, color: colors.textPrimary),
            const SizedBox(width: AzSpace.sm),
            Text(
              section.title,
              style: AzText.titleL.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          section.caption,
          style: AzText.caption.copyWith(
            color: section.live && section.hasWindow
                ? colors.success
                : colors.textSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: AzSpace.sm),
        for (final item in section.items)
          _DishRow(
            item: item,
            section: section,
            config: config,
            colors: colors,
          ),
      ],
    ),
  );
}

class _DishRow extends ConsumerWidget {
  const _DishRow({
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
    final product = item.product;
    final count = ref.watch(
      cartProvider.select(
        (cart) => config.ordering.countInBasket(cart, product.id),
      ),
    );
    final reason = section.unavailableReason(item);
    final configurable = config.ordering.hasOptions(product);
    final description = product.description?.trim();
    return InkWell(
      key: Key('eat-row-${product.id}'),
      onTap: reason == null
          ? () => eatTap(config.ordering, context, product)
          : () => AzamanHaptics.warn(),
      onLongPress: () => showEatDish(context, item, section, config, colors),
      child: Opacity(
        opacity: reason == null ? 1 : 0.5,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              EatDishPhoto(
                product: product,
                icon: section.icon,
                colors: colors,
                width: 56,
                height: 56,
                radius: AzRadius.md,
                // The reason is printed beside it; here the picture only
                // goes grey.
                greyed: reason != null,
              ),
              const SizedBox(width: AzSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.label.copyWith(
                        color: colors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (description != null && description.isNotEmpty)
                      Text(
                        description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AzText.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    Text(
                      reason ??
                          StorePrice.of(product).label(from: configurable),
                      style: AzText.caption.copyWith(
                        color: reason == null
                            ? colors.textPrimary
                            : colors.warning,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AzSpace.sm),
              if (reason == null)
                count > 0
                    ? _CountBadge(count: count, colors: colors)
                    : Icon(
                        HugeIconsStroke.addCircle,
                        size: 24,
                        color: colors.textPrimary,
                      ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A dish, close up: photo, what's in it, its choices, how many, and Add.
void showEatDish(
  BuildContext context,
  MenuItemView item,
  EatSection section,
  EatPageConfig config,
  AzamanColors colors,
) {
  config.ordering.chooseOptions(
    context,
    item.product,
    icon: section.icon,
    unavailableReason: section.unavailableReason(item),
    unavailableTag: section.tileTag(item),
  );
}
