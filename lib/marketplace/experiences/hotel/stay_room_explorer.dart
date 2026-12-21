// =============================================================================
// STAY ROOM EXPLORER: find a room by walking the building.
//
//   1. The hotel is drawn from the outside, one band per real floor and one
//      window per real room. A lit window is a room the guest can have.
//   2. Tapping a floor slides it out like a drawer. It tips from the upright
//      facade to a flat row of doors, each with its number, state and rate.
//   3. Tapping a door swings it open on that room: the hotel's photos (or a
//      picture said to be an illustration), who it sleeps, the bed, the price.
//
// Choosing dates or guests asks the server's stay quote and the windows change
// from the ground floor up. Until the answer arrives no window is lit, and a
// failed check says so: a room is never called free on a guess.
//
// Nothing here books, holds or prices a stay. The floors and rooms are the
// hotel's inventory, the total is the quote's own, and "Continue" hands the
// picked room to the existing booking flow. Prices are cedi only; a room with
// no cedi rate says so.
//
// Tiers: Full tips the floor, swings the door and ripples the windows. Lite
// grows and fades. Still (and reduced motion) goes straight to the end state.
// Every step is a plain button with a spoken label; the one swipe (photos) has
// buttons that do the same.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:azaman/models/business_models.dart' show BusinessProfile;
import 'package:azaman/marketplace/share/marketplace_share.dart';
import 'package:azaman/marketplace/share/marketplace_share_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/marketplace/experiences/hotel/stay_decision.dart';
import 'package:azaman/marketplace/experiences/hotel/stay_room_render.dart';
import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/providers/hotel_marketplace_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/storefront_hotel_stay.dart'
    show HotelRoomTypeSummary, hotelRoomTypes;
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/visual/az_vertical_art.dart' show isArtUrl;
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/marketplace/hotel_building_picker.dart'
    show HotelFloor, hotelFloors;

// ── Room state ─────────────────────────────────────────────────────────────

/// What a room's window shows.
enum StayRoomLight {
  /// Open for booking; no dates chosen yet.
  open,

  /// The server says it is free for the dates and the group.
  free,
  tooSmall,
  taken,
  closed,

  /// The server is being asked.
  checking,

  /// The server could not be asked, or did not answer for this room.
  unknown;

  bool get isLit => this == StayRoomLight.open || this == StayRoomLight.free;

  /// The word on the door.
  String get word => switch (this) {
    StayRoomLight.open => 'Open',
    StayRoomLight.free => 'Free',
    StayRoomLight.tooSmall => 'Too small',
    StayRoomLight.taken => 'Taken',
    StayRoomLight.closed => 'Closed',
    StayRoomLight.checking => 'Checking',
    StayRoomLight.unknown => '—',
  };
}

/// A room's light and the sentence that explains it.
class StayRoomStatus {
  const StayRoomStatus(this.light, this.label);
  final StayRoomLight light;
  final String label;
}

/// Where [room] stands for [guests] and, when dates are chosen, [quote].
/// [quote] is null while no dates are chosen.
StayRoomStatus stayRoomStatus(
  HotelRoom room, {
  required int guests,
  AsyncValue<StayQuote>? quote,
}) {
  if (!room.isBookable) {
    return const StayRoomStatus(StayRoomLight.closed, 'Not open for booking');
  }
  if (room.capacity > 0 && room.capacity < guests) {
    return const StayRoomStatus(
      StayRoomLight.tooSmall,
      'Too small for your group',
    );
  }
  if (quote == null) {
    return const StayRoomStatus(
      StayRoomLight.open,
      'Open for booking. Add dates to see if it is free',
    );
  }
  if (quote.isLoading) {
    return const StayRoomStatus(StayRoomLight.checking, 'Checking your dates');
  }
  final answer = quote.hasError ? null : quote.valueOrNull?.rooms[room.id];
  if (answer == null) {
    return const StayRoomStatus(
      StayRoomLight.unknown,
      'Not confirmed for these dates',
    );
  }
  if (answer.bookable) {
    return const StayRoomStatus(StayRoomLight.free, 'Free for your dates');
  }
  return StayRoomStatus(switch (answer.reason) {
    'TOO_SMALL' => StayRoomLight.tooSmall,
    'BOOKED' => StayRoomLight.taken,
    _ => StayRoomLight.closed,
  }, answer.reasonLabel ?? 'Not available for these dates');
}

/// "3 of 6 free", "None open" or "Checking 6 rooms" for one floor.
String stayFloorCount(List<StayRoomLight> lights, {required bool dated}) {
  final n = lights.length;
  if (lights.contains(StayRoomLight.checking)) {
    return 'Checking $n ${n == 1 ? 'room' : 'rooms'}';
  }
  final lit = lights.where((l) => l.isLit).length;
  final word = dated ? 'free' : 'open';
  if (lit == 0) {
    return lights.contains(StayRoomLight.unknown)
        ? 'Not confirmed'
        : 'None $word';
  }
  return '$lit of $n $word';
}

/// The most guests any room of the hotel takes, as the booking flow counts it.
int stayMaxGuests(List<HotelRoom> rooms) => rooms.isEmpty
    ? 10
    : rooms.map((r) => r.capacity).reduce(math.max).clamp(1, 20);

String? _cedi(StayPrice? p) => p != null && p.isCedi ? p.label : null;

// ── Colours of the building ────────────────────────────────────────────────

const Color _wall = Color(0xFF0B3F48);
const Color _wallDeep = Color(0xFF082F36);
const Color _lamp = Color(0xFFFFD27A);
const Color _pane = Color(0xFF17545E);
const Color _wallInk = Colors.white;
const Color _wallMuted = Color(0xFFC4DDE0);

/// Floors shown at once; a taller hotel gets lift buttons.
const int _floorsShown = 5;

