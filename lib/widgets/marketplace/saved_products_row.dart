// =============================================================================
// The products a member saved, above the businesses they saved. Each shows its
// price and state as they are now. One that is no longer on offer says so and
// can be taken off. Nothing is drawn while there are none, or on a server that
// does not keep them.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/story_shop.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/business_profile_screen.dart';
import 'package:azaman/services/story_actions.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/stories/product/story_product_tones.dart'
    show storyPriceWords;

class SavedProductsRow extends ConsumerWidget {
  const SavedProductsRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final read = ref.watch(savedProductsProvider);
    if (read.hasError && !read.isLoading) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Your saved products did not load.',
                style: AzText.body.copyWith(color: colors.textSecondary),
              ),
            ),
            TextButton(
              onPressed: () => ref.invalidate(savedProductsProvider),
              child: const Text('Try again'),
            ),
          ],
        ),
      );
    }
    final saved = read.valueOrNull ?? const <SavedProduct>[];
    if (saved.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AzSpace.lg,
            AzSpace.lg,
            AzSpace.lg,
            AzSpace.sm,
          ),
          child: Semantics(
            header: true,
            child: Text(
              'Products',
              style: AzText.title.copyWith(color: colors.textPrimary),
            ),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [for (final one in saved) _card(context, ref, one)],
          ),
        ),
      ],
    );
  }

  Widget _card(BuildContext context, WidgetRef ref, SavedProduct one) {
    final colors = ref.watch(themeProvider).colors;
    final (:item, :shop) = one;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final open = shop == null
        ? null
        : () => Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => BusinessProfileScreen(
                bizId: shop.bizId,
                initialProductId: item.id,
              ),
            ),
          );
    return Padding(
      padding: const EdgeInsets.only(right: AzSpace.md),
      child: SizedBox(
        width: 124,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              button: open != null,
              onTap: open,
              label: item.name,
              excludeSemantics: true,
              child: GestureDetector(
                key: ValueKey('saved-product-${item.id}'),
                onTap: open,
                child: Opacity(
                  opacity: item.state == StoryShopState.ready ? 1 : 0.5,
                  child: ChatAvatar(
                    imageUrl: item.imageUrl,
                    name: item.name,
                    size: 124,
                  ),
                ),
              ),
            ),
            const SizedBox(height: AzSpace.xs),
            Text(
              item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AzText.body.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    storyItemNotice(item) ?? storyPriceWords(item),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AzText.bodyS.copyWith(color: colors.textSecondary),
                  ),
                ),
                IconButton(
                  tooltip: 'Remove ${item.name} from saved',
                  icon: Icon(
                    HugeIconsSolid.bookmark02,
                    size: 20,
                    color: colors.accent,
                  ),
                  onPressed: () async {
                    try {
                      await ref
                          .read(storyActionsProvider)
                          .saveProduct(item.id, save: false);
                      ref.invalidate(savedProductsProvider);
                    } on StoryActionFailure catch (e) {
                      messenger?.showSnackBar(
                        azMessage(e.message, kind: AzMessageKind.problem),
                      );
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
