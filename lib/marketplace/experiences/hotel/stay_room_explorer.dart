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
// A property whose manager published "not by floor" in Experience Studio (flats,
// villas, detached units) skips the building: its first place is shown at once,
// with Previous, Next and a tile for every other one. Missing floor numbers
// never switch the building off; only the manager's own choice does.
//
// Choosing dates or guests asks the server's stay quote and the windows change
// from the ground floor up. Until the answer arrives no window is lit, and a
// failed check says so: a room is never called free on a guess.
//
// A manager can also publish a designed storefront (by floor, independent stays
// or a retreat). Those are in stay_presentation.dart and use the same dates,
// quote, prices and room view as the two layouts here.
//
// Nothing here books, holds or prices a stay. The floors and rooms are the
// hotel's inventory, the total is the quote's own, and "Continue" hands the
// picked room to the existing booking flow. Prices are cedi only; a room with
// no cedi rate says so.
//
// Tiers: Full tips the floor, swings the door, ripples the windows and slides a
// gallery place in. Lite grows and fades. Still (and reduced motion) goes straight to the end state.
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
import 'package:azaman/marketplace/experiences/marketplace_experience_blueprint.dart';
import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/models/stay_when.dart';
import 'package:azaman/providers/hotel_marketplace_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/storefront_hotel_stay.dart'
    show HotelRoomTypeSummary, hotelRoomTypes, storefrontHotelRoomsProvider;
import 'package:azaman/screens/marketplace/storefront_frame.dart'
    show StorefrontFrame;
import 'package:azaman/storefront/models/store_presentation.dart';
import 'package:azaman/storefront/widgets/store_detail_style.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/visual/az_vertical_art.dart' show isArtUrl;
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/services/hotel_marketplace_service.dart'
    show stayDayRefusal;
import 'package:azaman/widgets/marketplace/stay_kind_switch.dart';
import 'package:azaman/widgets/marketplace/hotel_building_picker.dart'
    show HotelFloor, hotelFloors;
import 'package:azaman/widgets/az_message.dart';

import 'package:azaman/launch/money_phase.dart';
import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'stay_needs.dart';

part 'stay_guide.dart';
part 'stay_presentation.dart';

// ── How the property is walked ─────────────────────────────────────────────

enum StayLayout {
  /// Floor by floor, door by door.
  building('room'),

  /// Straight to each place, with no floors to choose.
  gallery('place');

  const StayLayout(this.noun);

  /// What one unit is called in a sentence.
  final String noun;
}

/// The layout the manager published. Anything else (nothing published, not
/// loaded, an unknown mode) is the building: a gap is never read as a choice.
StayLayout stayLayoutFor(Map<String, dynamic>? experience) {
  final mode = MarketplaceExperienceBlueprint.fromJson(
    experience,
    'HOSPITALITY',
  ).navigationMode;
  return mode == MarketplaceNavigationMode.contextual
      ? StayLayout.gallery
      : StayLayout.building;
}

/// "Ground floor", "Floor 2", or that the hotel has not said.
String stayFloorLabel(HotelFloor f) =>
    f.floor == null ? 'Floor not listed' : f.label;

/// The short mark on a floor's plate.
String stayFloorPlate(int? floor) => switch (floor) {
  null => '—',
  0 => 'G',
  _ => '$floor',
};

/// What [room] is called: "Room 101" in a building. In the gallery it is the
/// manager's own name ("Garden flat"), else the type with its number.
String stayRoomName(HotelRoom room, StayLayout layout) {
  final n = room.roomNumber.trim();
  if (layout == StayLayout.building) return 'Room ${n.isEmpty ? '—' : n}';
  if (n.isEmpty) return room.displayType;
  final named = RegExp(r'\p{L}{3,}', unicode: true).hasMatch(n);
  return named ? n : '${room.displayType} $n';
}

final _access = RegExp(
  r'step.?free|wheelchair|accessib|\b(lift|elevator|ramp|grab (rail|bar)s?)\b',
  caseSensitive: false,
);

/// The access facts the property listed for this room, in its own words.
List<String> stayAccessFacts(HotelRoom room) => [
  for (final a in room.amenities)
    if (_access.hasMatch(a)) a.trim(),
];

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
  final day = room.byDay;
  if (!room.isBookable) {
    return StayRoomStatus(StayRoomLight.closed, room.whyNotBookable);
  }
  if (room.capacity > 0 && room.capacity < guests) {
    return const StayRoomStatus(
      StayRoomLight.tooSmall,
      'Too small for your group',
    );
  }
  if (quote == null) {
    return StayRoomStatus(
      StayRoomLight.open,
      'Open for booking. ${day ? 'Choose a day' : 'Add dates'} to see if it '
      'is free',
    );
  }
  if (quote.isLoading) {
    return StayRoomStatus(
      StayRoomLight.checking,
      day ? 'Checking that day' : 'Checking your dates',
    );
  }
  final answer = quote.hasError ? null : quote.valueOrNull?.rooms[room.id];
  if (answer == null) {
    return StayRoomStatus(
      StayRoomLight.unknown,
      day ? 'Not confirmed for that day' : 'Not confirmed for these dates',
    );
  }
  if (answer.bookable) {
    return StayRoomStatus(
      StayRoomLight.free,
      day ? 'Free that day' : 'Free for your dates',
    );
  }
  return StayRoomStatus(
    switch (answer.reason) {
      'TOO_SMALL' => StayRoomLight.tooSmall,
      'BOOKED' => StayRoomLight.taken,
      _ => StayRoomLight.closed,
    },
    answer.reasonFor(forDay: day) ??
        (day ? 'Not available that day' : 'Not available for these dates'),
  );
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

