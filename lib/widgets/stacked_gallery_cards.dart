import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_release.dart';
import 'package:azaman/widgets/image_lightbox.dart'; // existing lightbox — reused as-is
import 'package:azaman/widgets/azaman_network_image.dart';

class StackedGalleryCards extends ConsumerStatefulWidget {
  final List<String> urls;
  final double width;
  final double height;

  const StackedGalleryCards({
    required this.urls,
    this.width = 130,
    this.height = 96,
    super.key,
  });

  @override
  ConsumerState<StackedGalleryCards> createState() =>
      _StackedGalleryCardsState();
}

class _StackedGalleryCardsState extends ConsumerState<StackedGalleryCards>
    with SingleTickerProviderStateMixin {
  late List<String> _order; // mutable stacking order, front = index 0

  /// How far the picture in hand is from the pile. It keeps its place while it
  /// goes under the others, so it slides in there instead of jumping.
  late final _aside = AnimationController.unbounded(vsync: this);
  String? _inHand;

  // Cap how many cards physically render behind the front one
  static const int _maxVisibleStack = 4;

  @override
  void initState() {
    super.initState();
    _order = widget.urls.toSet().toList();
  }

  @override
  void didUpdateWidget(covariant StackedGalleryCards oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.urls != widget.urls) {
      _order = widget.urls.toSet().toList();
    }
  }

  @override
  void dispose() {
    _aside.dispose();
    super.dispose();
  }

  void _letGo(DragEndDetails d) {
    final speed = d.primaryVelocity ?? 0;
    if (azLanding(_aside.value, speed).abs() > 90 && _order.length > 1) {
      setState(() => _order.add(_order.removeAt(0)));
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _aside.value = 0;
    } else {
      _aside.release(0, velocity: speed, response: .42, damping: .86);
    }
  }

  void _bringToFront(int index) {
    setState(() {
      final item = _order.removeAt(index);
      _order.insert(0, item);
    });
  }

  void _openLightbox() {
    final initialIndex = widget.urls.indexOf(_order.first);
    ImageLightbox.show(
      context,
      urls: widget.urls,
      initialIndex: initialIndex < 0 ? 0 : initialIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.urls.isEmpty) return const SizedBox.shrink();
    final colors = ref.watch(themeProvider).colors;
    final visible = _order.take(_maxVisibleStack).toList();

    return SizedBox(
      width: widget.width + (_maxVisibleStack - 1) * 6.0,
      height: widget.height + (_maxVisibleStack - 1) * 10.0,
      child: Stack(
        children: [
          for (int i = visible.length - 1; i >= 0; i--)
            AnimatedPositioned(
              key: ValueKey(visible[i]),
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              top: i * 8.0,
              left: i * 5.0,
              child: GestureDetector(
                onTap: i == 0
                    ? _openLightbox
                    : () => _bringToFront(
                        i,
                      ), // tap a peeking card -> bring it forward
                onHorizontalDragStart: i == 0
                    ? (_) => setState(() {
                        if (_inHand != _order.first) _aside.value = 0;
                        _aside.stop();
                        _inHand = _order.first;
                      })
                    : null,
                onHorizontalDragUpdate: i == 0
                    ? (d) => _aside.value += d.delta.dx
                    : null,
                onHorizontalDragEnd: i == 0 ? _letGo : null,
                child: AnimatedBuilder(
                  animation: _aside,
                  builder: (context, child) {
                    final x = _order[i] == _inHand ? _aside.value : 0.0;
                    return Transform.translate(
                      offset: Offset(x, 0),
                      child: Transform.rotate(
                        angle: (x / 900).clamp(-0.12, 0.12),
                        child: child,
                      ),
                    );
                  },
                  child: Hero(
                    tag: 'lightbox_${_order[i]}',
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        decoration: BoxDecoration(
                          border: Border.all(color: colors.divider, width: 0.6),
                        ),
                        child: AzamanNetworkImage(
                          imageUrl: _order[i],
                          width: widget.width,
                          height: widget.height,
                          fit: BoxFit.cover,
                          placeholder: (_, __) => Container(
                            width: widget.width,
                            height: widget.height,
                            color: colors.softSurface,
                          ),
                          errorWidget: (_, __, ___) => Container(
                            width: widget.width,
                            height: widget.height,
                            color: colors.softSurface,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (widget.urls.length > _maxVisibleStack)
            Positioned(
              right: 0,
              top: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: colors.card,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: colors.divider, width: 0.6),
                ),
                child: Text(
                  '+${widget.urls.length - _maxVisibleStack + 1}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: colors.textSecondary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
