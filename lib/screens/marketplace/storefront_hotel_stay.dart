// =============================================================================
// STOREFRONT HOTEL STAY — what a hotel's store page shows below its header.
//
// A hotel's rooms are not catalogue products: they are the hotel inventory
// the booking flow reads (`GET /marketplace/business/:bizId` → hotelRooms,
// with floor, type, capacity, bed and nightly USDC price). The store page
// reads the SAME inventory and shows it as the stay it is:
//   • the property at a glance (rooms, floors, what it offers);
//   • one card per room type: photo, sleeps, bed, "from GH₵ X / night" when
//     the hotel has confirmed cedi rates (room priceGhs, backend #447; null
//     until one exists), else "from X USDC / night" (the lowest server base
//     price of that type's open rooms — never 0, never converted, "Price
//     unavailable" when none is known), how many are open;
//   • a room-type card → the booking flow on that type (the stay quote is
//     asked for `roomType` only); "Choose dates & room" → the booking flow
//     on every room. The server's stay quote says what is free for those
//     dates and what the stay costs.
// Nothing here books, holds or prices a stay; it only opens the flow that
// does.
//
// The building: the hotel's real floors and rooms (HotelBuildingPicker),
// top floor first. Picking an open room opens the booking flow on that room.
// It is drawn static (each floor scrolls sideways), not as a vertical
// PageView, because it sits in a scrolling page.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/marketplace/store_price.dart' show cediPesewas;
import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/providers/hotel_marketplace_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/marketplace/hotel_building_picker.dart';
import 'package:azaman/widgets/skeleton_loader.dart';

/// The hotel's rooms, as the booking flow reads them.
final storefrontHotelRoomsProvider = FutureProvider.autoDispose
    .family<List<HotelRoom>, String>((ref, bizId) async {
      final detail = await ref
          .watch(hotelMarketplaceServiceProvider)
          .fetchHotel(bizId);
      return detail.rooms;
    });

/// One room type of a hotel, summarised for the store page.
class HotelRoomTypeSummary {
  final String type;
  final List<HotelRoom> rooms;

  const HotelRoomTypeSummary(this.type, this.rooms);

  /// Rooms of this type the hotel has open for booking.
  int get openCount => rooms.where((r) => r.isBookable).length;

  int get maxCapacity =>
      rooms.fold(0, (m, r) => r.capacity > m ? r.capacity : m);

  String? get bed {
    for (final r in rooms) {
      final b = r.bedConfig?.trim();
      if (b != null && b.isNotEmpty) return b;
    }
    return null;
  }

  String? get image {
    for (final r in rooms) {
      final i = r.primaryImage;
      if (i != null && i.trim().isNotEmpty) return i;
    }
    return null;
  }

  /// The lowest server base price among the open rooms (else all rooms),
  /// or null when no room of this type carries a real (> 0) price.
  double? get fromPriceUsdc {
    double? lowest(Iterable<HotelRoom> rs) {
      double? m;
      for (final r in rs) {
        final p = r.basePriceUsdc;
        if (!p.isFinite || p <= 0) continue;
        if (m == null || p < m) m = p;
      }
      return m;
    }

    return lowest(rooms.where((r) => r.isBookable)) ?? lowest(rooms);
  }

  /// The lowest confirmed nightly cedi rate (exact 2dp) among the open
  /// rooms (else all rooms), or null when no room of this type has one.
  String? get fromPriceGhs {
    String? lowest(Iterable<HotelRoom> rs) {
      String? m;
      int? mp;
      for (final r in rs) {
        final p = cediPesewas(r.priceGhs);
        if (p == null || p <= 0) continue;
        if (mp == null || p < mp) {
          mp = p;
          m = r.priceGhs;
        }
      }
      return m;
    }

    return lowest(rooms.where((r) => r.isBookable)) ?? lowest(rooms);
  }

  /// The hotel's own room-type label for this group (what the stay quote's
  /// `roomType` matches), or null when the group mixes labels.
  String? get roomType {
    final labels = rooms.map((r) => r.roomType).toSet();
    return labels.length == 1 ? labels.first : null;
  }

