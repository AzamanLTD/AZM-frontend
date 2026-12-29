import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/visual/az_tier.dart';

/// Between the lines of the small words.
const double _line = 1.3;

class BannerProduct {
  const BannerProduct(
    this.id,
    this.title,
    this.price,
    this.photo,
    this.open, {
    this.status,
  });
  final String id, title, price;
  final String? status;
  final Widget photo;
  final VoidCallback open;
}

/// One merchant per banner. Nothing advances without a swipe or button press.
class ProductBanner extends StatefulWidget {
  const ProductBanner({
    super.key,
    required this.store,
    required this.items,
    required this.mosaic,
    required this.fill,
    required this.ink,
    this.height,
  });
  final String store;
  final List<BannerProduct> items;
  final bool mosaic;
  final Color fill, ink;

  /// Where the room must be known before it is drawn: [heightFor]. Without it
  /// the banner is as tall as its words.
  final double? height;

  /// Room for the longest words it may show, at this text size.
  static double heightFor(BuildContext context) =>
      math.max(
        _pictures,
        MediaQuery.textScalerOf(context).scale(1) *
                (_storeSize * 2 * _line +
                    _nameSize * 1.1 * 3 +
                    (14 + 12) * _line) +
            // The gaps, and a little for rounding.
            32 +
            48,
      ) +
      _around * 2;

  static const double _pictures = 156;
  static const double _around = 14;
  static const double _storeSize = 12;
  static const double _nameSize = 20;
  @override
  State<ProductBanner> createState() => _ProductBannerState();
}

