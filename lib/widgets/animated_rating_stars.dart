// lib/widgets/animated_rating_stars.dart
// =============================================================================
// ANIMATED RATING STARS — Display & interactive modes
// Display: AnimatedRatingStars(rating: 4.5, size: 16)
// Interactive: AnimatedRatingStars.interactive(initialRating: 0, onRatingChanged: (r) => ...)
// =============================================================================
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class AnimatedRatingStars extends StatefulWidget {
  final double rating;
  final double size;
  final Color? filledColor;
  final Color? emptyColor;
  final bool interactive;
  final ValueChanged<double>? onRatingChanged;

  const AnimatedRatingStars({
    super.key,
    required this.rating,
    this.size = 16,
    this.filledColor,
    this.emptyColor,
    this.interactive = false,
    this.onRatingChanged,
  });

  const AnimatedRatingStars.interactive({
    super.key,
    required double initialRating,
    this.size = 36,
    this.filledColor,
    this.emptyColor,
    required this.onRatingChanged,
  }) : rating = initialRating,
       interactive = true;

  @override
  State<AnimatedRatingStars> createState() => _AnimatedRatingStarsState();
}

class _AnimatedRatingStarsState extends State<AnimatedRatingStars> {
  late double _currentRating;
  @override
  void initState() {
    super.initState();
    _currentRating = widget.rating;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final filled = widget.filledColor ?? const Color(0xFFF0B90B);
    final empty =
        widget.emptyColor ?? (isDark ? Colors.white12 : Colors.black12);
    if (widget.interactive) {
      return Wrap(
        alignment: WrapAlignment.center,
        children: [
          for (int i = 1; i <= 5; i++)
            Semantics(
              selected: _currentRating == i,
              child: IconButton(
                tooltip: i == 1 ? '1 star' : '$i stars',
                constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                padding: EdgeInsets.zero,
                onPressed: () {
                  setState(() => _currentRating = i.toDouble());
                  widget.onRatingChanged?.call(_currentRating);
                },
                icon: _buildStar(
                  _currentRating >= i,
                  false,
                  filled,
                  empty,
                  i - 1,
                ),
              ),
            ),
        ],
      );
    }
    return Semantics(
      container: true,
      label: _currentRating <= 0
          ? 'No ratings yet'
          : 'Rated ${_currentRating.toStringAsFixed(1)} out of 5',
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(5, (i) {
            final starValue = i + 1.0;
            final isFilled = _currentRating >= starValue;
            final isHalf = !isFilled && _currentRating >= starValue - 0.5;
            return Padding(
              padding: EdgeInsets.only(right: i < 4 ? widget.size * 0.15 : 0),
              child: _buildStar(isFilled, isHalf, filled, empty, i),
            );
          }),
        ),
      ),
    );
  }

  Widget _buildStar(
    bool isFilled,
    bool isHalf,
    Color filled,
    Color empty,
    int index,
  ) {
    final icon = isFilled
        ? HugeIconsSolid.star
        : isHalf
        ? HugeIconsSolid.starHalf
        : HugeIconsStroke.star;
    final star = Icon(
      icon,
      size: widget.size,
      color: isFilled || isHalf ? filled : empty,
    );
    if (MediaQuery.disableAnimationsOf(context)) return star;
    if (widget.interactive) {
      return star
          .animate(target: isFilled ? 1 : 0)
          .scale(
            begin: const Offset(0.8, 0.8),
            end: const Offset(1.15, 1.15),
            duration: 200.ms,
            curve: Curves.easeOutBack,
          )
          .then()
          .scale(
            begin: const Offset(1.15, 1.15),
            end: const Offset(1.0, 1.0),
            duration: 150.ms,
          );
    }
    return star.animate().scale(
      begin: const Offset(0, 0),
      end: const Offset(1, 1),
      delay: (index * 80).ms,
      duration: 300.ms,
      curve: Curves.easeOutBack,
    );
  }
}
