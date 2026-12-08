// =============================================================================
// HOTEL BUILDING PICKER — the hotel drawn as a building on its store page.
//
// The hotel's real rooms (GET /marketplace/business/:bizId → hotelRooms) laid
// out as the building they are in: the top floor first, down to the ground
// floor, each floor a row of its rooms in number order. Rooms with no floor
// recorded sit in an "Other rooms" row at the bottom. Nothing is invented: a
// floor exists only when a room says it is on it.
//
// A room shows its number, its type and its nightly rate (cedis first, else a
// USDC rate, else "No price"); a room the hotel has not opened for booking is
// shown closed and cannot be picked. Picking an open room opens the booking
// flow on that room, where the stay quote says whether it is free for the
// dates and what the stay costs. Nothing here books or holds a room.
//
// This sits inside a scrolling page, so it does not scroll vertically itself;
// each floor scrolls sideways when it has more rooms than fit.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';

/// One floor of the building: its number (null for rooms with no floor
/// recorded) and its rooms in number order.
class HotelFloor {
  final int? floor;
  final List<HotelRoom> rooms;

  const HotelFloor(this.floor, this.rooms);

  String get label => switch (floor) {
    null => 'Other rooms',
    0 => 'Ground floor',
    _ => 'Floor $floor',
  };

  int get openCount => rooms.where((r) => r.isBookable).length;
}

/// The building, top floor first; rooms with no floor last.
List<HotelFloor> hotelFloors(List<HotelRoom> rooms) {
  final byFloor = <int?, List<HotelRoom>>{};
  for (final r in rooms) {
    byFloor.putIfAbsent(r.floor, () => []).add(r);
  }
  int byNumber(HotelRoom a, HotelRoom b) {
    final na = int.tryParse(a.roomNumber), nb = int.tryParse(b.roomNumber);
    if (na != null && nb != null) return na.compareTo(nb);
    return a.roomNumber.compareTo(b.roomNumber);
  }

  final numbered = byFloor.keys.whereType<int>().toList()
    ..sort((a, b) => b.compareTo(a));
  return [
    for (final f in numbered) HotelFloor(f, byFloor[f]!..sort(byNumber)),
    if (byFloor.containsKey(null))
      HotelFloor(null, byFloor[null]!..sort(byNumber)),
  ];
}

class HotelBuildingPicker extends StatelessWidget {
  final List<HotelRoom> rooms;
  final AzamanColors colors;

  /// An open room was picked: open the booking flow on it.
  final ValueChanged<HotelRoom> onRoom;

  const HotelBuildingPicker({
    super.key,
    required this.rooms,
    required this.colors,
    required this.onRoom,
  });

  @override
  Widget build(BuildContext context) {
    final floors = hotelFloors(rooms);
    return Container(
      key: const Key('hotel-building'),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: AzRadius.brXl,
        border: Border.all(color: colors.divider.withValues(alpha: 0.6)),
      ),
      padding: const EdgeInsets.symmetric(vertical: AzSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < floors.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                thickness: 1,
                color: colors.divider.withValues(alpha: 0.5),
              ),
            _FloorRow(floor: floors[i], colors: colors, onRoom: onRoom),
          ],
        ],
      ),
    );
  }
}

class _FloorRow extends StatelessWidget {
  final HotelFloor floor;
  final AzamanColors colors;
  final ValueChanged<HotelRoom> onRoom;

  const _FloorRow({
    required this.floor,
    required this.colors,
    required this.onRoom,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: ValueKey('hotel-floor-${floor.floor ?? 'other'}'),
      padding: const EdgeInsets.symmetric(vertical: AzSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AzSpace.md),
            child: Row(
              children: [
                Text(
                  floor.label,
                  style: AzText.label.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                Text(
                  floor.openCount == 0
                      ? 'None open'
                      : '${floor.openCount} open',
                  style: AzText.caption.copyWith(color: colors.textTertiary),
                ),
              ],
            ),
          ),
          const SizedBox(height: AzSpace.sm),
          SizedBox(
            height: 84,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: AzSpace.md),
              itemCount: floor.rooms.length,
              separatorBuilder: (_, __) => const SizedBox(width: AzSpace.sm),
              itemBuilder: (context, i) => _RoomDoor(
                room: floor.rooms[i],
                colors: colors,
                onTap: () => onRoom(floor.rooms[i]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoomDoor extends StatelessWidget {
  final HotelRoom room;
  final AzamanColors colors;
  final VoidCallback onTap;

  const _RoomDoor({
    required this.room,
    required this.colors,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final open = room.isBookable;
    final price = room.nightly;
    final ink = open ? colors.textPrimary : colors.textTertiary;
    return Semantics(
      button: open,
      enabled: open,
      label:
          'Room ${room.roomNumber}, ${room.displayType}, '
          '${price == null ? 'no price set' : '${price.label} a night'}'
          '${open ? '' : ', not open for booking'}',
      child: ExcludeSemantics(
        child: Material(
          color: open ? colors.card : colors.softSurface,
          shape: RoundedRectangleBorder(
            borderRadius: AzRadius.brMd,
            side: BorderSide(color: colors.divider.withValues(alpha: 0.6)),
          ),
          child: InkWell(
            key: ValueKey('hotel-room-${room.id}'),
            borderRadius: AzRadius.brMd,
            onTap: open
                ? () {
                    AzamanHaptics.selection();
                    onTap();
                  }
                : null,
            child: SizedBox(
              width: 92,
              child: Padding(
                padding: const EdgeInsets.all(AzSpace.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            room.roomNumber,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AzText.title.copyWith(
                              color: ink,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Icon(
                          open
                              ? HugeIconsStroke.door01
                              : HugeIconsStroke.doorLock,
                          size: 14,
                          color: colors.textTertiary,
                        ),
                      ],
                    ),
                    Text(
                      room.displayType,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.caption.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    Text(
                      open ? (price?.short ?? 'No price') : 'Closed',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.caption.copyWith(
                        color: ink,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
