// =============================================================================
// FRONT DESK — the hotel's day on a receptionist's phone, in the work hub.
//
//   • Arriving: check a guest in by scanning their code (the check-in
//     scanner), or by looking at their photo ID and typing their AZM-ID.
//     A booking still pending is confirmed first (stay_confirm.dart).
//   • Leaving: check out. An open room bill stops it; the server says so.
//   • In the hotel: move a guest to another room, or report a problem with
//     the room.
//
// The same routes and rights as the business portal's front desk
// (services/hotel_staff_service.dart).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/screens/worker/hotel/hotel_work_pieces.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/hotel_staff_service.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/work/stay/stay_confirm.dart';
import 'package:azaman/work/work_ui.dart';

String arrivalRoomLabel(String? status) => switch (status) {
  'AVAILABLE' => 'Ready',
  'OCCUPIED' => 'Occupied',
  'DIRTY' => 'Needs cleaning',
  'CLEANING' => 'Cleaning',
  'MAINTENANCE' => 'Maintenance',
  'RESERVED' => 'Reserved',
  _ => '\u2014',
};

const _scanner = '/marketplace/business/checkin';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _date(DateTime? d) =>
    d == null ? '' : '${d.day} ${_months[d.month - 1]}';

Future<void> openStayCheckIn(
  BuildContext context,
  FrontDeskStay stay,
  VoidCallback reload, {
  Color? accent,
}) async {
  final scope = ProviderScope.containerOf(context, listen: false);
  final how = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    shape: const ContinuousRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(48)),
    ),
    builder: (ctx) => UncontrolledProviderScope(
      container: scope,
      child: stayActionSheet(ctx, accent, _CheckInSheet(stay: stay)),
    ),
  );
  if (!context.mounted) return;
  if (how == 'scan') {
    await context.push(_scanner);
    if (context.mounted) reload();
  } else if (how != null) {
    showStaffNote(context, how, aboveWorkNav: accent != null);
    reload();
  }
}

/// The rights the server accepts for confirming a booking.
const _confirmRights = ['reservations.manage', 'hotel.front_desk.manage'];

/// Whether [service] was replaced for this desk alone, as when an owner opens
/// their own hotel instead of the workplace selected in Work.
bool _boundToDesk(BuildContext context, ProviderBase<Object?> service) {
  final here = ProviderScope.containerOf(context, listen: false);
  final app = ProviderScope.containerOf(
    Navigator.of(context, rootNavigator: true).context,
    listen: false,
  );
  return !identical(here.read(service), app.read(service));
}

/// Whether bookings can be confirmed from this desk. The confirmation must go
/// to the hotel whose guests are listed, so a desk opened for a named business
/// offers it only when the confirmation is bound there too. Otherwise the call
/// would name the workplace selected in Work.
bool _canConfirmStays(BuildContext context, WidgetRef ref) {
  final id = ref.watch(hotelStaffServiceProvider).workplaceId;
  if (id != ref.watch(stayConfirmServiceProvider).workplaceId) return false;
  if (_boundToDesk(context, hotelStaffServiceProvider)) {
    if (id == null || id.isEmpty) return false;
    return _boundToDesk(context, stayConfirmServiceProvider);
  }
  // Unknown while the rights load or when they did not: nothing is offered.
  final access = ref.watch(staffAccessProvider).asData?.value;
  return access != null &&
      (id == null || access.business.id == id) &&
      access.canAny(_confirmRights);
}

class FrontDeskScreen extends ConsumerStatefulWidget {
  const FrontDeskScreen({super.key, this.today});

  /// The day the desk opens on; now, unless a test fixes it.
  final DateTime? today;

  @override
  ConsumerState<FrontDeskScreen> createState() => _FrontDeskScreenState();
}

class _FrontDeskScreenState extends ConsumerState<FrontDeskScreen> {
  late final DateTime _today;
  bool _tomorrow = false;

