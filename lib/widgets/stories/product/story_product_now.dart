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
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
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

/// Whether the dot that shows a product can be tapped has been seen. It lasts
/// as long as the stories stay open.
class StoryTapHint {
  String? _owner;
  bool _over = false;

  /// The first product shown has it, for as long as it stays on screen.
  bool give(String part) => !_over && (_owner ??= part) == part;

  /// [part] of a story is on screen now.
  void at(String part) {
    if (_owner != null && _owner != part) _over = true;
  }
}

final storyTapHintProvider = Provider.autoDispose<StoryTapHint>(
  (ref) => StoryTapHint(),
);

/// What the product is, where a friend's caption would be, when the shop wrote
/// nothing.
class StoryProductWords extends StatelessWidget {
  const StoryProductWords({super.key, required this.item, this.onTap});

  final StoryShopItem item;

  /// The words belong to the product, so they open it too.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    const shade = [Shadow(blurRadius: 8, color: Colors.black54)];
    return GestureDetector(
      key: const ValueKey('story-product-words'),
      behavior: HitTestBehavior.opaque,
      // The picture is the button for a screen reader.
      excludeFromSemantics: true,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AzSpace.xl,
          AzSpace.sm,
          AzSpace.xl,
          AzSpace.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AzText.bodyL.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                shadows: shade,
              ),
            ),
            if (item.about != null)
              Text(
                item.about!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AzText.body.copyWith(
                  color: Colors.white.withValues(alpha: 0.9),
                  shadows: shade,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
