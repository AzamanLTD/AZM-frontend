// =============================================================================
// EAT DISH PHOTO — one dish picture for the store page, the menu book and the
// item sheet.
//
// The Photo Studio cut-out comes first: it stands whole on a quiet tile, so
// phone photos read as one tidy menu. A dish with no cut-out shows its first
// photo filling the tile; a dish with neither shows its section's glyph,
// never a stock picture pretending to be the dish.
//
// A dish that cannot be ordered right now is drawn in greys and says why in
// a label on the picture itself, so it is clear before any tap. Corners are
// squircles.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_renders.dart'
    show eatDishKindFor;
import 'package:azaman/visual/az_vertical_art.dart';
import 'package:azaman/widgets/azaman_network_image.dart';

/// The picture a dish leads with and whether it is a Photo Studio cut-out.
({String? url, bool cutout}) eatPhotoOf(BusinessProduct product) {
  final cut = product.cutoutUrl;
  if (cut != null && cut.trim().isNotEmpty) return (url: cut, cutout: true);
  final first = product.primaryImage;
  if (first != null && first.trim().isNotEmpty) {
    return (url: first, cutout: false);
  }
  return (url: null, cutout: false);
}

/// Luminance-only colour matrix: the picture in greys.
const ColorFilter eatGreyscale = ColorFilter.matrix(<double>[
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0, 0, 0, 1, 0, //
]);

/// The dish's picture on its own, filling whatever shape holds it (a tile
/// here, a round plate on the serving table).
class EatDishPicture extends StatelessWidget {
  const EatDishPicture({
    super.key,
    required this.product,
    required this.icon,
    required this.colors,
    required this.height,
    this.greyed = false,
    this.photoFit = BoxFit.cover,
  });

  final BusinessProduct product;

  /// The section's glyph, for a dish with no picture.
  final IconData icon;
  final AzamanColors colors;
  final double height;
  final bool greyed;
  final BoxFit photoFit;

  @override
  Widget build(BuildContext context) {
    final photo = eatPhotoOf(product);
    final url = photo.url;
    final well = colors.textPrimary.withValues(alpha: 0.05);
    Widget picture;
    final kind = url == null ? eatDishKindFor(product.name) : null;
    if (kind != null) {
      // No photo: an illustration of this KIND of dish on a tile (never a
      // stock picture pretending to be the dish), each tile toned by name.
      picture = AzDishArt(kind: kind, seed: artSeedOf(product.name) % 9);
    } else if (url == null) {
      picture = ColoredBox(
        color: well,
        child: Center(
          child: Icon(icon, size: height * 0.3, color: colors.textTertiary),
        ),
      );
    } else if (photo.cutout) {
      picture = ColoredBox(
        color: well,
        child: Padding(
          padding: EdgeInsets.all(height * 0.06),
          child: AzamanNetworkImage(imageUrl: url, fit: BoxFit.contain),
        ),
      );
    } else {
      picture = AzamanNetworkImage(imageUrl: url, fit: photoFit);
    }
    return greyed
        ? ColorFiltered(colorFilter: eatGreyscale, child: picture)
        : picture;
  }
}

class EatDishPhoto extends StatelessWidget {
  const EatDishPhoto({
    super.key,
    required this.product,
    required this.icon,
    required this.colors,
    required this.width,
    required this.height,
    this.unavailableLabel,
    this.greyed = false,
    this.radius,
  });

  final BusinessProduct product;

  /// The section's glyph, for a dish with no picture.
  final IconData icon;
  final AzamanColors colors;
  final double width;
  final double height;

  /// Why the dish cannot be ordered ("Sold out", "From 07:00"); null when it
  /// can. Draws the picture in greys and prints the label on it.
  final String? unavailableLabel;

  /// Draw in greys without a label (the reason is printed beside it).
  final bool greyed;

  /// Corner radius; defaults to the large radius.
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final off = unavailableLabel != null || greyed;
    final r = radius ?? AzRadius.lg;
    final picture = EatDishPicture(
      product: product,
      icon: icon,
      colors: colors,
      height: height,
      greyed: off,
    );
    return ClipPath(
      clipper: ShapeBorderClipper(
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(r * 2),
        ),
      ),
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            picture,
            if (unavailableLabel != null)
              Positioned(
                left: 6,
                right: 6,
                bottom: 6,
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: Container(
                    key: const Key('eat-dish-unavailable-label'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: colors.textPrimary,
                      borderRadius: BorderRadius.circular(AzRadius.pill),
                    ),
                    child: Text(
                      unavailableLabel!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.caption.copyWith(
                        color: colors.background,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
