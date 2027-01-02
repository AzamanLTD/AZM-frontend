// =============================================================================
// HOTEL BOOKING — dates and guests first, then a room, then the request.
//
// The order a guest decides in: when, how many, which room. The room picker
// shows which rooms are free for those dates and that group (the server's
// stay quote: taken, closed or too small rooms are greyed, with the reason),
// and the total is the server's own per-night price.
//
// Paying (the quote says payAt APP): "Pay $X" charges price + Azaman fee from
// the wallet behind the second factor; the money is held until the guest
// checks in with their QR, and the stay is confirmed at once (its QR is
// ready). A server without in-app pay answers payAt HOTEL: the stay is then a
// request the hotel confirms, paid at the hotel.
//
// Opened on a room type (the store page's room-type cards pass `roomType`,
// the hotel's own label): the stay quote is asked for that type only, rooms
// of other types are greyed, and the guest books the room they pick by its
// id. A type the hotel no longer has (400 ROOM_TYPE_UNKNOWN) or one the
// server cannot read (400 ROOM_TYPE_INVALID) says so plainly and offers all
// rooms.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/launch/money_phase.dart';
import 'package:azaman/marketplace/experiences/marketplace_experience_blueprint.dart';
import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/models/stay_when.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/hotel_marketplace_service.dart'
    show HotelBookingFailureClass, stayDayRefusal, stayQuoteErrorMessage;
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/hotel_marketplace_provider.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/widgets/security/second_factor.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/marketplace/experiences/hotel/stay_room_render.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/marketplace/building_cross_section.dart';
import 'package:azaman/widgets/marketplace/hotel_arrival_sheet.dart';
import 'package:azaman/widgets/marketplace/marketplace_dossier_sheet.dart';
import 'package:azaman/widgets/marketplace/room_dossier_content.dart';
import 'package:azaman/widgets/marketplace/stay_date_ribbon.dart';
import 'package:azaman/marketplace/experiences/hotel/stay_decision.dart';
import 'package:azaman/widgets/marketplace/stay_kind_switch.dart';
import 'package:azaman/widgets/marketplace/stay_step_indicator.dart';
import 'package:azaman/widgets/marketplace/stay_summary_bar.dart';
import 'package:azaman/widgets/rating_stars.dart';
import 'package:azaman/widgets/skeleton_loader.dart';
import 'package:azaman/widgets/az_leave_guard.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// The booked stay's price from the reservation the server answered: cedis
/// for a cedi stay, else USDC; null when it has none (never 0).
StayPrice? _reservationPrice(Map<String, dynamic> r) =>
    '${r['currency'] ?? ''}'.toUpperCase() == 'GHS'
    ? StayPrice.of(ghs: ghsFromServerDecimal(r['amountGhs']))
    : StayPrice.of(usdc: double.tryParse('${r['amountUsdc'] ?? ''}'));

class HotelBookingScreen extends ConsumerStatefulWidget {
  final String bizId;

  /// The room type the guest picked on the store page (the hotel's exact
  /// `roomType` label), or null for every room.
  final String? roomType;

  /// Replaces the second-factor sheet (tests).
  final Future<SecondFactor?> Function({
    required SecondFactorKind kind,
    String? errorText,
  })?
  secondFactorPrompt;

  /// The room the guest picked from the building on the store page, or
  /// null. It starts selected; the quote says if it is free for the dates.
  final String? roomId;

  const HotelBookingScreen({
    super.key,
    required this.bizId,
    this.roomType,
    this.roomId,
    this.secondFactorPrompt,
  });

  @override
  ConsumerState<HotelBookingScreen> createState() => _HotelBookingScreenState();
}

class _HotelBookingScreenState extends ConsumerState<HotelBookingScreen> {
  DateTime? _checkIn;
  DateTime? _checkOut;
  late String? _selectedRoomId = widget.roomId;
  int _guests = 1;

