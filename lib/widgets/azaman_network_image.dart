import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/providers/data_use_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/utils/lighter_picture.dart';
import 'package:azaman/visual/az_vertical_art.dart';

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
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    final less = ref.watch(fetchLessProvider);
    if (width != null && height != null) {
      return _buildImage(context, colors, less, width!, height!);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = width ?? constraints.maxWidth;
        final h = height ?? constraints.maxHeight;
        final resolvedW = w.isFinite ? w : 400.0;
        final resolvedH = h.isFinite ? h : 400.0;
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
    final decode = decodeSizeFor(fit: fit, width: w, height: h, dpr: dpr);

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
      Widget picture(
        String url,
        Widget Function(BuildContext, String, Object) onError,
      ) => CachedNetworkImage(
        cacheManager: cacheManager,
        imageUrl: url,
        width: width,
        height: height,
        fit: fit,
        memCacheWidth: decode.width,
        memCacheHeight: decode.height,
        fadeInDuration: MotionTokens.control,
        placeholder: placeholder ?? (_, __) => _shimmerBlock(colors, w, h),
        errorWidget: onError,
      );
      final failed = errorWidget ?? (_, __, ___) => _fallback(colors, w, h);
      final smaller = less ? lighterPictureUrl(imageUrl!, w * dpr) : null;
      image = smaller == null
          ? picture(imageUrl!, failed)
          // The store may refuse to resize: then the picture itself.
          : picture(smaller, (_, __, ___) => picture(imageUrl!, failed));
    }

    return borderRadius != null
        ? ClipRRect(borderRadius: borderRadius!, child: image)
        : image;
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
      Icons.image_outlined,
      size: (w * 0.35).clamp(16.0, 48.0),
      color: colors.textTertiary,
    ),
  );
}
