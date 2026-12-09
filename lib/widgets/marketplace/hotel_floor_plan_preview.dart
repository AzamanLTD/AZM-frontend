// =============================================================================
// HOTEL FLOOR PLAN PREVIEW — the building on a hotel's marketplace stage.
//
// The hotel's real rooms (GET /marketplace/business/:bizId → hotelRooms, the
// inventory the booking flow reads), drawn by HotelBuildingPicker: each floor
// a room says it is on, top floor first, and rooms with no floor recorded in
// their own row. Nothing is guessed from product names: until the rooms are
// known (loading, an error, a hotel with no rooms) nothing is shown, and the
// stage's "Continue to rooms" still opens the booking flow.
//
// Picking an open room opens the booking flow on that room.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/storefront_hotel_stay.dart'
    show storefrontHotelRoomsProvider;
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/marketplace/hotel_building_picker.dart';

class HotelFloorPlanPreview extends ConsumerWidget {
  /// The hotel's bizId (BIZ-…), as the booking flow reads it.
  final String bizId;
  final AzamanColors colors;

  /// An open room was picked.
  final ValueChanged<HotelRoom> onRoom;

  const HotelFloorPlanPreview({
    super.key,
    required this.bizId,
    required this.colors,
    required this.onRoom,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rooms = ref.watch(storefrontHotelRoomsProvider(bizId)).valueOrNull;
    if (rooms == null || rooms.isEmpty) return const SizedBox.shrink();
    final floors = rooms.map((r) => r.floor).whereType<int>().toSet().length;
    final facts = [
      '${rooms.length} room${rooms.length == 1 ? '' : 's'}',
      if (floors > 1) '$floors floors',
    ].join(' · ');
    return Padding(
      key: const Key('hotel-floor-plan'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Explore the property',
                  style: AzText.titleL.copyWith(color: colors.textPrimary),
                ),
              ),
              Text(
                facts,
                style: AzText.label.copyWith(color: colors.textTertiary),
              ),
            ],
          ),
          const SizedBox(height: 10),
          HotelBuildingPicker(rooms: rooms, colors: colors, onRoom: onRoom),
        ],
      ),
    );
  }
}
