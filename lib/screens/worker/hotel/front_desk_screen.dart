// =============================================================================
// FRONT DESK — the hotel's day on a receptionist's phone, in the work hub.
//
//   • What waits first: requests nobody answered (business_stay/), then guests
//     who are late to leave.
//   • Walk-in: somebody takes a room now, with or without an Azaman account.
//   • Arriving: check a guest in by scanning their code (the check-in
//     scanner), or by looking at their photo ID and typing their AZM-ID.
//     A booking still pending is confirmed first (stay_confirm.dart).
//   • Leaving: check out. An open room bill stops it; the server says so.
//   • In the hotel: move a guest to another room, with both prices said before
//     it is saved, or report a problem with the room.
//   • Rooms: close a room for some days and open it again.
//
// The same routes and rights as the business portal's front desk
// (services/hotel_staff_service.dart).
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/business_api.dart' show cedis;
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/business_stay/desk_data.dart';
import 'package:azaman/business_stay/room_data.dart' show ghanaToday;
import 'package:azaman/business_stay/rooms_screen.dart';
import 'package:azaman/business_stay/waiting_section.dart';
import 'package:azaman/business_stay/walk_in_steps.dart';
import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/models/stay_when.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/screens/worker/hotel/desk_bill_sheet.dart';
import 'package:azaman/screens/worker/hotel/hotel_work_pieces.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/hotel_staff_service.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/work/stay/stay_confirm.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/nav_transitions.dart';

String arrivalRoomLabel(String? status) => switch (status) {
  'AVAILABLE' => 'Ready',
  'OCCUPIED' => 'Occupied',
  'DIRTY' => 'Needs cleaning',
  'CLEANING' => 'Cleaning',
  'MAINTENANCE' => 'Maintenance',
  'RESERVED' => 'Reserved',
  _ => '\u2014',
};

String _scanner(String? id) => id == null
    ? '/marketplace/business/checkin'
    : '/marketplace/business/checkin?business=${Uri.encodeQueryComponent(id)}';

/// The hotel this desk is for: the one it was opened for, else the job that is
/// selected in Work. Null while that is not known.
String? _deskOf(WidgetRef ref) =>
    ref.watch(hotelStaffServiceProvider).workplaceId ??
    ref.watch(scheduleBusinessIdProvider);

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
    await context.push(
      _scanner(scope.read(hotelStaffServiceProvider).workplaceId),
    );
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

/// The desk of one named hotel, whatever job is selected in Work: for its
/// owner, and for a notice about it.
class FrontDeskOf extends StatelessWidget {
  const FrontDeskOf({super.key, required this.businessId});

