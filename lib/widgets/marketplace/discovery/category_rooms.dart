import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:azaman/marketplace/mix/mix_models.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/hotel_marketplace_provider.dart';
import 'package:azaman/services/hotel_marketplace_service.dart';
import 'mix_offer_card.dart';

final _details = FutureProvider.autoDispose.family<HotelBusinessDetail, String>(
  (ref, id) => ref.watch(hotelMarketplaceServiceProvider).fetchHotel(id),
);

/// Inventory is separate from the hotel's catalogue. Limit concurrent
/// lookups and keep already loaded rooms visible while paging through hotels.
class CategoryRooms extends ConsumerStatefulWidget {
  const CategoryRooms({
    super.key,
    required this.query,
    required this.bottomPadding,
  });
  final String query;
  final double bottomPadding;
  @override
  ConsumerState<CategoryRooms> createState() => _CategoryRoomsState();
}

class _CategoryRoomsState extends ConsumerState<CategoryRooms> {
  int limit = 4;
  @override
  Widget build(BuildContext context) {
    final search = ref.watch(businessSearchProvider);
    if (search.error != null && search.results.isEmpty) {
      return Center(
        child: TextButton(
          onPressed: () => ref
              .read(businessSearchProvider.notifier)
              .search(search.query, category: 'HOSPITALITY'),
          child: const Text('Hotels could not load. Retry'),
        ),
      );
    }
    final ids = search.results
        .where(
          (b) => b.category == 'HOSPITALITY' || b.category == 'REAL_ESTATE',
        )
        .map((b) => b.bizId)
        .toSet();
    final offers = <MixOffer>[];
    final failed = <String>[];
    bool loading = search.isLoading || search.isLoadingMore;
    for (final id in ids.take(limit)) {
      final result = ref.watch(_details(id));
      if (result.isLoading) loading = true;
      if (result.hasError) failed.add(id);
      final detail = result.valueOrNull;
      if (detail == null || detail.business.bizId != id) continue;
      final hotel = detail.business;
      for (final room in detail.rooms) {
        if (room.businessProfileId != hotel.id) continue;
        final name = room.displayType;
        if (!'$name ${hotel.businessName} ${room.bedConfig ?? ''} ${room.amenities.join(' ')}'
            .toLowerCase()
            .contains(widget.query.trim().toLowerCase())) {
          continue;
        }
        final rate = room.priceGhs;
        offers.add(
          MixOffer(
            productId: room.id,
            businessId: hotel.id,
            bizId: id,
            businessName: hotel.businessName,
            businessCategory: hotel.category,
            businessLogoUrl: hotel.logoUrl,
            name: name,
            imageUrls: room.imageUrls,
            price: rate == null
                ? const MixOfferPrice.unknown()
                : MixOfferPrice.fixedGhs(rate),
            isAvailable: room.isBookable,
          ),
        );
      }
    }
    final more = ids.length > limit || search.hasMore;
    Widget roomAt(int i) => Expanded(
      child: i >= offers.length
          ? const SizedBox.shrink()
          : MixOfferCard(
              productFirst: true,
              nightly: true,
              offer: offers[i],
              onOpenStore: (offer) => context.push(
                Uri(
                  pathSegments: ['', 'business', offer.bizId],
                  queryParameters: {'room': offer.productId},
                ).toString(),
              ),
            ),
    );
    final rows = (offers.length + 1) ~/ 2;
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(16, 8, 16, widget.bottomPadding),
      itemCount: rows + 1,
      itemBuilder: (context, i) {
        if (i < rows) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                roomAt(i * 2),
                const SizedBox(width: 12),
                roomAt(i * 2 + 1),
              ],
            ),
          );
        }
        return Column(
          children: [
            if (loading) const LinearProgressIndicator(),
            if (!loading && offers.isEmpty && failed.isEmpty)
              Text(
                more
                    ? 'No matching rooms in these hotels.'
                    : 'No matching rooms.',
              ),
            if (failed.isNotEmpty)
              TextButton(
                onPressed: () {
                  for (final id in failed) {
                    ref.invalidate(_details(id));
                  }
                },
                child: const Text('Some rooms could not load. Retry'),
              ),
            if (!loading && more)
              TextButton(
                onPressed: () {
                  if (ids.length <= limit) {
                    ref.read(businessSearchProvider.notifier).loadMore();
                  } else {
                    setState(() => limit += 4);
                  }
                },
                child: Text(
                  search.loadMoreError == null
                      ? 'More rooms'
                      : 'More hotels could not load. Retry',
                ),
              ),
          ],
        );
      },
    );
  }
}