/// The amount for [room] and what it is for. Once the server has priced the
/// dates it is the quote's own total, else the property's nightly rate; never
/// nights times rate.
(String, String) stayPriceWords(
  HotelRoom room, {
  required StayRoomLight light,
  required RoomQuote? quote,
  required int nights,
  required StayLayout layout,
}) {
  final gallery = layout == StayLayout.gallery;
  if (light == StayRoomLight.free) {
    final total = _cedi(quote?.total);
    return total == null
        ? ('—', 'No cedi price for ${room.byDay ? 'that day' : 'these dates'}')
        : room.byDay
        ? (total, room.per)
        : (
            total,
            '${gallery ? 'Total' : 'Room total'} for $nights '
                '${nights == 1 ? 'night' : 'nights'}',
          );
  }
  final nightly = _cedi(room.nightly);
  if (nightly == null && room.byDay) return ('—', 'Not sold for the day');
  if (nightly == null) {
    return (
      'Price unavailable',
      gallery
          ? 'No cedi rate has been set'
          : 'The hotel has not set a cedi rate',
    );
  }
  final weekend = _cedi(room.weekendNightly);
  return (
    nightly,
    weekend == null ? room.per : 'a night · $weekend at the weekend',
  );
}

/// "Thu 3 Dec to Sat 5 Dec · 2 nights", "Thu 3 Dec, 09:00 to 17:00" for the
/// day, or the invitation to choose.
String _datesText(StayDecision d) {
  final day = DateFormat('EEE d MMM');
  if (d.hours case final hours?) {
    final from = d.checkIn == null ? 'Choose a day' : day.format(d.checkIn!);
    return '$from, ${hours.from} to ${hours.until}';
  }
  if (!d.datesChosen) return 'Add your dates';
  final n = d.nights!;
  return '${day.format(d.checkIn!)} to ${day.format(d.checkOut!)} · '
      '$n ${n == 1 ? 'night' : 'nights'}';
}

/// A room of the same type the guest can have when [room] cannot be had.
HotelRoom? _alternativeTo(
  HotelRoom room,
  List<HotelRoom> rooms,
  Map<String, StayRoomStatus> status,
) => status[room.id]!.light.isLit
    ? null
    : rooms
          .where(
            (r) =>
                r.displayType == room.displayType && status[r.id]!.light.isLit,
          )
          .firstOrNull;

MarketplaceShare? _shareOf(BusinessProfile? b, HotelRoom room) {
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

/// The guest's dates and group, and the server's answer for every room.
class _StayPlan {
  const _StayPlan({
    required this.decision,
    required this.guests,
    required this.maxGuests,
    required this.quote,
    required this.status,
    required this.retry,
    required this.hours,
  });

  /// The hours a day is sold for here; null when there is no choice to offer.
  final DayHours? hours;
  final StayDecision decision;
  final int guests;
  final int maxGuests;

  /// Null while no dates are chosen.
  final AsyncValue<StayQuote>? quote;
  final Map<String, StayRoomStatus> status;
  final VoidCallback retry;

  bool get dated => decision.datesChosen;
  bool get forDay => decision.forDay;
  int get nights => decision.nights ?? 0;
  RoomQuote? quoteOf(HotelRoom r) => quote?.valueOrNull?.rooms[r.id];
}

/// Choosing dates and guests, shared by every way of showing a property.
mixin _StayPlanning<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  String get _planBizId;

  StateController<StayDecision> get _decision =>
      ref.read(stayDecisionProvider(_planBizId).notifier);

  Future<void> _pickDates() async {
    AzamanHaptics.selection();
    final now = DateTime.now();
    final today = DateUtils.dateOnly(now);
    final d = _decision.state;
    if (d.forDay) {
      final first = d.checkIn;
      final day = await showDatePicker(
        context: context,
        firstDate: today,
        lastDate: DateTime(now.year + 1, now.month, now.day),
        initialDate: first == null || first.isBefore(today) ? today : first,
        helpText: 'Which day?',
      );
      if (!mounted || day == null) return;
      _decision.state = _decision.state.copyWith(
        checkIn: DateUtils.dateOnly(day),
      );
      return;
    }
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(azMessage('Pick a check-out day after check-in.'));
      return;
    }
    _decision.state = _decision.state.copyWith(checkIn: from, checkOut: to);
  }

  void _setGuests(int n) {
    AzamanHaptics.selection();
    _decision.state = _decision.state.copyWith(guests: n);
  }

  /// Night or day: the room and the group stay, the dates are asked again.
  void _setKind(DayHours? hours) =>
      _decision.state = _decision.state.forKind(hours);

  void _clearDates() {
    AzamanHaptics.selection();
    _decision.state = _decision.state.copyWith(clearDates: true);
  }

  /// Watches the choice and its quote. Call from build only.
  _StayPlan _plan(List<HotelRoom> rooms) =>
      _watchStayPlan(ref, _planBizId, rooms);
}

