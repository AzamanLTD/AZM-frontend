// =============================================================================
// AZAMAN GLASS — THE BASE SURFACE
//
// Every glass widget is built on [AzGlassSurface]. It is the ONLY place in the
// nav and launcher chrome that creates a backdrop filter: the uniformity guard
// (test/widgets/glass/glass_uniformity_guard_test.dart) fails if those files
// blur anything themselves.
//
// Layers, back to front:
//   1. shadow   short and soft (blur 16, offset 6), painted OUTSIDE the shape
//               only, so it never darkens the glass from underneath
//   2. blur     the backdrop filter (full and frosted tiers only)
//   3. tint     the theme surface colour, translucent (opaque when solid)
//   4. sheen    a soft top highlight (full tier only)
//   5. child
//   6. rim      a 1px edge lit from the top-left, falling away to the
//               bottom-right
//
// Colours come from the active theme (themeProvider). A caller may pass an
// [accent] colour (a theme colour, never a literal) to wash the glass with it.
// =============================================================================

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_elevation.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/widgets/glass/az_glass_tier.dart';

/// The resolved paint values for one glass surface. Public so the glass tests
/// can check the contrast rules without rasterising.
@immutable
class AzGlassStyle {
  const AzGlassStyle({
    required this.tier,
    required this.fill,
    required this.rimLight,
    required this.rimShade,
    required this.sheen,
    required this.shadow,
  });

  final AzGlassTier tier;
  final Color fill;
  final Color rimLight;
  final Color rimShade;

  /// Null when the tier has no sheen.
  final Color? sheen;

  /// Null when the surface casts no shadow.
  final Color? shadow;

  /// Builds the paint values for [tier] from the theme [colors].
  ///
  /// [accent] washes the surface with a theme accent (the nav's active
  /// capsule, the primary launcher rows). [opacity] (0..1) thins the tint of a
  /// translucent tier; a solid surface stays opaque whatever it is given.
  ///
  /// [vivid] makes the accent the glass itself rather than a wash over the
  /// surface colour: the + trigger, whose mark is drawn in `onAccent` and
  /// needs the accent behind it to stay legible.
  factory AzGlassStyle.resolve({
    required AzamanColors colors,
    required AzGlassTier tier,
    required bool highContrast,
    Color? accent,
    bool vivid = false,
    double opacity = 1,
    bool castShadow = true,
  }) {
    final dark = colors.isDark;
    final base = dark ? colors.card : colors.surface;
    final isVivid = vivid && accent != null;
    final washed = accent == null
        ? base
        : isVivid
        ? accent
        : Color.alphaBlend(accent.withValues(alpha: dark ? 0.22 : 0.16), base);

    final Color fill;
    switch (tier) {
      case AzGlassTier.full:
        final a = isVivid ? 0.90 : (dark ? 0.70 : 0.66);
        fill = washed.withValues(alpha: a * opacity);
      case AzGlassTier.frosted:
        final a = isVivid ? 0.94 : (dark ? 0.80 : 0.78);
        fill = washed.withValues(alpha: a * opacity);
      case AzGlassTier.solid:
        fill = washed.withValues(alpha: 1);
    }

    // The rim. Translucent tiers catch the light on the top-left; a solid
    // surface needs a real edge instead, and high contrast a stronger one.
    final Color rimLight;
    final Color rimShade;
    if (tier == AzGlassTier.solid) {
      final edge = highContrast
          ? colors.textSecondary
          : (accent?.withValues(alpha: 0.55) ?? colors.border);
      rimLight = edge;
      rimShade = edge;
    } else if (isVivid) {
      // Light catching the edge of coloured glass.
      rimLight = const Color(0xFFFFFFFF).withValues(alpha: 0.45);
      rimShade = const Color(0xFF000000).withValues(alpha: 0.12);
    } else {
      rimLight = accent != null
          ? accent.withValues(alpha: dark ? 0.55 : 0.45)
          : AzElevation.rimHighlight(dark);
      rimShade = accent != null
          ? accent.withValues(alpha: dark ? 0.22 : 0.20)
          : (dark
                ? AzElevation.rimShade(dark)
                : colors.border.withValues(alpha: 0.9));
    }

    // The sheen is light falling on the top of the glass: a white highlight
    // whose strength depends on the mode, never a skin colour.
    final sheen = tier == AzGlassTier.full
        ? const Color(
            0xFFFFFFFF,
          ).withValues(alpha: isVivid ? 0.22 : (dark ? 0.07 : 0.40))
        : null;

    final shadow = castShadow
        ? const Color(0xFF000000).withValues(alpha: dark ? 0.40 : 0.10)
        : null;

    return AzGlassStyle(
      tier: tier,
      fill: fill,
      rimLight: rimLight,
      rimShade: rimShade,
      sheen: sheen,
      shadow: shadow,
    );
  }
}

/// A free outline for glass that is not a rounded box: the bottom bar, whose
/// one bubble swells around the launcher and stretches into its preview.
/// Two outlines that are equal draw the same path.
@immutable
abstract class AzGlassOutline {
  const AzGlassOutline();

  Path pathFor(Size size);
}

