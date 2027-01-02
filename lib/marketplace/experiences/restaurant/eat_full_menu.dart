import 'package:azaman/marketplace/menu/menu_document.dart';
import 'package:azaman/marketplace/store_price.dart';
import 'package:azaman/marketplace/store_query.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/storefront_frame.dart';
import 'package:azaman/storefront/widgets/business_tide.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/chat/message_input_style.dart';
import 'package:azaman/widgets/az_squircle.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'eat_dish_photo.dart';
import 'eat_item_sheet.dart';
import 'eat_menu.dart';
import 'eat_section_icons.dart';
import 'eat_visit_frame.dart';
import 'restaurant_experience.dart';

/// A category is supplied on a dish, never inferred from its price,
/// ingredients or a restaurant's own category. "More" is still a real section.
String? _category(MenuItemView item) {
  final value = item.product.category?.trim();
  return value == null || value.isEmpty ? null : value;
}

typedef EatMenuEntry = ({EatSection section, MenuItemView item});

/// Search spans all courses. The popularity rail repeats dishes and does
/// not belong to the menu index. Never substitute an item from another shop.
List<EatMenuEntry> menuIndex(EatPageConfig page) {
  final seen = <String>{};
  return [
    for (final section in page.data.sections)
      if (section.id != eatMostOrderedId)
        for (final item in section.items)
          if (item.product.businessProfileId == page.business.id &&
              seen.add(item.id))
            (section: section, item: item),
  ];
}

bool menuMatches(EatMenuEntry entry, String query) {
  final p = entry.item.product;
  return matchesStoreQuery(
    query,
    name: p.name,
    description: p.description,
    tags: [
      ...p.tags,
      entry.section.title,
      ?_category(entry.item),
      for (final group
          in entry.item.dish?.optionGroups ?? const <RestaurantOptionGroup>[])
        for (final option in group.options) option.name,
    ],
  );
}

class EatFullMenu extends ConsumerStatefulWidget {
  const EatFullMenu({
    super.key,
    required this.page,
    required this.saved,
    required this.onBack,
    required this.onStart,
    this.mark,
    this.logoLeft = false,
    this.onInfo,
    this.warning,
    this.confirmTable = false,
    this.backLabel,
    this.initialShortlist = false,
  });

  final EatPageConfig page;
  final Map<String, EatDishDraft> saved;
  final VoidCallback onBack;
  final VoidCallback? onStart, onInfo;
  final Widget? mark;
  final Widget? warning;
  final bool logoLeft, confirmTable, initialShortlist;
  final String? backLabel;

  @override
  ConsumerState<EatFullMenu> createState() => _MenuState();
}