/// The guest's choice at [bizId] and the server's quote for it, watched.
_StayPlan _watchStayPlan(WidgetRef ref, String bizId, List<HotelRoom> rooms) {
  final decision = ref.watch(stayDecisionProvider(bizId));
  final maxGuests = stayMaxGuests(rooms);
  final guests = decision.guests.clamp(1, maxGuests);
  final key = !decision.datesChosen
      ? null
      : decision.forDay
      ? dayQuoteKey(bizId, decision.checkIn!, guests)
      : stayQuoteKey(bizId, decision.checkIn!, decision.checkOut!, guests);
  final quote = key == null ? null : ref.watch(stayQuoteProvider(key));
  return _StayPlan(
    decision: decision,
    guests: guests,
    maxGuests: maxGuests,
    quote: quote,
    hours: daysSold(rooms),
    status: {
      for (final r in rooms)
        r.id: stayRoomStatus(
          r.sold(forDay: decision.forDay),
          guests: guests,
          quote: quote,
        ),
    },
    retry: () {
      if (key != null) ref.invalidate(stayQuoteProvider(key));
    },
  );
}

// ── Colours of the building ────────────────────────────────────────────────

const Color _wall = Color(0xFF0B3F48);
const Color _wallDeep = Color(0xFF082F36);
const Color _lamp = Color(0xFFFFD27A);
const Color _pane = Color(0xFF17545E);
const Color _wallInk = Colors.white;
const Color _wallMuted = Color(0xFFC4DDE0);

/// The wall around a row of windows, a dark pane, and the lines on it.
typedef StayWallColors = ({Color wall, Color pane, Color line});
const StayWallColors _facadeWall = (wall: _wall, pane: _pane, line: _wallMuted);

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
    this.layout = StayLayout.building,
  });
  final StayLayout layout;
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

