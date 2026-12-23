import 'package:flutter/material.dart';
import '../models/store_presentation.dart';

TextStyle storeHeading(TextStyle base, StoreStyling? styling) =>
    switch (styling?.heading) {
      'editorial' => base.copyWith(
        fontFamily: 'Georgia',
        fontFamilyFallback: const ['serif'],
        fontWeight: FontWeight.w500,
        letterSpacing: 0,
      ),
      'clean' => base.copyWith(
        fontFamily: 'Inter',
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
      'bold' => base.copyWith(
        fontFamily: 'Inter',
        fontWeight: FontWeight.w900,
        letterSpacing: -0.4,
      ),
      _ => base,
    };

Widget storeLabel({
  required StoreStyling? styling,
  required String category,
  required int index,
  required Color ink,
}) {
  final label = switch (styling?.label) {
    'category' => category.trim(),
    'numbered' => (index + 1).toString().padLeft(2, '0'),
    _ => '',
  };
  if (label.isEmpty) return const SizedBox.shrink();
  return Container(
    margin: const EdgeInsets.symmetric(vertical: 4),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      border: Border.all(color: ink.withValues(alpha: 0.5)),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      label,
      style: TextStyle(color: ink, fontSize: 12, fontWeight: FontWeight.w700),
    ),
  );
}

// Stretch the fade with the photo so a tall portrait keeps its top and bottom.
class _PhotoBounds extends GradientTransform {
  const _PhotoBounds();
  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) {
    if (bounds.isEmpty) return null;
    final x = bounds.width / bounds.shortestSide;
    final y = bounds.height / bounds.shortestSide;
    return Matrix4.diagonal3Values(x, y, 1)..setTranslationRaw(
      bounds.center.dx * (1 - x),
      bounds.center.dy * (1 - y),
      0,
    );
  }
}

/// Only the perimeter fades. No blur pass over the merchandise.
Widget storePhoto({
  required Widget child,
  required StoreStyling? styling,
  required Color paper,
  String? price,
}) {
  if (styling == null) return child;
  if (styling.photo == 'hidden') return const SizedBox.shrink();
  final tagged = styling.price == 'tag';
  final showPrice =
      (tagged || styling.price == 'overlay') &&
      price != null &&
      price.trim().isNotEmpty;
  if (!showPrice && styling.photo != 'soft') return child;
  return Stack(
    fit: StackFit.passthrough,
    children: [
      child,
      if (styling.photo == 'soft')
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  radius: 0.7071,
                  transform: const _PhotoBounds(),
                  colors: [
                    paper.withValues(alpha: 0),
                    paper.withValues(alpha: 0.36),
                  ],
                  stops: const [0.65, 1],
                ),
              ),
            ),
          ),
        ),
      if (showPrice)
        PositionedDirectional(
          start: 8,
          end: 8,
          bottom: 8,
          child: Align(
            alignment: AlignmentDirectional.bottomStart,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
              decoration: BoxDecoration(
                color: tagged
                    ? const Color(0xfffffae9)
                    : const Color(0xff20231f),
                borderRadius: BorderRadius.circular(tagged ? 4 : 12),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (tagged)
                    const Padding(
                      padding: EdgeInsets.only(right: 6),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0xffa35630),
                        ),
                        child: SizedBox.square(dimension: 6),
                      ),
                    ),
                  Flexible(
                    child: Text(
                      price,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: tagged ? const Color(0xff29261e) : Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
    ],
  );
}
