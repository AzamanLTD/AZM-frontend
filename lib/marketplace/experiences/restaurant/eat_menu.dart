// =============================================================================
// EAT MENU — a restaurant's store page below the cover.
//
// The whole menu is visible with a little scrolling: each section is one row
// of dish previews (photo, name, price) under its icon and serving time.
// One tap adds a dish; holding it shows the dish. "Serve yourself" (and a
// tap on a section's name) opens the serving table, where dishes turn past
// on plates and are put together with their choices. The section rail pins
// under the store's bar and follows the page. How the order leaves (delivery,
// pickup, at a table) is one small switch above the menu. A basket kept for
// later comes back from here.
//
// Facts come from what the restaurant set in its portal. A dish that is
// sold out or outside its serving time stays on the page, dimmed, and says
// so; nothing unknown is shown as 0.
// =============================================================================

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:azaman/theme/az_control_motion.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/experiences/restaurant/eat_dish_photo.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_menu_controller.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_ordering.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_section_icons.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_serve_yourself.dart';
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
import 'package:azaman/widgets/az_fit_text.dart';
import 'package:azaman/widgets/az_category_pill.dart';
import 'package:azaman/widgets/inbox/inbox_action_pills.dart';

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
    this.pickup = true,
    this.delivery = true,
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
  final bool pickup;
  final bool delivery;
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

  static const double height = 64;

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
          Expanded(child: _CategoryStrip(rail: this)),
          if (onOpenMenuBook != null)
            Padding(
              padding: const EdgeInsets.only(right: AzSpace.sm),
              child: IconButton(
                key: const Key('eat-open-menu-book'),
                tooltip: 'Menu book',
                onPressed: onOpenMenuBook,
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

/// Keep the active category in sight without scrolling the enclosing page.
/// Only the small category labels are laid out here, never the dish lists.
class _CategoryStrip extends ConsumerStatefulWidget {
  const _CategoryStrip({required this.rail});
  final EatSectionRail rail;
  @override
  ConsumerState<_CategoryStrip> createState() => _CategoryStripState();
}

class _CategoryStripState extends ConsumerState<_CategoryStrip> {
  final _horizontal = ScrollController(keepScrollOffset: false);
  final _labels = <String, GlobalKey>{};
  String? _shown;

  @override
  void dispose() {
    _horizontal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rail = widget.rail;
    final controller = rail.controller;
    final ids = {for (final section in rail.sections) section.id};
    _labels.removeWhere((id, _) => !ids.contains(id));
    final motion = AzControlMotion.of(context, ref);
    return SingleChildScrollView(
      controller: _horizontal,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final current = controller.activeSectionId;
          if (current != _shown) {
            _shown = current;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || current != _shown || !_horizontal.hasClients) {
                return;
              }
              final box = _labels[current]?.currentContext?.findRenderObject();
              final pos = _horizontal.position;
              if (box == null ||
                  !box.attached ||
                  pos.isScrollingNotifier.value &&
                      pos.userScrollDirection != ScrollDirection.idle) {
                return;
              }
              pos.ensureVisible(
                box,
                alignment: .5,
                duration: motion.selection,
                curve: motion.curve,
              );
            });
          }
          return Row(
            children: [
              for (final section in rail.sections) ...[
                if (section != rail.sections.first)
                  const SizedBox(width: AzSpace.xs),
                KeyedSubtree(
                  key: _labels.putIfAbsent(section.id, () => GlobalKey()),
                  child: EatSectionPill(
                    key: Key('eat-rail-${section.id}'),
                    section: section,
                    selected: current == section.id,
                    colors: rail.colors,
                    onTap: () {
                      AzamanHaptics.selection();
                      controller.jumpTo(section.id, animate: motion.moving);
                    },
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class EatSectionPill extends StatelessWidget {
  const EatSectionPill({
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
    final color = switch (section.icon) {
      HugeIconsStroke.fire02 => InboxAction.susu.color,
      HugeIconsStroke.coffee02 => InboxAction.scan.color,
      HugeIconsStroke.bbqGrill => InboxAction.request.color,
      HugeIconsStroke.riceBowl01 => InboxAction.send.color,
      _ => InboxAction.ticket.color,
    };
    return AzCategoryPill(
      label: section.title,
      semantics: '${section.title}, ${section.caption}',
      selected: selected,
      icon: section.icon,
      discKey: ValueKey('eat-category-disc-${section.id}'),
      discColor: color,
      ink: colors.textPrimary,
      paper: colors.card,
      solid: colors.textPrimary,
      onSolid: colors.background,
      onTap: onTap,
      trailing: section.live && section.hasWindow
          ? Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: colors.success,
                shape: BoxShape.circle,
              ),
            )
          : null,
    );
  }
}

// ── Slivers ─────────────────────────────────────────────────────────────────

/// The page below the rail: the serving line, the order switch, the table
/// or saved basket when there is one, then every section.
List<Widget> eatMenuSlivers({
  Widget? presentation,
  Widget Function(Widget ordering)? componentBuilder,
  required EatPageConfig config,
  required EatMenuController controller,
  required AzamanColors colors,
}) {
  controller.setSections([for (final s in config.data.sections) s.id]);
  final ordering = Padding(
    padding: const EdgeInsets.fromLTRB(AzSpace.lg, AzSpace.sm, AzSpace.lg, 0),
    child: _TopBlock(
      config: config,
      colors: colors,
      showEntry: presentation == null && componentBuilder == null,
    ),
  );
  if (componentBuilder != null) {
    return [SliverToBoxAdapter(child: componentBuilder(ordering))];
  }
  return [
    SliverToBoxAdapter(child: ordering),
    if (presentation != null)
      SliverToBoxAdapter(child: presentation)
    else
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
  const _TopBlock({
    required this.config,
    required this.colors,
    required this.showEntry,
  });
  final bool showEntry;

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
          pickup: config.pickup,
          delivery: config.delivery,
        ),
        if (showEntry && !config.data.isEmpty) ...[
          const SizedBox(height: AzSpace.md),
          EatServeEntry(config: config, colors: colors),
        ],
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
class EatModeSwitch extends ConsumerWidget {
  const EatModeSwitch({
    super.key,
    required this.mode,
    required this.colors,
    required this.onChanged,
    this.pickup = true,
    this.delivery = true,
  });

  final bool pickup;
  final bool delivery;
  final RestaurantOrderMode mode;
  final AzamanColors colors;
  final ValueChanged<RestaurantOrderMode> onChanged;

  static const _order = [
    (RestaurantOrderMode.delivery, 'Delivery', HugeIconsStroke.scooter02),
    (RestaurantOrderMode.takeaway, 'Pickup', HugeIconsStroke.shoppingBag01),
    (RestaurantOrderMode.dineIn, 'At a table', HugeIconsStroke.restaurantTable),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final motion = AzControlMotion.of(context, ref);
    final options = _order.where(
      (item) => switch (item.$1) {
        RestaurantOrderMode.delivery => delivery,
        RestaurantOrderMode.takeaway => pickup,
        RestaurantOrderMode.dineIn => true,
      },
    );
    return Container(
      key: const Key('eat-mode-switch'),
      height: 48,
      decoration: BoxDecoration(
        color: colors.textPrimary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(AzRadius.pill),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (m, label, icon) in options)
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
                    margin: const EdgeInsets.all(3),
                    duration: motion.selection,
                    curve: motion.curve,
                    decoration: BoxDecoration(
                      color: m == mode
                          ? colors.textPrimary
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
                              ? colors.background
                              : colors.textSecondary,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: AzFitText(
                            label,
                            largeLines: 1,
                            style: AzText.caption.copyWith(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: m == mode
                                  ? colors.background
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
        : kReleaseMode
        ? '\u2014'
        : '${AzMoney.amount(tab.grandTotal)} USDC';
    return _Row(
      key: const Key('eat-table-card'),
      colors: colors,
      icon: HugeIconsStroke.restaurantTable,
      title: where,
      subtitle: ready ? 'Bill ready · $total' : 'Bill so far · $total',
      // The bill is paid to the restaurant, so this opens it and no more.
      action: 'View bill',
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
            onTap: () =>
                openEatServeYourself(context, config, sectionId: section.id),
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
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
                    semanticLabel: 'Serve yourself from ${section.title}',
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
    final reason =
        section.unavailableReason(item) ?? config.ordering.serviceIssue;
    final price = cataloguePriceLabel(product);
    final description = product.description?.trim();
    return Semantics(
      button: reason == null,
      label:
          '${product.name}, $price'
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
                          reason ?? price,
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
    final reason =
        section.unavailableReason(item) ?? config.ordering.serviceIssue;
    final price = cataloguePriceLabel(product);
    return Semantics(
      button: reason == null,
      label:
          '${product.name}, $price'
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
                  price,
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

/// A dish, close up: photo, what's in it, its choices, how many, and Add.
void showEatDish(
  BuildContext context,
  MenuItemView item,
  EatSection section,
  EatPageConfig config,
  AzamanColors colors, {
  String? detailStyle,
  bool showCalories = false,
}) {
  config.ordering.chooseOptions(
    context,
    item.product,
    icon: section.icon,
    detailStyle: detailStyle,
    showCalories: showCalories,
    unavailableReason: section.unavailableReason(item),
    unavailableTag: section.tileTag(item),
  );
}
