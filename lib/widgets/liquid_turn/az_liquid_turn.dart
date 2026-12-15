// =============================================================================
// AZAMAN — THE LIQUID PAGE TURN, EVERYWHERE THE FIRST-RUN FLOW MOVES
//
// The intro tour turns its pages with a boundary that bulges toward the thumb
// and a band of the member's card colour running just ahead of it
// (lib/screens/intro/intro_liquid_turn.dart). The owner loves it, so the rest
// of the first-run flow now turns the same way:
//
//   [AzLiquidTurnHost]   wraps a screen whose content changes in place (the
//                        conversation's steps): when [turnKey] changes it
//                        keeps a picture of the page it is leaving and turns
//                        it away over the new one.
//   [liquidTurnPage]     a router page whose entrance is the same turn, for
//                        the hand-off from the tour into the conversation.
//
// Motion tiers (plan U.4): Full plays the liquid turn; Lite is a short plain
// fade of the outgoing page; Still, which is reduced motion, shows the new
// page at once. The turn never blocks touches and never reaches screen
// readers: it only paints.
// =============================================================================
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/intro/intro_liquid_turn.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/visual/az_tier.dart';

/// The band colour the tour uses: the member's card colour, brighter in dark.
Color azLiquidBandColor(ThemeProvider theme) {
  final palette = kCardPalettes[theme.cardVariant]!;
  return theme.colors.isDark ? palette.bright : palette.mid;
}

/// Where the bulge of a turn is centred, as a fraction of the height: low on
/// the page, where the thumb pressed the button.
const double kLiquidTurnAnchor = 0.84;

/// The region of the page that is NOT yet turned: everything outside the
/// reveal shape that [inner] (when given) leaves.
class _RemainderClipper extends CustomClipper<Path> {
  const _RemainderClipper({
    required this.progress,
    required this.forward,
    required this.anchorY,
    this.lead = 0,
    this.innerLead,
  });

  final double progress;
  final bool forward;
  final double anchorY;

  /// The outer edge: the page's own reveal plus this much band.
  final double lead;

  /// When set, the clip is the band itself: the outer shape minus the page.
  final double? innerLead;

  @override
  Path getClip(Size size) {
    final rect = Path()..addRect(Offset.zero & size);
    Path shape(double l) => IntroLiquidClipper.shape(
      size,
      progress: progress,
      forward: forward,
      anchorY: anchorY * size.height,
      lead: l,
    );
    final outer = shape(lead);
    if (innerLead == null) {
      return Path.combine(PathOperation.difference, rect, outer);
    }
    return Path.combine(PathOperation.difference, outer, shape(innerLead!));
  }

  @override
  bool shouldReclip(_RemainderClipper old) =>
      old.progress != progress ||
      old.forward != forward ||
      old.anchorY != anchorY ||
      old.lead != lead ||
      old.innerLead != innerLead;
}

/// Turns the page away whenever [turnKey] changes.
class AzLiquidTurnHost extends StatefulWidget {
  const AzLiquidTurnHost({
    super.key,
    required this.turnKey,
    required this.tier,
    required this.bandColor,
    required this.child,
    this.forward = true,
  });

  /// A value that changes when the content moves to its next (or previous)
  /// page. Equal values never turn.
  final Object turnKey;
  final AzTier tier;
  final Color bandColor;

  /// True when going on to the next page (revealed from the right).
  final bool forward;
  final Widget child;

  @override
  State<AzLiquidTurnHost> createState() => _AzLiquidTurnHostState();
}