  /// "from GH₵ 450.00 / night" when a cedi rate is known, else
  /// "from 60.00 USDC / night", or "Price unavailable".
  String get priceLabel {
    final ghs = AzMoney.ghsExact(fromPriceGhs);
    if (ghs != null) return 'from $ghs / night';
    final p = fromPriceUsdc;
    return p == null
        ? 'Price unavailable'
        : 'from ${AzMoney.amount(p)} USDC / night';
  }
}

/// Groups rooms by type, cheapest type first: types with a cedi rate by
/// that rate, then types with only a USDC rate, then types with no known
/// price; the server's order is kept within a type.
List<HotelRoomTypeSummary> hotelRoomTypes(List<HotelRoom> rooms) {
  final byType = <String, List<HotelRoom>>{};
  for (final r in rooms) {
    byType.putIfAbsent(r.displayType, () => []).add(r);
  }
  final out = [
    for (final e in byType.entries) HotelRoomTypeSummary(e.key, e.value),
  ];
  int rank(HotelRoomTypeSummary t) => t.fromPriceGhs != null
      ? 0
      : t.fromPriceUsdc != null
      ? 1
      : 2;
  out.sort((a, b) {
    final ra = rank(a), rb = rank(b);
    if (ra != rb) return ra.compareTo(rb);
    if (ra == 0) {
      return cediPesewas(
        a.fromPriceGhs,
      )!.compareTo(cediPesewas(b.fromPriceGhs)!);
    }
    if (ra == 1) return a.fromPriceUsdc!.compareTo(b.fromPriceUsdc!);
    return 0;
  });
  return out;
}

class StorefrontHotelStay extends ConsumerWidget {
  final String bizId;
  final AzamanColors colors;

  /// Opens the booking flow.
  final VoidCallback onBook;

  /// Opens the booking flow on one room type (the hotel's exact label).
  /// Null: a room-type card opens [onBook].
  final ValueChanged<String>? onBookRoomType;

  /// Opens the booking flow on one room picked from the building. Null: the
  /// building is not shown.
  final ValueChanged<HotelRoom>? onBookRoom;

