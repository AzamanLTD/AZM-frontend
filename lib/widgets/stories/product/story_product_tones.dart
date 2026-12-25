// =============================================================================
// AZAMAN — A PRODUCT ON A STORY: ITS COLOURS AND WORDS
//
// The colours the sheet uses for one shop, how a price and the stock are said,
// and the small mark in the story row. On the story itself a product has no
// colours of its own: it is a picture (story_product_photo.dart).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/models/shared_bill_models.dart' show ghsOrDash;
import 'package:azaman/models/story_shop.dart';
import 'package:azaman/theme/merchant_identity.dart';

/// The colours of one shop's products on a story.
@immutable
class StoryProductTones {
  const StoryProductTones._({
    required this.paperInk,
    required this.shop,
    required this.shopInk,
  });

  /// [accent] is the shop's own colour; without one its vertical's is used.
  factory StoryProductTones.of({
    Color? accent,
    String? vertical,
    required bool dark,
  }) {
    final paper = dark ? const Color(0xFF141414) : Colors.white;
    var shop =
        accent ??
        PortholeVertical.values
            .where((v) => v.wire != null && v.wire == vertical)
            .firstOrNull
            ?.color ??
        const Color(0xFF4A4A4F);
    // A white shop on white paper, or a black one on black, keeps two tones.
    if (_contrast(shop, paper) < 1.3) {
      shop = Color.lerp(shop, dark ? Colors.white : Colors.black, 0.16)!;
    }
    return StoryProductTones._(
      paperInk: dark ? Colors.white : Colors.black,
      shop: shop,
      shopInk: merchantInk(shop),
    );
  }

  final Color paperInk;
  final Color shop;
  final Color shopInk;

  static double _contrast(Color a, Color b) {
    final x = a.computeLuminance() + .05, y = b.computeLuminance() + .05;
    return x > y ? x / y : y / x;
  }
}

/// "One left", "3 left", or null when the server does not say.
String? storyStockWords(StoryShopItem item) => switch (item.stockLeft) {
  null => null,
  1 => 'One left',
  final left => '$left left',
};

/// What is said at the top of the story, small: that it is gone, or how many
/// are left when the server says they are few. Closed, held and the price are
/// for the sheet.
String? storyTopWords(StoryShopItem item) => switch (item.state) {
  StoryShopState.soldOut || StoryShopState.itemGone => storyItemNotice(item),
  _ => storyStockWords(item),
};

/// The price as it is read, with what follows it for a room or a trip.
String storyPriceWords(StoryShopItem item) {
  final price = ghsOrDash(item.priceGhs);
  return switch (item.kind) {
    StoryShopItemKind.room when item.priceGhs != null => '$price a night',
    StoryShopItemKind.trip when item.priceGhs != null => 'from $price',
    _ => price,
  };
}

/// Says in the story row that a story has something for sale: a small bag, as
/// quiet as the play mark on a video.
class StorySellingMark extends StatelessWidget {
  const StorySellingMark({super.key, this.size = 18});

  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      key: const ValueKey('story-selling-mark'),
      width: size,
      height: size,
      decoration: ShapeDecoration(
        color: Colors.black.withValues(alpha: 0.45),
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(size * 0.6),
        ),
      ),
      child: Icon(
        HugeIconsStroke.shoppingBag01,
        size: size * 0.6,
        color: Colors.white,
      ),
    ),
  );
}
