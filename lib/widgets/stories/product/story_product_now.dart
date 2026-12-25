// =============================================================================
// AZAMAN — A PRODUCT ON A STORY: WHAT IS TRUE NOW
//
// The feed already says what a story sells, so its words are there at once.
// The server is asked again as the story opens, and what it says replaces what
// the feed said. If that answer does not come, the feed's stays, and the sheet
// asks once more before anything is bought.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/story_model.dart';
import 'package:azaman/models/story_shop.dart';
import 'package:azaman/utils/picture_size.dart';
import 'package:azaman/widgets/stories/product/story_product_tones.dart';

@immutable
class StoryProductNow {
  const StoryProductNow({
    required this.item,
    required this.brand,
    required this.at,
    required this.of,
  });

  /// The thing shown at [part] of [story]. [now] is the server's last answer.
  factory StoryProductNow.at(StoryItem story, int part, StoryShop? now) {
    final offers = story.shownOffers;
    final fed = offers[part.clamp(0, offers.length - 1)];
    return StoryProductNow(
      // One that was taken off sale since stays in view and says so.
      item: now == null
          ? fed
          : now.items
                    .where((i) => i.kind == fed.kind && i.id == fed.id)
                    .firstOrNull ??
                fed.withState(StoryShopState.itemGone),
      brand:
          story.shop ??
          now?.brand ??
          StoryShopBrand(id: story.linkedBizId ?? '', bizId: '', name: ''),
      at: part + 1,
      of: offers.length,
    );
  }

  final StoryShopItem item;
  final StoryShopBrand brand;

  /// "Product [at] of [of]".
  final int at;
  final int of;

  /// Without the shop's own code there is nothing to open yet.
  bool get opens => brand.bizId.isNotEmpty;

  /// Under the poster's name: the shop when that is somebody else's name, and
  /// how many are left when they are few. Null when there is nothing to say.
  String? lineUnder(String poster) {
    final words = [
      if (brand.name.isNotEmpty && brand.name != poster) brand.name,
      ?storyTopWords(item),
    ];
    return words.isEmpty ? null : words.join(' · ');
  }

  String get spoken => [
    item.name,
    storyPriceWords(item),
    ?storyTopWords(item),
    if (of > 1) 'product $at of $of',
    if (brand.name.isNotEmpty) 'from ${brand.name}',
  ].join(', ');
}

/// The picture at an address, at a width in device pixels (replaced in tests).
final storyPictureProvider =
    Provider<ImageProvider Function(String url, num width, {bool less})>(
      (ref) => sizedPictureProvider,
    );
