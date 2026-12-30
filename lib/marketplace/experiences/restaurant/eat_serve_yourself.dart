// =============================================================================
// SERVE YOURSELF — the restaurant's own dishes on a turning serving table.
//
// The customer stands at a round table. Each part of the menu is a table;
// its dishes sit on plates around the rim. Turning the table brings the next
// plate to the front, and the plate in front is the one being put together:
// its size and its add-ons are chosen right there, the price follows, and it
// goes on the tray. The tray at the foot of the screen is the real basket.
//
// Everything shown is the restaurant's: sections, dishes, photos, serving
// times, sizes, option groups and cedi prices, as the server sent them. A
// dish that is sold out or not being served stays on the table in greys and
// says why. A dish whose choices have not loaded cannot be added until they
// have. Adding goes through [EatOrdering], the same as every other Eat page.
//
// No payment happens here. The tray leads to the order review, and the
// restaurant is paid outside Azaman after it accepts.
//
// Tiers: Full turns the rim and the plates and carries the plate to the
// tray; Lite slides the plates without turning them; Still and reduced
// motion show the selected plate immediately. Previous and Next
// buttons work on every tier, so no gesture is needed.
// =============================================================================

import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:azaman/widgets/marketplace/eat_order_bag.dart';
import 'package:azaman/marketplace/share/marketplace_share.dart';
import 'package:azaman/marketplace/share/marketplace_share_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/experiences/restaurant/eat_dish_photo.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_item_sheet.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_menu.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_ordering.dart';
import 'package:azaman/marketplace/experiences/restaurant/restaurant_experience.dart';
import 'package:azaman/marketplace/experiences/restaurant/restaurant_order_mode.dart';
import 'package:azaman/marketplace/menu/menu_document.dart';
import 'package:azaman/marketplace/shop/confirmed_fulfilment.dart';
import 'package:azaman/marketplace/store_price.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/marketplace/restaurant_native_menu_journey.dart'
    show restaurantSelectionsFor;
import 'package:azaman/widgets/az_fit_text.dart';

/// Stands for the dish's size among its option groups.
const String eatSizeGroupId = '__size';

/// What the customer has chosen for one dish so far. Kept per dish, so
/// turning the table away and back loses nothing.
class EatPlateChoice {
  String? size;
  final Map<String, Set<String>> options = {};
  int quantity = 1;

  /// The first thing the restaurant requires that is still open: a group's
  /// id, [eatSizeGroupId], or null when the dish can go on the tray.
  String? missing(RestaurantDish? dish) {
    if (dish == null) return null;
    if (dish.variants.isNotEmpty && (size == null || size!.isEmpty)) {
      return eatSizeGroupId;
    }
    for (final g in dish.optionGroups) {
      if (g.required && (options[g.id]?.isEmpty ?? true)) return g.id;
    }
    return null;
  }

  /// Picks or drops an option by the group's own rules. False when the rules
  /// refuse it: the limit is reached, or it would empty a required choice.
  bool toggle(RestaurantOptionGroup group, String optionId) {
    final chosen = options.putIfAbsent(group.id, () => <String>{});
    final single = group.maxSelection <= 1;
    if (chosen.contains(optionId)) {
      if (group.required && single) return false;
      chosen.remove(optionId);
      return true;
    }
    if (single) {
      chosen
        ..clear()
        ..add(optionId);
      return true;
    }
    if (chosen.length >= group.maxSelection) return false;
    chosen.add(optionId);
    return true;
  }
}

/// The plate a section opens on: the first that can be ordered now, else the
/// first.
int eatFirstPlate(EatSection section) {
  final i = section.items.indexWhere((item) => item.availableNow);
  return i < 0 ? 0 : i;
}

/// The dishes that can be ordered now (served, not sold out, with a cedi
/// price), once each, in menu order.
List<(MenuItemView, EatSection)> eatDishesNow(EatMenuData data) {
  final seen = <String>{};
  return [
    for (final section in data.sections)
      for (final item in section.items)
        if (item.availableNow &&
            StorePrice.of(item.product).ghs != null &&
            seen.add(item.id))
          (item, section),
  ];
}

/// Opens the serving table, at [sectionId] when given.
void openEatServeYourself(
  BuildContext context,
  EatPageConfig config, {
  String? sectionId,
}) {
  if (config.data.isEmpty) return;
  AzamanHaptics.nav();
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => EatServeYourself(config: config, sectionId: sectionId),
    ),
  );
}

// ── The way in, on the store page ───────────────────────────────────────────

/// The card on the store page: three of the restaurant's own dishes on the
/// table, and how many can be ordered now.
class EatServeEntry extends StatelessWidget {
  const EatServeEntry({super.key, required this.config, required this.colors});

  final EatPageConfig config;
  final AzamanColors colors;

