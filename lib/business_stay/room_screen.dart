// lib/business_stay/room_screen.dart
// =============================================================================
// ONE ROOM: what it costs and the days it is closed first, then its pictures
// and details behind one more row, and putting it away last.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:azaman/widgets/photo_frame.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:image_picker/image_picker.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/picture_row.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/business_stay/price_steps.dart';
import 'package:azaman/business_stay/room_data.dart';
import 'package:azaman/business_stay/room_steps.dart';
import 'package:azaman/business_stay/rooms_screen.dart'
    show RoomPicture, roomStateWords;
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/nav_transitions.dart';

class RoomScreen extends ConsumerStatefulWidget {
  const RoomScreen({
    super.key,
    required this.businessId,
    required this.roomId,
    this.picker,
  });

  final String businessId;
  final String roomId;
  final ImagePicker? picker;

  @override
  ConsumerState<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends ConsumerState<RoomScreen> {
  bool _details = false;
  bool _busy = false;

  void _readAgain() => ref.invalidate(roomsProvider(widget.businessId));

  Future<void> _act(Future<void> Function(RoomApi api) act, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await act(ref.read(roomApiProvider(widget.businessId)));
      if (mounted) {
        AzamanHaptics.confirm();
        say(context, done);
      }
    } catch (e) {
      if (mounted) {
        AzamanHaptics.warn();
        say(context, plainError(e), problem: true);
      }
    }
    if (!mounted) return;
    setState(() => _busy = false);
    _readAgain();
  }

  void _price(Room r, PriceKind kind) => pushWithHorizontalTransition<void>(
    context,
    PriceStep(
      businessId: widget.businessId,
      type: RoomType.one(r),
      kinds: [kind],
    ),
  );

  void _ask(Room r, RoomQuestion q) => pushWithHorizontalTransition<void>(
    context,
    RoomSteps.correct(businessId: widget.businessId, room: r, only: q),
  );

  Future<void> _addPicture(Room r) async {
    final workplace = widget.businessId;
    bool allowed() =>
        mounted &&
        widget.businessId == workplace &&
        ref
                .read(handsProvider(workplace))
                .valueOrNull
                ?.can('hotel.rooms.manage') ==
            true;
    if (_busy) return;
    try {
      final picked = await pickPicture(widget.picker);
      if (picked == null || !mounted) return;
      final file = await frameFile(context, picked, PhotoShape.gallery);
      if (file == null) return;
      try {
        if (!allowed()) return;
        await _act((api) async {
          final url = await api.picture(file, folder: 'rooms');
          if (!allowed()) throw StateError('Workplace access changed.');
          await api.correct(r.id, {
            'imageUrls': [...r.pictures, url],
          });
        }, 'The picture is on.');
      } finally {
        await discardFrame(file);
      }
    } catch (e) {
      if (mounted) say(context, plainError(e), problem: true);
    }
  }

  Future<void> _putAway(Room r) async {
    final yes = await AzamanConfirmSheet.show(
      context,
      title: 'Put ${r.name} away?',
      message:
          'Guests no longer see it. Its past stays are kept, and you can '
          'bring it back.',
      confirmLabel: 'Put it away',
      cancelLabel: 'Keep it',
    );
    if (yes == true) {
      await _act((api) => api.putAway(r.id), '${r.name} is put away.');
    }
  }

  Future<void> _maintenance(Room r) async {
    final workplace = widget.businessId;
    final start = !r.underRepair;
    final yes = await AzamanConfirmSheet.show(
      context,
      title: start ? 'Take ${r.name} out of service?' : 'Is ${r.name} ready?',
      message: start
          ? 'Guests cannot book this room for any date until you mark it '
                'ready. Existing bookings can prevent this change.'
          : 'Confirm that repairs are finished and the room is clean. '
                'Any dates you closed separately will stay closed.',
      confirmLabel: start ? 'Start maintenance' : 'Mark ready',
      cancelLabel: 'Cancel',
    );
    if (yes != true || !mounted || widget.businessId != workplace) return;
    final hands = ref.read(handsProvider(workplace)).asData?.value;
    final rooms = ref.read(roomsProvider(workplace)).asData?.value;
    if (widget.roomId != r.id ||
        hands?.can('hotel.rooms.manage') != true ||
        rooms?.any(
              (room) =>
                  room.id == r.id &&
                  room.status == r.status &&
                  room.canChangeMaintenance,
            ) !=
            true) {
      say(context, 'Check your access and the room status.', problem: true);
      return;
    }
    await _act(
      (api) => api.setMaintenance(r, active: start),
      start
          ? '${r.name} is out of service.'
          : 'Maintenance ended for ${r.name}.',
    );
  }