/// Doors shown before "Show all".
const int _doorsShown = 12;

/// Windows drawn on one floor; the words beside them count every room.
const int _windowsShown = 12;

class StayRoomExplorer extends ConsumerStatefulWidget {
  const StayRoomExplorer({
    super.key,
    required this.bizId,
    required this.rooms,
    required this.colors,
    required this.onContinue,
    required this.onAboutType,
    this.business,
    this.initialRoomId,
  });
  final BusinessProfile? business;
  final String? initialRoomId;
  final String bizId;
  final List<HotelRoom> rooms;
  final AzamanColors colors;

  /// Takes a room that is free for the dates to the booking flow.
  final ValueChanged<HotelRoom> onContinue;

  /// Opens the page of the room's type.
  final ValueChanged<HotelRoomTypeSummary> onAboutType;

  @override
  ConsumerState<StayRoomExplorer> createState() => _StayRoomExplorerState();
}

class _StayRoomExplorerState extends ConsumerState<StayRoomExplorer> {
  final _roomKey = GlobalKey();
  late List<HotelFloor> _floors = hotelFloors(widget.rooms);

  /// The open floor and room are kept by identity, so a refreshed inventory
  /// never leaves the guest looking at a different room.
  String? _openFloor;
  String? _roomId;
  int _top = 0;
  bool _allDoors = false;

