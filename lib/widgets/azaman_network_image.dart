import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/providers/data_use_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/utils/picture_size.dart';
import 'package:azaman/visual/az_vertical_art.dart';
import 'package:azaman/widgets/az_squircle.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// Drop-in replacement for CachedNetworkImage that ALWAYS constrains decode
/// resolution to the actual display size. This is the single biggest image
/// performance fix available in this codebase.
///
/// Accepts the same placeholder/errorWidget builder signatures as
/// CachedNetworkImage so migration is a simple name swap + import change.
/// When [width]/[height] are provided, they're used to compute memCacheWidth/
/// memCacheHeight (× devicePixelRatio). When not provided, LayoutBuilder
/// reads parent constraints at runtime.
///
/// The download is sized too: a Cloudinary picture is asked for at the width
/// it is decoded at ([sizedPictureUrl]), not at the size the camera made. If
/// that copy cannot be fetched the original is tried before the picture is
/// called missing.
///
/// Placeholder and fallback read AzamanColors from the live theme, never M3
/// fallback roles, so a failed load can never leak framework lavender.
class AzamanNetworkImage extends ConsumerWidget {
  final String? imageUrl;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final Widget Function(BuildContext, String)? placeholder;
  final Widget Function(BuildContext, String, Object)? errorWidget;

  /// Optional cache manager passthrough (defaults to the manager
  /// CachedNetworkImage uses when null — identical to previous behavior).
  /// Lets tests feed REAL local files through the same render path.
  final BaseCacheManager? cacheManager;

  /// The width to ask for, in logical pixels, when the box does not say it: a
  /// box that changes while the picture loads, or a story that can be pinched
  /// larger. One width means one download.
  final double? requestWidth;

  /// Set where a person zooms in. The original is downloaded and decoded
  /// whole, over a light copy that shows at once.
  final bool fullSize;

  /// What the picture shows, read aloud. Leave it out where the words beside
  /// the picture already say it: the picture is then passed over in silence,
  /// with its placeholder and its fallback. Give one wherever the picture is
  /// the content, or where [errorWidget] has words of its own.
  final String? semanticLabel;

  const AzamanNetworkImage({
    super.key,
    required this.imageUrl,
    this.cacheManager,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.placeholder,
    this.errorWidget,
    this.requestWidth,
    this.fullSize = false,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    final less = ref.watch(fetchLessProvider);
    // "As wide as you can" is not a size to decode at: the parent knows it.
    if ((width?.isFinite ?? false) && (height?.isFinite ?? false)) {
      return _buildImage(context, colors, less, width!, height!);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        double settle(double? asked, double available) =>
            asked != null && asked.isFinite
            ? asked
            : available.isFinite
            ? available
            : 400.0;
        final resolvedW = settle(width, constraints.maxWidth);
        final resolvedH = settle(height, constraints.maxHeight);
        return _buildImage(context, colors, less, resolvedW, resolvedH);
      },
    );
  }

  Widget _buildImage(
    BuildContext context,
    AzamanColors colors,
    bool less,
    double w,
    double h,
  ) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final decode = requestWidth != null
        ? (width: (requestWidth! * dpr).round(), height: null)
        : decodeSizeFor(fit: fit, width: w, height: h, dpr: dpr);