  const StorefrontHotelStay({
    super.key,
    required this.bizId,
    required this.colors,
    required this.onBook,
    this.onBookRoomType,
    this.onBookRoom,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rooms = ref.watch(storefrontHotelRoomsProvider(bizId));
    return Padding(
      key: const Key('storefront-hotel'),
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: rooms.when(
        loading: () => const Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SkeletonBlock(height: 22, width: 160),
            SizedBox(height: 14),
            SkeletonBlock(height: 210),
          ],
        ),
        error: (_, __) => _message(
          icon: Icons.cloud_off_rounded,
          title: 'Couldn\'t load the rooms',
          body: 'Check your connection and try again.',
          action: TextButton(
            onPressed: () =>
                ref.invalidate(storefrontHotelRoomsProvider(bizId)),
            child: Text('Retry', style: TextStyle(color: colors.accent)),
          ),
        ),
        data: (list) => list.isEmpty
            ? _message(
                icon: Icons.bed_outlined,
                title: 'No rooms listed yet',
                body: 'This stay hasn\'t put its rooms on Azaman yet.',
              )
            : _stay(list),
      ),
    );
  }

  Widget _stay(List<HotelRoom> rooms) {
    final types = hotelRoomTypes(rooms);
    final floors = rooms.map((r) => r.floor).whereType<int>().toSet().length;
    final open = rooms.where((r) => r.isBookable).length;
    final amenities = <String>{
      for (final r in rooms)
        for (final a in r.amenities)
          if (a.trim().isNotEmpty) a.trim(),
    }.take(6).toList(growable: false);

    final facts = [
      '${rooms.length} room${rooms.length == 1 ? '' : 's'}',
      if (floors > 1) '$floors floors',
      '$open open for booking',
    ].join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Rooms & suites',
          style: AzText.titleL.copyWith(color: colors.textPrimary),
        ),
        const SizedBox(height: AzSpace.xxs),
        Text(facts, style: AzText.bodyS.copyWith(color: colors.textTertiary)),
        const SizedBox(height: AzSpace.md),
        SizedBox(
          height: 214,
          child: ListView.separated(
            key: const Key('storefront-hotel-types'),
            clipBehavior: Clip.none,
            scrollDirection: Axis.horizontal,
            itemCount: types.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, i) => _typeCard(types[i]),
          ),
        ),
        if (onBookRoom != null) ...[
          const SizedBox(height: AzSpace.lg),
          Text(
            'Pick your room',
            style: AzText.title.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: AzSpace.xxs),
          Text(
            'Every floor and room in the building. Pick one, then your dates.',
            style: AzText.bodyS.copyWith(color: colors.textTertiary),
          ),
          const SizedBox(height: AzSpace.sm),
          HotelBuildingPicker(
            rooms: rooms,
            colors: colors,
            onRoom: onBookRoom!,
          ),
        ],
        if (amenities.isNotEmpty) ...[
          const SizedBox(height: AzSpace.lg),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final a in amenities) _chip(a)],
          ),
        ],
        const SizedBox(height: AzSpace.lg),
        SizedBox(
          height: 52,
          child: FilledButton.icon(
            key: const Key('storefront-hotel-book'),
            onPressed: () {
              AzamanHaptics.selection();
              onBook();
            },
            style: FilledButton.styleFrom(
              backgroundColor: colors.accent,
              foregroundColor: Colors.white,
              shape: const StadiumBorder(),
            ),
            icon: const Icon(Icons.calendar_month_rounded, size: 20),
            label: Text(
              'Choose dates & room',
              style: AzText.bodyL.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        const SizedBox(height: AzSpace.sm),
        Text(
          'You\'ll see which rooms are free and the exact price for your '
          'dates before you pay.',
          textAlign: TextAlign.center,
          style: AzText.caption.copyWith(color: colors.textTertiary),
        ),
      ],
    );
  }

  Widget _typeCard(HotelRoomTypeSummary t) {
    final image = t.image;
    final known = t.fromPriceGhs != null || t.fromPriceUsdc != null;
    final details = [
      'Sleeps ${t.maxCapacity}',
      if (t.bed != null) t.bed!,
    ].join(' · ');
    return SizedBox(
      width: 220,
      child: Material(
        color: colors.surface,
        clipBehavior: Clip.antiAlias,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(AzRadius.xxl * 1.6),
        ),
        child: InkWell(
          key: Key('storefront-hotel-type-${t.type}'),
          onTap: () {
            AzamanHaptics.selection();
            final type = t.roomType;
            final book = onBookRoomType;
            if (type != null && book != null) {
              book(type);
            } else {
              onBook();
            }
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 116,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (image != null)
                      AzamanNetworkImage(imageUrl: image, fit: BoxFit.cover)
                    else
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              colors.accent.withValues(alpha: 0.85),
                              colors.accent.withValues(alpha: 0.45),
                            ],
                          ),
                        ),
                        child: const Center(
                          child: Icon(
                            Icons.king_bed_rounded,
                            size: 40,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    Positioned(
                      left: 10,
                      top: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.45),
                          borderRadius: AzRadius.brPill,
                        ),
                        child: Text(
                          t.openCount == 0
                              ? 'None open'
                              : '${t.openCount} of ${t.rooms.length} open',
                          style: AzText.caption.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.type,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.bodyL.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      details,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.bodyS.copyWith(color: colors.textSecondary),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      t.priceLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.bodyS.copyWith(
                        color: known ? colors.accent : colors.textTertiary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: BoxDecoration(
      color: colors.surface.withValues(alpha: 0.7),
      borderRadius: AzRadius.brPill,
    ),
    child: Text(
      label,
      style: AzText.caption.copyWith(
        color: colors.textSecondary,
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  Widget _message({
    required IconData icon,
    required String title,
    required String body,
    Widget? action,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(AzRadius.xl),
      ),
      child: Column(
        children: [
          Icon(icon, size: 30, color: colors.textTertiary),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: AzText.bodyL.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            body,
            textAlign: TextAlign.center,
            style: AzText.bodyS.copyWith(color: colors.textSecondary),
          ),
          if (action != null) ...[const SizedBox(height: 8), action],
        ],
      ),
    );
  }
}