  final String businessId;

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: [
      stayConfirmServiceProvider.overrideWith(
        (ref) => StayConfirmService(
          ref.watch(apiClientProvider),
          workplaceId: businessId,
        ),
      ),
      hotelStaffServiceProvider.overrideWith(
        (ref) => HotelStaffService(
          ref.watch(apiClientProvider),
          workplaceId: businessId,
        ),
      ),
    ],
    child: const FrontDeskScreen(),
  );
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

  void _reload() => ref.invalidate(frontDeskDayProvider);

  Future<void> _walkIn(String id) async {
    final done = await pushWithHorizontalTransition<Object?>(
      context,
      WalkInSteps(businessId: id),
    );
    if (done == true && mounted) _reload();
  }

  Future<void> _rooms(String id) async {
    await pushWithHorizontalTransition<void>(
      context,
      RoomsScreen(businessId: id),
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final day = ref.watch(frontDeskDayProvider(_day));
    final d = day.asData?.value;
    final desk = _deskOf(ref);
    final hands = desk == null
        ? null
        : ref.watch(handsProvider(desk)).asData?.value;
    final maySeat = hands?.can('hotel.front_desk.manage') ?? false;
    final mayClose = hands?.can('hotel.rooms.manage') ?? false;
    // A request that waits is said once, on top, not again as an arrival.
    final waits = desk == null
        ? const <String>{}
        : {
            for (final r
                in ref.watch(waitingProvider(desk)).asData?.value ??
                    const <StayRequest>[])
              r.id,
          };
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
        if (desk != null) {
          ref.invalidate(waitingProvider(desk));
          ref.invalidate(handsProvider(desk));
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
            _actions([
              AzFrameAction(
                key: const ValueKey('front-desk-scan'),
                icon: HugeIconsSolid.qrCode01,
                label: 'Scan',
                semanticLabel: 'Scan a guest code',
                primary: true,
                onTap: () => context.push(_scanner(desk)),
              ),
              if (maySeat)
                AzFrameAction(
                  key: const ValueKey('front-desk-walk-in'),
                  icon: HugeIconsSolid.userAdd01,
                  label: 'Walk-in',
                  semanticLabel: 'Somebody walks in',
                  onTap: () => _walkIn(desk!),
                ),
              if (mayClose)
                AzFrameAction(
                  key: const ValueKey('front-desk-rooms'),
                  icon: HugeIconsSolid.bed,
                  label: 'Rooms',
                  semanticLabel: 'Close or open a room',
                  onTap: () => _rooms(desk!),
                ),
              AzFrameAction(
                key: const ValueKey('front-desk-today'),
                icon: _tomorrow
                    ? HugeIconsSolid.calendar03
                    : HugeIconsSolid.checkmarkCircle02,
                label: 'Today',
                semanticLabel: _tomorrow ? 'Show today' : 'Showing today',
                onTap: () => setState(() => _tomorrow = false),
              ),
              AzFrameAction(
                key: const ValueKey('front-desk-tomorrow'),
                icon: _tomorrow
                    ? HugeIconsSolid.checkmarkCircle02
                    : HugeIconsSolid.calendar03,
                label: 'Tomorrow',
                semanticLabel: _tomorrow ? 'Showing tomorrow' : 'Show tomorrow',
                onTap: () => setState(() => _tomorrow = true),
              ),
            ]),
          ],
        ),
      ),
      lower: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
        child: day.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(AzSpace.xxl),
            child: AzLoadingRows(rows: 3),
          ),
          error: (e, _) => StaffEmpty(
            tone: tone,
            text: staffSaid(
              e,
              'The front desk did not load. Pull to try again.',
            ),
          ),
          data: (d) {
            // Everybody is listed once, where they need something first.
            final late = _tomorrow ? const <FrontDeskStay>[] : _late(d);
            final lateIds = {for (final s in late) s.id};
            final departures = d.departures
                .where((s) => !lateIds.contains(s.id))
                .toList();
            final leaving = {...lateIds, for (final s in departures) s.id};
            final staying = d.inHouse
                .where((s) => !leaving.contains(s.id))
                .toList();
            final arrivals = d.arrivals
                .where((s) => !waits.contains(s.id))
                .toList();
            final earlier = _tomorrow
                ? const <FrontDeskStay>[]
                : d.expectedEarlier;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (desk != null)
                  WaitingSection(
                    businessId: desk,
                    tone: tone,
                    onAnswered: _reload,
                  ),
                if (late.isNotEmpty) ...[
                  StaffHeading(
                    title: 'Late to leave',
                    tone: tone,
                    count: late.length,
                  ),
                  for (final s in late)
                    _StayCard(
                      stay: s,
                      tone: tone,
                      kind: _Kind.leaving,
                      day: _day,
                    ),
                ],
                StaffHeading(
                  title: _tomorrow ? 'Arriving tomorrow' : 'Arriving',
                  tone: tone,
                  count: arrivals.length + earlier.length,
                ),
                if (arrivals.isEmpty && earlier.isEmpty)
                  StaffEmpty(
                    tone: tone,
                    text: d.arrivals.isEmpty
                        ? 'Nobody is due.'
                        : 'Nobody else is due.',
                  ),
                for (final s in earlier)
                  _StayCard(
                    stay: s,
                    tone: tone,
                    kind: _Kind.arriving,
                    day: _day,
                    wasDue: true,
                  ),
                for (final s in arrivals)
                  _StayCard(
                    stay: s,
                    tone: tone,
                    kind: _Kind.arriving,
                    day: _day,
                  ),
                StaffHeading(
                  title: _tomorrow ? 'Leaving tomorrow' : 'Leaving',
                  tone: tone,
                  count: departures.length,
                ),
                if (departures.isEmpty)
                  StaffEmpty(
                    tone: tone,
                    text: late.isEmpty
                        ? 'Nobody is due to leave.'
                        : 'Nobody else is due to leave.',
                  ),
                for (final s in departures)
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

  /// Side by side where they fit, on a second line where they do not.
  Widget _actions(List<Widget> all) => LayoutBuilder(
    builder: (context, box) {
      final width = (box.maxWidth / all.length).clamp(68.0, 92.0);
      return Wrap(
        runSpacing: 14,
        children: [for (final a in all) SizedBox(width: width, child: a)],
      );
    },
  );

  List<FrontDeskStay> _late(FrontDeskDay d) => [
    for (final s in {
      for (final s in [...d.inHouse, ...d.departures]) s.id: s,
    }.values)
      if (s.late && s.status == 'CHECKED_IN') s,
  ];

  String _summary(FrontDeskDay d) {
    final late = _tomorrow ? 0 : _late(d).length;
    final parts = <String>[
      if (late > 0) '$late late to leave',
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
    this.wasDue = false,
  });

  final FrontDeskStay stay;
  final AzTwoTone tone;
  final _Kind kind;
  final DateTime day;

  /// They were due on an earlier day and have not come.
  final bool wasDue;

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
    final ok = await AzamanConfirmSheet.show(
      context,
      title: 'Check out ${s.guest}?',
      message: '${s.roomLabel}. The room goes to housekeeping.',
      confirmLabel: 'Check out',
      cancelLabel: 'Not yet',
      confirmKey: const Key('checkout-confirm'),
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
    final stay = widget.stay;
    final job = RoomJob.of(context, may: (a) => a.canRunFrontDesk);
    final account = ref.read(authProvider).user?.id;
    final moved = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      shape: const ContinuousRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(48)),
      ),
      builder: (_) => UncontrolledProviderScope(
        container: scope,
        child: _MoveSheet(stay: stay, job: job, account: account),
      ),
    );
    if (moved != null &&
        mounted &&
        job.changed == null &&
        ref.read(authProvider).user?.id == account &&
        widget.stay.id == stay.id) {
      showStaffNote(
        context,
        stay.status != 'CHECKED_IN'
            ? '${stay.guest} gets room $moved.'
            : '${stay.guest} is now in room $moved.',
      );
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
    final hotel = ref.watch(hotelStaffServiceProvider).workplaceId;
    final canViewBill =
        inHouse &&
        hotel != null &&
        ref.watch(handsProvider(hotel)).asData?.value.can('hotel.folio.view') ==
            true;
    // Another room for somebody who has not come needs their dates, and the
    // hotel whose rooms are free then.
    final mayMove =
        s.room != null &&
        (inHouse || (confirmed && s.when != null && _deskOf(ref) != null));
    final canConfirm =
        widget.kind == _Kind.arriving &&
        stayNeedsConfirming(s) &&
        _canConfirmStays(context, ref);
    final lines = <String>[
      s.roomLabel,
      if (widget.kind == _Kind.arriving && s.room != null)
        arrivalRoomLabel(s.room?.status),
      if (s.partySize != null && s.partySize! > 1) '${s.partySize} guests',
      ?s.when?.words,
    ];
    final note = s.late && widget.kind == _Kind.leaving
        ? s.when?.until == null
              ? 'Should have left by now'
              : 'Should have left at ${s.when!.until}'
        : widget.wasDue
        ? 'Was due earlier and has not come'
        : widget.kind == _Kind.arriving && !confirmed
        ? 'Not confirmed yet'
        : null;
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
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  note,
                  style: AzText.bodyS.copyWith(
                    color: tone.lowerSecondaryInk,
                    fontWeight: s.late || widget.wasDue
                        ? FontWeight.w700
                        : null,
                  ),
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
                if (canViewBill)
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: StaffPill(
                      key: ValueKey('stay-bill-${s.id}'),
                      label: 'Room bill',
                      tone: tone,
                      onTap: _busy ? null : () => showDeskBill(context, s),
                    ),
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
                if (mayMove)
                  StaffPill(
                    key: ValueKey('stay-move-${s.id}'),
                    label: inHouse ? 'Move room' : 'Other room',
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

  /// A guest without an account has nothing to scan or type.
  Future<void> _byPaper() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(hotelStaffServiceProvider)
          .checkInWithoutAccount(widget.stay.id);
      if (!mounted) return;
      Navigator.of(context).pop('${widget.stay.guest} is checked in.');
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
    final paper = !s.hasAzaman;
    final ready = _looked && (paper || _id.text.trim().isNotEmpty) && !_busy;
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
          if (!paper) ...[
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
          ],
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
            onPressed: ready ? (paper ? _byPaper : _byId) : null,
            child: Text(
              _busy
                  ? 'Checking in…'
                  : paper
                  ? 'Check in'
                  : 'Check in by ID',
            ),
          ),
        ],
      ),
    );
  }
}

