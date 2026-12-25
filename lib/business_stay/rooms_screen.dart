// lib/business_stay/rooms_screen.dart
// =============================================================================
// ROOMS: every room by its type, with its picture, its price and how it
// stands now. A tap opens the room. Prices have a page of their own.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/business_stay/prices_screen.dart';
import 'package:azaman/business_stay/room_data.dart';
import 'package:azaman/business_stay/room_screen.dart';
import 'package:azaman/business_stay/room_steps.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class RoomsScreen extends ConsumerStatefulWidget {
  const RoomsScreen({super.key, required this.businessId});

  final String businessId;

  @override
  ConsumerState<RoomsScreen> createState() => _RoomsScreenState();
}

class _RoomsScreenState extends ConsumerState<RoomsScreen> {
  bool _away = false;

  String get _id => widget.businessId;

  Future<void> _refresh() async {
    ref.invalidate(roomsProvider(_id));
    ref.invalidate(handsProvider(_id));
    try {
      await ref.read(roomsProvider(_id).future);
    } catch (_) {
      // The page says it.
    }
  }

  void _go(Widget page) => pushWithHorizontalTransition<void>(context, page);

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(roomsProvider(_id));
    final hands = ref.watch(handsProvider(_id)).valueOrNull;
    final mayChange = hands?.can('hotel.rooms.manage') ?? false;
    final mayPrice = hands?.can('hotel.rates.manage') ?? false;
    return SettingsPage(
      title: 'Rooms',
      scrollKey: const PageStorageKey('business-rooms'),
      onRefresh: _refresh,
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          if (mayPrice)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: SettingsCard(
                tone: tone,
                children: [
                  SettingsRow(
                    key: const ValueKey('rooms-prices'),
                    look: look,
                    icon: HugeIconsStroke.tag01,
                    title: 'Prices',
                    subtitle: 'Night, weekend, day, and special nights',
                    onTap: () => _go(PricesScreen(businessId: _id)),
                  ),
                ],
              ),
            ),
          ...read.when(
            skipLoadingOnRefresh: true,
            skipError: true,
            loading: () => const [
              Padding(
                padding: EdgeInsets.symmetric(vertical: 60),
                child: Center(child: AzTurning(size: 26)),
              ),
            ],
            error: (e, _) => [
              SettingsProblem(
                tone: tone,
                text: plainError(e),
                onRetry: _refresh,
              ),
            ],
            data: (all) => _rooms(tone, look, all, mayChange),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  List<Widget> _rooms(
    AzTwoTone tone,
    SettingsLook look,
    List<Room> all,
    bool mayChange,
  ) {
    final types = RoomType.of(all);
    final away = [
      for (final r in all)
        if (r.away) r,
    ];
    return [
      if (types.isEmpty)
        SettingsNote(
          'No rooms yet. Add the first one: its number, its type, how many '
          'people it sleeps and what a night costs.',
          look: look,
        ),
      for (final t in types) ...[
        SettingsGroupTitle(
          types.length == 1 ? t.name : '${t.name} · ${t.rooms.length}',
          look: look,
        ),
        SettingsCard(
          tone: tone,
          children: [for (final r in t.rooms) _row(look, r)],
        ),
        const SizedBox(height: 14),
      ],
      if (mayChange)
        SettingsButton(
          key: const ValueKey('room-add'),
          look: look,
          solid: true,
          icon: HugeIconsStroke.add01,
          label: 'Add a room',
          onTap: () => _go(
            RoomSteps.add(
              businessId: _id,
              types: [for (final t in types) t.name],
            ),
          ),
        ),
      if (away.isNotEmpty) ...[
        const SizedBox(height: 14),
        SettingsCard(
          tone: tone,
          children: [
            SettingsRow(
              key: const ValueKey('rooms-away'),
              look: look,
              icon: HugeIconsStroke.archive,
              title: 'Rooms put away',
              value: '${away.length}',
              trailing: Icon(
                _away ? HugeIconsStroke.arrowUp01 : HugeIconsStroke.arrowDown01,
                size: 16,
                color: look.quietInk,
              ),
              onTap: () => setState(() => _away = !_away),
            ),
            if (_away)
              for (final r in away) _row(look, r),
          ],
        ),
      ],
    ];
  }

  Widget _row(SettingsLook look, Room r) => _RoomRow(
    key: ValueKey('room-${r.id}'),
    look: look,
    room: r,
    onTap: () => _go(RoomScreen(businessId: _id, roomId: r.id)),
  );
}

/// How a room stands, in words, and whether it needs somebody.
(String, bool) roomStateWords(Room r, DateTime today) =>
    switch (r.stateOn(today)) {
      RoomState.ready => ('Ready', false),
      RoomState.guestInside => ('Guest inside', false),
      RoomState.cleaning => ('Being cleaned', false),
      RoomState.repair => ('Out of use', true),
      RoomState.noPrice => ('No price, so nobody can book it', true),
      RoomState.away => ('Put away', false),
      RoomState.closed => (
        'Closed ${r.closed.firstWhere((c) => c.covers(today)).days}',
        false,
      ),
    };

class _RoomRow extends StatelessWidget {
  const _RoomRow({
    super.key,
    required this.look,
    required this.room,
    required this.onTap,
  });

  final SettingsLook look;
  final Room room;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (says, needs) = roomStateWords(room, ghanaToday());
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: () {
            AzamanHaptics.nav();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
            child: Row(
              children: [
                ExcludeSemantics(
                  child: Opacity(
                    opacity: room.away ? 0.5 : 1,
                    child: RoomPicture(room: room, look: look, side: 58),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        room.name,
                        style: TextStyle(
                          color: look.ink,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        [
                          room.sleepsWords,
                          if (room.nightPrice != null)
                            '${cedis(room.nightPrice)} a night',
                        ].join(' · '),
                        style: TextStyle(color: look.quietInk, fontSize: 13.5),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          says,
                          style: TextStyle(
                            color: needs ? look.danger : look.quietInk,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  HugeIconsStroke.arrowRight01,
                  size: 16,
                  color: look.quietInk,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The room's first picture, or a bed.
class RoomPicture extends StatelessWidget {
  const RoomPicture({
    super.key,
    required this.room,
    required this.look,
    required this.side,
  });

  final Room room;
  final SettingsLook look;
  final double side;

  @override
  Widget build(BuildContext context) {
    final bed = ColoredBox(
      color: look.iconTint,
      child: SizedBox.square(
        dimension: side,
        child: Icon(HugeIconsStroke.bed, size: side * 0.42, color: look.ink),
      ),
    );
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(side * 0.3),
      child: room.pictures.isEmpty
          ? bed
          : AzamanNetworkImage(
              imageUrl: room.pictures.first,
              width: side,
              height: side,
              errorWidget: (_, _, _) => bed,
            ),
    );
  }
}