  @override
  void initState() {
    super.initState();
    final now = widget.today ?? DateTime.now();
    _today = DateTime(now.year, now.month, now.day);
  }

  DateTime get _day => _tomorrow ? _today.add(const Duration(days: 1)) : _today;

  @override
  Widget build(BuildContext context) {
    final day = ref.watch(frontDeskDayProvider(_day));
    final d = day.valueOrNull;
    return AzTwoToneFrame(
      title: 'Front desk',
      titleKey: const ValueKey('front-desk-title'),
      scrollKey: const ValueKey('front-desk-scroll'),
      onRefresh: () async {
        // Rights that did not load would keep Confirm booking hidden.
        if (ref.exists(staffAccessProvider) &&
            ref.read(staffAccessProvider).hasError) {
          ref.invalidate(staffAccessProvider);
        }
        final _ = await ref.refresh(frontDeskDayProvider(_day).future);
      },
      upper: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              d == null
                  ? 'Arrivals, departures and guests in the hotel.'
                  : _summary(d),
              key: const ValueKey('front-desk-summary'),
              style: AzText.bodyL.copyWith(color: tone.upper.textSecondary),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                SizedBox(
                  width: 92,
                  child: AzFrameAction(
                    key: const ValueKey('front-desk-scan'),
                    icon: HugeIconsSolid.qrCode01,
                    label: 'Scan',
                    semanticLabel: 'Scan a guest code',
                    primary: true,
                    onTap: () => context.push(_scanner),
                  ),
                ),
                SizedBox(
                  width: 92,
                  child: AzFrameAction(
                    key: const ValueKey('front-desk-today'),
                    icon: _tomorrow
                        ? HugeIconsSolid.calendar03
                        : HugeIconsSolid.checkmarkCircle02,
                    label: 'Today',
                    semanticLabel: _tomorrow ? 'Show today' : 'Showing today',
                    onTap: () => setState(() => _tomorrow = false),
                  ),
                ),
                SizedBox(
                  width: 92,
                  child: AzFrameAction(
                    key: const ValueKey('front-desk-tomorrow'),
                    icon: _tomorrow
                        ? HugeIconsSolid.checkmarkCircle02
                        : HugeIconsSolid.calendar03,
                    label: 'Tomorrow',
                    semanticLabel: _tomorrow
                        ? 'Showing tomorrow'
                        : 'Show tomorrow',
                    onTap: () => setState(() => _tomorrow = true),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      lower: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
        child: day.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(AzSpace.xxl),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => StaffEmpty(
            tone: tone,
            text: staffSaid(
              e,
              'The front desk did not load. Pull to try again.',
            ),
          ),
          data: (d) {
            final leaving = {for (final s in d.departures) s.id};
            final staying = d.inHouse
                .where((s) => !leaving.contains(s.id))
                .toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StaffHeading(
                  title: _tomorrow ? 'Arriving tomorrow' : 'Arriving',
                  tone: tone,
                  count: d.arrivals.length,
                ),
                if (d.arrivals.isEmpty)
                  StaffEmpty(tone: tone, text: 'Nobody is due.'),
                for (final s in d.arrivals)
                  _StayCard(
                    stay: s,
                    tone: tone,
                    kind: _Kind.arriving,
                    day: _day,
                  ),
                StaffHeading(
                  title: _tomorrow ? 'Leaving tomorrow' : 'Leaving',
                  tone: tone,
                  count: d.departures.length,
                ),
                if (d.departures.isEmpty)
                  StaffEmpty(tone: tone, text: 'Nobody is due to leave.'),
                for (final s in d.departures)
                  _StayCard(
                    stay: s,
                    tone: tone,
                    kind: _Kind.leaving,
                    day: _day,
                  ),
                if (!_tomorrow) ...[
                  StaffHeading(
                    title: 'In the hotel',
                    tone: tone,
                    count: staying.length,
                  ),
                  if (staying.isEmpty)
                    StaffEmpty(tone: tone, text: 'No other guests in.'),
                  for (final s in staying)
                    _StayCard(
                      stay: s,
                      tone: tone,
                      kind: _Kind.staying,
                      day: _day,
                    ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  String _summary(FrontDeskDay d) {
    final parts = <String>[
      '${d.arrivals.length} arriving',
      '${d.departures.length} leaving',
      if (!_tomorrow) '${d.inHouse.length} in',
      if (!_tomorrow && d.freeRooms != null)
        '${d.freeRooms} ${d.freeRooms == 1 ? 'room' : 'rooms'} ready',
    ];
    return '${_tomorrow ? 'Tomorrow' : 'Today'}: ${parts.join(' · ')}';
  }
}

enum _Kind { arriving, leaving, staying }

class _StayCard extends ConsumerStatefulWidget {
  const _StayCard({
    required this.stay,
    required this.tone,
    required this.kind,
    required this.day,
  });

  final FrontDeskStay stay;
  final AzTwoTone tone;
  final _Kind kind;
  final DateTime day;

  @override
  ConsumerState<_StayCard> createState() => _StayCardState();
}

class _StayCardState extends ConsumerState<_StayCard> {
  bool _busy = false;

  void _reload() => ref.invalidate(frontDeskDayProvider(widget.day));

  Future<void> _checkIn() => openStayCheckIn(context, widget.stay, _reload);

  Future<void> _confirm() => openStayConfirm(
    context,
    widget.stay,
    _reload,
    tone: WorkTone.of(
      _boundToDesk(context, hotelStaffServiceProvider)
          ? null
          : ref.read(currentWorkplaceProvider),
    ),
  );

  Future<void> _checkOut() async {
    final s = widget.stay;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(40),
        ),
        title: Text('Check out ${s.guest}?'),
        content: Text('${s.roomLabel}. The room goes to housekeeping.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Not yet'),
          ),
          FilledButton(
            key: const Key('checkout-confirm'),
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Check out'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(hotelStaffServiceProvider).checkOut(s.id);
      if (mounted) showStaffNote(context, '${s.guest} is checked out.');
    } catch (e) {
      if (!mounted) return;
      final billOpen = e is ApiException && e.code == 'ROOM_BILL_OPEN';
      showStaffNote(
        context,
        billOpen
            ? 'The room bill is still open. It must be paid before checkout.'
            : staffSaid(e, 'Checkout did not go through.'),
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _reload();
      }
    }
  }

  Future<void> _move() async {
    final scope = ProviderScope.containerOf(context, listen: false);
    final moved = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      shape: const ContinuousRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(48)),
      ),
      builder: (_) => UncontrolledProviderScope(
        container: scope,
        child: _MoveSheet(stay: widget.stay),
      ),
    );
    if (moved != null && mounted) {
      showStaffNote(context, '${widget.stay.guest} is now in room $moved.');
      _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.stay;
    final tone = widget.tone;
    final c = tone.lower;
    final confirmed = s.status == 'CONFIRMED';
    final inHouse = s.status == 'CHECKED_IN';
    final canConfirm =
        widget.kind == _Kind.arriving &&
        stayNeedsConfirming(s) &&
        _canConfirmStays(context, ref);
    final lines = <String>[
      s.roomLabel,
      if (widget.kind == _Kind.arriving && s.room != null)
        arrivalRoomLabel(s.room?.status),
      if (s.partySize != null && s.partySize! > 1) '${s.partySize} guests',
      if (s.start != null && s.end != null)
        '${_date(s.start)} – ${_date(s.end)}',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: AzSpace.sm),
      child: StaffCard(
        key: ValueKey('stay-${s.id}'),
        tone: tone,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.guest,
              style: AzText.bodyL.copyWith(
                color: c.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              lines.join(' · '),
              style: AzText.bodyS.copyWith(color: tone.lowerSecondaryInk),
            ),
            if (widget.kind == _Kind.arriving && !confirmed)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  'Not confirmed yet',
                  style: AzText.bodyS.copyWith(color: tone.lowerSecondaryInk),
                ),
              ),
            const SizedBox(height: AzSpace.md),
            Wrap(
              spacing: AzSpace.sm,
              runSpacing: AzSpace.sm,
              children: [
                if (canConfirm)
                  StaffPill(
                    key: ValueKey('stay-confirm-${s.id}'),
                    label: 'Confirm booking',
                    tone: tone,
                    strong: true,
                    onTap: _confirm,
                  ),
                if (widget.kind == _Kind.arriving &&
                    confirmed &&
                    (s.room?.status == null || s.room?.status == "AVAILABLE"))
                  StaffPill(
                    key: ValueKey('stay-checkin-${s.id}'),
                    label: 'Check in',
                    tone: tone,
                    strong: true,
                    onTap: _checkIn,
                  ),
                if (widget.kind == _Kind.leaving && inHouse)
                  StaffPill(
                    key: ValueKey('stay-checkout-${s.id}'),
                    label: 'Check out',
                    tone: tone,
                    strong: true,
                    busy: _busy,
                    onTap: _checkOut,
                  ),
                if (inHouse)
                  StaffPill(
                    key: ValueKey('stay-move-${s.id}'),
                    label: 'Move room',
                    tone: tone,
                    onTap: _move,
                  ),
                if (inHouse && s.room != null)
                  StaffPill(
                    key: ValueKey('stay-problem-${s.id}'),
                    label: 'Problem',
                    tone: tone,
                    onTap: () => showRoomProblemSheet(context, s.room!),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// How to check this guest in. Pops 'scan' to open the scanner, or the
/// words to show once an ID check went through.
class _CheckInSheet extends ConsumerStatefulWidget {
  const _CheckInSheet({required this.stay});
  final FrontDeskStay stay;

  @override
  ConsumerState<_CheckInSheet> createState() => _CheckInSheetState();
}

class _CheckInSheetState extends ConsumerState<_CheckInSheet> {
  final _id = TextEditingController();
  bool _looked = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _id.dispose();
    super.dispose();
  }

  Future<void> _byId() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final held = await ref
          .read(hotelStaffServiceProvider)
          .checkInById(widget.stay.id, _id.text);
      if (!mounted) return;
      Navigator.of(context).pop(
        held
            ? '${widget.stay.guest} is checked in. They are asked to confirm it was them.'
            : '${widget.stay.guest} is checked in.',
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = staffSaid(e, 'Check-in did not go through.');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = widget.stay;
    final ready = _looked && _id.text.trim().isNotEmpty && !_busy;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        AzSpace.lg,
        AzSpace.lg,
        AzSpace.lg,
        AzSpace.lg + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Check in ${s.guest}', style: AzText.title),
          const SizedBox(height: 4),
          Text(
            s.roomLabel,
            style: AzText.body.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: AzSpace.md),
          FilledButton.icon(
            key: const Key('checkin-scan'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(48, 52),
              visualDensity: VisualDensity.standard,
              backgroundColor: scheme.primary,
              foregroundColor: scheme.onPrimary,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: _busy ? null : () => Navigator.of(context).pop('scan'),
            icon: const Icon(HugeIconsSolid.qrCode01, size: 18),
            label: const Text('Scan their code'),
          ),
          const SizedBox(height: AzSpace.lg),
          Text(
            'No code? Check their photo ID',
            style: AzText.bodyL.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: AzSpace.xs),
          TextField(
            key: const Key('checkin-azm-id'),
            controller: _id,
            textCapitalization: TextCapitalization.characters,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Their AZM-ID',
              hintText: 'AZM-000000123',
            ),
          ),
          CheckboxListTile(
            key: const Key('checkin-looked'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _looked,
            onChanged: _busy
                ? null
                : (v) => setState(() => _looked = v == true),
            title: const Text(
              'I looked at their photo ID and it is the guest on this booking',
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AzSpace.sm),
              child: Text(
                _error!,
                key: const Key('checkin-error'),
                style: AzText.body.copyWith(color: scheme.error),
              ),
            ),
          OutlinedButton(
            key: const Key('checkin-by-id'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(48, 52),
              visualDensity: VisualDensity.standard,
              foregroundColor: scheme.primary,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: ready ? _byId : null,
            child: Text(_busy ? 'Checking in…' : 'Check in by ID'),
          ),
        ],
      ),
    );
  }
}

/// Moving a guest: a free room and the reason. Pops the new room's number.
class _MoveSheet extends ConsumerStatefulWidget {
  const _MoveSheet({required this.stay});
  final FrontDeskStay stay;

  @override
  ConsumerState<_MoveSheet> createState() => _MoveSheetState();
}

class _MoveSheetState extends ConsumerState<_MoveSheet> {
  late final Future<List<StaffRoom>> _rooms;
  final _reason = TextEditingController();
  StaffRoom? _to;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _rooms = ref.read(hotelStaffServiceProvider).freeRooms();
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _move() async {
    final to = _to;
    if (to == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(hotelStaffServiceProvider)
          .moveRoom(widget.stay.id, newRoomId: to.id, reason: _reason.text);
      if (mounted) Navigator.of(context).pop(to.number);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = staffSaid(e, 'The move did not go through.');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = widget.stay;
    final ready = _to != null && _reason.text.trim().isNotEmpty && !_busy;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AzSpace.lg,
        AzSpace.lg,
        AzSpace.lg,
        AzSpace.lg + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Move ${s.guest}', style: AzText.title),
          const SizedBox(height: 4),
          Text(
            'Now in ${s.roomLabel.toLowerCase()}. Pick a room that is ready.',
            style: AzText.body.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: AzSpace.md),
          FutureBuilder<List<StaffRoom>>(
            future: _rooms,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.all(AzSpace.lg),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snap.hasError) {
                final e = snap.error;
                return Text(
                  e is ApiException && e.statusCode == 403
                      ? 'Moving a guest needs the right to see the rooms. Ask your manager.'
                      : staffSaid(e!, 'The rooms did not load.'),
                  key: const Key('move-rooms-error'),
                  style: AzText.body.copyWith(color: scheme.error),
                );
              }
              final rooms = snap.data!
                  .where((r) => r.id != s.room?.id)
                  .toList();
              if (rooms.isEmpty) {
                return Text(
                  'No room is ready right now.',
                  key: const Key('move-no-rooms'),
                  style: AzText.body.copyWith(color: scheme.onSurfaceVariant),
                );
              }
              return Wrap(
                spacing: AzSpace.sm,
                runSpacing: AzSpace.sm,
                children: [
                  for (final r in rooms)
                    ChoiceChip(
                      key: ValueKey('move-to-${r.id}'),
                      shape: ContinuousRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      label: Text(r.number),
                      selected: _to?.id == r.id,
                      onSelected: _busy ? null : (_) => setState(() => _to = r),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: AzSpace.sm),
          TextField(
            key: const Key('move-reason'),
            controller: _reason,
            maxLength: 200,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Why',
              hintText: 'e.g. the AC in the old room is broken',
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AzSpace.sm),
              child: Text(
                _error!,
                key: const Key('move-error'),
                style: AzText.body.copyWith(color: scheme.error),
              ),
            ),
          FilledButton(
            key: const Key('move-send'),
            style: FilledButton.styleFrom(
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: ready ? _move : null,
            child: Text(
              _busy
                  ? 'Moving…'
                  : _to == null
                  ? 'Move'
                  : 'Move to room ${_to!.number}',
            ),
          ),
        ],
      ),
    );
  }
}