/// Moving a guest: a free room and the reason. Pops the new room's number.
class _MoveSheet extends ConsumerStatefulWidget {
  const _MoveSheet({
    required this.stay,
    required this.job,
    required this.account,
  });
  final FrontDeskStay stay;
  final RoomJob job;
  final String? account;

  @override
  ConsumerState<_MoveSheet> createState() => _MoveSheetState();
}

class _MoveSheetState extends ConsumerState<_MoveSheet> {
  late final Future<List<StaffRoom>> _rooms;

  /// What every room costs for this stay's own dates; null while it is read
  /// and when it did not come.
  Map<String, RoomForStay>? _costs;
  bool _costing = false;
  final _reason = TextEditingController();
  StaffRoom? _to;
  bool _busy = false;
  bool _locked = false;
  String? _error;

  bool get _current =>
      mounted &&
      widget.job.changed == null &&
      ref.read(authProvider).user?.id == widget.account;

  // An availability read for a stay that already started can cover past
  // nights too. Only rule out conflicts when the dates still apply.
  bool _taken(StaffRoom room) {
    final from = widget.stay.when?.first;
    return _here &&
        from != null &&
        !from.isBefore(ghanaToday()) &&
        _costs?[room.id]?.bookable == false;
  }

  bool get _here => widget.stay.status == 'CHECKED_IN';