class _StayRoomExplorerState extends ConsumerState<StayRoomExplorer>
    with _StayPlanning {
  @override
  String get _planBizId => widget.bizId;

  final _roomKey = GlobalKey();
  late List<HotelFloor> _floors = hotelFloors(widget.rooms);

  /// The open floor and room are kept by identity, so a refreshed inventory
  /// never leaves the guest looking at a different room.
  String? _openFloor;
  String? _roomId;
  int _top = 0;
  bool _allDoors = false;

  /// The place on show in the gallery was taken off the list.
  bool _gone = false;

  bool get _isGallery => widget.layout == StayLayout.gallery;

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
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(azMessage('This room is no longer listed.'));
        return;
      }
      _lookIn(room);
    });
  }

  static String _idOf(HotelFloor f) => '${f.floor ?? 'other'}';

  @override
  void didUpdateWidget(StayRoomExplorer old) {
    super.didUpdateWidget(old);
    if (old.rooms == widget.rooms) return;
    _floors = hotelFloors(widget.rooms);
    if (!_floors.any((f) => _idOf(f) == _openFloor)) _openFloor = null;
    // The gallery shows its first place unasked; keep that one too.
    final looking = _roomId ?? (_isGallery ? old.rooms.firstOrNull?.id : null);
    final listed = widget.rooms.any((r) => r.id == looking);
    _gone = _isGallery && looking != null && !listed;
    _roomId = listed ? looking : null;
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
      _gone = false;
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

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final tier = azTierOf(context, ref);
    final plan = _plan(widget.rooms);
    final _StayPlan(:decision, :guests, :maxGuests, :quote, :status, :retry) =
        plan;
    final dated = plan.dated;

    return Column(
      key: const Key('stay-explorer'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            _isGallery ? 'Choose your place' : 'Find your room',
            style: AzText.titleL.copyWith(color: colors.textPrimary),
          ),
        ),
        const SizedBox(height: AzSpace.xs),
        Text(
          _isGallery
              ? 'Look around each place, then add dates to see if it is free.'
              : 'Choose a floor, then open a door to look inside.',
          style: AzText.body.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: AzSpace.lg),
        _StayInputs(
          decision: decision,
          guests: guests,
          maxGuests: maxGuests,
          hours: plan.hours,
          colors: colors,
          onKind: _setKind,
          onDates: _pickDates,
          onClear: _clearDates,
          onGuests: _setGuests,
        ),
        const SizedBox(height: AzSpace.md),
        _StatusLine(
          lights: [for (final s in status.values) s.light],
          quote: quote,
          guests: guests,
          noun: widget.layout.noun,
          colors: colors,
          onRetry: retry,
          forDay: plan.forDay,
        ),
        const SizedBox(height: AzSpace.md),
        if (_isGallery)
          _gallery(
            status: status,
            nights: decision.nights ?? 0,
            quote: quote,
            tier: tier,
            retry: retry,
          )
        else
          ..._building(
            status: status,
            dated: dated,
            nights: decision.nights ?? 0,
            quote: quote,
            tier: tier,
            retry: retry,
          ),
      ],
    );
  }

  List<Widget> _building({
    required Map<String, StayRoomStatus> status,
    required bool dated,
    required int nights,
    required AsyncValue<StayQuote>? quote,
    required AzTier tier,
    required VoidCallback retry,
  }) {
    final colors = widget.colors;
    final shown = _hasLift
        ? _floors.sublist(_top, _top + _floorsShown)
        : _floors;
    return [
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
                const ColoredBox(color: _wallDeep, child: SizedBox(height: 3)),
              _FloorBand(
                key: ValueKey('stay-floor-${_idOf(shown[i])}'),
                floor: shown[i],
                lights: [for (final r in shown[i].rooms) status[r.id]!.light],
                dated: dated,
                open: _idOf(shown[i]) == _openFloor,
                selected: shown[i].rooms.indexWhere((r) => r.id == _roomId),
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
                    nights: nights,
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
        '${dated ? '' : 'A lit window is open for booking; add your dates to '
                  'see if it is free. '}'
        'A diagram of the hotel\'s floors and room numbers, not a floor plan '
        'to scale.',
        style: AzText.bodyS.copyWith(color: colors.textSecondary),
      ),
    ];
  }

  /// Every place in turn: the one on show, then a tile for each.
  Widget _gallery({
    required Map<String, StayRoomStatus> status,
    required int nights,
    required AsyncValue<StayQuote>? quote,
    required AzTier tier,
    required VoidCallback retry,
  }) {
    final colors = widget.colors;
    final rooms = widget.rooms;
    if (rooms.isEmpty) return const SizedBox.shrink();
    final at = math.max(0, rooms.indexWhere((r) => r.id == _roomId));
    final floor = rooms[at].floor;
    return Material(
      key: const Key('stay-gallery-places'),
      color: colors.surface,
      borderRadius: AzRadius.brXl,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_gone)
              Padding(
                padding: const EdgeInsets.only(bottom: AzSpace.sm),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    'The place you were looking at is no longer listed.',
                    key: const Key('stay-gallery-gone'),
                    style: AzText.body.copyWith(color: colors.textPrimary),
                  ),
                ),
              ),
            _look(
              rooms: rooms,
              at: at,
              position: '${at + 1} of ${rooms.length}',
              floorLabel: floor == null
                  ? null
                  : HotelFloor(floor, const []).label,
              status: status,
              nights: nights,
              quote: quote,
              tier: tier,
              retry: retry,
            ),
            if (rooms.length > 1) ...[
              const SizedBox(height: AzSpace.lg),
              Semantics(
                header: true,
                child: Text(
                  'All ${rooms.length} places',
                  style: AzText.title.copyWith(color: colors.textPrimary),
                ),
              ),
              const SizedBox(height: AzSpace.sm),
              ..._doors(rooms: rooms, at: at, status: status),
            ],
          ],
        ),
      ),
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

    return Material(
      color: colors.surface,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ..._doors(rooms: rooms, at: at, status: status),
            if (at >= 0) ...[
              const SizedBox(height: AzSpace.lg),
              _look(
                rooms: rooms,
                at: at,
                position: floor.floor == null
                    ? '${at + 1} of ${rooms.length}, floor not listed'
                    : '${at + 1} of ${rooms.length} on this floor',
                floorLabel: stayFloorLabel(floor),
                status: status,
                nights: nights,
                quote: quote,
                tier: tier,
                retry: retry,
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// A door (or a picture tile, in the gallery) for each of [rooms].
  List<Widget> _doors({
    required List<HotelRoom> rooms,
    required int at,
    required Map<String, StayRoomStatus> status,
  }) {
    final colors = widget.colors;
    final all = _allDoors || at >= _doorsShown || rooms.length <= _doorsShown;
    final doors = all ? rooms : rooms.sublist(0, _doorsShown);
    return [
      LayoutBuilder(
        builder: (context, box) {
          final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
          final narrow = scale > 1.35 || box.maxWidth < 260;
          final wide = box.maxWidth >= 440;
          final columns = _isGallery
              ? (narrow ? 1 : (wide ? 3 : 2))
              : (narrow ? 2 : (wide ? 4 : 3));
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
                    room: r.sold(forDay: _decision.state.forDay),
                    layout: widget.layout,
                    status: status[r.id]!,
                    selected: at >= 0 && r.id == rooms[at].id,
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
          child: Text('Show all ${rooms.length} ${widget.layout.noun}s'),
        ),
    ];
  }

  /// The room at [at], with the ones either side of it in [rooms].
  Widget _look({
    required List<HotelRoom> rooms,
    required int at,
    required String position,
    required String? floorLabel,
    required Map<String, StayRoomStatus> status,
    required int nights,
    required AsyncValue<StayQuote>? quote,
    required AzTier tier,
    required VoidCallback retry,
  }) {
    final room = rooms[at];

    // A room that cannot be had points to one of the same type that can.
    final alternative = _alternativeTo(room, widget.rooms, status);
    final decision = _decision.state;
    return KeyedSubtree(
      key: _roomKey,
      child: _RoomView(
        share: _shareOf(widget.business, room),
        key: ValueKey('stay-look-${room.id}'),
        room: room.sold(forDay: decision.forDay),
        dated: decision.datesChosen,
        layout: widget.layout,
        position: position,
        floorLabel: floorLabel,
        status: status[room.id]!,
        quote: quote?.valueOrNull?.rooms[room.id],
        nights: nights,
        tier: tier,
        colors: widget.colors,
        onPrevious: at > 0 ? () => _lookIn(rooms[at - 1], reveal: false) : null,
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
    );
  }
}

// ── Dates and guests ───────────────────────────────────────────────────────

class _StayInputs extends StatelessWidget {
  const _StayInputs({
    required this.decision,
    required this.guests,
    required this.maxGuests,
    required this.hours,
    required this.colors,
    required this.onKind,
    required this.onDates,
    required this.onClear,
    required this.onGuests,
  });

  final StayDecision decision;
  final int guests;
  final int maxGuests;

  /// The hours a day is sold for; null when nights are all there is.
  final DayHours? hours;
  final ValueChanged<DayHours?> onKind;
  final AzamanColors colors;
  final VoidCallback onDates;
  final VoidCallback onClear;
  final ValueChanged<int> onGuests;

  @override
  Widget build(BuildContext context) {
    final days = hours;
    final inputs = _inputs();
    if (days == null) return inputs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StayKindSwitch(
          hours: days,
          forDay: decision.forDay,
          colors: colors,
          onChanged: onKind,
        ),
        const SizedBox(height: AzSpace.sm),
        inputs,
      ],
    );
  }

  Widget _inputs() {
    final dates = _datesText(decision);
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
    required this.noun,
    required this.colors,
    required this.onRetry,
    this.forDay = false,
  });

  final bool forDay;
  final List<StayRoomLight> lights;
  final AsyncValue<StayQuote>? quote;
  final int guests;
  final String noun;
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
          ? 'No $noun is open for $party right now.'
          : '$lit ${lit == 1 ? noun : '${noun}s'} open for $party. '
                '${forDay ? 'Choose a day' : 'Add dates'} to see which are '
                'free.';
    } else if (q.isLoading) {
      text = 'Checking every $noun for ${forDay ? 'that day' : 'your dates'}…';
    } else if (failed) {
      text =
          stayDayRefusal(q.error) ??
          'Could not check ${forDay ? 'that day' : 'these dates'}, so no $noun '
              'is shown as free.';
    } else if (lit == 0) {
      text =
          'No $noun is confirmed free for $party on '
          '${forDay ? 'that day. Try another day' : 'these dates. Try other dates'} '
          'or a smaller group.';
    } else {
      text =
          '$lit ${lit == 1 ? '$noun is' : '${noun}s are'} free for $party on '
          '${forDay ? 'that day' : 'your dates'}.';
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
    this.fill = _wallDeep,
  });

  final Color fill;
  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: onTap,
    style: TextButton.styleFrom(
      foregroundColor: _wallInk,
      disabledForegroundColor: _wallMuted.withValues(alpha: 0.5),
      backgroundColor: fill,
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
    required this.selected,
    required this.step,
    required this.tier,
    required this.onTap,
  });

  final HotelFloor floor;
  final List<StayRoomLight> lights;
  final bool dated;
  final bool open;

  /// The room being looked at on this floor, or -1.
  final int selected;

  /// How many window-steps the ripple waits before reaching this floor.
  final int step;
  final AzTier tier;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final count = stayFloorCount(lights, dated: dated);
    final label = stayFloorLabel(floor);
    final extra = lights.length - _windowsShown;
    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
    return Semantics(
      button: true,
      expanded: open,
      label: '$label, $count',
      value: selected < 0
          ? null
          : 'Showing ${stayRoomName(floor.rooms[selected], StayLayout.building)}',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: LayoutBuilder(
              builder: (context, box) {
                // A long floor gives its windows the whole width.
                final stacked =
                    lights.length > 6 || scale > 1.3 || box.maxWidth < 270;
                final windows = _FloorWindows(
                  lights: lights,
                  selected: selected,
                  alignEnd: !stacked,
                  step: step,
                  tier: tier,
                );
                final head = Row(
                  children: [
                    _FloorPlate(floor: floor.floor, open: open),
                    const SizedBox(width: AzSpace.md),
                    Expanded(
                      flex: 5,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            label,
                            style: AzText.bodyL.copyWith(
                              color: _wallInk,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            count,
                            style: AzText.body.copyWith(
                              color: _wallMuted,
                              fontWeight: FontWeight.w600,
                              fontFeatures: AzText.tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!stacked) ...[
                      const SizedBox(width: AzSpace.sm),
                      Expanded(flex: 6, child: windows),
                    ],
                    const SizedBox(width: AzSpace.sm),
                    Icon(
                      open
                          ? HugeIconsStroke.arrowUp01
                          : HugeIconsStroke.arrowDown01,
                      size: 18,
                      color: _wallInk,
                    ),
                  ],
                );
                if (!stacked) return head;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    head,
                    const SizedBox(height: AzSpace.xs),
                    Row(
                      children: [
                        Expanded(child: windows),
                        if (extra > 0) ...[
                          const SizedBox(width: AzSpace.sm),
                          Text(
                            '+$extra more',
                            style: AzText.bodyS.copyWith(color: _wallMuted),
                          ),
                        ],
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// The floor's mark, as by a lift: lamp-coloured while the floor is open.
class _FloorPlate extends StatelessWidget {
  const _FloorPlate({required this.floor, required this.open});
  final int? floor;
  final bool open;

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    padding: const EdgeInsets.all(6),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: open ? _lamp : _wallDeep,
      borderRadius: AzRadius.brMd,
    ),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        stayFloorPlate(floor),
        style: AzText.title.copyWith(
          color: open ? _wallDeep : _wallInk,
          fontWeight: FontWeight.w800,
          fontFeatures: AzText.tabular,
        ),
      ),
    ),
  );
}

class _FloorWindows extends StatefulWidget {
  const _FloorWindows({
    required this.lights,
    required this.selected,
    required this.alignEnd,
    required this.step,
    required this.tier,
    this.wall = _facadeWall,
  });

  final StayWallColors wall;

  final List<StayRoomLight> lights;
  final int selected;
  final bool alignEnd;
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
      height: 40,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) => CustomPaint(
          size: Size.infinite,
          painter: StayWindowPainter(
            from: _from.take(n).toList(),
            to: widget.lights.take(n).toList(),
            progress: [for (var i = 0; i < n; i++) _progressOf(i)],
            selected: widget.selected,
            alignEnd: widget.alignEnd,
            wall: widget.wall,
          ),
        ),
      ),
    );
  }
}