    Widget image;
    if (imageUrl == null || imageUrl!.isEmpty) {
      image = _fallback(colors, w, h);
    } else if (isArtUrl(imageUrl)) {
      // Our own art ("art:eat:3"): drawn locally, no network.
      image = SizedBox(
        width: width,
        height: height,
        child: azArtFromUrl(imageUrl, fit: fit) ?? _fallback(colors, w, h),
      );
    } else {
      final url = imageUrl!;
      final missing = errorWidget ?? (_, __, ___) => _fallback(colors, w, h);
      final waiting = placeholder ?? (_, __) => _shimmerBlock(colors, w, h);
      // A height-only decode still needs a width to ask for; the height with
      // room for a wide photo covers it.
      final sized = sizedPictureUrl(
        url,
        decode.width ?? decode.height! * 1.5,
        less: less,
      );
      CachedNetworkImage draw(
        String from, {
        required Widget Function(BuildContext, String, Object) onError,
      }) => CachedNetworkImage(
        cacheManager: cacheManager,
        imageUrl: from,
        httpHeaders: from == url ? null : kPictureHeaders,
        width: width,
        height: height,
        fit: fit,
        memCacheWidth: decode.width,
        memCacheHeight: decode.height,
        fadeInDuration: MotionTokens.control,
        placeholder: waiting,
        errorWidget: onError,
      );
      Widget light() => sized == url
          ? draw(url, onError: missing)
          : draw(sized, onError: (_, __, ___) => draw(url, onError: missing));
      // Saving data, the original is not fetched even to look closer.
      image = fullSize && !(less && sized != url)
          ? CachedNetworkImage(
              cacheManager: cacheManager,
              imageUrl: url,
              width: width,
              height: height,
              fit: fit,
              memCacheWidth: kFullPictureWidth,
              fadeInDuration: MotionTokens.control,
              // Nothing lighter to show first when the original is all there
              // is; asking for it twice would only decode it twice.
              placeholder: sized == url ? waiting : (_, __) => light(),
              errorWidget: missing,
            )
          : light();
    }

    final shown = borderRadius != null
        ? ClipRRect(borderRadius: borderRadius!, child: image)
        : image;
    return semanticLabel == null
        ? ExcludeSemantics(child: shown)
        : Semantics(image: true, label: semanticLabel, child: shown);
  }

  /// How large to decode a picture shown in a [width] x [height] box.
  ///
  /// Flutter treats a decode size with BOTH sides set as an exact target
  /// (like BoxFit.fill): the bitmap is warped to the box before the fit is
  /// applied, so a 4:3 photo in a square tile came out stretched. Only
  /// BoxFit.fill may set both. Every other fit sets one side so the aspect
  /// ratio of the photo survives, and cover over-decodes a little (1.5x the
  /// longer side) so a photo wider or taller than the box is not upscaled soft.
  @visibleForTesting
  static ({int? width, int? height}) decodeSizeFor({
    required BoxFit fit,
    required double width,
    required double height,
    required double dpr,
  }) {
    final w = (width * dpr).round();
    final h = (height * dpr).round();
    switch (fit) {
      case BoxFit.fill:
        return (width: w, height: h);
      case BoxFit.fitHeight:
        return (width: null, height: h);
      case BoxFit.cover:
        final side = ((width > height ? width : height) * dpr * 1.5).round();
        return (width: side, height: null);
      case BoxFit.fitWidth:
      case BoxFit.contain:
      case BoxFit.none:
      case BoxFit.scaleDown:
        return (width: w, height: null);
    }
  }

  Widget _shimmerBlock(AzamanColors colors, double w, double h) => Container(
    width: width ?? w,
    height: height ?? h,
    color: colors.softSurface,
  );

  Widget _fallback(AzamanColors colors, double w, double h) => Container(
    width: width ?? w,
    height: height ?? h,
    color: colors.softSurface,
    child: Icon(
      HugeIconsStroke.image01,
      size: (w * 0.35).clamp(16.0, 48.0),
      color: colors.textTertiary,
    ),
  );
}

/// A person's or a store's picture in the house squircle. [fallback] (initials or an
/// icon) shows while it loads, when there is none, and when it cannot be
/// fetched, so a missing picture never leaves an empty box.
class AzamanRoundPicture extends StatelessWidget {
  const AzamanRoundPicture({
    super.key,
    required this.imageUrl,
    required this.radius,
    required this.fallback,
    this.backgroundColor,
  });

  final String? imageUrl;
  final double radius;
  final Widget fallback;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl?.trim() ?? '';
    final empty = Center(child: fallback);
    return AzSquircle(
      side: radius * 2,
      color: backgroundColor ?? Theme.of(context).colorScheme.primaryContainer,
      child: url.isEmpty
          ? fallback
          : AzamanNetworkImage(
              imageUrl: url,
              width: radius * 2,
              height: radius * 2,
              placeholder: (_, __) => empty,
              errorWidget: (_, __, ___) => empty,
            ),
    );
  }
}