  @override
  void initState() {
    super.initState();
    final service = widget.job.service;
    final desk = service.workplaceId ?? ref.read(scheduleBusinessIdProvider);
    final when = widget.stay.when;
    if (desk == null || when == null) {
      _rooms = service.freeRooms();
      return;
    }
    _costing = true;
    final costs = _costsOf(ref.read(deskApiProvider(desk)), when);
    unawaited(
      costs.then<void>(
        (all) {
          if (mounted) {
            setState(() {
              _costs = {for (final r in all) r.room.id: r};
              if (_to != null && _taken(_to!)) _to = null;
              _costing = false;
            });
          }
        },
        onError: (Object _) {
          if (mounted) setState(() => _costing = false);
        },
      ),
    );
    // Somebody who is here needs a room that is ready now; somebody who is
    // still to come needs one that is free on their dates.
    _rooms = _here
        ? service.freeRooms()
        : costs.then(
            (all) => [
              for (final r in all)
                if (r.bookable) StaffRoom(id: r.room.id, number: r.room.number),
            ],
          );
  }

  /// A day that has passed cannot be asked for, so a day stay reads the rooms'
  /// day prices from another day's answer: that price is the same every day.
  Future<List<RoomForStay>> _costsOf(DeskApi api, StayWhen when) =>
      when.forDay && _here ? api.roomsNow() : api.roomsFor(when);

