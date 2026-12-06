// =============================================================================
// AZAMAN GLASS — TIERS AND THE ONE RULE THAT PICKS THEM
//
// Every glass widget in this folder renders at one of three tiers:
//
//   full     backdrop blur + translucent tint + 1px rim lit from the top-left
//            + a soft top sheen + a short soft shadow
//   frosted  a lighter blur, the same tint and rim, no sheen
//   solid    no backdrop filter at all: an opaque surface colour and the rim
//
// A widget ASKS for full or frosted. It is forced to solid when:
//
//   * the member turned on "Reduce effects" (reduceEffectsProvider), or
//   * the platform asks for high contrast (MediaQuery.highContrastOf).
//
// iOS "Reduce Transparency" is not exposed by Flutter 3.47 (MediaQueryData and
// AccessibilityFeatures carry no such flag), so it cannot be read here. Members
// who want it use "Reduce effects", which has the same result.
//
// Motion is separate: when MediaQuery.disableAnimationsOf (or the app's own
// reduce-motion override, via AzMotion) is set, glass widgets run no
// animation at all — state changes land on the next frame.
// =============================================================================

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/reduce_effects_provider.dart';
import 'package:azaman/theme/az_motion.dart';

enum AzGlassTier { full, frosted, solid }

abstract final class AzGlass {
  /// Backdrop blur sigma for the full tier.
  static const double fullBlur = 18;

  /// Backdrop blur sigma for the frosted tier.
  static const double frostedBlur = 10;

  /// The glass shadow: short and soft. Blur and offset are capped here so no
  /// glass surface can grow a heavy drop shadow.
  static const double shadowBlur = 16;
  static const double shadowOffsetY = 6;

  /// How long the glass's own motion (the nav capsule slide) takes.
  static const Duration slide = Duration(milliseconds: 240);
  static const Curve slideCurve = Curves.easeOutCubic;

  /// The tier rule. Pure, so it is tested directly.
  static AzGlassTier resolve({
    required AzGlassTier requested,
    required bool reduceEffects,
    required bool highContrast,
  }) {
    if (reduceEffects || highContrast) return AzGlassTier.solid;
    return requested;
  }

  /// The tier a glass widget at [context] renders at.
  static AzGlassTier tierOf(
    BuildContext context,
    WidgetRef ref, {
    AzGlassTier requested = AzGlassTier.full,
  }) {
    return resolve(
      requested: requested,
      reduceEffects: ref.watch(reduceEffectsProvider),
      highContrast: MediaQuery.highContrastOf(context),
    );
  }

  /// Whether glass motion may run. False under the OS "remove animations"
  /// flag and under the app's own reduce-motion override.
  static bool animate(BuildContext context) =>
      !MediaQuery.disableAnimationsOf(context) && AzMotion.of(context).travel;
}
