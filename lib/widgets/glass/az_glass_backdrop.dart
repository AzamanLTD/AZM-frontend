// =============================================================================
// AZAMAN GLASS — THE BARE BACKDROP BLUR
//
// [AzGlassSurface] paints the whole pane: blur, tint, sheen and rim. Some
// surfaces already own their fill and only need the blur behind it: the sheet
// shell (an opaque Material), the notification panel, and the dimmed scrims
// behind the card selector and the P2P flip card. They use [AzGlassBackdrop].
//
// It applies the same tier rule as every other glass widget:
//
//   full / frosted  a backdrop blur at the caller's [sigma]
//   solid           no backdrop filter at all (Reduce effects, high contrast)
//
// A caller whose fill is translucent should switch to an opaque fill at the
// solid tier, or it would read as a flat tint over sharp content. [builder]
// hands it the resolved tier for exactly that.
//
// The caller still owns the clip: a backdrop filter blurs everything inside
// its clip, so wrap this in the same ClipRRect/ClipRect the surface uses.
//
// Unlike the other glass widgets, this one also builds outside a
// ProviderScope (a widget test that pumps a bare card). There it cannot read
// "Reduce effects", so only high contrast can force the solid tier. In the
// app there is always a scope and the full rule applies.
// =============================================================================

import 'dart:ui' show ImageFilter;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/widgets/glass/az_glass_tier.dart';

class AzGlassBackdrop extends StatelessWidget {
  /// Blurs behind [child] at [sigma], or not at all when solid.
  const AzGlassBackdrop({
    super.key,
    required this.sigma,
    required Widget this.child,
    this.tier = AzGlassTier.full,
  }) : builder = null;

  /// Like the default constructor, but the child is built for the resolved
  /// tier, so a translucent fill can turn opaque at the solid tier.
  const AzGlassBackdrop.builder({
    super.key,
    required this.sigma,
    required Widget Function(BuildContext context, AzGlassTier tier)
    this.builder,
    this.tier = AzGlassTier.full,
  }) : child = null;

  /// Blur sigma at the translucent tiers. Zero or less draws no filter.
  final double sigma;

  /// The tier this backdrop asks for. Solid whenever the tier rule says so.
  final AzGlassTier tier;

  final Widget? child;
  final Widget Function(BuildContext context, AzGlassTier tier)? builder;

  @override
  Widget build(BuildContext context) {
    final hasScope =
        context
            .getElementForInheritedWidgetOfExactType<
              UncontrolledProviderScope
            >() !=
        null;
    if (!hasScope) {
      return _paint(
        context,
        AzGlass.resolve(
          requested: tier,
          reduceEffects: false,
          highContrast: MediaQuery.highContrastOf(context),
        ),
      );
    }
    return Consumer(
      builder: (context, ref, _) =>
          _paint(context, AzGlass.tierOf(context, ref, requested: tier)),
    );
  }

  Widget _paint(BuildContext context, AzGlassTier resolved) {
    final body = builder?.call(context, resolved) ?? child!;
    if (resolved == AzGlassTier.solid || sigma <= 0) return body;
    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
      child: body,
    );
  }
}