  /// Both prices, said before anything is saved. The guest keeps the price
  /// they agreed.
  String? get _price {
    final to = _to;
    if (to == null) return null;
    if (_costing) return 'Looking up the price…';
    final when = widget.stay.when;
    final cost = _costs?[to.id];
    final now = (when?.forDay ?? false) ? cost?.room.dayPrice : cost?.price;
    final agreed = widget.stay.amountGhs;
    if (now == null || agreed == null) {
      return 'What room ${to.number} costs for these dates is not known. The '
          'guest keeps the price they agreed.';
    }
    return now == agreed
        ? 'Room ${to.number} costs the same, ${cedis(agreed)}.'
        : 'Room ${to.number} costs ${cedis(now)} for these dates. The guest '
              'keeps the price they agreed, ${cedis(agreed)}.';
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _move() async {
    final to = _to;
    final stay = widget.stay;
    final source = stay.room;
    if (_busy ||
        _locked ||
        _costing ||
        to == null ||
        source == null ||
        _taken(to) ||
        _reason.text.trim().isEmpty ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (!_current) {
      setState(() {
        _locked = true;
        _error = 'Your workplace or access changed. Open the front desk again.';
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.job.service.moveRoom(
        stay.id,
        newRoomId: to.id,
        reason: _reason.text,
        expectedRoomId: source.id,
        expectedStatus: stay.status,
      );
      if (!mounted) return;
      closeStaffSheet<String?>(context, _current ? to.number : null);
    } catch (e) {
      if (!mounted) return;
      final active = _current;
      // The move may already have committed. Discard this choice, reload the
      // allocation and require a new review before any other attempt.
      if (active) widget.job.reload();
      setState(() {
        _busy = false;
        _locked = true;
        _error = !active
            ? 'Your workplace or access changed. Open the front desk again.'
            : e is ApiException && e.statusCode == 409
            ? 'The booking or room changed. Close this sheet and check the front desk again.'
            : 'Move not confirmed. Close this sheet and check the guest’s current room before trying again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = widget.stay;
    final service = ref.watch(hotelStaffServiceProvider);
    final account = ref.watch(authProvider.select((a) => a.user?.id));
    if (!identical(service, widget.job.service) || account != widget.account) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Text(
          'Your workplace or access changed. Open the front desk again.',
        ),
      );
    }
    final ready =
        _to != null &&
        !_taken(_to!) &&
        !_locked &&
        _reason.text.trim().isNotEmpty &&
        !_busy &&
        !_costing;
    final price = _costs == null && !_costing && s.amountGhs == null
        ? null
        : _price;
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
          Text('Move ${s.guest}', style: AzText.title),
          const SizedBox(height: 4),
          Text(
            _here
                ? 'Now in ${s.roomLabel.toLowerCase()}. Pick a room that is ready.'
                : 'Booked in ${s.roomLabel.toLowerCase()}. Pick a room that is '
                      'free on their dates.',
            style: AzText.body.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: AzSpace.md),
          FutureBuilder<List<StaffRoom>>(
            future: _rooms,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.all(AzSpace.lg),
                  child: AzLoadingRows(rows: 3),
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
                  .where((r) => r.id != s.room?.id && !_taken(r))
                  .toList();
              if (rooms.isEmpty) {
                return Text(
                  _here
                      ? 'No room is ready right now.'
                      : 'No other room is free on their dates.',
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
                      onSelected: _busy || _locked
                          ? null
                          : (_) => setState(() => _to = r),
                    ),
                ],
              );
            },
          ),
          if (price != null)
            Padding(
              padding: const EdgeInsets.only(top: AzSpace.md),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  price,
                  key: const Key('move-price'),
                  style: AzText.body.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          const SizedBox(height: AzSpace.sm),
          TextField(
            key: const Key('move-reason'),
            controller: _reason,
            enabled: !_busy && !_locked,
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