/// The base glass surface. See the file header for the layer order.
class AzGlassSurface extends ConsumerWidget {
  const AzGlassSurface({
    super.key,
    required this.child,
    this.tier = AzGlassTier.full,
    this.borderRadius = AzRadius.brPill,
    this.accent,
    this.vivid = false,
    this.opacity = 1,
    this.backdrop = true,
    this.castShadow = true,
    this.padding = EdgeInsets.zero,
    this.width,
    this.height,
    this.outline,
  });

  final Widget child;

  /// Replaces [borderRadius] when the glass is not a rounded box. The same
  /// tint, rim, blur and shadow follow it.
  final AzGlassOutline? outline;

  /// The tier this surface asks for. It renders solid whenever the tier rule
  /// says so (see [AzGlass.resolve]).
  final AzGlassTier tier;

  final BorderRadius borderRadius;

  /// A theme accent to wash the glass with. Null for plain glass.
  final Color? accent;

  /// See [AzGlassStyle.resolve]: the accent becomes the glass.
  final bool vivid;

  /// Thins the translucent tint (used by the nav's scroll compression).
  final double opacity;

  /// False for glass drawn ON another glass surface (the nav's active
  /// capsule), and for glass that sits in the page itself: it keeps the tint,
  /// rim and sheen but does not blur again. A page affords one live blur, and
  /// none on anything that scrolls (test/performance/live_blur_test.dart).
  final bool backdrop;

  final bool castShadow;
  final EdgeInsetsGeometry padding;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    final resolved = AzGlass.tierOf(context, ref, requested: tier);
    final style = AzGlassStyle.resolve(
      colors: colors,
      tier: resolved,
      highContrast: MediaQuery.highContrastOf(context),
      accent: accent,
      vivid: vivid,
      opacity: opacity,
      castShadow: castShadow,
    );

    Widget body = DecoratedBox(
      decoration: BoxDecoration(color: style.fill),
      child: style.sheen == null
          ? Padding(padding: padding, child: child)
          : DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [style.sheen!, style.sheen!.withValues(alpha: 0)],
                  stops: const [0.0, 0.55],
                ),
              ),
              child: Padding(padding: padding, child: child),
            ),
    );

    body = CustomPaint(
      foregroundPainter: _RimPainter(
        borderRadius: borderRadius,
        outline: outline,
        light: style.rimLight,
        shade: style.rimShade,
      ),
      child: body,
    );

    final blur = switch (resolved) {
      AzGlassTier.full => AzGlass.fullBlur,
      AzGlassTier.frosted => AzGlass.frostedBlur,
      AzGlassTier.solid => 0.0,
    };
    if (backdrop && blur > 0) {
      // Panes inside one BackdropGroup share a single blur of the page.
      body = BackdropFilter.grouped(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: body,
      );
    }

    final free = outline;
    body = free == null
        ? ClipRRect(borderRadius: borderRadius, child: body)
        : ClipPath(clipper: _OutlineClipper(free), child: body);

    if (style.shadow != null) {
      body = CustomPaint(
        painter: _OuterShadowPainter(
          borderRadius: borderRadius,
          outline: outline,
          color: style.shadow!,
        ),
        child: body,
      );
    }

    if (width != null || height != null) {
      body = SizedBox(width: width, height: height, child: body);
    }
    return body;
  }
}

class _OutlineClipper extends CustomClipper<Path> {
  const _OutlineClipper(this.outline);

  final AzGlassOutline outline;

  @override
  Path getClip(Size size) => outline.pathFor(size);

  @override
  bool shouldReclip(_OutlineClipper old) => old.outline != outline;
}

/// The 1px rim: light on the top-left, falling away to the bottom-right.
class _RimPainter extends CustomPainter {
  _RimPainter({
    required this.borderRadius,
    required this.light,
    required this.shade,
    this.outline,
  });

  final BorderRadius borderRadius;
  final AzGlassOutline? outline;
  final Color light;
  final Color shade;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = borderRadius.toRRect(rect).deflate(0.5);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [light, shade],
      ).createShader(rect);
    final free = outline;
    if (free == null) {
      canvas.drawRRect(rrect, paint);
    } else {
      canvas.drawPath(free.pathFor(size), paint..strokeWidth = 1.6);
    }
  }

  @override
  bool shouldRepaint(_RimPainter old) =>
      old.light != light ||
      old.shade != shade ||
      old.outline != outline ||
      old.borderRadius != borderRadius;
}

/// A short soft shadow painted only OUTSIDE the shape. A plain BoxShadow is
/// drawn under the whole box, and translucent glass would show it through
/// its own tint as a grey smudge.
class _OuterShadowPainter extends CustomPainter {
  _OuterShadowPainter({
    required this.borderRadius,
    required this.color,
    this.outline,
  });

  final BorderRadius borderRadius;
  final AzGlassOutline? outline;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shape =
        outline?.pathFor(size) ??
        (Path()..addRRect(borderRadius.toRRect(rect)));
    const reach = AzGlass.shadowBlur * 2 + AzGlass.shadowOffsetY;
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(rect.inflate(reach))
      ..addPath(shape, Offset.zero);
    canvas.save();
    canvas.clipPath(outside);
    canvas.drawPath(
      shape.shift(const Offset(0, AzGlass.shadowOffsetY)),
      Paint()
        ..color = color
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          Shadow.convertRadiusToSigma(AzGlass.shadowBlur),
        ),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OuterShadowPainter old) =>
      old.color != color ||
      old.outline != outline ||
      old.borderRadius != borderRadius;
}
