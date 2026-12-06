// =============================================================================
// AZAMAN GLASS — PILL, BUTTON, ICON BUTTON
//
// Thin shapes over [AzGlassSurface]. None of them blurs on its own; the tier
// rule, colours and rim all come from the surface.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/widgets/glass/az_glass_surface.dart';
import 'package:azaman/widgets/glass/az_glass_tier.dart';

/// A non-interactive glass capsule. Used for highlights (the nav's active
/// capsule) and labels sitting on glass.
class AzGlassPill extends StatelessWidget {
  const AzGlassPill({
    super.key,
    this.child,
    this.tier = AzGlassTier.full,
    this.accent,
    this.backdrop = true,
    this.castShadow = false,
    this.padding = EdgeInsets.zero,
    this.width,
    this.height,
  });

  final Widget? child;
  final AzGlassTier tier;
  final Color? accent;
  final bool backdrop;
  final bool castShadow;
  final EdgeInsetsGeometry padding;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    return AzGlassSurface(
      tier: tier,
      accent: accent,
      backdrop: backdrop,
      castShadow: castShadow,
      padding: padding,
      width: width,
      height: height,
      child: child ?? const SizedBox.expand(),
    );
  }
}

/// A tappable glass pill: the launcher's action rows.
///
/// The [child] is laid out by the caller (label and icon order belong to the
/// screen, not to the glass).
class AzGlassButton extends StatelessWidget {
  const AzGlassButton({
    super.key,
    required this.child,
    required this.onTap,
    this.semanticLabel,
    this.tier = AzGlassTier.frosted,
    this.accent,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
    this.height,
  });

  final Widget child;
  final VoidCallback? onTap;

  /// When given, replaces the child's own semantics with one button label.
  final String? semanticLabel;
  final AzGlassTier tier;
  final Color? accent;
  final EdgeInsetsGeometry padding;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final body = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AzGlassSurface(
        tier: tier,
        accent: accent,
        padding: padding,
        height: height,
        child: child,
      ),
    );
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: semanticLabel,
      excludeSemantics: semanticLabel != null,
      child: body,
    );
  }
}

/// A round glass button holding an icon or a mark: the + launcher trigger.
///
/// [anchorKey] tags the physical circle so a host can measure it (the
/// launcher overlay anchors to it). [onTap] is optional: a host with its own
/// gesture and semantics contract (the launcher trigger) wraps this instead.
class AzGlassIconButton extends StatelessWidget {
  const AzGlassIconButton({
    super.key,
    required this.child,
    required this.size,
    this.onTap,
    this.semanticLabel,
    this.anchorKey,
    this.tier = AzGlassTier.full,
    this.accent,
    this.vivid = false,
  });

  final Widget child;
  final double size;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final Key? anchorKey;
  final AzGlassTier tier;
  final Color? accent;

  /// The accent is the glass (see [AzGlassStyle.resolve]).
  final bool vivid;

  @override
  Widget build(BuildContext context) {
    final circle = _circle();
    if (onTap == null) return circle;
    return Semantics(
      button: true,
      label: semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: circle,
      ),
    );
  }

  Widget _circle() {
    return SizedBox(
      key: anchorKey,
      width: size,
      height: size,
      child: AzGlassSurface(
        tier: tier,
        accent: accent,
        vivid: vivid,
        borderRadius: AzRadius.brPill,
        child: Center(child: child),
      ),
    );
  }
}