class _AzLiquidTurnHostState extends State<AzLiquidTurnHost>
    with SingleTickerProviderStateMixin {
  final GlobalKey _boundary = GlobalKey();
  late final AnimationController _c = AnimationController(vsync: this)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _release();
    });
  ui.Image? _snap;
  bool _forward = true;

  @override
  void didUpdateWidget(AzLiquidTurnHost old) {
    super.didUpdateWidget(old);
    if (old.turnKey == widget.turnKey || widget.tier == AzTier.still) return;
    _begin();
  }

  /// Keeps a picture of the page as it was painted last frame, which is the
  /// one being left: this runs before the new content has been laid out.
  void _begin() {
    final box = _boundary.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary || !box.hasSize) return;
    ui.Image? image;
    try {
      final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 2.0);
      image = box.toImageSync(pixelRatio: dpr);
    } catch (_) {
      // A picture that cannot be taken only means no turn this time.
      return;
    }
    _release();
    _forward = widget.forward;
    final full = widget.tier == AzTier.full;
    final tokens = AzMotion.tokens(context);
    setState(() => _snap = image);
    _c
      ..duration = full ? tokens.page : const Duration(milliseconds: 200)
      ..forward(from: 0);
  }

  void _release() {
    final s = _snap;
    if (s == null) return;
    _snap = null;
    // The picture may still be painting this frame; free it after.
    WidgetsBinding.instance.addPostFrameCallback((_) => s.dispose());
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _c.dispose();
    _snap?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AzMotion.tokens(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(key: _boundary, child: widget.child),
        if (_snap != null)
          IgnorePointer(
            child: ExcludeSemantics(
              child: AnimatedBuilder(
                animation: _c,
                builder: (context, _) {
                  final image = _snap;
                  if (image == null) return const SizedBox.shrink();
                  final picture = RawImage(
                    image: image,
                    fit: BoxFit.fill,
                    width: double.infinity,
                    height: double.infinity,
                  );
                  if (widget.tier != AzTier.full) {
                    return Opacity(
                      opacity: (1 - _c.value).clamp(0.0, 1.0),
                      child: picture,
                    );
                  }
                  final p = tokens.standard.transform(_c.value);
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipPath(
                        clipper: _RemainderClipper(
                          progress: p,
                          forward: _forward,
                          anchorY: kLiquidTurnAnchor,
                          lead: IntroLiquidBand.width,
                        ),
                        child: picture,
                      ),
                      ClipPath(
                        clipper: _RemainderClipper(
                          progress: p,
                          forward: _forward,
                          anchorY: kLiquidTurnAnchor,
                          lead: IntroLiquidBand.width,
                          innerLead: 0,
                        ),
                        child: ColoredBox(color: widget.bandColor),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}

/// A router page that enters with the liquid turn: the new page is revealed
/// from the right over the one it replaces, with the band running ahead.
/// Reduced motion is a short plain fade.
CustomTransitionPage<T> liquidTurnPage<T>({
  required LocalKey key,
  required Widget child,
  String? restorationId,
}) {
  return CustomTransitionPage<T>(
    key: key,
    restorationId: restorationId,
    child: child,
    transitionDuration: const Duration(milliseconds: 550),
    reverseTransitionDuration: const Duration(milliseconds: 250),
    transitionsBuilder: (context, animation, secondary, page) {
      if (!AzMotion.of(context).travel) {
        return FadeTransition(opacity: animation, child: page);
      }
      return _LiquidEntrance(animation: animation, child: page);
    },
  );
}

class _LiquidEntrance extends ConsumerWidget {
  const _LiquidEntrance({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = azLiquidBandColor(ref.watch(themeProvider));
    final curve = AzMotion.tokens(context).standard;
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final p = animation.status == AnimationStatus.reverse
            ? 1.0
            : curve.transform(animation.value);
        if (p >= 1 || animation.status == AnimationStatus.reverse) {
          return child;
        }
        return LayoutBuilder(
          builder: (context, box) {
            final anchor = box.maxHeight * kLiquidTurnAnchor;
            return Stack(
              fit: StackFit.expand,
              children: [
                IntroLiquidBand(
                  progress: p,
                  forward: true,
                  anchorY: anchor,
                  color: color,
                ),
                ClipPath(
                  clipper: IntroLiquidClipper(
                    progress: p,
                    forward: true,
                    anchorY: anchor,
                  ),
                  child: child,
                ),
              ],
            );
          },
        );
      },
    );
  }
}