  static const double _art = 128;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final now = eatDishesNow(config.data);
    final line = switch (now.length) {
      0 => 'Nothing to order right now. Look around for later.',
      1 => '1 dish you can order now',
      final n => '$n dishes you can order now',
    };
    final shown = now.isNotEmpty
        ? now.take(3).toList(growable: false)
        : [
            for (final item in config.data.sections.first.items.take(3))
              (item, config.data.sections.first),
          ];
    return Semantics(
      button: true,
      label: 'Serve yourself. $line',
      excludeSemantics: true,
      onTap: () => openEatServeYourself(context, config),
      child: Material(
        color: c.textPrimary.withValues(alpha: 0.06),
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(AzRadius.xxl * 1.6),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const Key('eat-serve-yourself'),
          onTap: () => openEatServeYourself(context, config),
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AzSpace.lg,
                    AzSpace.md,
                    AzSpace.sm,
                    AzSpace.md,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AzFitText(
                        'Serve yourself',
                        style: AzText.titleL.copyWith(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: AzSpace.xs),
                      Text(
                        line,
                        style: AzText.bodyS.copyWith(
                          color: c.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(
                width: _art * 1.2,
                height: _art,
                child: Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: EatTablePainter(
                          ink: c.textPrimary,
                          ground: c.background,
                        ),
                      ),
                    ),
                    if (shown.length > 1)
                      Positioned(left: 8, top: 12, child: _plate(shown[1], 48)),
                    if (shown.length > 2)
                      Positioned(
                        right: 8,
                        top: 12,
                        child: _plate(shown[2], 48),
                      ),
                    if (shown.isNotEmpty)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 14,
                        child: Center(child: _plate(shown[0], 78)),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _plate((MenuItemView, EatSection) dish, double size) => EatPlate(
    product: dish.$1.product,
    icon: dish.$2.icon,
    colors: colors,
    diameter: size,
    greyed: !dish.$1.availableNow,
  );
}

// ── The page ────────────────────────────────────────────────────────────────

class EatServeYourself extends ConsumerStatefulWidget {
  const EatServeYourself({
    super.key,
    required this.config,
    this.sectionId,
    this.initialProductId,
  });
  final String? initialProductId;

  final EatPageConfig config;
  final String? sectionId;

  @override
  ConsumerState<EatServeYourself> createState() => _EatServeYourselfState();
}

class _EatServeYourselfState extends ConsumerState<EatServeYourself>
    with SingleTickerProviderStateMixin {
  EatPageConfig get _config => widget.config;
  List<EatSection> get _sections => _config.data.sections;

  late int _section = _startSection();
  late int _plate = _startPlate();

  int _startPlate() {
    final section = _sections[_section];
    final index = section.items.indexWhere(
      (i) => i.product.id == widget.initialProductId,
    );
    return index < 0 ? eatFirstPlate(section) : index;
  }

  final _choices = <String, EatPlateChoice>{};
  final _groupKeys = <String, GlobalKey>{};
  final _chipKeys = <String, GlobalKey>{};
  final _tableKeys = <String, GlobalKey<_ServingTableState>>{};
  final _scroll = ScrollController();

  /// The customer pressed the button with a required choice still open.
  bool _nudged = false;
  bool _busy = false;

  // The plate on its way to the tray (Full only).
  final _bodyKey = GlobalKey();
  final _stageKey = GlobalKey();
  final _trayKey = GlobalKey();
  late final AnimationController _flight = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );
  ({BusinessProduct product, IconData icon, Offset from, Offset to})? _flying;

  int _startSection() {
    final asked = _sections.indexWhere((s) => s.id == widget.sectionId);
    if (asked >= 0) return asked;
    final open = _sections.indexWhere(
      (s) => s.items.any((item) => item.availableNow),
    );
    return open < 0 ? 0 : open;
  }

  @override
  void initState() {
    super.initState();
    if (_section > 0) _revealChip();
  }

  @override
  void dispose() {
    _flight.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ── Moving around ─────────────────────────────────────────────────────────

  void _openSection(int index) {
    if (index == _section) return;
    AzamanHaptics.selection();
    setState(() {
      _section = index;
      _plate = eatFirstPlate(_sections[index]);
      _nudged = false;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _revealChip();
  }

  void _revealChip() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final chip = _chipKeys[_sections[_section].id]?.currentContext;
      if (chip == null) return;
      Scrollable.ensureVisible(
        chip,
        alignment: 0.5,
        duration: azReducedMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 240),
      );
    });
  }

  void _focusPlate(int index) {
    if (index == _plate) return;
    setState(() {
      _plate = index;
      _nudged = false;
    });
  }

  void _showMissing(String groupKey) {
    AzamanHaptics.warn();
    setState(() => _nudged = true);
    final group = _groupKeys[groupKey]?.currentContext;
    if (group == null) return;
    Scrollable.ensureVisible(
      group,
      alignment: 0.1,
      duration: azReducedMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _pickPlate(AzamanColors c) async {
    final section = _sections[_section];
    final current = _plate;
    AzamanHaptics.nav();
    final picked = await AzamanSheet.showPanel<int>(
      context,
      builder: (sheetContext, controller) => ListView.builder(
        key: const Key('serve-all-dishes'),
        controller: controller,
        padding: const EdgeInsets.fromLTRB(
          AzSpace.lg,
          AzSpace.sm,
          AzSpace.lg,
          AzSpace.huge,
        ),
        itemCount: section.items.length + 1,
        itemBuilder: (_, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: AzSpace.sm),
              child: Text(
                section.title,
                style: AzText.titleL.copyWith(
                  color: c.textPrimary,
                  fontWeight: FontWeight.w900,
                ),
              ),
            );
          }
          final item = section.items[i - 1];
          final reason = section.unavailableReason(item);
          return Semantics(
            selected: i - 1 == current,
            child: InkWell(
              key: Key('serve-pick-${item.id}'),
              onTap: () => Navigator.of(sheetContext).pop(i - 1),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AzSpace.sm),
                child: Row(
                  children: [
                    EatPlate(
                      product: item.product,
                      icon: section.icon,
                      colors: c,
                      diameter: 48,
                      greyed: reason != null,
                    ),
                    const SizedBox(width: AzSpace.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.product.name,
                            style: AzText.bodyL.copyWith(
                              color: c.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            reason ??
                                StorePrice.of(item.product).ghs ??
                                StorePrice.unavailable,
                            style: AzText.bodyS.copyWith(
                              color: c.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (i - 1 == current)
                      Icon(
                        HugeIconsStroke.tick02,
                        size: 20,
                        color: c.textPrimary,
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (picked == null || !mounted) return;
    _tableKeys[section.id]?.currentState?.goTo(picked);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  // ── Ordering ──────────────────────────────────────────────────────────────

  Future<void> _put(
    EatOrdering ordering,
    BusinessProduct product,
    IconData icon,
    Map<String, String> selections,
    EatPlateChoice choice,
    AzTier tier,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    int held() => ordering.countInBasket(ref.read(cartProvider), product.id);
    final before = held();
    try {
      await ordering.add(context, product, selections, choice.quantity);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    // At a table EatOrdering says what the kitchen answered.
    if (!mounted || ordering.atTable || held() <= before) return;
    setState(() => choice.quantity = 1);
    if (tier == AzTier.full) _fly(product, icon);
  }

  Offset? _centreOf(GlobalKey key) {
    final body = _bodyKey.currentContext?.findRenderObject();
    final box = key.currentContext?.findRenderObject();
    if (body is! RenderBox || box is! RenderBox || !box.hasSize) return null;
    return box.localToGlobal(box.size.center(Offset.zero), ancestor: body);
  }

  void _fly(BusinessProduct product, IconData icon) {
    final from = _centreOf(_stageKey);
    final to = _centreOf(_trayKey);
    if (from == null || to == null) return;
    setState(
      () => _flying = (product: product, icon: icon, from: from, to: to),
    );
    _flight.forward(from: 0).whenComplete(() {
      if (mounted) setState(() => _flying = null);
    });
  }

  Future<void> _openTray(AzamanColors c) async {
    AzamanHaptics.nav();
    final review = await AzamanSheet.showPanel<bool>(
      context,
      builder: (_, controller) =>
          _TraySheet(config: _config, colors: c, controller: controller),
    );
    if (review != true || !mounted) return;
    final router = GoRouter.maybeOf(context);
    Navigator.of(context).pop();
    router?.push(AzRoutes.cart);
  }

  void _openBill(DineInTab tab) {
    AzamanHaptics.nav();
    Navigator.of(context).pop();
    _config.onOpenTab?.call(tab);
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final upper = homePanelColors(theme);
    final lower = homeLowerColors(theme);
    final lowerFill = homeLowerFill(theme.colors.isDark, theme.cardVariant);
    final tier = azTierOf(context, ref);
    final business = _config.business;
    if (_config.ordering.checkServices) {
      ref.watch(eatOptionsFor(business));
    }

    // Read live: this page may open before the dishes' choices have loaded.
    final products = ref.watch(storefrontProductsProvider(business.id));
    final raw = products.valueOrNull;
    var tab = _config.tab;
    if (_config.mode == RestaurantOrderMode.dineIn) {
      final tabs = ref.watch(myDineInTabsProvider).valueOrNull;
      if (tabs != null) tab = eatTabAt(business, tabs);
    }
    final ordering = EatOrdering(
      ref: ref,
      business: business,
      dishes: raw == null ? _config.ordering.dishes : eatDishesFrom(raw),
      mode: _config.mode,
      checkServices: _config.ordering.checkServices,
      colors: lower,
      tab: tab,
    );

    final section = _sections[_section];
    final item = section.items[_plate];
    final flying = _flying;
    final stageHeight = (MediaQuery.sizeOf(context).height * 0.30).clamp(
      190.0,
      300.0,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: upper.isDark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: Scaffold(
        key: const Key('eat-serve-page'),
        backgroundColor: lowerFill,
        body: Stack(
          key: _bodyKey,
          fit: StackFit.expand,
          children: [
            ToneTide.backdrop(upper: upper.background, lower: lowerFill),
            Column(
              children: [
                _header(upper, tab, ordering.serviceIssue),
                Expanded(
                  child: SingleChildScrollView(
                    key: const Key('serve-scroll'),
                    controller: _scroll,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          key: _stageKey,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            color: upper.background,
                            borderRadius: const BorderRadius.vertical(
                              bottom: Radius.circular(AzRadius.xxl),
                            ),
                          ),
                          child: Stack(
                            fit: StackFit.passthrough,
                            children: [
                              Positioned.fill(
                                child: ToneTide(
                                  upper: upper.background,
                                  lower: lowerFill,
                                  fromBottom: 0,
                                  anchor: true,
                                ),
                              ),
                              _ServingTable(
                                key: _tableKeys.putIfAbsent(
                                  section.id,
                                  GlobalKey<_ServingTableState>.new,
                                ),
                                section: section,
                                initial: _plate,
                                tier: tier,
                                colors: upper,
                                height: stageHeight,
                                onFocus: _focusPlate,
                              ),
                            ],
                          ),
                        ),
                        _narrow(_details(section, item, ordering, lower)),
                      ],
                    ),
                  ),
                ),
                _narrow(
                  _footer(section, item, ordering, products, lower, tier),
                ),
              ],
            ),
            if (flying != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: ExcludeSemantics(
                    child: AnimatedBuilder(
                      key: const Key('serve-flying-plate'),
                      animation: _flight,
                      child: EatPlate(
                        product: flying.product,
                        icon: flying.icon,
                        colors: upper,
                        diameter: 120,
                      ),
                      builder: (_, child) {
                        final t = Curves.easeInOutCubic.transform(
                          _flight.value,
                        );
                        final at = Offset.lerp(flying.from, flying.to, t)!;
                        final lift = math.sin(t * math.pi) * 48;
                        return Stack(
                          children: [
                            Positioned(
                              left: at.dx - 60,
                              top: at.dy - 60 - lift,
                              child: Transform.scale(
                                scale: 1 - 0.7 * t,
                                child: child,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Keeps lines and buttons a comfortable width on a tablet.
  Widget _narrow(Widget child) => Center(
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: child,
    ),
  );

  Widget _header(AzamanColors c, DineInTab? tab, String? serviceIssue) {
    final how =
        serviceIssue ??
        switch (_config.mode) {
          RestaurantOrderMode.delivery => 'Delivery',
          RestaurantOrderMode.takeaway => 'Pickup',
          RestaurantOrderMode.dineIn => _tableName(tab) ?? 'At a table',
        };
    return ColoredBox(
      color: c.background,
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SizedBox.square(
                  dimension: 56,
                  child: IconButton(
                    key: const Key('serve-close'),
                    tooltip: 'Back to the restaurant',
                    icon: Icon(HugeIconsStroke.cancel01, color: c.textPrimary),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _config.business.businessName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AzText.title.copyWith(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'Serve yourself · $how',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AzText.bodyS.copyWith(
                          color: c.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AzSpace.lg),
              ],
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
              child: Row(
                children: [
                  for (var i = 0; i < _sections.length; i++)
                    Padding(
                      key: _chipKeys.putIfAbsent(
                        _sections[i].id,
                        GlobalKey.new,
                      ),
                      padding: const EdgeInsets.only(right: AzSpace.sm),
                      child: _SectionChip(
                        key: Key('serve-section-${_sections[i].id}'),
                        section: _sections[i],
                        selected: i == _section,
                        colors: c,
                        onTap: () => _openSection(i),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _details(
    EatSection section,
    MenuItemView item,
    EatOrdering ordering,
    AzamanColors c,
  ) {
    final product = item.product;
    final share = MarketplaceShare.product(_config.business, product);
    final dish = ordering.dishes[product.id];
    final choice = _choices.putIfAbsent(product.id, EatPlateChoice.new);
    final reason = section.unavailableReason(item);
    final quote = _quoteOf(product, dish, choice);
    final unit = AzMoney.ghsExact(quote.unitGhs);
    final open = choice.missing(dish) != null;
    final description = product.description?.trim();
    final facts = [
      if (product.preparationMins != null)
        'About ${product.preparationMins} min',
      ...product.tags.where((t) => t.trim().isNotEmpty),
    ];
    final many = section.items.length > 1;
    final next = _section + 1 < _sections.length
        ? _sections[_section + 1]
        : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AzSpace.lg,
        AzSpace.sm,
        AzSpace.lg,
        AzSpace.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  section.caption,
                  style: AzText.bodyS.copyWith(
                    color: c.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (many)
                Flexible(
                  child: TextButton(
                    key: const Key('serve-see-all'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      foregroundColor: c.textPrimary,
                    ),
                    onPressed: () => _pickPlate(c),
                    child: Text(
                      '${_plate + 1} of ${section.items.length} · See all',
                      style: AzText.bodyS.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                )
              else
                const SizedBox(height: 48),
              if (share != null)
                IconButton(
                  tooltip: 'Share dish',
                  constraints: const BoxConstraints.tightFor(
                    width: 48,
                    height: 48,
                  ),
                  icon: Icon(HugeIconsStroke.share01, color: c.textPrimary),
                  onPressed: () => showMarketplaceShareSheet(context, share),
                ),
            ],
          ),
          Semantics(
            liveRegion: true,
            header: true,
            child: Text(
              product.name,
              key: const Key('serve-dish-name'),
              style: AzText.titleXl.copyWith(
                color: c.textPrimary,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(height: AzSpace.xs),
          Text(
            reason ??
                (unit == null
                    ? StorePrice.unavailable
                    : open
                    ? 'From $unit'
                    : unit),
            key: const Key('serve-dish-price'),
            style: AzText.bodyL.copyWith(
              color: c.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (description != null && description.isNotEmpty) ...[
            const SizedBox(height: AzSpace.sm),
            Text(
              description,
              style: AzText.bodyL.copyWith(color: c.textSecondary),
            ),
          ],
          if (facts.isNotEmpty) ...[
            const SizedBox(height: AzSpace.sm),
            Text(
              facts.join(' · '),
              style: AzText.bodyS.copyWith(
                color: c.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (reason == null && dish != null) ...[
            if (dish.variants.isNotEmpty)
              _group(
                product.id,
                eatSizeGroupId,
                title: 'Size',
                note: 'Choose one',
                pending: choice.size == null,
                colors: c,
                chips: [
                  for (final v in dish.variants)
                    _ChoiceChip(
                      key: Key('serve-size-${v.id}'),
                      label: v.name,
                      delta: _delta(v.priceDeltaGhsPesewas, v.priceDelta),
                      selected: choice.size == v.name,
                      single: true,
                      colors: c,
                      onTap: () {
                        AzamanHaptics.selection();
                        setState(() => choice.size = v.name);
                      },
                    ),
                ],
              ),
            for (final g in dish.optionGroups)
              _group(
                product.id,
                g.id,
                title: g.name,
                note: _groupNote(g),
                pending: g.required && (choice.options[g.id]?.isEmpty ?? true),
                colors: c,
                chips: [
                  for (final o in g.options)
                    _ChoiceChip(
                      key: Key('serve-option-${g.id}-${o.id}'),
                      label: o.name,
                      delta: _delta(o.priceDeltaGhsPesewas, o.priceDelta),
                      selected: choice.options[g.id]?.contains(o.id) ?? false,
                      single: g.maxSelection <= 1,
                      colors: c,
                      onTap: () {
                        if (choice.toggle(g, o.id)) {
                          AzamanHaptics.selection();
                          setState(() {});
                        } else {
                          AzamanHaptics.warn();
                        }
                      },
                    ),
                ],
              ),
          ],
          if (next != null) ...[
            const SizedBox(height: AzSpace.lg),
            TextButton.icon(
              key: const Key('serve-next-section'),
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                padding: EdgeInsets.zero,
                foregroundColor: c.textPrimary,
              ),
              onPressed: () => _openSection(_section + 1),
              icon: Icon(next.icon, size: 20),
              label: Text(
                'Next: ${next.title}',
                style: AzText.bodyL.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _groupNote(RestaurantOptionGroup g) {
    final many = g.maxSelection > 1;
    if (g.required) {
      return many ? 'Choose 1 to ${g.maxSelection}' : 'Choose one';
    }
    return many ? 'Up to ${g.maxSelection}, if you like' : 'If you like';
  }

  /// An option's price in cedi. One that changes the price without a stored
  /// cedi amount says "—"; it is never shown as free.
  String? _delta(int? pesewas, double usdc) {
    if (pesewas == null) return usdc == 0 ? null : '—';
    return pesewas == 0 ? null : cediDeltaLabel(pesewas);
  }

  Widget _group(
    String productId,
    String groupId, {
    required String title,
    required String note,
    required bool pending,
    required AzamanColors colors,
    required List<Widget> chips,
  }) {
    final nudge = pending && _nudged;
    return Padding(
      key: _groupKeys.putIfAbsent('$productId/$groupId', GlobalKey.new),
      padding: const EdgeInsets.only(top: AzSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (nudge) ...[
                Icon(
                  HugeIconsStroke.alertCircle,
                  size: 18,
                  color: colors.textPrimary,
                  semanticLabel: 'Still to choose',
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: title,
                    children: [
                      TextSpan(
                        text: '  $note',
                        style: AzText.bodyS.copyWith(
                          color: colors.textSecondary,
                          fontWeight: nudge ? FontWeight.w800 : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                  style: AzText.bodyL.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AzSpace.sm),
          Wrap(spacing: AzSpace.sm, runSpacing: AzSpace.sm, children: chips),
        ],
      ),
    );
  }

  EatItemQuote _quoteOf(
    BusinessProduct product,
    RestaurantDish? dish,
    EatPlateChoice choice,
  ) => EatItemQuote.of(
    product: product,
    dish: dish,
    selections: dish == null
        ? const {}
        : restaurantSelectionsFor(dish, choice.size, choice.options),
  );

  Widget _footer(
    EatSection section,
    MenuItemView item,
    EatOrdering ordering,
    AsyncValue<Map<String, dynamic>> products,
    AzamanColors c,
    AzTier tier,
  ) {
    final product = item.product;
    final dish = ordering.dishes[product.id];
    final choice = _choices.putIfAbsent(product.id, EatPlateChoice.new);
    final reason = section.unavailableReason(item) ?? ordering.serviceIssue;
    final total = AzMoney.ghsExact(
      cediTimes(_quoteOf(product, dish, choice).unitGhs, choice.quantity),
    );
    final missing = choice.missing(dish);
    // The menu says it has choices but they are not here: never add it
    // without asking.
    final unread =
        product.hasOptions &&
        (dish == null || (dish.variants.isEmpty && dish.optionGroups.isEmpty));

    final String label;
    VoidCallback? onTap;
    if (reason != null) {
      label = reason;
    } else if (unread && products.isLoading) {
      label = 'Loading its choices';
    } else if (unread) {
      label = 'Choices did not load. Try again';
      onTap = () =>
          ref.invalidate(storefrontProductsProvider(_config.business.id));
    } else if (total == null) {
      label = StorePrice.unavailable;
    } else if (missing != null) {
      final name = missing == eatSizeGroupId
          ? 'size'
          : dish!.optionGroups.firstWhere((g) => g.id == missing).name;
      label = 'Choose: $name';
      onTap = () => _showMissing('${product.id}/$missing');
    } else {
      label = ordering.atTable
          ? 'Send to the kitchen · $total'
          : 'Put on tray · $total';
      onTap = _busy
          ? null
          : () => _put(
              ordering,
              product,
              section.icon,
              dish == null
                  ? const {}
                  : restaurantSelectionsFor(dish, choice.size, choice.options),
              choice,
              tier,
            );
    }

    final canCount = reason == null && total != null;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AzSpace.lg,
          AzSpace.sm,
          AzSpace.lg,
          AzSpace.sm,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                if (canCount) ...[
                  _Stepper(
                    keyName: 'serve-qty',
                    quantity: choice.quantity,
                    colors: c,
                    onLess: choice.quantity > 1
                        ? () => setState(() => choice.quantity--)
                        : null,
                    onMore: choice.quantity < eatMaxQuantity
                        ? () => setState(() => choice.quantity++)
                        : null,
                  ),
                  const SizedBox(width: AzSpace.md),
                ],
                Expanded(
                  child: FilledButton(
                    key: const Key('serve-put'),
                    style: _buttonStyle(c),
                    onPressed: onTap,
                    child: Text(
                      label,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.button.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AzSpace.sm),
            KeyedSubtree(
              key: ordering.atTable ? _trayKey : null,
              child: ordering.atTable
                  ? _BillBar(
                      tab: ordering.tab!,
                      colors: c,
                      onTap: _config.onOpenTab == null
                          ? null
                          : () => _openBill(ordering.tab!),
                    )
                  : _TrayBar(
                      config: _config,
                      colors: c,
                      tier: tier,
                      bagKey: _trayKey,
                      onTap: () => _openTray(c),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

String? _tableName(DineInTab? tab) {
  if (tab == null) return null;
  final label = tab.tableLabel;
  return label == null || label.isEmpty ? 'Your table' : 'Table $label';
}

ButtonStyle _buttonStyle(AzamanColors c) => FilledButton.styleFrom(
  minimumSize: const Size.fromHeight(48),
  backgroundColor: c.textPrimary,
  foregroundColor: c.background,
  disabledBackgroundColor: c.textPrimary.withValues(alpha: 0.10),
  disabledForegroundColor: c.textSecondary,
  shape: ContinuousRectangleBorder(borderRadius: BorderRadius.circular(32)),
);

// ── The table ───────────────────────────────────────────────────────────────

/// One section's plates around the table, one in front.
class _ServingTable extends StatefulWidget {
  const _ServingTable({
    super.key,
    required this.section,
    required this.initial,
    required this.tier,
    required this.colors,
    required this.height,
    required this.onFocus,
  });

  final EatSection section;
  final int initial;
  final AzTier tier;
  final AzamanColors colors;
  final double height;
  final ValueChanged<int> onFocus;

  @override
  State<_ServingTable> createState() => _ServingTableState();
}

class _ServingTableState extends State<_ServingTable> {
  static const double _slot = 0.56;

  late int _index = widget.initial;
  late PageController _pages = _controllerAt(_index);

  List<MenuItemView> get _items => widget.section.items;
  bool get _still => widget.tier == AzTier.still;

  PageController _controllerAt(int page) =>
      PageController(initialPage: page, viewportFraction: _slot);

  @override
  void didUpdateWidget(_ServingTable old) {
    super.didUpdateWidget(old);
    // Leaving Still: the plates slide again, from the one now in front. The
    // old controller has had no view since Still began.
    if (old.tier == AzTier.still && !_still) {
      _pages.dispose();
      _pages = _controllerAt(_index);
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void goTo(int index) {
    if (index < 0 || index >= _items.length || index == _index) return;
    if (_still || !_pages.hasClients) {
      _focused(index);
    } else {
      _pages.animateToPage(
        index,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _focused(int index) {
    setState(() => _index = index);
    widget.onFocus(index);
  }

  double _page() {
    if (_still || !_pages.hasClients || !_pages.position.haveDimensions) {
      return _index.toDouble();
    }
    return _pages.page ?? _index.toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    return SizedBox(
      height: widget.height,
      child: LayoutBuilder(
        builder: (context, box) {
          final size = math.min(
            widget.height * 0.76,
            box.maxWidth * (_slot - 0.02),
          );
          return Stack(
            fit: StackFit.expand,
            children: [
              ExcludeSemantics(
                child: RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: _pages,
                    builder: (_, __) => CustomPaint(
                      painter: EatTablePainter(
                        ink: c.textPrimary,
                        ground: c.background,
                        turn: widget.tier == AzTier.full ? _page() : 0,
                      ),
                    ),
                  ),
                ),
              ),
              if (_still)
                GestureDetector(
                  onHorizontalDragEnd: (d) {
                    final v = d.primaryVelocity ?? 0;
                    if (v != 0) goTo(_index + (v < 0 ? 1 : -1));
                  },
                  child: AnimatedSwitcher(
                    duration: Duration.zero,
                    child: Center(
                      key: ValueKey(_items[_index].id),
                      child: _plateAt(_index, size),
                    ),
                  ),
                )
              else
                PageView.builder(
                  key: const Key('serve-table'),
                  controller: _pages,
                  itemCount: _items.length,
                  onPageChanged: _focused,
                  itemBuilder: (_, i) => _turning(i, size),
                ),
              if (_index > 0)
                Positioned(
                  left: AzSpace.sm,
                  bottom: AzSpace.md,
                  child: _RoundButton(
                    key: const Key('serve-prev'),
                    icon: HugeIconsStroke.arrowLeft01,
                    label: 'Previous dish',
                    colors: c,
                    onTap: () => goTo(_index - 1),
                  ),
                ),
              if (_index < _items.length - 1)
                Positioned(
                  right: AzSpace.sm,
                  bottom: AzSpace.md,
                  child: _RoundButton(
                    key: const Key('serve-next'),
                    icon: HugeIconsStroke.arrowRight01,
                    label: 'Next dish',
                    colors: c,
                    onTap: () => goTo(_index + 1),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  /// A plate leaving the front rises and shrinks: it is going round the far
  /// side of the table.
  Widget _turning(int i, double size) => AnimatedBuilder(
    animation: _pages,
    child: _plateAt(i, size),
    builder: (_, child) {
      final d = (_page() - i).clamp(-1.0, 1.0);
      final away = d.abs();
      return Center(
        child: Transform.translate(
          offset: Offset(0, -26 * away),
          child: Transform.scale(
            scale: 1 - 0.36 * away,
            child: Transform.rotate(
              angle: widget.tier == AzTier.full ? d * 0.08 : 0,
              child: child,
            ),
          ),
        ),
      );
    },
  );

  Widget _plateAt(int i, double size) {
    final item = _items[i];
    final front = i == _index;
    void bringForward() {
      AzamanHaptics.selection();
      goTo(i);
    }

    final reason = widget.section.unavailableReason(item);
    return Semantics(
      key: Key('serve-plate-${item.id}'),
      container: true,
      selected: front,
      button: !front,
      label:
          '${item.product.name}, ${i + 1} of ${_items.length}'
          '${reason == null ? '' : ', $reason'}',
      excludeSemantics: true,
      onTap: front ? null : bringForward,
      child: GestureDetector(
        onTap: front ? null : bringForward,
        child: EatPlate(
          product: item.product,
          icon: widget.section.icon,
          colors: widget.colors,
          diameter: size,
          greyed: reason != null,
        ),
      ),
    );
  }
}

/// A dish on a round plate: its own photo or cut-out, or the same
/// illustration of its kind that the menu shows.
class EatPlate extends StatelessWidget {
  const EatPlate({
    super.key,
    required this.product,
    required this.icon,
    required this.colors,
    required this.diameter,
    this.greyed = false,
  });

  final BusinessProduct product;
  final IconData icon;
  final AzamanColors colors;
  final double diameter;
  final bool greyed;

  @override
  Widget build(BuildContext context) {
    final photo = eatPhotoOf(product);
    // Keep the merchant's composition intact. A rectangular photo already
    // includes its surroundings and should never be cut into a second plate.
    final framed = photo.url != null && !photo.cutout;
    final picture = EatDishPicture(
      product: product,
      icon: icon,
      colors: colors,
      height: diameter * .88,
      greyed: greyed,
      photoFit: BoxFit.contain,
    );
    final radius = BorderRadius.circular(diameter * .13);
    return SizedBox.square(
      dimension: diameter,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (framed)
            Container(
              key: const ValueKey('serve-merchant-photo'),
              padding: EdgeInsets.all(diameter * .024),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: radius,
                border: Border.all(color: colors.border),
              ),
              child: ClipRRect(
                borderRadius: radius * .83,
                child: SizedBox.expand(child: picture),
              ),
            )
          else ...[
            // A low ceramic base in perspective. The item stays upright,
            // including bottled drinks and boxes with a transparent cut-out.
            Positioned(
              bottom: diameter * .065,
              width: diameter * .94,
              height: diameter * .33,
              child: DecoratedBox(
                key: const ValueKey('serve-table-base'),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8F5EF),
                  borderRadius: BorderRadius.all(
                    Radius.elliptical(diameter * .47, diameter * .165),
                  ),
                  border: Border.all(color: const Color(0x2615181C)),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFCBC5BA),
                      offset: Offset(0, diameter * .025),
                    ),
                    BoxShadow(
                      color: const Color(0x33000000),
                      offset: Offset(0, diameter * .055),
                      blurRadius: diameter * .07,
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              top: 0,
              bottom: diameter * .16,
              left: diameter * .06,
              right: diameter * .06,
              child: ClipRRect(borderRadius: radius, child: picture),
            ),
          ],
        ],
      ),
    );
  }
}

/// The round table seen from the customer's side: its top, its front edge
/// and the inlay near the rim, which moves as the table turns.
class EatTablePainter extends CustomPainter {
  const EatTablePainter({
    required this.ink,
    required this.ground,
    this.turn = 0,
  });

  final Color ink;
  final Color ground;

  /// How far the table has turned, in plates.
  final double turn;

  static const int _marks = 28;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(size.width / 2, size.height * 0.52);
    final rx = size.width * 0.60;
    final ry = size.height * 0.36;
    Rect oval(double k, [double drop = 0]) => Rect.fromCenter(
      center: centre.translate(0, drop),
      width: rx * 2 * k,
      height: ry * 2 * k,
    );
    Color tone(double alpha) =>
        Color.alphaBlend(ink.withValues(alpha: alpha), ground);
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawOval(oval(1, size.height * 0.05), Paint()..color = tone(0.22))
      ..drawOval(oval(1), Paint()..color = tone(0.09))
      ..drawOval(
        oval(0.80),
        Paint()
          ..color = tone(0.16)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    final mark = Paint()
      ..color = tone(0.26)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < _marks; i++) {
      final a = i * 2 * math.pi / _marks + turn * 0.7;
      final edge = Offset(math.cos(a) * rx, math.sin(a) * ry);
      canvas.drawLine(centre + edge * 0.86, centre + edge * 0.93, mark);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(EatTablePainter old) =>
      old.turn != turn || old.ink != ink || old.ground != ground;
}

// ── The tray ────────────────────────────────────────────────────────────────

/// What a basket line looks like on the tray: its plate when the dish is on
/// this menu.
Widget _linePlate(
  EatPageConfig config,
  CartItem line,
  AzamanColors c,
  double size,
) {
  for (final s in config.data.sections) {
    for (final item in s.items) {
      if (item.id == line.productId) {
        return EatPlate(
          product: item.product,
          icon: s.icon,
          colors: c,
          diameter: size,
        );
      }
    }
  }
  return SizedBox.square(
    dimension: size,
    child: Icon(HugeIconsStroke.dish01, size: size * 0.6, color: c.textPrimary),
  );
}

/// The basket total in cedi, or "—" when a line has no cedi price.
String _cediTotal(CartState cart) => AzMoney.ghsExact(cart.subtotalGhs) ?? '—';

class _TrayBar extends ConsumerWidget {
  const _TrayBar({
    required this.config,
    required this.colors,
    required this.tier,
    required this.bagKey,
    required this.onTap,
  });

  final EatPageConfig config;
  final AzamanColors colors;
  final AzTier tier;
  final GlobalKey bagKey;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final still = tier == AzTier.still;
    final c = colors;
    final cart = ref.watch(cartProvider);
    final mine = cart.businessProfileId == config.business.id && !cart.isEmpty;
    final latest = ref.watch(latestDishProvider);
    final words = mine
        ? '${cart.itemCount} on your tray'
        : 'Your tray is empty';
    return _FootBar(
      key: const Key('serve-tray'),
      colors: c,
      semanticLabel: mine ? '$words, ${_cediTotal(cart)}. Open tray' : words,
      onTap: mine ? onTap : null,
      leading: EatOrderBag(
        key: bagKey,
        accent: c.accent,
        count: mine ? cart.itemCount : 0,
        tier: tier,
        externalFlight: true,
        dish: !mine
            ? const SizedBox.shrink()
            : _linePlate(config, latest.line(cart), c, 24),
      ),
      title: AnimatedSwitcher(
        duration: still ? Duration.zero : const Duration(milliseconds: 200),
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.centerLeft,
          children: [...previous, ?current],
        ),
        child: Text(
          words,
          key: ValueKey(words),
          style: AzText.bodyL.copyWith(
            color: mine ? c.textPrimary : c.textSecondary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      trailing: mine ? _cediTotal(cart) : null,
    );
  }
}

/// At a table the dishes go straight to the kitchen, so the foot of the page
/// is the running bill.
class _BillBar extends StatelessWidget {
  const _BillBar({required this.tab, required this.colors, this.onTap});

  final DineInTab tab;
  final AzamanColors colors;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final where = _tableName(tab)!;
    final total = tab.isGhs ? AzMoney.ghs(tab.grandTotal) : '—';
    return _FootBar(
      key: const Key('serve-bill'),
      colors: colors,
      semanticLabel: '$where, bill so far $total',
      onTap: onTap,
      leading: Icon(HugeIconsStroke.restaurantTable, color: colors.textPrimary),
      title: Text(
        '$where · bill so far',
        style: AzText.bodyL.copyWith(
          color: colors.textPrimary,
          fontWeight: FontWeight.w700,
        ),
      ),
      trailing: total,
    );
  }
}

class _FootBar extends StatelessWidget {
  const _FootBar({
    super.key,
    required this.colors,
    required this.semanticLabel,
    required this.leading,
    required this.title,
    this.trailing,
    this.onTap,
  });

  final AzamanColors colors;
  final String semanticLabel;
  final Widget leading;
  final Widget title;
  final String? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final shape = ContinuousRectangleBorder(
      borderRadius: BorderRadius.circular(36),
      side: BorderSide(color: c.divider),
    );
    return Semantics(
      container: true,
      liveRegion: true,
      button: onTap != null,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: c.textPrimary.withValues(alpha: 0.05),
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AzSpace.md,
                vertical: AzSpace.xs,
              ),
              child: Row(
                children: [
                  leading,
                  const SizedBox(width: AzSpace.md),
                  Expanded(child: title),
                  if (trailing != null) ...[
                    const SizedBox(width: AzSpace.sm),
                    Text(
                      trailing!,
                      style: AzText.bodyL.copyWith(
                        color: c.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontFeatures: AzText.tabular,
                      ),
                    ),
                  ],
                  if (onTap != null) ...[
                    const SizedBox(width: AzSpace.xs),
                    Icon(
                      HugeIconsStroke.arrowRight01,
                      size: 18,
                      color: c.textPrimary,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The tray, close up: every line with its choices, how many, and the way to
/// the order review.
class _TraySheet extends ConsumerWidget {
  const _TraySheet({
    required this.config,
    required this.colors,
    required this.controller,
  });

  final EatPageConfig config;
  final AzamanColors colors;
  final ScrollController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = colors;
    final cart = ref.watch(cartProvider);
    final lines = cart.businessProfileId == config.business.id
        ? cart.items
        : const <CartItem>[];
    return Column(
      key: const Key('serve-tray-sheet'),
      children: [
        Expanded(
          child: ListView(
            controller: controller,
            padding: const EdgeInsets.all(AzSpace.lg),
            children: [
              Text(
                'Your tray',
                style: AzText.titleL.copyWith(
                  color: c.textPrimary,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: AzSpace.sm),
              if (lines.isEmpty)
                Text(
                  'Nothing on it yet.',
                  style: AzText.bodyL.copyWith(color: c.textSecondary),
                ),
              for (final line in lines) _line(ref, line, c),
            ],
          ),
        ),
        if (lines.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AzSpace.lg,
              AzSpace.sm,
              AzSpace.lg,
              AzSpace.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'You pay the restaurant outside Azaman, once it accepts '
                  'your order.',
                  style: AzText.bodyS.copyWith(color: c.textSecondary),
                ),
                const SizedBox(height: AzSpace.sm),
                FilledButton(
                  key: const Key('serve-review'),
                  style: _buttonStyle(c),
                  onPressed: () => Navigator.of(context).pop(true),
                  child: Text(
                    'Review order · ${_cediTotal(cart)}',
                    style: AzText.button.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _line(WidgetRef ref, CartItem line, AzamanColors c) {
    final cart = ref.read(cartProvider.notifier);
    final choices = line.variants.values
        .where((v) => v.trim().isNotEmpty)
        .join(', ');
    return Padding(
      key: ValueKey('serve-line-${line.lineKey}'),
      padding: const EdgeInsets.symmetric(vertical: AzSpace.sm),
      child: Row(
        children: [
          _linePlate(config, line, c, 48),
          const SizedBox(width: AzSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.name,
                  style: AzText.bodyL.copyWith(
                    color: c.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (choices.isNotEmpty)
                  Text(
                    choices,
                    style: AzText.bodyS.copyWith(color: c.textSecondary),
                  ),
                Text(
                  AzMoney.ghsExact(line.lineTotalGhs) ?? '—',
                  style: AzText.bodyS.copyWith(
                    color: c.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          _Stepper(
            keyName: 'serve-line-qty-${line.lineKey}',
            quantity: line.quantity,
            colors: c,
            lessLabel: line.quantity == 1 ? 'Take ${line.name} off' : null,
            lessIcon: line.quantity == 1 ? HugeIconsStroke.delete02 : null,
            onLess: () =>
                cart.updateLineQuantity(line.lineKey, line.quantity - 1),
            onMore: () =>
                cart.updateLineQuantity(line.lineKey, line.quantity + 1),
          ),
        ],
      ),
    );
  }
}

// ── Small parts ─────────────────────────────────────────────────────────────

class _SectionChip extends StatelessWidget {
  const _SectionChip({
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
    final c = colors;
    final ink = selected ? c.background : c.textPrimary;
    return Semantics(
      button: true,
      selected: selected,
      label: '${section.title}, ${section.caption}',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected ? c.textPrimary : c.textPrimary.withValues(alpha: 0.07),
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(section.icon, size: 18, color: ink),
                  const SizedBox(width: AzSpace.sm),
                  Text(
                    section.title,
                    style: AzText.body.copyWith(
                      color: ink,
                      fontWeight: FontWeight.w700,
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
}

class _ChoiceChip extends StatelessWidget {
  const _ChoiceChip({
    super.key,
    required this.label,
    required this.delta,
    required this.selected,
    required this.single,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final String? delta;
  final bool selected;
  final bool single;
  final AzamanColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final ink = selected ? c.background : c.textPrimary;
    final shape = ContinuousRectangleBorder(
      borderRadius: BorderRadius.circular(32),
      side: BorderSide(color: selected ? c.textPrimary : c.border),
    );
    return Semantics(
      inMutuallyExclusiveGroup: single,
      checked: selected,
      label: delta == null ? label : '$label, $delta',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected ? c.textPrimary : Colors.transparent,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AzSpace.lg,
                vertical: AzSpace.sm,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // A mark as well as the fill: never colour alone.
                  if (selected) ...[
                    Icon(HugeIconsStroke.tick02, size: 16, color: ink),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text.rich(
                      TextSpan(
                        text: label,
                        children: [
                          if (delta != null)
                            TextSpan(
                              text: '  $delta',
                              style: const TextStyle(
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                        ],
                      ),
                      style: AzText.body.copyWith(
                        color: ink,
                        fontWeight: FontWeight.w700,
                      ),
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
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.keyName,
    required this.quantity,
    required this.colors,
    required this.onLess,
    required this.onMore,
    this.lessLabel,
    this.lessIcon,
  });

  final String keyName;
  final int quantity;
  final AzamanColors colors;
  final VoidCallback? onLess;
  final VoidCallback? onMore;
  final String? lessLabel;
  final IconData? lessIcon;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _RoundButton(
          key: Key('$keyName-less'),
          icon: lessIcon ?? HugeIconsStroke.minusSign,
          label: lessLabel ?? 'One fewer',
          colors: colors,
          onTap: onLess,
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 32),
          child: Semantics(
            liveRegion: true,
            label: 'Quantity $quantity',
            excludeSemantics: true,
            child: Text(
              '$quantity',
              key: Key(keyName),
              textAlign: TextAlign.center,
              style: AzText.bodyL.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ),
        _RoundButton(
          key: Key('$keyName-more'),
          icon: HugeIconsStroke.plusSign,
          label: 'One more',
          colors: colors,
          onTap: onMore,
        ),
      ],
    );
  }
}

/// A 48dp squircle icon button.
class _RoundButton extends StatelessWidget {
  const _RoundButton({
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
  Widget build(BuildContext context) {
    final c = colors;
    final shape = ContinuousRectangleBorder(
      borderRadius: BorderRadius.circular(28),
    );
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        // Solid, so it reads over a plate as well as over the page.
        color: Color.alphaBlend(
          c.textPrimary.withValues(alpha: onTap == null ? 0.04 : 0.10),
          c.background,
        ),
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onTap == null
              ? null
              : () {
                  AzamanHaptics.selection();
                  onTap!();
                },
          child: SizedBox.square(
            dimension: 48,
            child: Icon(
              icon,
              size: 20,
              color: onTap == null ? c.textTertiary : c.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
