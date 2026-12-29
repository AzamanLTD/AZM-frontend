// lib/screens/marketplace/saved_businesses_screen.dart
// =============================================================================
// Saved Businesses Screen — the user's wishlist.
// Shows all bookmarked businesses as BusinessCard(tall:false) tiles.
// Swipe-to-remove (Dismissible) lets them clean up the list.
// =============================================================================
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/saved_businesses_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/business_profile_screen.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/azaman_empty_state.dart';
import 'package:azaman/widgets/premium_glass_container.dart';
import 'package:azaman/widgets/animated_rating_stars.dart';
import 'package:azaman/widgets/skeleton_loader.dart';
import 'package:azaman/widgets/marketplace/saved_products_row.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:hugeicons_pro/hugeicons.dart';

// Only request visible tiles. Replacing the account's bookmark notifier also
// drops pending lookups, even if two accounts saved the same business.
final _savedStore = FutureProvider.autoDispose.family<BusinessProfile?, String>(
  (ref, id) {
    ref.watch(savedBusinessesProvider.notifier);
    return ref.watch(businessServiceProvider).getBusinessByBizId(id);
  },
);

class SavedBusinessesScreen extends ConsumerWidget {
  const SavedBusinessesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final saved = ref.watch(savedBusinessesProvider).toList(growable: false);

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.surface,
        elevation: 0,
        iconTheme: IconThemeData(color: colors.textPrimary),
        title: Text(
          'Saved Businesses',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        actions: [
          if (saved.isNotEmpty)
            TextButton(
              onPressed: () {
                AzamanHaptics.toggle();
                ref.read(savedBusinessesProvider.notifier).clear();
              },
              child: Text(
                'Clear all',
                style: TextStyle(color: colors.textTertiary, fontSize: 13),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          const SavedProductsRow(),
          Expanded(
            child: saved.isEmpty
                ? const AzamanEmptyState(
                    icon: HugeIconsStroke.bookmark01,
                    title: 'No saved businesses',
                    subtitle:
                        'Tap the bookmark icon on any business to save it here.',
                  )
                : GridView.builder(
                    padding: const EdgeInsets.all(16),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          childAspectRatio: 0.78,
                        ),
                    itemCount: saved.length,
                    itemBuilder: (context, i) {
                      final bizId = saved[i];
                      return Consumer(
                        key: ValueKey('saved-store-$bizId'),
                        builder: (context, ref, _) {
                          final lookup = _savedStore(bizId);
                          final result = ref.watch(lookup);
                          if (result.isLoading) return const SkeletonBlock();
                          final b = result.asData?.value;
                          return Dismissible(
                            key: ValueKey(bizId),
                            direction: DismissDirection.up,
                            background: Container(
                              decoration: BoxDecoration(
                                color: colors.danger.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 12),
                                  child: Icon(
                                    HugeIconsStroke.delete02,
                                    color: colors.danger,
                                  ),
                                ),
                              ),
                            ),
                            onDismissed: (_) {
                              AzamanHaptics.toggle();
                              ref
                                  .read(savedBusinessesProvider.notifier)
                                  .remove(bizId);
                            },
                            child: b == null
                                ? Center(
                                    child: SingleChildScrollView(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            result.hasError
                                                ? 'Could not load this business'
                                                : 'Business unavailable',
                                            textAlign: TextAlign.center,
                                          ),
                                          Text(
                                            bizId,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          TextButton(
                                            onPressed: () =>
                                                ref.invalidate(lookup),
                                            style: TextButton.styleFrom(
                                              minimumSize: const Size(48, 48),
                                            ),
                                            child: const Text('Retry'),
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                : GestureDetector(
                                    onTap: () => pushWithVerticalTransition(
                                      context,
                                      BusinessProfileScreen(bizId: bizId),
                                    ),
                                    child: PremiumGlassContainer(
                                      blur: 12,
                                      opacity: 0.04,
                                      borderRadius: 16,
                                      padding: const EdgeInsets.all(12),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            flex: 3,
                                            child: Center(
                                              child: b.logoUrl != null
                                                  ? ClipRRect(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            12,
                                                          ),
                                                      child: AzamanNetworkImage(
                                                        imageUrl: b.logoUrl!,
                                                        fit: BoxFit.cover,
                                                        width: double.infinity,
                                                        height: double.infinity,
                                                      ),
                                                    )
                                                  : Container(
                                                      decoration: BoxDecoration(
                                                        color: colors.accent
                                                            .withValues(
                                                              alpha: 0.1,
                                                            ),
                                                        shape: BoxShape.circle,
                                                      ),
                                                      padding:
                                                          const EdgeInsets.all(
                                                            16,
                                                          ),
                                                      child: Icon(
                                                        HugeIconsStroke.store01,
                                                        size: 28,
                                                        color: colors.accent,
                                                      ),
                                                    ),
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                          Text(
                                            b.businessName,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                              color: colors.textPrimary,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          const SizedBox(height: 3),
                                          Row(
                                            children: [
                                              AnimatedRatingStars(
                                                rating: b.averageRating,
                                                size: 10,
                                              ),
                                              const Spacer(),
                                              Icon(
                                                HugeIconsSolid.bookmark01,
                                                size: 14,
                                                color: colors.accent,
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
