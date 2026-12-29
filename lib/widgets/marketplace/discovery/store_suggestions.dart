import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/browse/store_interests.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/safety/blocked_people.dart';
import 'package:azaman/widgets/azaman_network_image.dart';

/// This uses only the marketplace results the person has already loaded.
/// No requests for more stores, locations, promotions or tracking.
class StoreSuggestions extends ConsumerWidget {
  const StoreSuggestions({super.key, required this.store});

  final BusinessProfile store;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final interests = ref.watch(storeInterestsProvider);
    final account = ref.watch(storeInterestAccountProvider);
    if (!interests.enabled || account == null) return const SizedBox.shrink();
    final catalogue = ref.watch(businessSearchProvider);
    if (catalogue.query.isNotEmpty ||
        catalogue.error != null ||
        catalogue.isLoading) {
      return const SizedBox.shrink();
    }
    final blocked = ref.watch(blockedPeopleProvider.select((s) => s.known));
    final others = interests.suggestions(
      store,
      catalogue.results,
      account,
      blocked,
    );
    if (others.isEmpty) return const SizedBox.shrink();
    final eat = store.category == 'FOOD_BEVERAGE';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Semantics(
                header: true,
                child: Text(
                  eat ? 'Other places to eat' : 'Other shops to explore',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
            for (final other in others)
              ListTile(
                key: ValueKey('suggestion-${other.id}'),
                minTileHeight: 56,
                leading: other.logoUrl?.isNotEmpty == true
                    ? AzamanNetworkImage(
                        imageUrl: other.logoUrl!,
                        width: 40,
                        height: 40,
                        borderRadius: BorderRadius.circular(14),
                      )
                    : Icon(
                        eat
                            ? HugeIconsStroke.restaurant01
                            : HugeIconsStroke.shoppingBag01,
                      ),
                title: Text(
                  other.businessName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(HugeIconsStroke.arrowRight01, size: 20),
                onTap: () =>
                    context.push(AzRoutes.businessProfile(other.bizId)),
              ),
          ],
        ),
      ),
    );
  }
}