class _ProductBannerState extends State<ProductBanner>
    with SingleTickerProviderStateMixin {
  late final _pull = AnimationController(
    vsync: this,
    lowerBound: -1,
    upperBound: 1,
    value: 0,
  );
  bool _tracking = false;

  @override
  void dispose() {
    _pull.dispose();
    super.dispose();
  }

  // Only photo transforms listen to the finger. Never relayout prices or
  // change the order target until the user releases the gesture.
  Widget _photo(int offset, AzTier tier, Widget child) => AnimatedBuilder(
    animation: _pull,
    child: child,
    builder: (context, photo) {
      if (tier != AzTier.full) return photo!;
      final d = _pull.value;
      final lead = offset == 0;
      return Transform.translate(
        key: ValueKey('product-pull-$offset'),
        offset: Offset(
          d *
              (lead
                  ? 21
                  : offset == 1
                  ? 6
                  : 2),
          lead ? -4 * d.abs() : 0,
        ),
        child: Transform.rotate(
          angle: d * (lead ? .074 : -.024),
          alignment: Alignment.bottomCenter,
          child: Transform.scale(
            scale: 1 + d.abs() * (lead ? -.036 : .028),
            child: photo,
          ),
        ),
      );
    },
  );

  void _finish({double? speed}) {
    if (!_tracking) return;
    _tracking = false;
    if (speed != null &&
        (drag.abs() > 26 || (speed.abs() > 350 && drag.abs() > 6))) {
      move((speed.abs() > 350 ? speed : drag) < 0 ? 1 : -1);
    }
    if (_pull.value != 0) {
      _pull.animateTo(
        0,
        duration: const Duration(milliseconds: 190),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Widget _surface({required Widget child}) => Listener(
    onPointerCancel: (_) => _finish(),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) {
        _tracking = true;
        _pull.stop();
        drag = 0;
      },
      onHorizontalDragUpdate: (d) {
        if (!_tracking) return;
        drag += d.delta.dx;
        _pull.value = drag / (drag.abs() + 48);
      },
      onHorizontalDragCancel: _finish,
      onHorizontalDragEnd: (d) => _finish(speed: d.primaryVelocity ?? 0),
      child: child,
    ),
  );

  String? selected;
  double drag = 0;
  int get current {
    final index = widget.items.indexWhere((p) => p.id == selected);
    return index < 0 ? 0 : index;
  }

  void move(int by) => setState(
    () => selected = widget.items[(current + by) % widget.items.length].id,
  );

  @override
  Widget build(BuildContext context) {
    final index = current;
    final active = widget.items[index];
    final count = widget.items.length;
    final ink = widget.ink;
    Widget control(int by) => IconButton(
      tooltip: by < 0 ? 'Previous product' : 'Next product',
      style: IconButton.styleFrom(
        minimumSize: const Size.square(48),
        backgroundColor: ink,
        foregroundColor: widget.fill,
      ),
      onPressed: () => move(by),
      icon: Icon(
        by < 0 ? HugeIconsStroke.arrowLeft01 : HugeIconsStroke.arrowRight01,
        size: 19,
      ),
    );
    Widget words(BannerProduct item) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            item.title,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: ProductBanner._nameSize,
              height: 1.1,
            ),
          ),
        ),
        const SizedBox(height: 6),
        // A price is never broken over two lines.
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            item.price,
            maxLines: 1,
            style: AzText.money(ink, size: 14, tracking: 0, height: _line),
          ),
        ),
        if (item.status != null)
          Text(item.status!, style: const TextStyle(fontSize: 12)),
      ],
    );
    final banner = Material(
      color: widget.fill,
      borderRadius: BorderRadius.circular(28),
      clipBehavior: Clip.antiAlias,
      child: _surface(
        child: InkWell(
          onTap: active.open,
          child: Padding(
            padding: const EdgeInsets.all(ProductBanner._around),
            child: Row(
              children: [
                Expanded(
                  flex: 46,
                  child: DefaultTextStyle.merge(
                    style: AzText.body.copyWith(
                      color: ink,
                      fontSize: 14,
                      height: _line,
                      fontWeight: FontWeight.w600,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.store,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: ProductBanner._storeSize,
                            color: ink.withValues(alpha: .84),
                          ),
                        ),
                        const SizedBox(height: 10),
                        // Sized to the tallest product, so the buttons stay
                        // put when a longer or shorter name comes forward.
                        IndexedStack(
                          index: index,
                          children: [
                            for (final item in widget.items) words(item),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [control(-1), control(1)],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 54,
                  child: AzTierBuilder(
                    builder: (context, tier) {
                      final duration = switch (tier) {
                        AzTier.still => Duration.zero,
                        AzTier.lite => const Duration(milliseconds: 110),
                        AzTier.full => const Duration(milliseconds: 270),
                      };
                      final split = widget.mosaic && count >= 3;
                      final tall = widget.height == null
                          ? ProductBanner._pictures
                          : widget.height! - ProductBanner._around * 2;
                      return SizedBox(
                        height: tall,
                        child: LayoutBuilder(
                          builder: (context, box) {
                            final w = box.maxWidth;
                            Widget tile(int offset) {
                              final item =
                                  widget.items[(index + offset) % count];
                              final lead = offset == 0;
                              final width = split
                                  ? w * (lead ? .58 : .38)
                                  : w * (.79 - .08 * offset);
                              final height = split
                                  ? (lead ? tall : (tall - 6) / 2)
                                  : tall - 18 - offset * 15;
                              return AnimatedPositioned(
                                key: ValueKey(item.id),
                                duration: duration,
                                curve: Curves.easeOutCubic,
                                top: split
                                    ? (offset == 2 ? (tall + 6) / 2 : 0)
                                    : (tall - height) / 2,
                                left: split
                                    ? (lead ? 0 : w * .62)
                                    : offset * w * .18,
                                width: width,
                                height: height,
                                child: AnimatedRotation(
                                  turns: split ? 0 : offset * .017,
                                  duration: duration,
                                  child: _photo(
                                    offset,
                                    tier,
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(
                                        lead ? 21 : 14,
                                      ),
                                      child: lead
                                          ? ExcludeSemantics(child: item.photo)
                                          : Semantics(
                                              button: true,
                                              label: 'Show ${item.title}',
                                              child: GestureDetector(
                                                onTap: () => move(offset),
                                                child: ExcludeSemantics(
                                                  child: item.photo,
                                                ),
                                              ),
                                            ),
                                    ),
                                  ),
                                ),
                              );
                            }

                            return Stack(
                              clipBehavior: Clip.none,
                              children: [
                                if (count >= 3) tile(2),
                                tile(1),
                                tile(0),
                              ],
                            );
                          },
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return widget.height == null
        ? banner
        : SizedBox(height: widget.height, child: banner);
  }
}