/// The windows of one floor. The state is drawn as a shape as well as a
/// colour: curtains for taken, a shutter for closed, a bar for too small, an
/// empty frame for not known. The room being looked at has a ring round it.
class StayWindowPainter extends CustomPainter {
  const StayWindowPainter({
    required this.from,
    required this.to,
    required this.progress,
    this.selected = -1,
    this.alignEnd = true,
    this.wall = _facadeWall,
  });

  final StayWallColors wall;

  final List<StayRoomLight> from;
  final List<StayRoomLight> to;
  final List<double> progress;
  final int selected;
  final bool alignEnd;

  Color _fill(StayRoomLight l) => switch (l) {
    StayRoomLight.open || StayRoomLight.free => _lamp,
    StayRoomLight.checking || StayRoomLight.unknown => wall.wall,
    _ => wall.pane,
  };

  @override
  void paint(Canvas canvas, Size size) {
    final n = to.length;
    if (n == 0) return;
    const gap = 7.0;
    const sill = 4.0;
    // Room at each end for the ring round the selected window.
    const edge = 4.0;
    final w = math.min(20.0, (size.width - edge * 2 - gap * (n - 1)) / n);
    if (w <= 0) return;
    final h = math.min(28.0, size.height - sill);
    final left = alignEnd ? size.width - edge - (w * n + gap * (n - 1)) : edge;
    final top = (size.height - h - sill) / 2;
    final line = Paint()
      ..color = wall.line
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    final mullion = Paint()
      ..color = wall.wall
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
      canvas.drawRect(
        Rect.fromLTWH(rect.left - 1, rect.bottom + 1, w + 2, sill - 2),
        Paint()..color = shown.isLit ? _lamp : wall.line,
      );
      if (i == selected) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(
              rect.left - 2.5,
              rect.top - 2.5,
              rect.right + 2.5,
              rect.bottom + sill,
            ),
            const Radius.circular(6),
          ),
          Paint()
            ..color = _wallInk
            ..strokeWidth = 2
            ..style = PaintingStyle.stroke,
        );
      }
    }
  }

  @override
  bool shouldRepaint(StayWindowPainter old) =>
      old.selected != selected ||
      old.alignEnd != alignEnd ||
      old.wall != wall ||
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
        width: 28,
        height: 32,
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
    required this.layout,
    required this.status,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final HotelRoom room;
  final StayLayout layout;
  final StayRoomStatus status;
  final bool selected;
  final AzamanColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final lit = status.light.isLit;
    final price = room.nightly;
    final rate = price != null && price.isCedi ? price.short : null;
    final gallery = layout == StayLayout.gallery;
    final name = stayRoomName(room, layout);
    final number = room.roomNumber.isEmpty ? '—' : room.roomNumber;
    // The one being looked at is filled in, so it stands out at a glance.
    final ink = selected ? colors.background : colors.textPrimary;
    final quiet = selected ? colors.background : colors.textSecondary;
    return Semantics(
      button: true,
      selected: selected,
      label:
          '$name, ${room.displayType}, '
          '${rate == null ? 'price unavailable' : '$rate ${room.per}'}, '
          '${status.label}',
      hint: gallery
          ? 'Shows this place above'
          : 'Opens the door to look inside',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: selected
            ? colors.textPrimary
            : (lit ? colors.card : colors.softSurface),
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (gallery) _PlaceThumb(room: room, colors: colors),
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: gallery ? 72 : 88),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              gallery ? name : number,
                              maxLines: gallery ? 2 : 1,
                              overflow: TextOverflow.ellipsis,
                              style: (gallery ? AzText.bodyL : AzText.title)
                                  .copyWith(
                                    color: ink,
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: AzText.tabular,
                                  ),
                            ),
                          ),
                          if (selected || !gallery)
                            Icon(
                              selected
                                  ? HugeIconsStroke.tick02
                                  : lit
                                  ? HugeIconsStroke.door01
                                  : HugeIconsStroke.doorLock,
                              size: 16,
                              color: quiet,
                            ),
                        ],
                      ),
                      const SizedBox(height: AzSpace.xs),
                      Text(
                        status.light.word,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AzText.bodyS.copyWith(
                          color: lit ? ink : quiet,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      // A price is shrunk to fit, never cut short.
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          rate == null
                              ? 'No price'
                              : (gallery ? '$rate ${room.per}' : rate),
                          maxLines: 1,
                          style: AzText.bodyS.copyWith(
                            color: quiet,
                            fontFeatures: AzText.tabular,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The picture on a gallery tile: the property's first photo of the place, or
/// an illustration that says it is one.
class _PlaceThumb extends StatelessWidget {
  const _PlaceThumb({
    super.key,
    required this.room,
    required this.colors,
    this.ratio = 16 / 10,
    this.markAt = Alignment.bottomLeft,
  });
  final double ratio;

  /// Where a drawn picture says it is one.
  final Alignment markAt;
  final HotelRoom room;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    final url = room.imageUrls
        .map((u) => u.trim())
        .where((u) => u.isNotEmpty)
        .firstOrNull;
    final drawn = _tagged(StayRoomThumb(roomType: room.roomType));
    return AspectRatio(
      aspectRatio: ratio,
      child: url == null
          ? drawn
          : isArtUrl(url)
          ? _tagged(AzamanNetworkImage(imageUrl: url, fit: BoxFit.cover))
          : AzamanNetworkImage(
              imageUrl: url,
              fit: BoxFit.cover,
              errorWidget: (_, __, ___) => drawn,
            ),
    );
  }

  Widget _tagged(Widget picture) => Stack(
    fit: StackFit.expand,
    children: [
      picture,
      Align(
        alignment: markAt,
        child: Container(
          margin: const EdgeInsets.all(6),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: colors.background,
            borderRadius: AzRadius.brSm,
          ),
          child: Text(
            'Illustration',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AzText.label.copyWith(color: colors.textPrimary),
          ),
        ),
      ),
    ],
  );
}

// ── Door to room ───────────────────────────────────────────────────────────

class _RoomView extends StatelessWidget {
  final MarketplaceShare? share;
  const _RoomView({
    this.share,
    this.planner,
    required this.dated,
    super.key,
    required this.room,
    required this.layout,
    required this.position,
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

  /// Dates and guests, where the page around the room does not carry them.
  final Widget? planner;

  /// The dates, or the day, are chosen.
  final bool dated;

  /// As it is sold: for nights or for the day.
  final HotelRoom room;
  final StayLayout layout;

  /// Where it stands among its neighbours: "2 of 6 on this floor".
  final String position;

  /// Null when a gallery place has no floor recorded.
  final String? floorLabel;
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

  bool get _gallery => layout == StayLayout.gallery;

  /// The room's name inside a sentence.
  String _inline(HotelRoom r) => _gallery
      ? stayRoomName(r, layout)
      : 'room ${r.roomNumber.isEmpty ? '—' : r.roomNumber}';

  (String, VoidCallback?) get _action => switch (status.light) {
    StayRoomLight.open => (
      '${room.byDay ? 'Choose a day' : 'Add dates'} for this ${layout.noun}',
      onDates,
    ),
    StayRoomLight.free => ('Continue with ${_inline(room)}', onContinue),
    StayRoomLight.checking => (
      'Checking ${room.byDay ? 'that day' : 'your dates'}…',
      null,
    ),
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
      ?floorLabel,
      r.capacity > 0 ? 'Sleeps ${r.capacity}' : 'Sleeps —',
      bed.isEmpty ? 'Bed —' : bed,
    ].join(' · ');
    final access = stayAccessFacts(r);
    final amenities = [
      for (final a in r.amenities)
        if (a.trim().isNotEmpty && !access.contains(a.trim())) a.trim(),
    ];
    final (amount, per) = stayPriceWords(
      r,
      light: status.light,
      quote: quote,
      nights: nights,
      layout: layout,
    );
    final (cta, act) = _action;
    final other = alternative;
    final picture = photos.isEmpty
        ? StayRoomPreview(
            roomType: r.roomType,
            bed: r.bedConfig,
            textColor: colors.textPrimary,
            mutedColor: colors.textSecondary,
            note:
                'An illustration, not this ${layout.noun}. No photo of it has '
                'been added yet.',
          )
        : _RoomPhotos(
            photos: photos,
            room: r,
            named: _inline(r),
            tier: tier,
            colors: colors,
          );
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
              label: 'Previous ${layout.noun}',
              icon: HugeIconsStroke.arrowLeft01,
              colors: colors,
              onTap: onPrevious,
            ),
            Expanded(
              child: Column(
                children: [
                  Semantics(
                    header: true,
                    liveRegion: true,
                    child: Text(
                      stayRoomName(r, layout),
                      key: const Key('stay-look-title'),
                      textAlign: TextAlign.center,
                      style: AzText.titleL.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    position,
                    key: const Key('stay-look-position'),
                    textAlign: TextAlign.center,
                    style: AzText.bodyS.copyWith(
                      color: colors.textSecondary,
                      fontFeatures: AzText.tabular,
                    ),
                  ),
                ],
              ),
            ),
            _IconAction(
              key: const Key('stay-look-next'),
              label: 'Next ${layout.noun}',
              icon: HugeIconsStroke.arrowRight01,
              colors: colors,
              onTap: onNext,
            ),
          ],
        ),
        const SizedBox(height: AzSpace.sm),
        if (_gallery)
          _PlaceEnter(tier: tier, child: picture)
        else
          Stack(
            children: [
              picture,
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
        if (access.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            'Access: ${access.join(' · ')}',
            key: const Key('stay-look-access'),
            style: AzText.body.copyWith(color: colors.textPrimary),
          ),
        ],
        if (planner case final dates?) ...[
          const SizedBox(height: AzSpace.lg),
          dates,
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
            label: Text('Share this ${layout.noun}'),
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
              'See ${_inline(other)}: same type, '
              '${!dated
                  ? 'open for booking'
                  : room.byDay
                  ? 'free that day'
                  : 'free for your dates'}',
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

/// A gallery place coming into view. Full slides it in, Lite fades it, Still
/// shows it at once.
class _PlaceEnter extends StatelessWidget {
  const _PlaceEnter({super.key, required this.tier, required this.child});
  final AzTier tier;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final still = tier == AzTier.still;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: still ? 1.0 : 0.0, end: 1.0),
      duration: Duration(milliseconds: tier == AzTier.full ? 360 : 200),
      curve: Curves.easeOutCubic,
      child: child,
      builder: (_, t, child) => Opacity(
        opacity: still ? 1 : t,
        child: Transform.translate(
          offset: Offset(tier == AzTier.full ? (1 - t) * 28 : 0, 0),
          child: child,
        ),
      ),
    );
  }
}