  Future<void> _openAgain(Room r, Closed c) async {
    final yes = await AzamanConfirmSheet.show(
      context,
      title: 'Open ${r.name} again?',
      message:
          'Remove the closure for ${c.days}? Other restrictions still apply.',
      confirmLabel: 'Open it',
      cancelLabel: 'Keep it closed',
    );
    if (yes == true) {
      await _act((api) => api.open(c.id), 'Closure removed for ${c.days}.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(roomsProvider(widget.businessId));
    Room? room;
    for (final r in read.valueOrNull ?? const <Room>[]) {
      if (r.id == widget.roomId) room = r;
    }
    final r = room;
    if (r == null) {
      return SettingsPage(
        title: 'Rooms',
        lower: (context, tone, look) => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: read.isLoading
              ? const Center(child: AzTurning(size: 26))
              : SettingsProblem(
                  tone: tone,
                  text: read.hasError
                      ? plainError(read.error)
                      : 'This room is not on your list any more.',
                  onRetry: _readAgain,
                ),
        ),
      );
    }
    final hands = ref.watch(handsProvider(widget.businessId)).valueOrNull;
    final may = (hands?.can('hotel.rooms.manage') ?? false) && !r.away;
    final choices = ref
        .watch(hotelChoicesProvider(widget.businessId))
        .valueOrNull;
    final (says, needs) = roomStateWords(r, ghanaToday());
    VoidCallback? ask(RoomQuestion q) => may ? () => _ask(r, q) : null;
    // Whoever may set prices sets this room's, also without the rooms.
    final prices = (hands?.can('hotel.rates.manage') ?? false) && !r.away;
    VoidCallback? price(PriceKind kind, RoomQuestion q) =>
        prices ? () => _price(r, kind) : ask(q);
    return SettingsPage(
      title: r.name,
      onRefresh: () async {
        _readAgain();
        try {
          await ref.read(roomsProvider(widget.businessId).future);
        } catch (_) {
          // What was read before stays on the page.
        }
      },
      upper: (context, tone, look) => Row(
        children: [
          ExcludeSemantics(
            child: RoomPicture(room: r, look: look, side: 76),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${typeName(r.type)} · ${r.sleepsWords}',
                  style: TextStyle(
                    color: tone.upper.textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  says,
                  style: TextStyle(
                    color: needs ? look.danger : look.upperQuietInk,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          if (r.away && (hands?.can('hotel.rooms.manage') ?? false)) ...[
            SettingsButton(
              key: const ValueKey('room-back'),
              look: look,
              solid: true,
              label: 'Bring it back',
              busy: _busy,
              onTap: () => _act(
                (api) => api.bringBack(r.id),
                '${r.name} is back. Guests can book it.',
              ),
            ),
            const SizedBox(height: 14),
          ],
          SettingsCard(
            tone: tone,
            children: [
              SettingsRow(
                key: const ValueKey('room-price'),
                look: look,
                icon: HugeIconsStroke.moon02,
                title: 'A night',
                value: r.nightPrice == null ? 'Not set' : cedis(r.nightPrice),
                onTap: price(PriceKind.night, RoomQuestion.price),
              ),
              if (choices?.weekendOn ?? false)
                SettingsRow(
                  key: const ValueKey('room-weekend'),
                  look: look,
                  icon: HugeIconsStroke.calendar03,
                  title: 'A weekend night',
                  subtitle: choices!.nightsWords,
                  value: r.weekendPrice == null
                      ? 'The same'
                      : cedis(r.weekendPrice),
                  onTap: price(PriceKind.weekend, RoomQuestion.weekend),
                ),
              if (choices?.dayOn ?? false)
                SettingsRow(
                  key: const ValueKey('room-day'),
                  look: look,
                  icon: HugeIconsStroke.sun03,
                  title: 'For the day',
                  subtitle: '${choices!.dayFrom} to ${choices.dayUntil}',
                  value: r.dayPrice == null ? 'Not sold' : cedis(r.dayPrice),
                  onTap: price(PriceKind.day, RoomQuestion.day),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (r.closed.isNotEmpty || may) ...[
            SettingsCard(
              tone: tone,
              children: [
                for (final c in r.closed)
                  SettingsRow(
                    key: ValueKey('closed-${c.id}'),
                    look: look,
                    icon: HugeIconsStroke.lock,
                    title: 'Closed ${c.days}',
                    subtitle: c.reason,
                    onTap: may ? () => _openAgain(r, c) : null,
                  ),
                if (may)
                  SettingsRow(
                    key: const ValueKey('room-close'),
                    look: look,
                    icon: HugeIconsStroke.pause,
                    title: 'Close it for some days',
                    onTap: () => pushWithHorizontalTransition<void>(
                      context,
                      CloseRoomSteps(businessId: widget.businessId, room: r),
                    ),
                  ),
                if (may && r.canChangeMaintenance)
                  SettingsRow(
                    key: const ValueKey('room-maintenance'),
                    look: look,
                    icon: HugeIconsStroke.wrench01,
                    title: r.underRepair
                        ? 'End maintenance'
                        : 'Close for maintenance',
                    subtitle: r.underRepair
                        ? 'Out of service until marked ready'
                        : 'No end date needed',
                    onTap: _busy ? null : () => _maintenance(r),
                  ),
              ],
            ),
            const SizedBox(height: 14),
          ],
          SettingsCard(
            tone: tone,
            children: [
              SettingsRow(
                key: const ValueKey('room-details'),
                look: look,
                icon: HugeIconsStroke.settings02,
                title: 'Pictures and details',
                trailing: Icon(
                  _details
                      ? HugeIconsStroke.arrowUp01
                      : HugeIconsStroke.arrowDown01,
                  size: 16,
                  color: look.quietInk,
                ),
                onTap: () => setState(() => _details = !_details),
              ),
              if (_details) ...[
                if (may || r.pictures.isNotEmpty)
                  PictureRow(
                    look: look,
                    pictures: r.pictures,
                    keyName: 'room-picture',
                    busy: _busy,
                    onAdd: may ? () => _addPicture(r) : null,
                    onChanged: may
                        ? (all) => _act(
                            (api) => api.correct(r.id, {'imageUrls': all}),
                            'Saved.',
                          )
                        : null,
                  ),
                SettingsRow(
                  key: const ValueKey('room-number-row'),
                  look: look,
                  icon: HugeIconsStroke.tag01,
                  title: 'Number or name',
                  value: r.number,
                  onTap: ask(RoomQuestion.number),
                ),
                SettingsRow(
                  key: const ValueKey('room-type-row'),
                  look: look,
                  icon: HugeIconsStroke.bed,
                  title: 'Type',
                  value: typeName(r.type),
                  onTap: ask(RoomQuestion.type),
                ),
                SettingsRow(
                  key: const ValueKey('room-sleeps-row'),
                  look: look,
                  icon: HugeIconsStroke.userGroup,
                  title: 'Sleeps',
                  value: r.sleepsWords,
                  onTap: ask(RoomQuestion.sleeps),
                ),
                SettingsRow(
                  key: const ValueKey('room-beds-row'),
                  look: look,
                  icon: HugeIconsStroke.bedDouble,
                  title: 'Beds',
                  value: r.beds ?? 'Not said',
                  onTap: ask(RoomQuestion.beds),
                ),
                SettingsRow(
                  key: const ValueKey('room-has-row'),
                  look: look,
                  icon: HugeIconsStroke.checkmarkCircle02,
                  title: 'What it has',
                  subtitle: r.has.isEmpty ? null : r.has.join(', '),
                  value: r.has.isEmpty ? 'Not said' : null,
                  onTap: ask(RoomQuestion.has),
                ),
                if (may)
                  SettingsRow(
                    key: const ValueKey('room-away'),
                    look: look,
                    icon: HugeIconsStroke.archive,
                    title: 'Put this room away',
                    danger: true,
                    onTap: () => _putAway(r),
                  ),
              ],
            ],
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
