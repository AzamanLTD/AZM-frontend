import 'package:flutter/material.dart';
import 'package:azaman/widgets/marketplace/eat_order_bag.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/azaman_network_image.dart';

/// Drag-adjustable order tray rail for restaurant journeys.
///
/// Collapsed: a slim pill (line count + subtotal + handle). Drag it upward
/// (or tap it) to expand a peek panel with the current lines and quantity
/// steppers; drag the handle down (or tap it) to collapse. The cart provider
/// remains the single source of truth — the rail only reads and edits it.
class RestaurantTrayRail extends ConsumerStatefulWidget {
  final String label;
  final VoidCallback onOpen;

  /// Collapsed, the pill hugs its content at the trailing edge instead of
  /// spanning the width — over a full-width page (the menu book) it then
  /// never sits across centred content.
  final bool compact;
  final bool floating;

  /// The tray's glyph — a plate for a restaurant, a bag for a shop.
  final IconData icon;

  const RestaurantTrayRail({
    super.key,
    required this.onOpen,
    this.label = 'Order tray',
    this.compact = false,
    this.floating = false,
    this.icon = HugeIconsStroke.restaurant01,
  });

  @override
  ConsumerState<RestaurantTrayRail> createState() => _RestaurantTrayRailState();
}

class _RestaurantTrayRailState extends ConsumerState<RestaurantTrayRail> {
  static const double _dragThreshold = 44;
  bool _expanded = false;
  double _dragAccum = 0;

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    _dragAccum += details.delta.dy;
    if (_dragAccum <= -_dragThreshold && !_expanded) {
      setState(() {
        _expanded = true;
        _dragAccum = 0;
      });
      AzamanHaptics.toggle();
    } else if (_dragAccum >= _dragThreshold && _expanded) {
      setState(() {
        _expanded = false;
        _dragAccum = 0;
      });
      AzamanHaptics.toggle();
    }
  }

  void _onVerticalDragEnd(DragEndDetails details) => _dragAccum = 0;

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);
    final colors = ref.watch(themeProvider.select((theme) => theme.colors));
    final duration = MotionTokens.accessibleDuration(
      context,
      MotionTokens.spatial,
    );

    if (widget.floating && !cart.isEmpty) {
      if (_expanded) {
        return Align(
          alignment: Alignment.bottomCenter,
          child: TapRegion(
            behavior: HitTestBehavior.opaque,
            consumeOutsideTaps: true,
            onTapOutside: (_) => setState(() {
              _expanded = false;
              _dragAccum = 0;
            }),
            child: _expandedRail(context, cart, colors),
          ),
        );
      }
      return _floatingBag(cart, colors);
    }
    final Widget rail;
    if (cart.isEmpty) {
      rail = const SizedBox.shrink(key: ValueKey('restaurant-tray-rail-empty'));
    } else if (_expanded) {
      rail = _expandedRail(context, cart, colors);
    } else {
      rail = _collapsedPill(context, cart, colors);
    }
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: MotionTokens.enter,
      switchOutCurve: MotionTokens.exit,
      child: rail,
    );
  }

  Offset _position = const Offset(1, .94);
  bool _dragging = false;

  Widget _floatingBag(CartState cart, AzamanColors colors) {
    final tier = azTierOf(context, ref);
    final bag = _bag(cart, colors);
    final total = _subtotal(cart, colors);
    void open() {
      AzamanHaptics.toggle();
      setState(() => _expanded = true);
    }

    return LayoutBuilder(
      builder: (context, bounds) {
        const width = 106.0, height = 102.0;
        final dx = (bounds.maxWidth - width).clamp(0.0, double.infinity);
        final dy = (bounds.maxHeight - height).clamp(0.0, double.infinity);
        void move(Offset delta) {
          _position = Offset(
            dx == 0 ? 0 : (_position.dx + delta.dx / dx).clamp(0.0, 1.0),
            dy == 0 ? 0 : (_position.dy + delta.dy / dy).clamp(0.0, 1.0),
          );
        }

        return Stack(
          children: [
            AnimatedPositioned(
              duration: _dragging || tier == AzTier.still
                  ? Duration.zero
                  : Duration(milliseconds: tier == AzTier.full ? 320 : 155),
              curve: Curves.easeOutCubic,
              left: dx * _position.dx,
              top: dy * _position.dy,
              width: width,
              height: height,
              child: Semantics(
                button: true,
                label:
                    '${widget.label}, ${cart.itemCount} items, ${cart.totalLabel ?? "total unavailable"}',
                hint: 'Tap to review. Drag to move.',
                onTap: open,
                excludeSemantics: true,
                child: GestureDetector(
                  key: const ValueKey('restaurant-tray-rail-collapsed'),
                  behavior: HitTestBehavior.opaque,
                  onTap: open,
                  onPanStart: (_) => setState(() => _dragging = true),
                  onPanUpdate: (d) => setState(() => move(d.delta)),
                  onPanCancel: () => setState(() => _dragging = false),
                  onPanEnd: (d) => setState(() {
                    _dragging = false;
                    if (tier == AzTier.full) {
                      move(d.velocity.pixelsPerSecond * .14);
                    }
                  }),
                  child: Column(
                    children: [
                      SizedBox(
                        height: 72,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            const SizedBox.expand(),
                            SizedBox(
                              width: 82,
                              height: 71,
                              child: FittedBox(child: bag),
                            ),
                            Positioned(
                              right: 3,
                              top: 2,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.textPrimary,
                                  borderRadius: AzRadius.brPill,
                                  border: Border.all(
                                    color: colors.surface,
                                    width: 2,
                                  ),
                                ),
                                child: Text(
                                  '${cart.itemCount}',
                                  style: TextStyle(
                                    color: colors.surface,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        height: 30,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          border: Border.all(color: colors.border),
                          borderRadius: AzRadius.brPill,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(child: total),
                            Icon(
                              HugeIconsStroke.arrowUp01,
                              size: 16,
                              color: colors.textPrimary,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _collapsedPill(
    BuildContext context,
    CartState cart,
    AzamanColors colors,
  ) {
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: _pillContent(cart, colors),
    );
    final pill = GestureDetector(
      key: const ValueKey('restaurant-tray-rail-collapsed'),
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: _onVerticalDragUpdate,
      onVerticalDragEnd: _onVerticalDragEnd,
      onTap: () {
        AzamanHaptics.toggle();
        setState(() => _expanded = true);
      },
      child: Container(
        constraints: BoxConstraints(
          minHeight: 48,
          maxWidth: widget.compact
              ? (MediaQuery.sizeOf(context).width * .59).clamp(180.0, 228.0)
              : double.infinity,
        ),
        padding: EdgeInsets.symmetric(
          horizontal: widget.compact ? 8 : AzSpace.md,
          vertical: widget.icon == HugeIconsStroke.restaurant01 ? 5 : 10,
        ),
        // A hairline edge, no under-shadow.
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: AzRadius.brPill,
          border: Border.all(color: colors.border, width: 1),
        ),
        child: widget.compact ? row : Center(child: row),
      ),
    );
    return widget.compact
        ? Align(alignment: Alignment.centerRight, child: pill)
        : pill;
  }

  Widget _bag(CartState cart, AzamanColors colors) {
    final latest = widget.icon == HugeIconsStroke.restaurant01
        ? ref.watch(latestDishProvider)
        : null;
    final shop = widget.icon == HugeIconsStroke.shoppingBag01;
    final image = shop
        ? cart.items.lastOrNull?.imageUrl
        : latest?.line(cart).imageUrl;
    final arriving = latest?.pending ?? false;
    if (latest != null) latest.pending = false;
    return EatOrderBag(
      animateOnMount: arriving,
      count: cart.itemCount,
      tier: azTierOf(context, ref),
      accent: colors.accent,
      dish: (image ?? '').isEmpty
          ? Icon(
              shop ? widget.icon : HugeIconsStroke.dish01,
              color: colors.textPrimary,
              size: 20,
            )
          : AzamanNetworkImage(
              imageUrl: image!,
              width: 24,
              height: 24,
              fit: BoxFit.cover,
            ),
    );
  }

  Widget _subtotal(CartState cart, AzamanColors colors) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(
      cart.totalLabel ?? '—',
      key: const ValueKey('tray-rail-subtotal'),
      // Normal tracking: the money style's display tracking (-1)
      // collapses small figures.
      style: AzText.money(
        colors.textPrimary,
        size: AzText.sizeBody,
        weight: FontWeight.w700,
        tracking: 0,
      ),
    ),
  );

  List<Widget> _pillContent(CartState cart, AzamanColors colors) {
    return [
      if (widget.icon == HugeIconsStroke.restaurant01)
        _bag(cart, colors)
      else
        Icon(widget.icon, size: 17, color: colors.accent),
      const SizedBox(width: AzSpace.sm),
      Container(
        constraints: const BoxConstraints(minWidth: 26),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: colors.accent,
          borderRadius: AzRadius.brPill,
        ),
        child: Text(
          '${cart.itemCount}',
          textAlign: TextAlign.center,
          style: AzText.label.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      const SizedBox(width: AzSpace.sm),
      // What checkout charges: cedis when every line has a cedi price, else
      // USDC.
      Flexible(child: _subtotal(cart, colors)),
      const SizedBox(width: AzSpace.sm),
      Icon(HugeIconsStroke.arrowUp01, size: 18, color: colors.textTertiary),
    ];
  }

  Widget _expandedRail(
    BuildContext context,
    CartState cart,
    AzamanColors colors,
  ) {
    return Container(
      key: const ValueKey('restaurant-tray-rail-expanded'),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.42,
      ),
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: 0.97),
        borderRadius: AzRadius.brXl,
        border: Border.all(
          color: colors.isDark
              ? Colors.white.withValues(alpha: 0.10)
              : Colors.white.withValues(alpha: 0.55),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x40000000),
            blurRadius: 20,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragUpdate: _onVerticalDragUpdate,
            onVerticalDragEnd: _onVerticalDragEnd,
            onTap: () {
              AzamanHaptics.toggle();
              setState(() => _expanded = false);
            },
            child: Semantics(
              button: true,
              label: 'Make the basket small',
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AzSpace.sm),
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.textTertiary.withValues(alpha: 0.4),
                    borderRadius: AzRadius.brPill,
                  ),
                ),
              ),
            ),
          ),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(
                AzSpace.md,
                0,
                AzSpace.md,
                AzSpace.xs,
              ),
              itemCount: cart.items.length,
              separatorBuilder: (_, __) =>
                  Divider(color: colors.divider, height: 1),
              itemBuilder: (_, index) => _lineRow(cart.items[index], colors),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AzSpace.md,
              AzSpace.sm,
              AzSpace.md,
              AzSpace.md,
            ),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () {
                  AzamanHaptics.nav();
                  widget.onOpen();
                },
                icon: const Icon(HugeIconsSolid.arrowRight01, size: 16),
                label: Text(widget.label),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _lineRow(CartItem item, AzamanColors colors) {
    final variantSummary = item.variants.values.join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AzSpace.sm),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: AzRadius.brSm,
            child: SizedBox(
              width: 38,
              height: 38,
              child: item.imageUrl == null || item.imageUrl!.isEmpty
                  ? ColoredBox(
                      color: colors.softSurface,
                      child: Icon(
                        widget.icon,
                        size: 17,
                        color: colors.textTertiary,
                      ),
                    )
                  : AzamanNetworkImage(
                      imageUrl: item.imageUrl!,
                      width: 38,
                      height: 38,
                      fit: BoxFit.cover,
                    ),
            ),
          ),
          const SizedBox(width: AzSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AzText.bodyS.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (variantSummary.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Text(
                      variantSummary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.caption.copyWith(
                        color: colors.textTertiary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AzSpace.sm),
          _stepper(item, colors),
        ],
      ),
    );
  }

  Widget _stepper(CartItem item, AzamanColors colors) {
    final notifier = ref.read(cartProvider.notifier);
    return Container(
      decoration: BoxDecoration(
        color: colors.softSurface,
        borderRadius: AzRadius.brMd,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _stepButton(HugeIconsStroke.minusSign, 'Decrease quantity', () {
            AzamanHaptics.toggle();
            notifier.decrementLine(item.lineKey);
          }, colors),
          SizedBox(
            width: 22,
            child: Text(
              '${item.quantity}',
              textAlign: TextAlign.center,
              style: AzText.bodyS.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          _stepButton(
            HugeIconsStroke.plusSign,
            'Increase quantity',
            !ref.read(cartProvider).canIncrease(item)
                ? null
                : () {
                    AzamanHaptics.toggle();
                    notifier.incrementLine(item.lineKey);
                  },
            colors,
          ),
        ],
      ),
    );
  }

  Widget _stepButton(
    IconData icon,
    String tooltip,
    VoidCallback? onTap,
    AzamanColors colors,
  ) => SizedBox(
    width: 30,
    height: 30,
    child: IconButton(
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      iconSize: 14,
      icon: Icon(
        icon,
        color: onTap == null ? colors.divider : colors.textPrimary,
      ),
      onPressed: onTap,
    ),
  );
}
