// =============================================================================
// AZAMAN — STORY VIEWER: A PRODUCT
//
// Puts what a story sells in its frame and keeps it true. The feed already says
// what it sells, so the product is there at once; the server is asked again as
// the story opens, and a new price or "Sold out" replaces what the feed said.
// If that answer does not come, the feed's stays, and the sheet asks once more
// before anything is bought.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/story_model.dart';
import 'package:azaman/models/story_shop.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/story_actions.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/stories/product/story_product_frame.dart';
import 'package:azaman/widgets/stories/product/story_product_sheet.dart';

/// The deep shade of the shop's colour a product hangs on.
class StoryProductGround extends ConsumerWidget {
  const StoryProductGround({super.key, required this.story});

  final StoryItem story;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(storyShopProvider(story.id)).valueOrNull?.brand;
    final brand = story.shop ?? shop;
    return ColoredBox(
      key: const ValueKey('story-product-ground'),
      color: StoryProductTones.of(
        accent: brand?.accent,
        vertical: brand?.vertical,
        dark: ref.watch(themeProvider.select((t) => t.colors.isDark)),
      ).ground,
    );
  }
}

class StoryProductView extends ConsumerStatefulWidget {
  const StoryProductView({
    super.key,
    required this.story,
    required this.tier,
    required this.onPause,
    required this.onResume,
  });

  final StoryItem story;
  final AzTier tier;

  /// The story waits while the choices, or a page they opened, are up, and
  /// while a finger is moving between pictures.
  final VoidCallback onPause;
  final VoidCallback onResume;

  @override
  ConsumerState<StoryProductView> createState() => _StoryProductViewState();
}

class _StoryProductViewState extends ConsumerState<StoryProductView> {
  String? _chosen;
  bool _open = false;

  Future<void> _choices(StoryShopBrand brand, StoryShopItem item) async {
    if (_open) return;
    _open = true;
    AzamanHaptics.selection();
    widget.onPause();
    try {
      await openStoryProduct(
        context,
        ref,
        storyId: widget.story.id,
        brand: brand,
        item: item,
      );
    } finally {
      _open = false;
      if (mounted) widget.onResume();
    }
  }

  @override
  Widget build(BuildContext context) {
    final story = widget.story;
    final now = ref.watch(storyShopProvider(story.id)).valueOrNull;
    // The feed's own items, each as the server tells it now. One that has been
    // taken off sale since stays in view and says so.
    final items = [
      for (final item in story.offers)
        now == null
            ? item
            : now.items
                      .where((i) => i.kind == item.kind && i.id == item.id)
                      .firstOrNull ??
                  item.withState(StoryShopState.itemGone),
    ];
    final lead = items
        .where((i) => i.pictures.contains(story.mediaUrl))
        .firstOrNull;
    final item =
        items.where((i) => i.id == _chosen).firstOrNull ?? lead ?? items.first;
    final brand =
        story.shop ??
        now?.brand ??
        StoryShopBrand(id: story.linkedBizId ?? '', bizId: '', name: '');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AzSpace.xl),
      child: StoryProductFrame(
        brand: brand,
        items: items,
        chosen: item,
        dark: ref.watch(themeProvider.select((t) => t.colors.isDark)),
        notice: now?.noticeFor(item) ?? storyItemNotice(item),
        // A photo the shop took itself leads the first product's pictures.
        firstPicture:
            item.pictures.contains(story.mediaUrl) ||
                (lead == null && item.id == items.first.id)
            ? story.mediaUrl
            : null,
        tier: widget.tier,
        // Without the shop's own code there is nothing to open yet.
        onOpen: brand.bizId.isEmpty ? null : () => _choices(brand, item),
        onChoose: (next) {
          AzamanHaptics.selection();
          setState(() => _chosen = next.id);
        },
        onSwiping: (moving) => moving ? widget.onPause() : widget.onResume(),
      ),
    );
  }
}