/// The photos the hotel put on this room. Swipe, or use the buttons.
class _RoomPhotos extends StatefulWidget {
  const _RoomPhotos({
    super.key,
    required this.photos,
    required this.room,
    required this.named,
    this.shore,
    required this.tier,
    required this.colors,
  });

  final List<String> photos;
  final HotelRoom room;

  /// The room's name inside a sentence.
  final String named;
  final Widget? shore;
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
          borderRadius: widget.shore == null
              ? AzRadius.brXl
              : BorderRadius.zero,
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: Stack(
              fit: StackFit.expand,
              children: [
                PageView.builder(
                  controller: _page,
                  itemCount: n,
                  onPageChanged: (i) => setState(() => _i = i),
                  itemBuilder: (_, i) => AzamanNetworkImage(
                    imageUrl: photos[i],
                    fit: BoxFit.cover,
                    semanticLabel:
                        '${isArtUrl(photos[i]) ? 'Illustration' : 'Photo'} '
                        '${i + 1} of $n of ${widget.named}',
                    errorWidget: (_, __, ___) =>
                        _PhotoFailed(room: widget.room, colors: colors),
                  ),
                ),
                if (widget.shore != null)
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(child: widget.shore),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AzSpace.xs),
        Row(
          children: [
            Expanded(
              child: Text(
                isArtUrl(photos[at])
                    ? 'An illustration, not a photo of ${widget.named}.'
                    : 'From the property\'s pictures of ${widget.named}.',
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
