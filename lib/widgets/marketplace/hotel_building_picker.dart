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
// This sits inside a scrolling page, so it does not scroll vertically itself.
// One floor is open at a time (the top floor with an open room, until another
// floor is tapped); its doors stand in a crate (AzCrate) that flips sideways,
// the side doors leaning away. A closed door is dimmed and cannot be picked.
// One tap on an open door picks it: the other doors clear away while the
// booking flow opens, and they are back when the guest returns.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/az_crate.dart';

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

class HotelBuildingPicker extends StatefulWidget {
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
  State<HotelBuildingPicker> createState() => _HotelBuildingPickerState();
}

class _HotelBuildingPickerState extends State<HotelBuildingPicker> {
  late List<HotelFloor> _floors;
  int _open = 0;
  AzCrateController? _crate;
  Timer? _restore;

  @override
  void initState() {
    super.initState();
    _floors = hotelFloors(widget.rooms);
    final firstWithOpen = _floors.indexWhere((f) => f.openCount > 0);
    _openFloor(firstWithOpen < 0 ? 0 : firstWithOpen);
  }

  @override
  void didUpdateWidget(HotelBuildingPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rooms != widget.rooms) {
      final was = _floors.isEmpty ? null : _floors[_open].floor;
      _floors = hotelFloors(widget.rooms);
      final keep = _floors.indexWhere((f) => f.floor == was);
      _openFloor(keep < 0 ? 0 : keep);
    }
  }

  @override
  void dispose() {
    _restore?.cancel();
    _crate?.dispose();
    super.dispose();
  }

  void _openFloor(int index) {
    _restore?.cancel();
    _crate?.dispose();
    _open = index;
    if (_floors.isEmpty) {
      _crate = null;
      return;
    }
    final rooms = _floors[index].rooms;
    final firstOpen = rooms.indexWhere((r) => r.isBookable);
    _crate = AzCrateController(
      initialIndex: firstOpen < 0 ? 0 : firstOpen,
      viewportFraction: 0.34,
    );
  }

  void _picked(HotelRoom room) {
    widget.onRoom(room);
    // The doors cleared away as booking opened; have them back by the time
    // the guest returns to the building.
    _restore?.cancel();
    _restore = Timer(AzMotion.tokens(context).page, () {
      if (mounted) _crate?.clearSelection();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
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
          for (var i = 0; i < _floors.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                thickness: 1,
                color: colors.divider.withValues(alpha: 0.5),
              ),
            _FloorRow(
              floor: _floors[i],
              colors: colors,
              isOpen: i == _open,
              crate: i == _open ? _crate : null,
              onOpen: () {
                if (i == _open) return;
                setState(() => _openFloor(i));
              },
              onRoom: _picked,
            ),
          ],
        ],
      ),
    );
  }
}

class _FloorRow extends StatelessWidget {
  final HotelFloor floor;
  final AzamanColors colors;
  final bool isOpen;
  final AzCrateController? crate;
  final VoidCallback onOpen;
  final ValueChanged<HotelRoom> onRoom;

  const _FloorRow({
    required this.floor,
    required this.colors,
    required this.isOpen,
    required this.crate,
    required this.onOpen,
    required this.onRoom,
  });

  @override
  Widget build(BuildContext context) {
    final header = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AzSpace.md,
        vertical: AzSpace.sm,
      ),
      child: Row(
        children: [
          Text(
            floor.label,
            style: AzText.label.copyWith(
              color: isOpen ? colors.textPrimary : colors.textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Spacer(),
          Text(
            floor.openCount == 0 ? 'None open' : '${floor.openCount} open',
            style: AzText.caption.copyWith(color: colors.textTertiary),
          ),
          const SizedBox(width: AzSpace.xs),
          Icon(
            isOpen ? HugeIconsStroke.arrowDown01 : HugeIconsStroke.arrowRight01,
            size: 16,
            color: colors.textTertiary,
          ),
        ],
      ),
    );
    return Padding(
      key: ValueKey('hotel-floor-${floor.floor ?? 'other'}'),
      padding: const EdgeInsets.symmetric(vertical: AzSpace.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: !isOpen,
            selected: isOpen,
            child: InkWell(
              key: ValueKey('hotel-floor-tab-${floor.floor ?? 'other'}'),
              onTap: onOpen,
              child: header,
            ),
          ),
          if (isOpen)
            AzCrate<HotelRoom>(
              key: ValueKey('hotel-floor-crate-${floor.floor ?? 'other'}'),
              controller: crate,
              items: floor.rooms,
              height: 124,
              maxTilt: 0.7,
              chooseOnTap: true,
              isSelectable: (r) => r.isBookable,
              semanticLabelOf: _doorLabel,
              onSelected: (_, room) => onRoom(room),
              itemBuilder: (context, room, state) =>
                  _RoomDoor(room: room, colors: colors),
            ),
        ],
      ),
    );
  }
}

String _doorLabel(HotelRoom room) {
  final price = room.nightly;
  return 'Room ${room.roomNumber}, ${room.displayType}, '
      '${price == null ? 'no price set' : '${price.label} a night'}'
      '${room.isBookable ? '' : ', not open for booking'}';
}

class _RoomDoor extends StatelessWidget {
  final HotelRoom room;
  final AzamanColors colors;

  const _RoomDoor({required this.room, required this.colors});

  @override
  Widget build(BuildContext context) {
    final open = room.isBookable;
    final price = room.nightly;
    final ink = open ? colors.textPrimary : colors.textTertiary;
    // The crate carries the door's semantics (label, enabled, button).
    return ExcludeSemantics(
      child: Opacity(
        // A door that is not open for booking reads as dimmed, not hidden.
        opacity: open ? 1 : 0.5,
        child: Container(
          key: ValueKey('hotel-room-${room.id}'),
          width: 96,
          height: 116,
          padding: const EdgeInsets.all(AzSpace.sm),
          decoration: BoxDecoration(
            color: open ? colors.card : colors.softSurface,
            borderRadius: AzRadius.brMd,
            border: Border.all(color: colors.divider.withValues(alpha: 0.6)),
          ),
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
                    open ? HugeIconsStroke.door01 : HugeIconsStroke.doorLock,
                    size: 14,
                    color: colors.textTertiary,
                  ),
                ],
              ),
              Text(
                room.displayType,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AzText.caption.copyWith(color: colors.textSecondary),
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
    );
  }
}
