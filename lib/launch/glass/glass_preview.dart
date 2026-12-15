// =============================================================================
// AZAMAN — THE PREVIEW UNDER THE GLASS
//
// A tasteful, NON-FUNCTIONAL picture of a locked screen: the feature's own
// two-tone layout with its real shape, but every value is "—" and nothing
// responds to touch. It is what you glimpse through the frost, and what is left
// when the glass breaks.
//
// It never shows an amount, a balance or a digit, and it cannot move money:
// there is no button in it. Hidden from screen readers by the glass.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:azaman/launch/glass/glass_feature_style.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class GlassPreview extends StatelessWidget {
  const GlassPreview({super.key, required this.feature});

  final LaunchFeature feature;

  @override
  Widget build(BuildContext context) {
    final style = GlassFeatureStyle.of(feature);
    return AzTwoToneFrame(
      title: feature.title,
      showBack: false,
      doodles: DoodlePage.home,
      upper: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SquircleTile(
              size: 64,
              fill: style.accent,
              child: Icon(style.icon, size: 28, color: Colors.white),
            ),
            const SizedBox(height: 18),
            Text(
              style.tagline,
              style: AzText.bodyL.copyWith(color: tone.upper.textSecondary),
            ),
            const SizedBox(height: 14),
            Text(
              '—',
              style: AzText.display.copyWith(
                color: tone.upper.textPrimary,
                fontSize: 44,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              style.figureCaption,
              style: AzText.body.copyWith(color: tone.upper.textSecondary),
            ),
          ],
        ),
      ),
      lower: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final row in style.rows) ...[
              AzFrameCard(
                child: Row(
                  children: [
                    _SquircleTile(
                      size: 44,
                      fill: style.accent.withValues(alpha: 0.22),
                      child: Icon(style.icon, size: 20, color: style.accent),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        row,
                        style: AzText.title.copyWith(color: tone.lowerInk),
                      ),
                    ),
                    Text(
                      '—',
                      style: AzText.title.copyWith(
                        color: tone.lowerSecondaryInk,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }
}

/// The app's squircle avatar shape.
class _SquircleTile extends StatelessWidget {
  const _SquircleTile({
    required this.size,
    required this.fill,
    required this.child,
  });

  final double size;
  final Color fill;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: ShapeDecoration(
      color: fill,
      shape: ContinuousRectangleBorder(
        borderRadius: BorderRadius.circular(size * 0.62),
      ),
    ),
    child: child,
  );
}