class _MenuState extends ConsumerState<EatFullMenu> {
  final search = TextEditingController();
  final scroll = ScrollController();
  late bool shortlist = widget.initialShortlist;
  String? section, category;
  late List<EatMenuEntry> entries = menuIndex(widget.page);
  bool reviewing = false;
  final anchors = <String, GlobalKey>{};
  final canvas = GlobalKey();
  int flightId = 0;
  Widget? flight;
  Future<void> showSave(
    EatMenuEntry entry,
    AzamanColors colors,
    Offset? origin,
  ) async {
    final id = ++flightId;
    if (flight != null) setState(() => flight = null);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || id != flightId) return;
    final anchor = anchors[entry.section.id]?.currentContext;
    if (anchor == null || !anchor.mounted) return;
    final tier = AzMotion.of(context).travel
        ? azTierOf(context, ref)
        : AzTier.still;
    await Scrollable.ensureVisible(
      anchor,
      alignment: .5,
      duration: tier == AzTier.full
          ? const Duration(milliseconds: 155)
          : Duration.zero,
      curve: Curves.easeOut,
    );
    if (!mounted ||
        id != flightId ||
        !anchor.mounted ||
        tier != AzTier.full ||
        origin == null) {
      return;
    }
    final target = anchor.findRenderObject() as RenderBox?;
    final area = canvas.currentContext?.findRenderObject() as RenderBox?;
    if (target == null || area == null || !target.hasSize || !area.hasSize) {
      return;
    }
    final end = area.globalToLocal(
      target.localToGlobal(Offset(target.size.width - 12, 14)),
    );
    final start = area.globalToLocal(origin);
    setState(
      () => flight = Positioned.fill(
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: TweenAnimationBuilder<double>(
              key: ValueKey(id),
              duration: const Duration(milliseconds: 420),
              curve: Curves.easeInOutCubic,
              tween: Tween(begin: 0, end: 1),
              onEnd: () {
                if (mounted && id == flightId) setState(() => flight = null);
              },
              child: AzSquircle(
                side: 52,
                child: EatDishPicture(
                  product: entry.item.product,
                  icon: entry.section.icon,
                  colors: colors,
                  height: 52,
                ),
              ),
              builder: (_, t, child) {
                final center =
                    Offset.lerp(start, end, t)! +
                    Offset(64 * t * (1 - t), -95 * t * (1 - t));
                return Stack(
                  children: [
                    Positioned(
                      left: center.dx - 26,
                      top: center.dy - 26,
                      child: Transform.scale(scale: 1 - .85 * t, child: child),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  @override
  void didUpdateWidget(EatFullMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page.data != widget.page.data) {
      entries = menuIndex(widget.page);
      if (!entries.any((e) => e.section.id == section)) section = null;
      if (!entries.any(
        (e) => e.section.id == section && _category(e.item) == category,
      )) {
        category = null;
      }
    }
  }

  @override
  void dispose() {
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  void resetScroll() {
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void switchList() {
    FocusScope.of(context).unfocus();
    setState(() => shortlist = !shortlist);
    resetScroll();
  }

  void back() {
    if (shortlist) {
      switchList();
    } else {
      widget.onBack();
    }
  }

  Future<void> detail(
    EatMenuEntry entry,
    AzamanColors colors,
    BuildContext row,
  ) async {
    if (reviewing) return;
    reviewing = true;
    final box = row.findRenderObject() as RenderBox?;
    final origin = box?.localToGlobal(Offset(42, box.size.height / 2));
    FocusScope.of(context).unfocus();
    final owner = ref.read(authProvider).user?.id;
    final item = entry.item;
    try {
      final result = await showEatDishDetail(
        context,
        item: item,
        section: entry.section,
        colors: colors,
        saved: widget.saved[item.id],
        saveOnly: widget.backLabel != null || widget.onStart == null,
        canStartOrder: widget.backLabel == null && widget.onStart != null,
      );
      if (!mounted ||
          result == null ||
          ref.read(authProvider).user?.id != owner ||
          result.draft.businessId != widget.page.business.id ||
          result.draft.productId != item.id) {
        return;
      }
      setState(() {
        if (result.action == EatDishAction.remove) {
          widget.saved.remove(item.id);
        } else {
          widget.saved[item.id] = result.draft;
        }
      });
      if (result.action == EatDishAction.startOrder) {
        widget.onStart?.call();
      } else if (result.action == EatDishAction.shortlist) {
        await showSave(entry, colors, origin);
      }
    } finally {
      reviewing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ink = eatInk(widget.page.business);
    final colors = ref
        .watch(themeProvider)
        .colors
        .copyWith(
          isDark: false,
          background: eatIvory,
          surface: eatIvory,
          card: Color.alphaBlend(ink.withValues(alpha: .06), eatIvory),
          textPrimary: ink,
          textSecondary: const Color(0xff665951),
          accent: ink,
        );
    final query = search.text.trim();
    final selected = query.isEmpty ? section : null;
    final sections = {for (final e in entries) e.section.id: e.section};
    final groups = <String>{
      for (final e in entries)
        if (selected == e.section.id && _category(e.item) != null)
          _category(e.item)!,
    };
    final visible = entries.where((e) {
      if (shortlist) return widget.saved.containsKey(e.item.id);
      if (query.isNotEmpty) return menuMatches(e, query);
      return selected == null ||
          (selected == e.section.id &&
              (category == null || _category(e.item) == category));
    }).toList();
    final counts = <String, int>{};
    for (final e in entries) {
      if (widget.saved.containsKey(e.item.id)) {
        counts.update(e.section.id, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    final count = entries
        .where((e) => widget.saved.containsKey(e.item.id))
        .length;
    final hero =
        visible
            .where((e) => eatPhotoOf(e.item.product).url != null)
            .firstOrNull ??
        visible.firstOrNull;
    final small =
        MediaQuery.sizeOf(context).height -
            MediaQuery.viewInsetsOf(context).bottom <
        540;
    final scaled = MediaQuery.textScalerOf(context).scale(16) > 20;
    final tier = AzMotion.of(context).travel
        ? azTierOf(context, ref)
        : AzTier.still;
    return PopScope(
      canPop: !shortlist && widget.backLabel == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) back();
      },
      child: Stack(
        key: canvas,
        fit: StackFit.expand,
        children: [
          Scaffold(
            backgroundColor: eatIvory,
            body: Column(
              children: [
                ColoredBox(
                  color: ink,
                  child: SafeArea(
                    bottom: false,
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Row(
                            children: [
                              IconButton(
                                tooltip: 'Back',
                                onPressed: back,
                                color: Colors.white,
                                icon: const Icon(HugeIconsStroke.arrowLeft01),
                              ),
                              if (widget.logoLeft && widget.mark != null) ...[
                                widget.mark!,
                                const SizedBox(width: 10),
                              ],
                              Expanded(
                                child: widget.logoLeft || widget.mark == null
                                    ? Text(
                                        widget.page.business.businessName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AzText.title.copyWith(
                                          color: Colors.white,
                                        ),
                                      )
                                    : Center(child: widget.mark!),
                              ),
                              IconButton(
                                tooltip: 'Restaurant information',
                                onPressed:
                                    widget.onInfo ?? widget.page.onOpenMenuBook,
                                color: Colors.white,
                                icon: const Icon(
                                  HugeIconsStroke.informationCircle,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (!small)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 5, 18, 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        shortlist
                                            ? 'Saved for this visit'
                                            : widget.backLabel != null
                                            ? 'Browse'
                                            : 'Browse · no check-in',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: AzText.bodyS.copyWith(
                                          color: eatGold,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        shortlist
                                            ? 'Your shortlist'
                                            : 'The full menu',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontFamily: 'DMSerifDisplay',
                                          fontSize: 33,
                                          height: 1.02,
                                          color: Colors.white,
                                        ),
                                      ),
                                      if (!widget.logoLeft &&
                                          widget.mark != null)
                                        Text(
                                          widget.page.business.businessName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AzText.body.copyWith(
                                            color: Colors.white,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                if (hero != null && !scaled)
                                  Padding(
                                    padding: const EdgeInsets.only(left: 8),
                                    child: AzSquircle(
                                      side: 101,
                                      child: EatDishPicture(
                                        product: hero.item.product,
                                        icon: hero.section.icon,
                                        colors: colors,
                                        height: 101,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        SizedBox(
                          height: small ? 10 : 26,
                          width: double.infinity,
                          key: BusinessTide.sheetKeyOf(context),
                          child: ListenableBuilder(
                            listenable: scroll,
                            builder: (_, _) => StoreCrest(
                              paintKey: const Key('storefront-sheet-water'),
                              painter: StoreWaterline.entrance(
                                upper: ink,
                                lower: eatIvory,
                                progress: scroll.hasClients
                                    ? (scroll.offset / 130).clamp(0.0, 1.0)
                                    : 0,
                                tier: tier,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (!shortlist)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.card,
                        borderRadius: BorderRadius.circular(28),
                      ),
                      child: TextField(
                        controller: search,
                        style: messageInputStyle(ink),
                        textInputAction: TextInputAction.search,
                        cursorColor: ink,
                        maxLines: 1,
                        decoration:
                            messageInputDecoration(
                              hint: 'Find a dish or ingredient',
                              hintColor: colors.textSecondary,
                            ).copyWith(
                              prefixIcon: Icon(
                                HugeIconsStroke.search01,
                                color: ink,
                              ),
                              constraints: const BoxConstraints(minHeight: 48),
                              suffixIcon: search.text.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'Clear search',
                                      icon: Icon(
                                        HugeIconsStroke.cancel01,
                                        color: ink,
                                      ),
                                      onPressed: () {
                                        search.clear();
                                        setState(() {});
                                        resetScroll();
                                      },
                                    ),
                            ),
                        onChanged: (_) {
                          setState(() {
                            category = null;
                          });
                          resetScroll();
                        },
                      ),
                    ),
                  ),
                if (!shortlist && (query.isEmpty || count > 0) && !small)
                  SingleChildScrollView(
                    key: const Key('eat-section-rail'),
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        for (final s in [
                          const EatSection(
                            id: '',
                            title: 'All',
                            icon: HugeIconsStroke.menuRestaurant,
                            items: [],
                          ),
                          ...sections.values,
                        ])
                          Padding(
                            key: ValueKey('browse-section-${s.id}'),
                            padding: const EdgeInsets.only(right: 8),
                            child: Badge.count(
                              key: anchors.putIfAbsent(s.id, () => GlobalKey()),
                              count: counts[s.id] ?? 0,
                              isLabelVisible: counts.containsKey(s.id),
                              backgroundColor: selected == s.id ? eatGold : ink,
                              textColor: selected == s.id ? ink : eatIvory,
                              offset: const Offset(-12, 2),
                              child: EatSectionPill(
                                section: s,
                                selected: (selected ?? '') == s.id,
                                colors: colors,
                                onTap: () {
                                  setState(() {
                                    search.clear();
                                    FocusScope.of(context).unfocus();
                                    section = s.id.isEmpty ? null : s.id;
                                    category = null;
                                  });
                                  resetScroll();
                                },
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                Expanded(
                  child: ListView.builder(
                    controller: scroll,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 22),
                    itemCount: visible.length + 1,
                    itemBuilder: (_, i) {
                      if (i == 0) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (widget.warning case final warning?) warning,
                            if (shortlist)
                              Text(
                                'Nothing here has been added to your order.',
                                style: AzText.body.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            if (widget.confirmTable)
                              Text(
                                'Confirm your table before adding dishes.',
                                style: AzText.body.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            if (visible.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 24,
                                ),
                                child: Text(
                                  shortlist
                                      ? 'Your shortlist is empty.'
                                      : query.isNotEmpty
                                      ? 'No dishes match your search.'
                                      : 'No dishes listed yet.',
                                  style: AzText.body.copyWith(color: ink),
                                ),
                              ),
                            if (!shortlist && groups.length > 1)
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: [
                                    for (final group in <String?>[
                                      null,
                                      ...groups,
                                    ])
                                      TextButton(
                                        style: TextButton.styleFrom(
                                          minimumSize: const Size(48, 48),
                                          foregroundColor: ink,
                                        ),
                                        onPressed: () =>
                                            setState(() => category = group),
                                        child: Text(
                                          group ?? 'All',
                                          style: TextStyle(
                                            fontWeight: group == category
                                                ? FontWeight.w800
                                                : FontWeight.w400,
                                            decoration: group == category
                                                ? TextDecoration.underline
                                                : null,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        );
                      }
                      final e = visible[i - 1];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (i == 1 ||
                              visible[i - 2].section.id != e.section.id)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: 15,
                                bottom: 6,
                              ),
                              child: Text(
                                e.section.title,
                                style: AzText.titleL.copyWith(color: ink),
                              ),
                            ),
                          Builder(
                            builder: (rowContext) => _DishRow(
                              entry: e,
                              colors: colors,
                              saved: widget.saved[e.item.id],
                              onSave: widget.confirmTable
                                  ? () => detail(e, colors, rowContext)
                                  : null,
                              onTap: () => widget.confirmTable
                                  ? widget.onBack()
                                  : detail(e, colors, rowContext),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                if (!small || MediaQuery.viewInsetsOf(context).bottom == 0)
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          if (!shortlist &&
                              count == 0 &&
                              widget.onStart == null)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Text(
                                'Tap a dish to see details and save it for this visit.',
                                textAlign: TextAlign.center,
                                style: AzText.bodyS.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            )
                          else if (shortlist || count > 0)
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: ink,
                                backgroundColor: colors.card,
                                minimumSize: const Size(48, 48),
                              ),
                              onPressed: switchList,
                              child: Semantics(
                                liveRegion: true,
                                child: AnimatedSwitcher(
                                  duration: switch (tier) {
                                    AzTier.full => const Duration(
                                      milliseconds: 250,
                                    ),
                                    AzTier.lite => const Duration(
                                      milliseconds: 140,
                                    ),
                                    AzTier.still => Duration.zero,
                                  },
                                  child: Text(
                                    shortlist
                                        ? 'Keep browsing'
                                        : 'Shortlist ($count)',
                                    key: ValueKey((count, shortlist)),
                                  ),
                                ),
                              ),
                            ),
                          if (widget.onStart != null)
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: ink,
                                foregroundColor: eatIvory,
                                minimumSize: const Size(48, 48),
                              ),
                              onPressed: widget.onStart,
                              child: Text(
                                widget.backLabel != null && count > 0
                                    ? 'Done'
                                    : widget.backLabel ?? 'Start order',
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (flight != null) flight!,
          if (tier == AzTier.full)
            IgnorePointer(
              child: TweenAnimationBuilder<double>(
                // The welcome tide needs to clear the centre before the covers part.
                duration: Duration(
                  milliseconds: widget.backLabel == null ? 850 : 510,
                ),
                tween: Tween(begin: 0, end: 1),
                curve: widget.backLabel == null
                    ? const Interval(.43, 1, curve: Curves.easeInOutCubic)
                    : Curves.easeInOutCubic,
                builder: (_, t, _) => t == 1
                    ? const SizedBox.shrink()
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final left in [true, false])
                            Expanded(
                              child: Transform(
                                alignment: left
                                    ? Alignment.centerLeft
                                    : Alignment.centerRight,
                                transform: Matrix4.identity()
                                  ..setEntry(3, 2, .00065)
                                  ..rotateY((left ? -1 : 1) * t * 1.571),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: left
                                          ? Alignment.centerLeft
                                          : Alignment.centerRight,
                                      end: left
                                          ? Alignment.centerRight
                                          : Alignment.centerLeft,
                                      colors: [
                                        ink,
                                        Color.lerp(ink, eatIvory, .14)!,
                                        Color.lerp(ink, Colors.black, .32)!,
                                      ],
                                      stops: const [0, .94, 1],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DishRow extends StatelessWidget {
  const _DishRow({
    required this.entry,
    required this.colors,
    required this.saved,
    required this.onTap,
    this.onSave,
  });
  final VoidCallback? onSave;
  final EatMenuEntry entry;
  final AzamanColors colors;
  final EatDishDraft? saved;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = entry.item.product;
    final unavailable = entry.section.unavailableReason(entry.item);
    final price = saved?.currentTotal(entry.item) ?? cataloguePriceLabel(p);
    final ink = colors.textPrimary;
    final stack =
        MediaQuery.textScalerOf(context).scale(16) > 18 ||
        MediaQuery.sizeOf(context).width < 360;
    return InkWell(
      key: ValueKey('browse-dish-${p.id}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            AzSquircle(
              side: stack ? 68 : 86,
              child: EatDishPicture(
                product: p,
                icon: entry.section.icon,
                colors: colors,
                height: stack ? 68 : 86,
                greyed: unavailable != null,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_category(entry.item) case final group?)
                    Text(
                      group,
                      style: AzText.bodyS.copyWith(color: colors.textSecondary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          p.name,
                          style: AzText.title.copyWith(color: ink),
                        ),
                      ),
                      if (saved != null)
                        Icon(
                          HugeIconsStroke.tick02,
                          semanticLabel: 'Shortlisted',
                          color: ink,
                          size: 18,
                        ),
                    ],
                  ),
                  if (saved case final draft?)
                    Text(
                      [
                        'Qty ${draft.quantity}',
                        if (draft.note != null) draft.note!,
                      ].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.bodyS.copyWith(color: ink),
                    ),
                  if (unavailable != null ||
                      (saved == null &&
                          p.description?.trim().isNotEmpty == true))
                    Text(
                      unavailable ?? p.description!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.bodyS.copyWith(color: colors.textSecondary),
                    ),
                  if (onSave != null && (unavailable == null || saved != null))
                    TextButton.icon(
                      onPressed: onSave,
                      style: TextButton.styleFrom(
                        foregroundColor: ink,
                        minimumSize: const Size(48, 48),
                        padding: EdgeInsets.zero,
                        alignment: Alignment.centerLeft,
                      ),
                      icon: const Icon(HugeIconsStroke.bookmark02, size: 17),
                      label: Text(saved == null ? 'Save' : 'Edit'),
                    ),
                  if (stack)
                    Text(
                      price,
                      style: AzText.body.copyWith(
                        color: ink,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                ],
              ),
            ),
            if (!stack)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 94),
                  child: Text(
                    price,
                    style: AzText.body.copyWith(
                      color: ink,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