  /// The hotel's hours when the guest wants a room for the day; null for
  /// nights. [_checkIn] is then the day.
  DayHours? _hours;
  bool get _forDay => _hours != null;

  /// The room type the quote is limited to; cleared by "Show all rooms".
  late String? _roomType = _cleanRoomType(widget.roomType);

  static String? _cleanRoomType(String? t) {
    final v = t?.trim();
    return v == null || v.isEmpty ? null : v;
  }

  /// ONE logical booking intent for the life of this screen (deep-dive
  /// step 6, parity with TransitSeatSelectionScreen._bookingRef): the
  /// durable instance this screen's reservation retries converge on. A
  /// materially changed room/dates/party begins a GENUINELY new
  /// operation; the unfinished old instance stays journal-recoverable.
  final FinancialOperationRef _bookingRef = FinancialOperationRef();
  static const _bookingOperationType = 'hotel.reserve_room';

  @override
  void initState() {
    super.initState();
    _takeStayDecision();
    Future.microtask(
      () => ref.read(hotelMarketplaceProvider.notifier).load(widget.bizId),
    );
  }

  /// Starts on what the guest already picked on the hotel's page (dates,
  /// guests, a room from the building). These are only starting picks: the
  /// quote is asked for here, and nothing is sent until the guest confirms.
  void _takeStayDecision() {
    final picked = ref.read(stayDecisionProvider(widget.bizId));
    final from = picked.checkIn;
    if (from != null &&
        picked.datesChosen &&
        !from.isBefore(DateUtils.dateOnly(DateTime.now()))) {
      _checkIn = from;
      _checkOut = picked.checkOut;
    }
    _hours = picked.hours;
    _guests = picked.guests;
    // A room or a type named by the link wins over an earlier pick.
    if (widget.roomId == null && _roomType == null) {
      _selectedRoomId = picked.roomId;
    }
  }

  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _showRooms() {
    if (!_scroll.hasClients) return;
    final end = _scroll.position.maxScrollExtent;
    if (!AzMotion.of(context).travel) {
      _scroll.jumpTo(end);
    } else {
      _scroll.animateTo(
        end,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// Night or day: the room and the group stay, the dates are asked again.
  void _setKind(DayHours? hours) {
    setState(() {
      if (hours == null) _checkIn = null;
      _checkOut = null;
      _hours = hours;
    });
    _syncStayDecision();
  }

  Future<void> _selectDates() async {
    final now = DateTime.now();
    if (_forDay) {
      final today = DateTime(now.year, now.month, now.day);
      final day = await showDatePicker(
        context: context,
        firstDate: today,
        lastDate: DateTime(now.year + 1, now.month, now.day),
        initialDate: _checkIn ?? today,
        helpText: 'Which day?',
      );
      if (!mounted || day == null) return;
      setState(() => _checkIn = DateUtils.dateOnly(day));
      _syncStayDecision();
      return;
    }
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 1, now.month, now.day),
      initialDateRange: _checkIn != null && _checkOut != null
          ? DateTimeRange(start: _checkIn!, end: _checkOut!)
          : DateTimeRange(start: now, end: now.add(const Duration(days: 1))),
    );
    if (!mounted || picked == null) return;
    if (!picked.end.isAfter(picked.start)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Choose a check-out date after check-in.'),
        ),
      );
      return;
    }
    _setDates(picked.start, picked.end);
  }

  void _setDates(DateTime start, DateTime end) {
    setState(() {
      _checkIn = DateTime(start.year, start.month, start.day);
      _checkOut = DateTime(end.year, end.month, end.day);
    });
    _syncStayDecision();
  }

  void _setGuests(int n, int max) {
    final next = n.clamp(1, max);
    if (next == _guests) return;
    AzamanHaptics.selection();
    setState(() => _guests = next);
    _syncStayDecision();
  }

  /// Mirrors the local picks into the UI-only [StayDecision] (Overhaul 03
  /// §4.1) so the step indicator and docks derive from one object. Price and
  /// availability authority stays with the server (stay quote).
  void _syncStayDecision() {
    ref.read(stayDecisionProvider(widget.bizId).notifier).state = StayDecision(
      checkIn: _checkIn,
      checkOut: _checkOut,
      guests: _guests,
      roomId: _selectedRoomId,
      hours: _hours,
    );
  }

  /// 0 for a room by the day.
  int get _nights {
    if (_forDay || _checkIn == null || _checkOut == null) return 0;
    return _checkOut!.difference(_checkIn!).inDays;
  }

  bool get _dated => _forDay ? _checkIn != null : _nights > 0;

  /// "12 Jan, 09:00 to 17:00" once the day is chosen, else null.
  String? get _dayWords => switch ((_hours, _checkIn)) {
    (final hours?, final day?) => StayWhen.day(
      day,
      from: hours.from,
      until: hours.until,
    ).words,
    _ => null,
  };

  String? get _quoteKey => _forDay
      ? (_checkIn == null
            ? null
            : dayQuoteKey(
                widget.bizId,
                _checkIn!,
                _guests,
                roomType: _roomType,
              ))
      : _nights > 0
      ? stayQuoteKey(
          widget.bizId,
          _checkIn!,
          _checkOut!,
          _guests,
          roomType: _roomType,
        )
      : null;

  void _showAllRooms() {
    AzamanHaptics.selection();
    setState(() => _roomType = null);
  }

  HotelRoom? _selectedRoom(List<HotelRoom> rooms) {
    if (_selectedRoomId == null) return null;
    for (final room in rooms) {
      if (room.id == _selectedRoomId) return room;
    }
    return null;
  }

  void _selectRoom(HotelRoom room) {
    if (!room.isBookable) return;
    setState(() => _selectedRoomId = room.id);
    _syncStayDecision();
  }

  void _openRoomDossier(HotelRoom room) {
    if (!room.isBookable) return;
    AzamanHaptics.selection();
    final colors = ref.read(themeProvider).colors;
    final rooms = ref.read(hotelMarketplaceProvider).rooms;
    final floorMates = rooms
        .where((r) => r.floor == room.floor)
        .map((r) => r.sold(forDay: _forDay))
        .toList(growable: false);
    showMarketplaceDossierSheet(
      context,
      presentation: MarketplaceDetailPresentation.roomDossier,
      title: '${room.displayType} · Room ${room.roomNumber}',
      colors: colors,
      tempo: MarketplaceMotionTempo.relaxed,
      content: (_) => Consumer(
        builder: (context, ref, _) {
          final key = _quoteKey;
          final quoteAsync = key == null
              ? null
              : ref.watch(stayQuoteProvider(key));
          return RoomDossierContent(
            room: room,
            floorMates: floorMates,
            colors: colors,
            quote: quoteAsync?.valueOrNull?.rooms[room.id],
            nights: _forDay && _dated ? 1 : _nights,
            pricing: quoteAsync?.isLoading == true,
          );
        },
      ),
      footer: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: () {
            Navigator.of(context).pop();
            _selectRoom(room);
          },
          icon: const Icon(HugeIconsStroke.key01),
          label: const Text('Select this room'),
        ),
      ),
    );
  }

  void _back() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      context.go('/business-market');
    }
  }

  /// A second tap before the first answer asks for nothing.
  bool _asking = false;

  Future<void> _bookOnce() async {
    if (_asking) return;
    _asking = true;
    try {
      await _confirmBooking();
    } finally {
      _asking = false;
    }
  }

  Future<void> _confirmBooking() async {
    final state = ref.read(hotelMarketplaceProvider);
    final room = _selectedRoom(state.rooms);
    if (room == null || !_dated) return;
    final key = _quoteKey;
    if (key == null ||
        !room.sold(forDay: _forDay).isBookable ||
        (_roomType != null && _roomType != room.roomType)) {
      return;
    }
    final current = ref.read(stayQuoteProvider(key));
    if (current.isLoading || current.hasError) return;
    final quote = current.valueOrNull;
    final roomQuote = quote?.rooms[room.id];
    if (quote == null || roomQuote == null || !roomQuote.bookable) return;
    // What paying in the app charges, in the currency the server prices this
    // room in: cedis from the cedi wallet, else USDC. Null: not payable in
    // the app (requested, paid at the hotel).
    final payTotal = roomQuote.payTotal;
    final payCurrency = roomQuote.payCurrencyOrInferred;
    // A quote can describe a wallet option while the app only takes a plain
    // request. No payment fields are sent then.
    final requestOnly = ref.read(payDirectOnlyProvider);

    final paying = !requestOnly && quote.payInApp && payTotal != null;
    final cedis = paying && payCurrency == 'GHS';
    final notifier = ref.read(hotelMarketplaceProvider.notifier);

    // A day is always paid to the hotel, so its quote never says it can be
    // paid here.
    Future<Map<String, dynamic>> reserve({Map<String, String>? factor}) =>
        _forDay
        ? notifier.reserveDay(
            bizId: widget.bizId,
            roomId: room.id,
            day: _checkIn!,
            partySize: _guests,
            operationType: _bookingOperationType,
            ref: _bookingRef,
          )
        : notifier.reserve(
            bizId: widget.bizId,
            roomId: room.id,
            checkIn: _checkIn!,
            checkOut: _checkOut!,
            partySize: _guests,
            operationType: _bookingOperationType,
            ref: _bookingRef,
            payWithWallet: paying,
            expectedTotalUsdc: paying && !cedis ? roomQuote.payTotalUsdc : null,
            expectedTotalGhs: cedis ? roomQuote.payTotalGhs : null,
            expectedTerms: paying ? quote.terms?.toWire() : null,
            secondFactor: factor,
          );

    try {
      Map<String, dynamic>? reservation;
      if (paying) {
        final label = 'Pay ${payTotal.label}';
        reservation = await withSecondFactor<Map<String, dynamic>>(
          context,
          initial: secondFactorKindFor(ref.read(authProvider).user),
          title: label,
          actionLabel: label,
          detail: cedis
              ? 'From your cedi wallet. Held until you check in with your QR.'
              : 'Held until you check in with your QR.',
          ask: widget.secondFactorPrompt,
          attempt: (f) => reserve(factor: f.toWire()),
        );
        if (reservation == null) return; // closed the second factor
      } else {
        reservation = await reserve();
      }
      if (!mounted) return;

      final reservationId = (reservation['id'] ?? '').toString();
      if (reservationId.isEmpty) {
        throw StateError('Reservation response did not include an id.');
      }
      // The hub's Reservations tab lists it from now on.
      ref.invalidate(myReservationsProvider);

      final choice = await HotelArrivalSheet.show(
        context,
        reservationRef:
            ((reservation['reservationRef'] ?? reservationId).toString())
                .split('-')
                .last,
        room: room,
        checkIn: _checkIn!,
        nights: _nights,
        dayWords: _dayWords,
        total: requestOnly
            ? (roomQuote.total?.isCedi == true ? roomQuote.total : null)
            : roomQuote.total ?? _reservationPrice(reservation),
        hotelName: state.business?.businessName,
        guests: _guests,
        paid: paying ? payTotal : null,
      );
      if (!mounted) return;
      if (choice == 'qr') {
        // A paid stay is confirmed: its check-in QR exists now.
        context.push('/marketplace/booking/checkin-qr/$reservationId');
      } else if (choice == 'bookings') {
        // The guest's page for this stay: room, dates, QR, money.
        context.push('/stays/$reservationId');
      }
    } catch (e) {
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      // Paying: a short balance offers a top-up; a changed price re-prices.
      if (!requestOnly &&
          e is ApiException &&
          e.code == 'INSUFFICIENT_BALANCE') {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              cedis
                  ? 'Not enough cedis in your wallet for this stay. Nothing was charged.'
                  : 'Not enough in your wallet for this stay. Nothing was charged.',
            ),
            action: launchFeatureLockedOn(context, LaunchFeature.walletTools)
                ? null
                : SnackBarAction(
                    label: 'Add money',
                    onPressed: () => context.push('/deposit'),
                  ),
          ),
        );
        return;
      }
      if (e is ApiException && e.code == 'PRICE_CHANGED') {
        ref.invalidate(stayQuoteProvider(key));
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'The price changed. Check the new total, then pay. Nothing was charged.',
            ),
          ),
        );
        return;
      }
      if (e is ApiException &&
          const {
            'BOOKED',
            'BLOCKED',
            'ROOM_UNAVAILABLE',
            'TOO_SMALL',
            'OCCUPIED',
            'NO_PRICE',
            'DAY_STAY_OFF',
            'DAY_STAY_TOO_LATE',
          }.contains(e.code)) {
        ref.invalidate(stayQuoteProvider(key));
        messenger.showSnackBar(SnackBar(content: Text(e.message)));
        return;
      }
      // Economic failure presentation (deep-dive step 6, parity with the
      // transit taxonomy): an UNPROVEN outcome (transport loss, 5xx,
      // 408/425, malformed success) must NOT be asserted as a failed
      // reservation — the room MAY be booked. The durable ref stays armed,
      // so retrying the SAME room and dates reuses the same key and
      // converges (the backend replays the committed reservation exactly).
      final failed = ref.read(hotelMarketplaceProvider);
      final cls = failed.bookingFailureClass;
      String message = (failed.error ?? 'Unable to complete the booking.')
          .replaceFirst('HotelMarketplaceException: ', '');
      if (e is ApiException) message = e.message;
      if (cls == HotelBookingFailureClass.ambiguousOrUnknown) {
        message =
            'We couldn\'t confirm your booking. Check Orders & bookings first. '
            'If it isn\'t there, booking the same room and dates again '
            'safely reuses your request (you are never charged twice).';
      } else if (cls == HotelBookingFailureClass.domainConflict) {
        message =
            'This booking conflicts with an earlier one. Check Orders & '
            'bookings before booking again.';
      } else if (cls == HotelBookingFailureClass.authenticationRequired) {
        message =
            'Please sign in again, then book the same room and dates. Your '
            'request will be safely reused.';
      } else if (cls == HotelBookingFailureClass.rateLimited) {
        message =
            'Too many attempts. Wait a moment, then book the same room and '
            'dates. Your request will be safely reused.';
      }
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) => AzLeaveGuard(
    sending: ref.watch(hotelMarketplaceProvider.select((s) => s.isBooking)),
    sendingMessage: 'Still booking. Wait a moment for the answer.',
    child: _page(context),
  );

  Widget _page(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final state = ref.watch(hotelMarketplaceProvider);

    if (state.isLoading && state.business == null) return _loading(colors);

    final business = state.business;
    final key = _quoteKey;
    final quoteAsync = key == null ? null : ref.watch(stayQuoteProvider(key));
    final quote = quoteAsync?.valueOrNull;
    final pricing = quoteAsync != null && quoteAsync.isLoading;

    // Rooms as the guest can book them for these dates and this group. On a
    // room type, rooms of other types are greyed (the quote leaves them out).
    bool openForStay(HotelRoom r) {
      if (_roomType != null && r.roomType != _roomType) return false;
      if (key == null) return true;
      return !pricing &&
          quoteAsync?.hasError != true &&
          quote?.rooms[r.id]?.bookable == true;
    }

    final hours = daysSold(state.rooms);
    final rooms = [
      for (final r in state.rooms.map((r) => r.sold(forDay: _forDay)))
        !r.isBookable || openForStay(r) ? r : r.unavailableForStay(),
    ];
    final roomTypeError = stayQuoteErrorMessage(quoteAsync?.error);
    final selectedRoom = _selectedRoom(rooms);
    final roomQuote = selectedRoom == null
        ? null
        : quote?.rooms[selectedRoom.id];
    final requestOnly = ref.watch(payDirectOnlyProvider);
    final cediOnly = ref.watch(cediOnlyProvider);
    final payInApp = !requestOnly && quote?.payInApp == true;
    // This room can be paid in the app now (the server named a pay total in
    // its currency); otherwise it is requested and paid at the hotel.
    final payable = payInApp && roomQuote?.payTotal != null;
    final unavailable = quoteAsync?.hasError == true
        ? (roomTypeError ??
              stayDayRefusal(quoteAsync?.error) ??
              'Could not price ${_forDay ? 'that day' : 'these dates'}')
        : key != null && !pricing && selectedRoom != null && roomQuote == null
        ? 'No quote for this room. Choose another room or change your dates.'
        : (roomQuote != null && !roomQuote.bookable
              ? roomQuote.reasonFor(forDay: _forDay) ??
                    'Not available ${_forDay ? 'that day' : 'for these dates'}'
              : null);
    final maxGuests = state.rooms.isEmpty
        ? 10
        : state.rooms
              .map((r) => r.capacity)
              .reduce((a, b) => a > b ? a : b)
              .clamp(1, 20);

    // The hotel's terms, as the backend will fix them on a stay paid now.
    final penaltyText = payable && quote?.terms != null
        ? quote!.terms!.summary
        : null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    return Scaffold(
      backgroundColor: colors.background,
      bottomNavigationBar: StaySummaryBar(
        room: selectedRoom,
        checkIn: _checkIn,
        checkOut: _checkOut,
        nights: _nights,
        forDay: _forDay,
        isBooking: state.isBooking,
        onReserve: _bookOnce,
        onChooseDates: _selectDates,
        onChooseRoom: _showRooms,
        colors: colors,
        cediOnly: cediOnly,
        quotedTotal: payable
            ? (roomQuote?.payTotal ?? roomQuote?.total)
            : roomQuote?.total,
        pricing: pricing,
        unavailableReason: unavailable,
        ctaLabel: payable
            ? 'Pay ${roomQuote!.payTotal!.label}'
            : 'Request stay',
        note: payable
            ? 'Held until you check in'
                  '${roomQuote!.fee != null ? ' · fee ${roomQuote.fee!.label}' : ''}'
            : 'The hotel confirms · pay at the hotel',
      ),
      body: CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 220,
            backgroundColor: colors.surface,
            automaticallyImplyLeading: false,
            leading: Padding(
              padding: const EdgeInsets.all(8),
              child: Material(
                color: Colors.black.withValues(alpha: 0.35),
                shape: const CircleBorder(),
                child: IconButton(
                  key: const ValueKey('hotel-back'),
                  tooltip: 'Back',
                  padding: EdgeInsets.zero,
                  icon: const Icon(
                    HugeIconsStroke.arrowLeft01,
                    color: Colors.white,
                  ),
                  onPressed: _back,
                ),
              ),
            ),
            flexibleSpace: FlexibleSpaceBar(
              background: _ShowcaseSlider(
                images: business?.showcaseUrls ?? const [],
                colors: colors,
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          business?.businessName ?? '',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      if (business?.isTesting == true)
                        TestingTag(ink: colors.textPrimary)
                      else if (business?.isVerified == true)
                        Icon(
                          HugeIconsSolid.checkmarkBadge01,
                          color: colors.accent,
                          size: 18,
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      if (business != null && business.averageRating > 0) ...[
                        RatingStars(
                          rating: business.averageRating,
                          size: 14,
                          showNumber: false,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          business.averageRating.toStringAsFixed(1),
                          style: TextStyle(color: colors.textSecondary),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Text(
                        'Stay',
                        style: TextStyle(
                          fontSize: 13,
                          color: colors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Stay story (Overhaul 03 §4.6), derived — never a second
                  // source of truth for the booking.
                  StayStepIndicator(
                    current: ref
                        .watch(stayDecisionProvider(widget.bizId))
                        .stepFor(confirmed: false),
                  ),
                ],
              ),
            ),
          ),
          // 1. When, and how many.
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Your stay',
                          style: AzText.title.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (!_forDay)
                        IconButton(
                          key: const ValueKey('hotel-pick-dates'),
                          tooltip: 'Pick exact dates',
                          onPressed: _selectDates,
                          icon: Icon(
                            HugeIconsStroke.calendar03,
                            size: 20,
                            color: colors.textTertiary,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: AzSpace.sm),
                  if (hours != null) ...[
                    StayKindSwitch(
                      hours: hours,
                      forDay: _forDay,
                      colors: colors,
                      onChanged: _setKind,
                    ),
                    const SizedBox(height: AzSpace.md),
                  ],
                  if (_forDay)
                    _DayRow(
                      words:
                          _dayWords ??
                          'Choose a day, ${_hours!.from} to ${_hours!.until}',
                      colors: colors,
                      onTap: _selectDates,
                    )
                  else
                    StayDateRibbon(
                      firstDay: today,
                      checkIn: _checkIn,
                      checkOut: _checkOut,
                      nightlyRate:
                          cediOnly && selectedRoom?.nightly?.isCedi != true
                          ? null
                          : selectedRoom?.nightly?.magnitude,
                      weekendRate:
                          cediOnly &&
                              selectedRoom?.weekendNightly?.isCedi != true
                          ? null
                          : selectedRoom?.weekendNightly?.magnitude,
                      weekendNights: business?.weekendNights,
                      onRangeChanged: (range) =>
                          _setDates(range.start, range.end),
                      onNightAdded: () => AzamanHaptics.threshold(),
                      colors: colors,
                    ),
                  const SizedBox(height: AzSpace.md),
                  _GuestsRow(
                    guests: _guests,
                    max: maxGuests,
                    colors: colors,
                    onChanged: (n) => _setGuests(n, maxGuests),
                  ),
                  if (penaltyText != null) ...[
                    const SizedBox(height: 11),
                    Row(
                      children: [
                        Icon(
                          HugeIconsStroke.informationCircle,
                          size: 16,
                          color: Colors.orange.shade700,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            penaltyText,
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.orange.shade900,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          // 2. Which room, among those free for those dates and that group.
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Choose a room',
                    style: AzText.title.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    roomTypeError ??
                        (!_dated
                            ? 'Pick your ${_forDay ? 'day' : 'dates'} first to '
                                  'see which rooms are free.'
                            : pricing
                            ? 'Checking which rooms are free…'
                            : 'Greyed rooms are taken, closed or too small for '
                                  '$_guests ${_guests == 1 ? 'guest' : 'guests'}.'),
                    key: const ValueKey('hotel-rooms-hint'),
                    style: AzText.caption.copyWith(
                      color: roomTypeError != null
                          ? colors.textSecondary
                          : colors.textTertiary,
                    ),
                  ),
                  if (_roomType != null)
                    Row(
                      key: const ValueKey('hotel-room-type-filter'),
                      children: [
                        Expanded(
                          child: Text(
                            roomTypeError != null
                                ? ''
                                : 'Showing ${_roomTypeLabel(_roomType!)} rooms',
                            style: AzText.caption.copyWith(
                              color: colors.textSecondary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        TextButton(
                          key: const ValueKey('hotel-show-all-rooms'),
                          onPressed: _showAllRooms,
                          child: Text(
                            'Show all rooms',
                            style: AzText.caption.copyWith(
                              color: colors.accent,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: AzSpace.sm),
                  BuildingCrossSection(
                    rooms: rooms,
                    selectedRoomId: _selectedRoomId,
                    onRoomTap: _openRoomDossier,
                    colors: colors,
                  ),
                ],
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }

  Widget _loading(dynamic colors) {
    return Scaffold(
      backgroundColor: colors.background,
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            const SizedBox(height: 54),
            SkeletonBlock(
              height: 220,
              width: double.infinity,
              borderRadius: BorderRadius.circular(20),
            ),
            const SizedBox(height: 18),
            SkeletonBlock(
              height: 24,
              width: 180,
              borderRadius: BorderRadius.circular(6),
            ),
            const SizedBox(height: 14),
            SkeletonBlock(
              height: 150,
              width: double.infinity,
              borderRadius: BorderRadius.circular(18),
            ),
            const SizedBox(height: 12),
            SkeletonBlock(
              height: 150,
              width: double.infinity,
              borderRadius: BorderRadius.circular(18),
            ),
          ],
        ),
      ),
    );
  }
}

/// The day of a room by the day; a tap opens the calendar.
class _DayRow extends StatelessWidget {
  const _DayRow({
    required this.words,
    required this.colors,
    required this.onTap,
  });

  final String words;
  final dynamic colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: colors.card,
    shape: ContinuousRectangleBorder(
      borderRadius: BorderRadius.circular(28),
      side: BorderSide(color: colors.divider, width: 0.6),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      key: const ValueKey('hotel-pick-day'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Row(
          children: [
            Icon(
              HugeIconsStroke.calendar03,
              size: 20,
              color: colors.textSecondary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                words,
                style: AzText.bodyL.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Icon(
              HugeIconsStroke.arrowRight01,
              size: 18,
              color: colors.textTertiary,
            ),
          ],
        ),
      ),
    ),
  );
}

class _GuestsRow extends StatelessWidget {
  const _GuestsRow({
    required this.guests,
    required this.max,
    required this.colors,
    required this.onChanged,
  });
  final int guests;
  final int max;
  final dynamic colors;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.divider, width: 0.6),
      ),
      child: Row(
        children: [
          Icon(
            HugeIconsStroke.userMultiple,
            size: 20,
            color: colors.textSecondary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Guests',
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('guests-minus'),
            tooltip: 'Fewer guests',
            onPressed: guests > 1 ? () => onChanged(guests - 1) : null,
            icon: const Icon(HugeIconsStroke.minusSignCircle),
          ),
          SizedBox(
            width: 28,
            child: Text(
              '$guests',
              key: const ValueKey('guests-count'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: 16,
                fontFeatures: AzText.tabular,
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('guests-plus'),
            tooltip: 'More guests',
            onPressed: guests < max ? () => onChanged(guests + 1) : null,
            icon: const Icon(HugeIconsStroke.addCircle),
          ),
        ],
      ),
    );
  }
}

class _ShowcaseSlider extends StatefulWidget {
  final List<String> images;
  final dynamic colors;
  const _ShowcaseSlider({required this.images, required this.colors});

  @override
  State<_ShowcaseSlider> createState() => _ShowcaseSliderState();
}

class _ShowcaseSliderState extends State<_ShowcaseSlider> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    if (widget.images.isEmpty) {
      return const StayFacadeHero(height: 220);
    }
    return Stack(
      children: [
        SizedBox(
          height: 220,
          child: PageView.builder(
            itemCount: widget.images.length,
            onPageChanged: (index) => setState(() => _index = index),
            itemBuilder: (_, index) => AzamanNetworkImage(
              imageUrl: widget.images[index],
              fit: BoxFit.cover,
            ),
          ),
        ),
        Positioned(
          bottom: 12,
          left: 0,
          right: 0,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: widget.images
                .asMap()
                .entries
                .map(
                  (entry) => Container(
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: entry.key == _index
                          ? Colors.white
                          : Colors.white54,
                    ),
                  ),
                )
                .toList(),
          ),
        ),
      ],
    );
  }
}

/// "DELUXE_SUITE" → "Deluxe Suite" (the room's own display rule).
String _roomTypeLabel(String type) => type
    .toLowerCase()
    .split('_')
    .map(
      (part) =>
          part.isEmpty ? part : '${part[0].toUpperCase()}${part.substring(1)}',
    )
    .join(' ');