  @override
  void initState() {
    super.initState();
    final id = widget.initialRoomId;
    if (id == null || id.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final room = widget.rooms
          .where(
            (r) => r.id == id && r.businessProfileId == widget.business?.id,
          )
          .firstOrNull;
      if (room == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This room is no longer listed.')),
        );
        return;
      }
      _lookIn(room);
    });
  }

  MarketplaceShare? _share(HotelRoom room) {
    final b = widget.business;
    if (b == null ||
        b.isSuspended ||
        room.businessProfileId != b.id ||
        room.id.isEmpty) {
      return null;
    }
    return MarketplaceShare.deal(
      bizId: b.bizId,
      businessName: b.businessName,
      title: room.displayType,
      roomId: room.id,
      detail: 'Check dates for current rates and availability',
      imageUrl: room.imageUrls.firstOrNull,
    );
  }

  static String _idOf(HotelFloor f) => '${f.floor ?? 'other'}';

  @override
  void didUpdateWidget(StayRoomExplorer old) {
    super.didUpdateWidget(old);
    if (old.rooms == widget.rooms) return;
    _floors = hotelFloors(widget.rooms);
    if (!_floors.any((f) => _idOf(f) == _openFloor)) _openFloor = null;
    if (!widget.rooms.any((r) => r.id == _roomId)) _roomId = null;
    _top = _top.clamp(0, _maxTop);
  }

  bool get _hasLift => _floors.length > _floorsShown + 1;
  int get _maxTop => _hasLift ? _floors.length - _floorsShown : 0;

  /// The tier in a tap handler: read, not watched.
  bool get _stillNow =>
      azReducedMotion(context) || ref.read(azBaseTierProvider) == AzTier.still;

  void _lift(int by) {
    AzamanHaptics.selection();
    setState(() => _top = (_top + by).clamp(0, _maxTop));
  }

  void _toggleFloor(HotelFloor f) {
    AzamanHaptics.selection();
    setState(() {
      _openFloor = _openFloor == _idOf(f) ? null : _idOf(f);
      _roomId = null;
      _allDoors = false;
    });
  }

  void _lookIn(HotelRoom room, {bool reveal = true}) {
    final at = _floors.indexWhere((f) => f.rooms.any((r) => r.id == room.id));
    if (at < 0) return;
    AzamanHaptics.selection();
    setState(() {
      final id = _idOf(_floors[at]);
      if (id != _openFloor) _allDoors = false;
      _openFloor = id;
      _roomId = room.id;
      if (_hasLift && (at < _top || at >= _top + _floorsShown)) {
        _top = at.clamp(0, _maxTop);
      }
    });
    if (!reveal) return;
    final still = _stillNow;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _roomKey.currentContext;
      if (!mounted || target == null) return;
      final scroll = Scrollable.maybeOf(target);
      final box = target.findRenderObject();
      if (scroll == null || box is! RenderBox || !box.hasSize) return;
      final position = scroll.position;
      final header = MediaQuery.paddingOf(target).top + 74;
      final offset =
          (position.pixels + box.localToGlobal(Offset.zero).dy - header)
              .clamp(position.minScrollExtent, position.maxScrollExtent)
              .toDouble();
      if (still) {
        position.jumpTo(offset);
      } else {
        position.animateTo(
          offset,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  StateController<StayDecision> get _decision =>
      ref.read(stayDecisionProvider(widget.bizId).notifier);

  Future<void> _pickDates() async {
    AzamanHaptics.selection();
    final now = DateTime.now();
    final today = DateUtils.dateOnly(now);
    final d = _decision.state;
    final picked = await showDateRangePicker(
      context: context,
      firstDate: today,
      lastDate: DateTime(now.year + 1, now.month, now.day),
      initialDateRange: d.datesChosen && !d.checkIn!.isBefore(today)
          ? DateTimeRange(start: d.checkIn!, end: d.checkOut!)
          : null,
      helpText: 'Check-in and check-out',
    );
    if (!mounted || picked == null) return;
    final from = DateUtils.dateOnly(picked.start);
    final to = DateUtils.dateOnly(picked.end);
    if (!to.isAfter(from)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pick a check-out day after check-in.')),
      );
      return;
    }
    _decision.state = _decision.state.copyWith(checkIn: from, checkOut: to);
  }

  void _setGuests(int n) {
    AzamanHaptics.selection();
    _decision.state = _decision.state.copyWith(guests: n);
  }

  void _clearDates() {
    AzamanHaptics.selection();
    _decision.state = _decision.state.copyWith(clearDates: true);
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final tier = azTierOf(context, ref);
    final decision = ref.watch(stayDecisionProvider(widget.bizId));
    final maxGuests = stayMaxGuests(widget.rooms);
    final guests = decision.guests.clamp(1, maxGuests);
    final dated = decision.datesChosen;
    final quoteKey = dated
        ? stayQuoteKey(
            widget.bizId,
            decision.checkIn!,
            decision.checkOut!,
            guests,
          )
        : null;
    final quote = quoteKey == null
        ? null
        : ref.watch(stayQuoteProvider(quoteKey));
    final status = {
      for (final r in widget.rooms)
        r.id: stayRoomStatus(r, guests: guests, quote: quote),
    };
    void retry() {
      if (quoteKey != null) ref.invalidate(stayQuoteProvider(quoteKey));
    }

    final shown = _hasLift
        ? _floors.sublist(_top, _top + _floorsShown)
        : _floors;
    return Column(
      key: const Key('stay-explorer'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Find your room',
            style: AzText.titleL.copyWith(color: colors.textPrimary),
          ),
        ),
        const SizedBox(height: AzSpace.xs),
        Text(
          'Slide out a floor, then open a door to look inside.',
          style: AzText.body.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: AzSpace.lg),
        _StayInputs(
          decision: decision,
          guests: guests,
          maxGuests: maxGuests,
          colors: colors,
          onDates: _pickDates,
          onClear: _clearDates,
          onGuests: _setGuests,
        ),
        const SizedBox(height: AzSpace.md),
        _StatusLine(
          lights: [for (final s in status.values) s.light],
          quote: quote,
          guests: guests,
          colors: colors,
          onRetry: retry,
        ),
        const SizedBox(height: AzSpace.md),
        // The parapet: the roof line above the top floor.
        if (_top == 0)
          Container(
            height: 10,
            margin: const EdgeInsets.symmetric(horizontal: 32),
            decoration: const BoxDecoration(
              color: _wallDeep,
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(AzRadius.sm),
              ),
            ),
          ),
        Material(
          key: const Key('stay-facade-floors'),
          color: _wall,
          borderRadius: AzRadius.brXl,
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_hasLift)
                _LiftButton(
                  key: const Key('stay-lift-up'),
                  label: 'Higher floors',
                  icon: HugeIconsStroke.arrowUp01,
                  onTap: _top > 0 ? () => _lift(-_floorsShown) : null,
                ),
              for (var i = 0; i < shown.length; i++) ...[
                if (i > 0)
                  const ColoredBox(
                    color: _wallDeep,
                    child: SizedBox(height: 3),
                  ),
                _FloorBand(
                  key: ValueKey('stay-floor-${_idOf(shown[i])}'),
                  floor: shown[i],
                  lights: [for (final r in shown[i].rooms) status[r.id]!.light],
                  dated: dated,
                  open: _idOf(shown[i]) == _openFloor,
                  step: (shown.length - 1 - i) * 4,
                  tier: tier,
                  onTap: () => _toggleFloor(shown[i]),
                ),
                if (_idOf(shown[i]) == _openFloor)
                  _FloorDrawer(
                    key: ValueKey('stay-drawer-${_idOf(shown[i])}'),
                    tier: tier,
                    child: _corridor(
                      floor: shown[i],
                      status: status,
                      nights: decision.nights ?? 0,
                      quote: quote,
                      tier: tier,
                      retry: retry,
                    ),
                  ),
              ],
              if (_hasLift)
                _LiftButton(
                  key: const Key('stay-lift-down'),
                  label: 'Lower floors',
                  icon: HugeIconsStroke.arrowDown01,
                  onTap: _top < _maxTop ? () => _lift(_floorsShown) : null,
                ),
            ],
          ),
        ),
        const SizedBox(height: AzSpace.md),
        _Legend(dated: dated, colors: colors),
        const SizedBox(height: AzSpace.sm),
        Text(
          'A diagram of the hotel\'s floors and room numbers, not a floor plan '
          'to scale.',
          style: AzText.bodyS.copyWith(color: colors.textSecondary),
        ),
      ],
    );
  }

  /// The slid-out floor: its doors, and the room behind the opened one.
  Widget _corridor({
    required HotelFloor floor,
    required Map<String, StayRoomStatus> status,
    required int nights,
    required AsyncValue<StayQuote>? quote,
    required AzTier tier,
    required VoidCallback retry,
  }) {
    final colors = widget.colors;
    final rooms = floor.rooms;
    final at = rooms.indexWhere((r) => r.id == _roomId);
    final all = _allDoors || at >= _doorsShown || rooms.length <= _doorsShown;
    final doors = all ? rooms : rooms.sublist(0, _doorsShown);
    final room = at < 0 ? null : rooms[at];

    // A room that cannot be had points to one of the same type that can.
    final alternative = room == null || status[room.id]!.light.isLit
        ? null
        : widget.rooms
              .where(
                (r) =>
                    r.displayType == room.displayType &&
                    status[r.id]!.light.isLit,
              )
              .firstOrNull;

    return Material(
      color: colors.surface,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, box) {
                final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
                final columns = scale > 1.35 || box.maxWidth < 260
                    ? 2
                    : (box.maxWidth >= 440 ? 4 : 3);
                const gap = 10.0;
                final width = ((box.maxWidth - gap * (columns - 1)) / columns)
                    .floorToDouble();
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final r in doors)
                      SizedBox(
                        width: width,
                        child: _Door(
                          key: ValueKey('stay-door-${r.id}'),
                          room: r,
                          status: status[r.id]!,
                          selected: r.id == _roomId,
                          colors: colors,
                          onTap: () => _lookIn(r),
                        ),
                      ),
                  ],
                );
              },
            ),
            if (!all)
              TextButton(
                key: const Key('stay-doors-all'),
                style: TextButton.styleFrom(
                  foregroundColor: colors.textPrimary,
                  minimumSize: const Size(48, 48),
                ),
                onPressed: () => setState(() => _allDoors = true),
                child: Text('Show all ${rooms.length} rooms'),
              ),
            if (room != null) ...[
              const SizedBox(height: AzSpace.lg),
              KeyedSubtree(
                key: _roomKey,
                child: _RoomView(
                  share: _share(room),
                  key: ValueKey('stay-look-${room.id}'),
                  room: room,
                  floorLabel: floor.label,
                  status: status[room.id]!,
                  quote: quote?.valueOrNull?.rooms[room.id],
                  nights: nights,
                  tier: tier,
                  colors: colors,
                  onPrevious: at > 0
                      ? () => _lookIn(rooms[at - 1], reveal: false)
                      : null,
                  onNext: at < rooms.length - 1
                      ? () => _lookIn(rooms[at + 1], reveal: false)
                      : null,
                  onDates: _pickDates,
                  onRetry: retry,
                  onContinue: () => widget.onContinue(room),
                  alternative: alternative,
                  onAlternative: _lookIn,
                  onAboutType: () => widget.onAboutType(
                    hotelRoomTypes(
                      widget.rooms,
                    ).firstWhere((t) => t.type == room.displayType),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ── Dates and guests ───────────────────────────────────────────────────────

class _StayInputs extends StatelessWidget {
  const _StayInputs({
    required this.decision,
    required this.guests,
    required this.maxGuests,
    required this.colors,
    required this.onDates,
    required this.onClear,
    required this.onGuests,
  });

  final StayDecision decision;
  final int guests;
  final int maxGuests;
  final AzamanColors colors;
  final VoidCallback onDates;
  final VoidCallback onClear;
  final ValueChanged<int> onGuests;

  @override
  Widget build(BuildContext context) {
    final day = DateFormat('EEE d MMM');
    final n = decision.nights ?? 0;
    final dates = decision.datesChosen
        ? '${day.format(decision.checkIn!)} to '
              '${day.format(decision.checkOut!)} · '
              '$n ${n == 1 ? 'night' : 'nights'}'
        : 'Add your dates';
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
      decoration: BoxDecoration(
        color: colors.softSurface,
        borderRadius: AzRadius.brXl,
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  button: true,
                  label: 'Dates: $dates',
                  onTap: onDates,
                  excludeSemantics: true,
                  child: GestureDetector(
                    key: const Key('stay-explorer-dates'),
                    behavior: HitTestBehavior.opaque,
                    onTap: onDates,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Row(
                        children: [
                          Icon(
                            HugeIconsStroke.calendar03,
                            size: 20,
                            color: colors.textPrimary,
                          ),
                          const SizedBox(width: AzSpace.md),
                          Expanded(
                            child: Text(
                              dates,
                              style: AzText.bodyL.copyWith(
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (decision.datesChosen)
                _IconAction(
                  key: const Key('stay-explorer-clear-dates'),
                  label: 'Clear dates',
                  icon: HugeIconsStroke.cancel01,
                  colors: colors,
                  onTap: onClear,
                ),
            ],
          ),
          Container(
            height: 1,
            margin: const EdgeInsets.only(right: AzSpace.md),
            color: colors.divider,
          ),
          Row(
            children: [
              Icon(
                HugeIconsStroke.userMultiple,
                size: 20,
                color: colors.textPrimary,
              ),
              const SizedBox(width: AzSpace.md),
              Expanded(
                child: Text(
                  '$guests ${guests == 1 ? 'guest' : 'guests'}',
                  key: const Key('stay-explorer-guests'),
                  style: AzText.bodyL.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _IconAction(
                key: const Key('stay-explorer-fewer'),
                label: 'Fewer guests',
                icon: HugeIconsStroke.minusSign,
                colors: colors,
                onTap: guests > 1 ? () => onGuests(guests - 1) : null,
              ),
              _IconAction(
                key: const Key('stay-explorer-more'),
                label: 'More guests',
                icon: HugeIconsStroke.plusSign,
                colors: colors,
                onTap: guests < maxGuests ? () => onGuests(guests + 1) : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A 48 dp icon button with a spoken name.
class _IconAction extends StatelessWidget {
  const _IconAction({
    super.key,
    required this.label,
    required this.icon,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final AzamanColors colors;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    onPressed: onTap,
    icon: Icon(
      icon,
      size: 20,
      color: onTap == null
          ? colors.textTertiary.withValues(alpha: 0.5)
          : colors.textPrimary,
    ),
  );
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({
    required this.lights,
    required this.quote,
    required this.guests,
    required this.colors,
    required this.onRetry,
  });

  final List<StayRoomLight> lights;
  final AsyncValue<StayQuote>? quote;
  final int guests;
  final AzamanColors colors;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final lit = lights.where((s) => s.isLit).length;
    final party = '$guests ${guests == 1 ? 'guest' : 'guests'}';
    final q = quote;
    final failed = q != null && !q.isLoading && q.hasError;
    final String text;
    if (q == null) {
      text = lit == 0
          ? 'No room is open for $party right now.'
          : '$lit ${lit == 1 ? 'room' : 'rooms'} open for $party. Add dates '
                'to see which are free.';
    } else if (q.isLoading) {
      text = 'Checking every room for your dates…';
    } else if (failed) {
      text = 'Could not check these dates, so no room is shown as free.';
    } else if (lit == 0) {
      text =
          'No room is confirmed free for $party on these dates. Try other '
          'dates or a smaller group.';
    } else {
      text =
          '$lit ${lit == 1 ? 'room is' : 'rooms are'} free for $party on your '
          'dates.';
    }
    return Row(
      children: [
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Text(
              text,
              key: const Key('stay-explorer-status'),
              style: AzText.body.copyWith(color: colors.textSecondary),
            ),
          ),
        ),
        if (failed)
          TextButton(
            key: const Key('stay-explorer-retry'),
            style: TextButton.styleFrom(
              foregroundColor: colors.textPrimary,
              minimumSize: const Size(48, 48),
            ),
            onPressed: onRetry,
            child: const Text('Try again'),
          ),
      ],
    );
  }
}

// ── The facade ─────────────────────────────────────────────────────────────

class _LiftButton extends StatelessWidget {
  const _LiftButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: onTap,
    style: TextButton.styleFrom(
      foregroundColor: _wallInk,
      disabledForegroundColor: _wallMuted.withValues(alpha: 0.5),
      backgroundColor: _wallDeep,
      minimumSize: const Size.fromHeight(48),
      shape: const RoundedRectangleBorder(),
    ),
    icon: Icon(icon, size: 18),
    label: Text(label),
  );
}

class _FloorBand extends StatelessWidget {
  const _FloorBand({
    super.key,
    required this.floor,
    required this.lights,
    required this.dated,
    required this.open,
    required this.step,
    required this.tier,
    required this.onTap,
  });

  final HotelFloor floor;
  final List<StayRoomLight> lights;
  final bool dated;
  final bool open;

  /// How many window-steps the ripple waits before reaching this floor.
  final int step;
  final AzTier tier;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final count = stayFloorCount(lights, dated: dated);
    return Semantics(
      button: true,
      expanded: open,
      label: '${floor.label}, $count',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  flex: 5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        floor.label,
                        style: AzText.bodyL.copyWith(
                          color: _wallInk,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        count,
                        style: AzText.bodyS.copyWith(color: _wallMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AzSpace.sm),
                Expanded(
                  flex: 7,
                  child: _FloorWindows(lights: lights, step: step, tier: tier),
                ),
                const SizedBox(width: AzSpace.sm),
                Icon(
                  open
                      ? HugeIconsStroke.arrowUp01
                      : HugeIconsStroke.arrowDown01,
                  size: 18,
                  color: _wallInk,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FloorWindows extends StatefulWidget {
  const _FloorWindows({
    required this.lights,
    required this.step,
    required this.tier,
  });

  final List<StayRoomLight> lights;
  final int step;
  final AzTier tier;

  @override
  State<_FloorWindows> createState() => _FloorWindowsState();
}

class _FloorWindowsState extends State<_FloorWindows>
    with SingleTickerProviderStateMixin {
  static const int _stepMs = 30;
  static const int _fadeMs = 220;

  late final AnimationController _c;
  late List<StayRoomLight> _from = widget.lights;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: _fadeMs),
      value: 1,
    );
  }

  @override
  void didUpdateWidget(_FloorWindows old) {
    super.didUpdateWidget(old);
    if (listEquals(old.lights, widget.lights)) {
      if (widget.tier == AzTier.still) _c.value = 1;
      return;
    }
    // Going dark to check is immediate; it is the answer that ripples.
    final travels =
        widget.tier != AzTier.still &&
        old.lights.length == widget.lights.length &&
        !widget.lights.contains(StayRoomLight.checking);
    if (!travels) {
      _from = widget.lights;
      _c.value = 1;
      return;
    }
    _from = old.lights;
    final windows = math.min(widget.lights.length, _windowsShown);
    _c.duration = Duration(
      milliseconds: widget.tier == AzTier.full
          ? _fadeMs + _stepMs * (widget.step + windows)
          : _fadeMs,
    );
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double _progressOf(int i) {
    if (_c.value >= 1) return 1;
    if (widget.tier != AzTier.full) return _c.value;
    final ms = _c.value * _c.duration!.inMilliseconds;
    return ((ms - _stepMs * (widget.step + i)) / _fadeMs).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final n = math.min(widget.lights.length, _windowsShown);
    return SizedBox(
      height: 34,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) => CustomPaint(
          size: Size.infinite,
          painter: StayWindowPainter(
            from: _from.take(n).toList(),
            to: widget.lights.take(n).toList(),
            progress: [for (var i = 0; i < n; i++) _progressOf(i)],
          ),
        ),
      ),
    );
  }
}

/// The windows of one floor. The state is drawn as a shape as well as a
/// colour: curtains for taken, a shutter for closed, a bar for too small, an
/// empty frame for not known.
class StayWindowPainter extends CustomPainter {
  const StayWindowPainter({
    required this.from,
    required this.to,
    required this.progress,
  });

  final List<StayRoomLight> from;
  final List<StayRoomLight> to;
  final List<double> progress;

  static Color _fill(StayRoomLight l) => switch (l) {
    StayRoomLight.open || StayRoomLight.free => _lamp,
    StayRoomLight.checking || StayRoomLight.unknown => _wall,
    _ => _pane,
  };

  @override
  void paint(Canvas canvas, Size size) {
    final n = to.length;
    if (n == 0) return;
    const gap = 5.0;
    final w = math.min(18.0, (size.width - gap * (n - 1)) / n);
    if (w <= 0) return;
    final h = math.min(28.0, size.height);
    final left = size.width - (w * n + gap * (n - 1));
    final top = (size.height - h) / 2;
    final line = Paint()
      ..color = _wallMuted
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    final mullion = Paint()
      ..color = _wall
      ..strokeWidth = 1.2;
    for (var i = 0; i < n; i++) {
      final rect = Rect.fromLTWH(left + i * (w + gap), top, w, h);
      final frame = RRect.fromRectAndCorners(
        rect,
        topLeft: Radius.circular(w * 0.45),
        topRight: Radius.circular(w * 0.45),
        bottomLeft: const Radius.circular(2),
        bottomRight: const Radius.circular(2),
      );
      final p = progress[i];
      canvas.drawRRect(
        frame,
        Paint()..color = Color.lerp(_fill(from[i]), _fill(to[i]), p)!,
      );
      final shown = p >= 0.5 ? to[i] : from[i];
      canvas.save();
      canvas.clipRRect(frame);
      switch (shown) {
        case StayRoomLight.open:
        case StayRoomLight.free:
          canvas.drawLine(rect.topCenter, rect.bottomCenter, mullion);
        case StayRoomLight.taken:
          for (final f in const [0.22, 0.4, 0.6, 0.78]) {
            final x = rect.left + w * f;
            canvas.drawLine(Offset(x, rect.top), Offset(x, rect.bottom), line);
          }
        case StayRoomLight.closed:
          for (final f in const [0.3, 0.5, 0.7, 0.9]) {
            final y = rect.top + h * f;
            canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), line);
          }
        case StayRoomLight.tooSmall:
          canvas.drawLine(rect.bottomLeft, rect.topRight, line);
        case StayRoomLight.checking:
        case StayRoomLight.unknown:
          break;
      }
      canvas.restore();
      if (!shown.isLit) canvas.drawRRect(frame.deflate(0.7), line);
    }
  }

  @override
  bool shouldRepaint(StayWindowPainter old) =>
      !listEquals(old.progress, progress) ||
      !listEquals(old.to, to) ||
      !listEquals(old.from, from);
}

class _Legend extends StatelessWidget {
  const _Legend({required this.dated, required this.colors});
  final bool dated;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: AzSpace.lg,
    runSpacing: AzSpace.sm,
    children: [
      _item(StayRoomLight.free, dated ? 'Free' : 'Open'),
      if (dated) _item(StayRoomLight.taken, 'Taken'),
      _item(StayRoomLight.tooSmall, 'Too small'),
      _item(StayRoomLight.closed, 'Closed'),
      if (dated) _item(StayRoomLight.unknown, 'Not confirmed'),
    ],
  );

  Widget _item(StayRoomLight light, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 22,
        height: 26,
        padding: const EdgeInsets.all(3),
        decoration: const BoxDecoration(
          color: _wall,
          borderRadius: AzRadius.brXs,
        ),
        child: CustomPaint(
          painter: StayWindowPainter(
            from: [light],
            to: [light],
            progress: const [1],
          ),
        ),
      ),
      const SizedBox(width: 6),
      Text(label, style: AzText.bodyS.copyWith(color: colors.textSecondary)),
    ],
  );
}

// ── Floor to doors ─────────────────────────────────────────────────────────

/// Slides a floor out from under its band. Full also tips it from upright to
/// flat, hinged at the facade.
class _FloorDrawer extends StatefulWidget {
  const _FloorDrawer({super.key, required this.tier, required this.child});
  final AzTier tier;
  final Widget child;

  @override
  State<_FloorDrawer> createState() => _FloorDrawerState();
}

class _FloorDrawerState extends State<_FloorDrawer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.tier == AzTier.full ? 460 : 200),
    );
    if (widget.tier == AzTier.still) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void didUpdateWidget(_FloorDrawer old) {
    super.didUpdateWidget(old);
    if (widget.tier == AzTier.still) _c.value = 1;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    child: widget.child,
    builder: (context, child) {
      final t = Curves.easeOutCubic.transform(_c.value);
      final tilt = widget.tier == AzTier.full ? (1 - t) * 1.15 : 0.0;
      return ClipRect(
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: t,
          child: Opacity(
            opacity: widget.tier == AzTier.lite ? t : 1,
            child: Transform(
              alignment: Alignment.topCenter,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0012)
                ..rotateX(tilt),
              child: child,
            ),
          ),
        ),
      );
    },
  );
}

class _Door extends StatelessWidget {
  const _Door({
    super.key,
    required this.room,
    required this.status,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final HotelRoom room;
  final StayRoomStatus status;
  final bool selected;
  final AzamanColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final lit = status.light.isLit;
    final price = room.nightly;
    final rate = price != null && price.isCedi ? price.short : null;
    final number = room.roomNumber.isEmpty ? '—' : room.roomNumber;
    return Semantics(
      button: true,
      selected: selected,
      label:
          'Room $number, ${room.displayType}, '
          '${rate == null ? 'price unavailable' : '$rate a night'}, '
          '${status.label}',
      hint: 'Opens the door to look inside',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: lit ? colors.card : colors.softSurface,
        shape: RoundedRectangleBorder(
          borderRadius: AzRadius.brMd,
          side: BorderSide(
            color: selected ? colors.textPrimary : colors.divider,
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 88),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          number,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AzText.title.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w800,
                            fontFeatures: AzText.tabular,
                          ),
                        ),
                      ),
                      Icon(
                        lit ? HugeIconsStroke.door01 : HugeIconsStroke.doorLock,
                        size: 16,
                        color: colors.textSecondary,
                      ),
                    ],
                  ),
                  const SizedBox(height: AzSpace.xs),
                  Text(
                    status.light.word,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AzText.bodyS.copyWith(
                      color: lit ? colors.textPrimary : colors.textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  // A price is shrunk to fit, never cut short.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      rate ?? 'No price',
                      maxLines: 1,
                      style: AzText.bodyS.copyWith(
                        color: colors.textSecondary,
                        fontFeatures: AzText.tabular,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Door to room ───────────────────────────────────────────────────────────

class _RoomView extends StatelessWidget {
  final MarketplaceShare? share;
  const _RoomView({
    this.share,
    super.key,
    required this.room,
    required this.floorLabel,
    required this.status,
    required this.quote,
    required this.nights,
    required this.tier,
    required this.colors,
    required this.onPrevious,
    required this.onNext,
    required this.onDates,
    required this.onRetry,
    required this.onContinue,
    required this.alternative,
    required this.onAlternative,
    required this.onAboutType,
  });

  final HotelRoom room;
  final String floorLabel;
  final StayRoomStatus status;
  final RoomQuote? quote;
  final int nights;
  final AzTier tier;
  final AzamanColors colors;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback onDates;
  final VoidCallback onRetry;
  final VoidCallback onContinue;
  final HotelRoom? alternative;
  final ValueChanged<HotelRoom> onAlternative;
  final VoidCallback onAboutType;

  /// The amount and what it is for. Once the server has priced the dates it
  /// is the quote's own total, else the hotel's nightly rate; never nights
  /// times rate.
  (String, String) get _price {
    if (status.light == StayRoomLight.free) {
      final total = _cedi(quote?.total);
      return total == null
          ? ('—', 'No cedi price for these dates')
          : (
              total,
              'Room total for $nights ${nights == 1 ? 'night' : 'nights'}',
            );
    }
    final nightly = _cedi(room.nightly);
    if (nightly == null) {
      return ('Price unavailable', 'The hotel has not set a cedi rate');
    }
    final weekend = _cedi(room.weekendNightly);
    return (
      nightly,
      weekend == null ? 'a night' : 'a night · $weekend at the weekend',
    );
  }

  (String, VoidCallback?) get _action => switch (status.light) {
    StayRoomLight.open => ('Add dates for this room', onDates),
    StayRoomLight.free => ('Continue with room ${room.roomNumber}', onContinue),
    StayRoomLight.checking => ('Checking your dates…', null),
    StayRoomLight.unknown => ('Check again', onRetry),
    StayRoomLight.tooSmall ||
    StayRoomLight.taken ||
    StayRoomLight.closed => (status.label, null),
  };

  @override
  Widget build(BuildContext context) {
    final r = room;
    final photos = <String>{
      for (final u in r.imageUrls)
        if (u.trim().isNotEmpty) u.trim(),
    }.toList();
    final bed = r.bedConfig?.trim() ?? '';
    final facts = [
      floorLabel,
      r.capacity > 0 ? 'Sleeps ${r.capacity}' : 'Sleeps —',
      bed.isEmpty ? 'Bed —' : bed,
    ].join(' · ');
    final amenities = [
      for (final a in r.amenities)
        if (a.trim().isNotEmpty) a.trim(),
    ];
    final (amount, per) = _price;
    final (cta, act) = _action;
    final other = alternative;
    final quiet = TextButton.styleFrom(
      foregroundColor: colors.textPrimary,
      minimumSize: const Size(48, 48),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _IconAction(
              key: const Key('stay-look-previous'),
              label: 'Previous room',
              icon: HugeIconsStroke.arrowLeft01,
              colors: colors,
              onTap: onPrevious,
            ),
            Expanded(
              child: Semantics(
                header: true,
                liveRegion: true,
                child: Text(
                  'Room ${r.roomNumber.isEmpty ? '—' : r.roomNumber}',
                  key: const Key('stay-look-title'),
                  textAlign: TextAlign.center,
                  style: AzText.titleL.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            _IconAction(
              key: const Key('stay-look-next'),
              label: 'Next room',
              icon: HugeIconsStroke.arrowRight01,
              colors: colors,
              onTap: onNext,
            ),
          ],
        ),
        const SizedBox(height: AzSpace.sm),
        Stack(
          children: [
            if (photos.isEmpty)
              StayRoomPreview(
                roomType: r.roomType,
                bed: r.bedConfig,
                textColor: colors.textPrimary,
                mutedColor: colors.textSecondary,
              )
            else
              _RoomPhotos(photos: photos, room: r, tier: tier, colors: colors),
            Positioned.fill(
              child: _DoorLeaf(number: r.roomNumber, tier: tier),
            ),
          ],
        ),
        const SizedBox(height: AzSpace.md),
        Text(
          r.displayType,
          style: AzText.title.copyWith(color: colors.textPrimary),
        ),
        const SizedBox(height: 2),
        Text(facts, style: AzText.body.copyWith(color: colors.textSecondary)),
        if (amenities.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            amenities.take(4).join(' · '),
            style: AzText.body.copyWith(color: colors.textSecondary),
          ),
        ],
        const SizedBox(height: AzSpace.md),
        Text(
          amount,
          key: const Key('stay-look-price'),
          style: AzText.titleL.copyWith(
            color: colors.textPrimary,
            fontWeight: FontWeight.w800,
            fontFeatures: AzText.tabular,
          ),
        ),
        Text(per, style: AzText.body.copyWith(color: colors.textSecondary)),
        const SizedBox(height: AzSpace.sm),
        Text(
          status.label,
          key: const Key('stay-look-status'),
          style: AzText.body.copyWith(
            color: colors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AzSpace.md),
        FilledButton(
          key: const Key('stay-look-action'),
          onPressed: act,
          style: FilledButton.styleFrom(
            backgroundColor: colors.accent,
            foregroundColor: colors.accent.computeLuminance() > .179
                ? Colors.black
                : Colors.white,
            disabledBackgroundColor: colors.softSurface,
            disabledForegroundColor: colors.textSecondary,
            minimumSize: const Size.fromHeight(52),
          ),
          child: Text(cta, textAlign: TextAlign.center),
        ),
        if (share case final listing?)
          TextButton.icon(
            style: quiet,
            onPressed: () => showMarketplaceShareSheet(context, listing),
            icon: const Icon(HugeIconsStroke.share01),
            label: const Text('Share this room'),
          ),
        if (status.light == StayRoomLight.free)
          Padding(
            padding: const EdgeInsets.only(top: AzSpace.xs),
            child: Text(
              'Nothing is booked yet. You review the stay next.',
              textAlign: TextAlign.center,
              style: AzText.bodyS.copyWith(color: colors.textSecondary),
            ),
          ),
        if (other != null)
          TextButton(
            key: const Key('stay-look-alternative'),
            style: quiet,
            onPressed: () => onAlternative(other),
            child: Text(
              'See room ${other.roomNumber}: same type, '
              '${nights > 0 ? 'free for your dates' : 'open for booking'}',
              textAlign: TextAlign.center,
            ),
          ),
        TextButton(
          key: const Key('stay-look-type'),
          style: quiet,
          onPressed: onAboutType,
          child: Text(
            'More about ${r.displayType}',
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }
}

/// The photos the hotel put on this room. Swipe, or use the buttons.
class _RoomPhotos extends StatefulWidget {
  const _RoomPhotos({
    required this.photos,
    required this.room,
    required this.tier,
    required this.colors,
  });

  final List<String> photos;
  final HotelRoom room;
  final AzTier tier;
  final AzamanColors colors;

  @override
  State<_RoomPhotos> createState() => _RoomPhotosState();
}

class _RoomPhotosState extends State<_RoomPhotos> {
  final _page = PageController();
  int _i = 0;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  void _go(int to) {
    if (widget.tier == AzTier.still) {
      _page.jumpToPage(to);
    } else {
      _page.animateToPage(
        to,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final photos = widget.photos;
    final n = photos.length;
    final at = _i.clamp(0, n - 1);
    final colors = widget.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: AzRadius.brXl,
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: PageView.builder(
              controller: _page,
              itemCount: n,
              onPageChanged: (i) => setState(() => _i = i),
              itemBuilder: (_, i) => Semantics(
                image: true,
                label:
                    '${isArtUrl(photos[i]) ? 'Illustration' : 'Photo'} '
                    '${i + 1} of $n of room ${widget.room.roomNumber}',
                child: AzamanNetworkImage(
                  imageUrl: photos[i],
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) =>
                      _PhotoFailed(room: widget.room, colors: colors),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: AzSpace.xs),
        Row(
          children: [
            Expanded(
              child: Text(
                isArtUrl(photos[at])
                    ? 'An illustration, not a photo of the room.'
                    : 'From the hotel\'s pictures of room '
                          '${widget.room.roomNumber}.',
                key: const Key('stay-look-caption'),
                style: AzText.bodyS.copyWith(color: colors.textSecondary),
              ),
            ),
            if (n > 1) ...[
              _IconAction(
                key: const Key('stay-look-photo-previous'),
                label: 'Previous picture',
                icon: HugeIconsStroke.arrowLeft01,
                colors: colors,
                onTap: at > 0 ? () => _go(at - 1) : null,
              ),
              Text(
                '${at + 1} / $n',
                key: const Key('stay-look-photo-count'),
                style: AzText.bodyS.copyWith(
                  color: colors.textPrimary,
                  fontFeatures: AzText.tabular,
                ),
              ),
              _IconAction(
                key: const Key('stay-look-photo-next'),
                label: 'Next picture',
                icon: HugeIconsStroke.arrowRight01,
                colors: colors,
                onTap: at < n - 1 ? () => _go(at + 1) : null,
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// A hotel photo that did not load: the illustration, said to be one.
class _PhotoFailed extends StatelessWidget {
  const _PhotoFailed({required this.room, required this.colors});
  final HotelRoom room;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      StayRoomThumb(roomType: room.roomType),
      Align(
        alignment: Alignment.bottomLeft,
        child: Container(
          margin: const EdgeInsets.all(AzSpace.md),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: colors.background,
            borderRadius: AzRadius.brMd,
          ),
          child: Text(
            'The photo did not load. This is an illustration.',
            style: AzText.bodyS.copyWith(color: colors.textPrimary),
          ),
        ),
      ),
    ],
  );
}

/// The door in front of the room picture. Full swings it inwards on its left
/// hinge, Lite fades it, Still never draws it.
class _DoorLeaf extends StatefulWidget {
  const _DoorLeaf({required this.number, required this.tier});
  final String number;
  final AzTier tier;

  @override
  State<_DoorLeaf> createState() => _DoorLeafState();
}

class _DoorLeafState extends State<_DoorLeaf>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.tier == AzTier.full ? 640 : 220),
    );
    if (widget.tier == AzTier.still) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void didUpdateWidget(_DoorLeaf old) {
    super.didUpdateWidget(old);
    if (widget.tier == AzTier.still) _c.value = 1;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _c,
        child: DecoratedBox(
          key: const Key('stay-door-leaf'),
          decoration: BoxDecoration(
            color: _pane,
            borderRadius: AzRadius.brXl,
            border: Border.all(color: _wallDeep, width: 6),
          ),
          child: Stack(
            children: [
              Center(
                child: Text(
                  widget.number,
                  style: AzText.hero.copyWith(color: _wallInk),
                ),
              ),
              Align(
                alignment: const Alignment(0.86, 0),
                child: Container(
                  width: 8,
                  height: 44,
                  decoration: const BoxDecoration(
                    color: _lamp,
                    borderRadius: AzRadius.brPill,
                  ),
                ),
              ),
            ],
          ),
        ),
        builder: (context, door) {
          if (_c.value >= 1) return const SizedBox.shrink();
          if (widget.tier != AzTier.full) {
            return Opacity(opacity: 1 - _c.value, child: door);
          }
          final t = const Interval(
            0.18,
            1,
            curve: Curves.easeInOutCubic,
          ).transform(_c.value);
          return Transform(
            alignment: Alignment.centerLeft,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0014)
              ..rotateY(-t * math.pi / 2),
            child: door,
          );
        },
      ),
    ),
  );
}
