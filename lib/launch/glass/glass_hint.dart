// =============================================================================
// AZAMAN — A SOFT HINT (no lock)
//
// A quiet row that tells the member something is on its way and opens the
// early-access sheet: "Start a Susu group — opening soon". It blocks nothing.
// It exists only in the launch edition: with the switch off it is not built,
// so the full edition shows no trace of it.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/launch/glass/early_access_sheet.dart';
import 'package:azaman/launch/glass/glass_feature_style.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/scale_tap.dart';

class GlassHintRow extends ConsumerWidget {
  const GlassHintRow({
    super.key,
    required this.feature,
    required this.label,
    this.margin = EdgeInsets.zero,
  });

  /// Which feature the sheet is for.
  final LaunchFeature feature;

  /// The words, e.g. "Start a Susu group — opening soon".
  final String label;

  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(featureLockedProvider(feature)))
      return const SizedBox.shrink();
    final colors = ref.watch(themeProvider).colors;
    final style = GlassFeatureStyle.of(feature);
    return Padding(
      padding: margin,
      child: Semantics(
        button: true,
        label: label,
        hint: 'Opens early access',
        excludeSemantics: true,
        child: ScaleTap(
          onTap: () {
            HapticFeedback.selectionClick();
            showEarlyAccessSheet(context, feature);
          },
          child: Container(
            key: ValueKey('glass-hint-${feature.id}'),
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: ShapeDecoration(
              color: colors.card,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(36),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: style.accent.withValues(alpha: 0.18),
                    shape: ContinuousRectangleBorder(
                      borderRadius: BorderRadius.circular(22),
                    ),
                  ),
                  child: Icon(style.icon, size: 18, color: style.accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: AzText.body.copyWith(color: colors.textSecondary),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  HugeIconsStroke.arrowRight01,
                  size: 18,
                  color: colors.textTertiary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
