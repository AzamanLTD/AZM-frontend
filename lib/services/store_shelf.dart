// =============================================================================
// A business's own shelf, as customers see it, to choose from when it sells
// from a story: its products, and for a hotel its room types, and for a coach
// operator the trips still to leave.
// =============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/models/story_sale.dart';
import 'package:azaman/models/story_shop.dart'
    show StoryShopItemKind, storyAboutLine, storyLeavesWords, storyRoomName;
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/services/marketplace_booking_service.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/hotel_marketplace_service.dart';

/// Pages of fifty read before the list stops growing.
const _maxPages = 10;

StorySaleItem storySaleProduct(BusinessProduct p) => StorySaleItem(
  kind: StoryShopItemKind.product,
  id: p.id,
  name: p.name,
  pictures: [
    for (final url in p.imageUrls)
      if (url.startsWith('https://')) url,
  ],
  priceGhs: p.priceGhs,
  stockLeft: p.stock.left,
  about: storyAboutLine(p.description),
  soldOut: p.soldOut,
  detail: p.soldOut
      ? 'Sold out'
      : p.priceGhs == null
      ? 'No cedi price yet'
      : null,
);

/// Whether the server takes items on a story. An older one would post the
/// photo and drop the items without a word, so it is asked first.
final storySellingProvider = FutureProvider.autoDispose<bool>((ref) async {
  try {
    final res = await ref.watch(apiClientProvider).get('/stories/selling');
    final body = jsonDecode(res.body);
    return body is Map && body['maxItems'] is num;
  } on ApiException catch (e) {
    if (e.statusCode == 404) return false;
    rethrow;
  }
});

/// How many stories with products the business may still post today. Null when
/// the server does not say or could not be asked: then nothing is said, and the
/// server decides when one is posted.
final storySellingTodayProvider = FutureProvider.autoDispose
    .family<StorySellingToday?, String>((ref, businessId) async {
      try {
        final res = await ref
            .watch(apiClientProvider)
            .get(
              '/stories/selling?businessProfileId='
              '${Uri.encodeQueryComponent(businessId)}',
            );
        final body = jsonDecode(res.body);
        return body is Map ? StorySellingToday.fromJson(body['today']) : null;
      } catch (_) {
        return null;
      }
    });

/// The time now, for the shop's day (pinned in tests).
final storyDayClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// The signed-in member's own business when it can sell from a story, else
/// null. It is only ever an offer: the server decides who may post.
final storySellerProvider = Provider.autoDispose<BusinessProfile?>((ref) {
  final mine = ref.watch(myBusinessProvider.select((b) => b.profile));
  if (mine == null || mine.isSuspended) return null;
  return ref.watch(storySellingProvider).valueOrNull == true ? mine : null;
});

final storeShelfProvider = FutureProvider.autoDispose
    .family<List<StorySaleItem>, ({String id, String bizId, String category})>((
      ref,
      shop,
    ) async {
      final service = ref.watch(businessServiceProvider);
      final items = <StorySaleItem>[];
      if (shop.category == 'HOSPITALITY') {
        final hotel = await HotelMarketplaceService(
          apiClient: ref.watch(apiClientProvider),
        ).fetchHotel(shop.bizId);
        final types = <String>{};
        for (final room in hotel.rooms) {
          // One room stands for its type.
          if (!types.add(room.roomType)) continue;
          items.add(
            StorySaleItem(
              kind: StoryShopItemKind.room,
              id: room.id,
              name: storyRoomName(room.roomType),
              pictures: [
                for (final url in room.imageUrls)
                  if (url.startsWith('https://')) url,
              ],
              priceGhs: room.priceGhs,
              detail: room.priceGhs == null ? 'No cedi price yet' : null,
              about: room.capacity > 0
                  ? 'For ${room.capacity} ${room.capacity == 1 ? 'guest' : 'guests'}'
                  : null,
            ),
          );
        }
      }
      if (shop.category == 'LOGISTICS') {
        final trips = await ref
            .watch(marketplaceBookingServiceProvider)
            .listTrips(businessProfileId: shop.id);
        final now = DateTime.now();
        for (final trip in trips) {
          if (trip.status != TripStatus.scheduled ||
              !trip.departureAt.isAfter(now)) {
            continue;
          }
          final picture = trip.vehicleImageUrl ?? '';
          final leaves = storyLeavesWords(trip.departureAt);
          items.add(
            StorySaleItem(
              kind: StoryShopItemKind.trip,
              id: trip.id,
              name: '${trip.origin} to ${trip.destination}',
              pictures: [if (picture.startsWith('https://')) picture],
              priceGhs: trip.fareGhs,
              detail: leaves,
              about: leaves,
            ),
          );
        }
      }
      String? cursor;
      for (var page = 0; page < _maxPages; page++) {
        final result = await service.getBusinessProducts(
          shop.bizId,
          limit: 50,
          cursor: cursor,
        );
        items.addAll(result.products.map(storySaleProduct));
        cursor = result.nextCursor;
        if (!result.hasMore || cursor == null) break;
      }
      return items;
    });
