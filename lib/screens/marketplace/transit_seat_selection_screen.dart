// =============================================================================
// AZAMAN — TRANSIT SEAT SELECTION
//
// One canonical seat interaction model for marketplace discovery and booking.
// The screen owns journey context and booking; RideSeatFlow owns the seat plan,
// occupancy, accessibility and the 3D step of a vehicle that has a body.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/launch/money_phase.dart';
import 'package:azaman/marketplace/share/marketplace_share.dart';
import 'package:azaman/marketplace/share/marketplace_share_sheet.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/config.dart';
import 'package:azaman/marketplace/experiences/transit/demo_transit_hold_gateway.dart';
import 'package:azaman/marketplace/experiences/transit/server_transit_hold_gateway.dart';
import 'package:azaman/services/ride_service.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/marketplace/experiences/transit/transit_boarding.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/money_refusal_copy.dart';
import 'package:azaman/widgets/marketplace/transit_boarding_pass.dart';
import 'package:azaman/widgets/marketplace/transit/ask_operator.dart';
import 'package:azaman/widgets/marketplace/transit/journey_thread.dart';
import 'package:azaman/widgets/home/money_lock_surface.dart';
import 'package:azaman/widgets/seat_selector/transit_hold_ring.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/second_factor_gate.dart';
import 'package:azaman/services/marketplace_booking_service.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/marketplace/experiences/transit/ride_board.dart'
    show rideGhanaTimeText;
import 'package:azaman/marketplace/experiences/transit/ride_vehicle.dart';
import 'package:azaman/marketplace/experiences/transit/ride_models.dart'
    show RideDeparture;
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/security/second_factor.dart';
import 'package:azaman/widgets/marketplace/booking_success_sheet.dart';
import 'package:azaman/widgets/seat_selector/bus_seat_selector.dart'
    show SeatSelectorController, vehicleLayoutFromSeats;
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/seat_selector/seat3d/ride_seat_flow.dart';
import 'package:azaman/widgets/seat_selector/seat3d/seat3d_catalogue.dart';
import 'package:azaman/widgets/seat_selector/seat3d/seat3d_providers.dart';
import 'package:azaman/widgets/az_leave_guard.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';

// While nothing is paid from a balance ([payDirectOnlyProvider]) the seats are
// reserved with no payment in the request (the server keeps them for a while)
// and the passenger pays the operator, as Stay does.

/// A trip can have a cheaper base tier with no seats on this vehicle.
/// Only quote a starting price that another passenger can actually select.
String? availableSeatFareGhs(SeatAvailability live) {
  if (!live.isCedi) return null;
  int? lowest;
  for (final seat in live.seats) {
    if (seat.isSpace || seat.status != SeatStatus.available || seat.heldByYou) {
      continue;
    }
    final amount = ghsToPesewas(
      seat.fareGhs ??
          live.tierFaresGhs[seat.tier.name.toUpperCase()] ??
          live.fareGhs,
    );
    if (amount == null || amount <= 0) return null;
    if (lowest == null || amount < lowest) lowest = amount;
  }
  return lowest == null ? null : pesewasToGhs(lowest);
}

class TransitSeatSelectionScreen extends ConsumerStatefulWidget {
  final String tripId;
  final bool sharedPreview;

  /// Seat-hold gateway. Defaults to the server's hold
  /// ([ServerTransitHoldGateway]: the seats are kept for this passenger and
  /// nobody else can hold or book them until it expires); the demo build
  /// uses the local stand-in.
  final TransitHoldGateway? holdGateway;

  /// Injectable clock for the hold countdown ring (tests). Defaults to the
  /// wall clock.
  final DateTime Function()? holdClock;

  /// Answers the second-factor prompt in tests; null shows the real sheet.
  final Future<SecondFactor?> Function({
    required SecondFactorKind kind,
    String? errorText,
  })?
  secondFactorPrompt;

  const TransitSeatSelectionScreen({
    super.key,
    required this.tripId,
    this.sharedPreview = false,
    this.holdGateway,
    this.holdClock,
    this.secondFactorPrompt,
  });

  @override
  ConsumerState<TransitSeatSelectionScreen> createState() =>
      _TransitSeatSelectionScreenState();
}

/// Why the server would not reserve free seats for this passenger. Its own
/// sentence is shown as written.
const _reserveRefusals = {
  'TOO_LATE_TO_RESERVE',
  'RESERVATION_SEAT_LIMIT',
  'RESERVATION_LIMIT',
  'RESERVED_TOO_OFTEN',
  'OWN_TRIP',
};

class _TransitSeatSelectionScreenState
    extends ConsumerState<TransitSeatSelectionScreen> {
  late final SeatSelectorController _seatController;
  final _passengerNames = <String, TextEditingController>{};
  late final TransitHoldGateway _holdGateway;
  TransitHoldSuccess? _activeHold;

  /// The seat flow has moved on from picking, so the booking dock (summary and
  /// Pay) comes up: at the 3D step, or, for a vehicle with no body, as soon as
  /// a seat is chosen.
  bool _flowConfirmed = false;

  /// Selection generation token (corrigendum §7): a hold result from an
  /// older selection must never replace the hold of a newer selection.
  int _holdGeneration = 0;

  /// The generation the currently displayed hold belongs to. The ring's
  /// expiry closure captures this, so a stale ring can never clear a
  /// newer selection.
  int? _activeHoldGeneration;

  /// §r42 (2026-10-01) — durable identity for THIS screen's booking intent:
  /// the ref binds the seat-booking operation to its journal instance, so
  /// a retry of the SAME seat selection after an ambiguous failure (lost
  /// response, 5xx, 408/425/429/409/401) reuses the SAME Idempotency-Key
  /// and the backend converges on the same booking (exact replay of the
  /// committed response) instead of turning into an indistinguishable
  /// 'Seats already booked'. A materially changed selection is a new
  /// economic intent — the registry gives it its own instance/key, and the
  /// old unfinished record stays recoverable in the journal. Same lifetime
  /// model as CartScreen's _checkoutRef.
  static const _bookingActionId = 'transit.book_seats';
  final _bookingRef = FinancialOperationRef();

  @override
  void initState() {
    super.initState();
    _seatController = SeatSelectorController();
    _holdGateway =
        widget.holdGateway ??
        (AppConfig.demoMode
            ? const DemoTransitHoldGateway()
            : ServerTransitHoldGateway(ref.read(rideServiceProvider)));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(selectedSeatsProvider.notifier).state = <String>{};
      }
    });
    if (widget.sharedPreview) return;
    ref.listenManual<BookingActionState>(bookingActionProvider, (_, state) {
      if (!mounted || (state.error == null && state.result == null)) return;
      final colors = ref.read(themeProvider.select((t) => t.colors));
      final error = state.error;
      if (error != null && ref.read(payDirectOnlyProvider)) {
        _showNotReserved(state);
        return;
      }
      if (error != null) {
        // §r42 failure presentation (deep-dive step 2 taxonomy, transit
        // variant): an UNPROVEN outcome (transport loss, 5xx, 408/425,
        // malformed success) must NOT be asserted as a failed booking —
        // the seats MAY be booked. The durable ref stays armed, so
        // retrying the SAME selection reuses the same key and converges
        // (the backend replays the committed booking exactly). Domain
        // conflicts (409 — key already used with a different selection)
        // and 401/429 get their own retry guidance; a definitive
        // pre-economic 4xx surfaces the backend's own message verbatim.
        final cls = state.failureClass;
        String message = error.replaceFirst(
          'MarketplaceBookingException: ',
          '',
        );
        final code = state.errorCode;
        // The shared money wording, for codes whose meaning the server
        // proves. It is asked before the transit classes below, which only
        // know the status: a 409 can be an earlier booking that went through
        // or one still in progress, and a 503 can be a refusal before
        // anything ran.
        final proven = refusalCopyForCode(code, action: 'booking');
        if (code == 'GHS_INSUFFICIENT_BALANCE') {
          // The cedi wallet cannot cover it: nothing was booked or charged.
          ref.invalidate(transitPaymentQuoteProvider);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text(
                'Your cedi wallet does not cover this. Nothing was charged.',
              ),
              backgroundColor: colors.warning,
              action: launchFeatureLockedOn(context, LaunchFeature.walletTools)
                  ? null
                  : SnackBarAction(label: 'Add money', onPressed: _addMoney),
            ),
          );
          return;
        }
        if (code == 'SEATS_HELD' || code == 'SEATS_TAKEN') {
          // Someone else holds or booked a seat first: show the map as it is
          // now and let the passenger pick again. Nothing was charged.
          ref.invalidate(seatAvailabilityProvider(widget.tripId));
          ++_holdGeneration;
          _activeHoldGeneration = null;
          setState(() => _activeHold = null);
          ref.read(selectedSeatsProvider.notifier).state = <String>{};
          _seatController.clearSelection();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('$message Nothing was charged.'),
              backgroundColor: colors.warning,
            ),
          );
          return;
        }
        if (code == 'INSUFFICIENT_BALANCE') {
          // Nothing was booked or charged (the whole transaction rolled
          // back). Refresh the quote so the dock offers Add money.
          ref.invalidate(transitPaymentQuoteProvider);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(proven!.message),
              backgroundColor: colors.warning,
              action: launchFeatureLockedOn(context, LaunchFeature.walletTools)
                  ? null
                  : SnackBarAction(label: 'Add money', onPressed: _addMoney),
            ),
          );
          return;
        }
        if (code == 'PRICE_CHANGED') {
          // The fare or the fee moved since the quote: nothing was charged.
          // Show the new total and let the passenger approve it.
          ref.invalidate(transitPaymentQuoteProvider);
          message =
              'The price changed. Check the new total. Nothing was charged.';
        } else if (code != null && code.startsWith('KYC_')) {
          message =
              'Verify your identity to pay for seats. Nothing was charged.';
        } else if (code != null &&
            const {
              'TRIP_UNAVAILABLE',
              'TRIP_DEPARTED',
              'SELF_PAYMENT',
              'DUPLICATE_SEATS',
              'PAYEE_UNAVAILABLE',
              'NATIVE_GHS_PURCHASE_DISABLED',
              'GHS_WALLET_UNRECONCILED',
            }.contains(code)) {
          // A definitive refusal before anything was charged: the server's
          // own words.
          message = '$message Nothing was charged.';
        } else if (proven != null) {
          message = proven.message;
        } else if (cls == TransitBookingFailureClass.ambiguousOrUnknown) {
          message =
              'We couldn\'t confirm your payment. Check your bookings first — '
              'if the seats aren\'t there, paying for the same seats again '
              'safely reuses your request and never charges twice.';
        } else if (cls == TransitBookingFailureClass.domainConflict) {
          message =
              'This booking request conflicts with an earlier one. Check your '
              'bookings before booking again.';
        } else if (cls == TransitBookingFailureClass.authenticationRequired) {
          message =
              'Please sign in again, then book the same seats — your request '
              'will be safely reused.';
        } else if (cls == TransitBookingFailureClass.rateLimited) {
          message =
              'Too many attempts. Wait a moment, then book the same seats — '
              'your request will be safely reused.';
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message), backgroundColor: colors.danger),
        );
        return;
      }

      final result = state.result!;
      final trip = ref.read(tripDetailProvider(widget.tripId)).valueOrNull;
      final total = result.totalFare;

      ref.invalidate(seatAvailabilityProvider(widget.tripId));
      ref.invalidate(myTransitBookingsProvider);
      // Invalidate every outstanding hold generation BEFORE clearing state,
      // so any in-flight hold result (and its expiry) is dead on arrival.
      ++_holdGeneration;
      _activeHoldGeneration = null;
      ref.read(selectedSeatsProvider.notifier).state = <String>{};
      _seatController.clearSelection();
      _activeHold = null;

      // The backend creates the booking PENDING and charges nothing; only an
      // operator-confirmed booking gets the boarding pass.
      final confirmed = result.status.toUpperCase() == 'CONFIRMED';
      BookingSuccessSheet.show(
        context,
        bookingRef: result.bookingRef,
        seatCount: result.seatIds.length,
        totalFare: total,
        route: trip == null
            ? 'Trip ${widget.tripId}'
            : '${trip.origin} → ${trip.destination}',
        departureTime: trip?.departureAt ?? DateTime.now(),
        pending: !confirmed,
        paidTotalUsdc: result.paidTotalUsdc,
        paidTotalGhs: result.paidTotalGhs,
        payOperator:
            !confirmed && !result.paid && ref.read(payDirectOnlyProvider),
        fareGhs: result.totalFareGhs,
        heldUntil: result.heldUntil,
        payBookingId: result.totalFareGhs == null ? null : result.bookingId,
        ticketBookingId: confirmed && result.bookingId.isNotEmpty
            ? result.bookingId
            : null,
        keepsake: trip == null || !confirmed
            ? null
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  JourneyThread(
                    model: JourneyThreadModel.fromTrip(
                      trip,
                      stage: JourneyStage.boarded,
                      seatLabel: journeySeatLabel(result.seatIds),
                    ),
                  ),
                  TransitBoardingPassCard(
                    pass: TransitBoardingPass(
                      bookingId: result.bookingId,
                      trip: transitExperienceTripFromBooking(trip),
                      seatIds: result.seatIds,
                      boardingTime: DateTime.now(),
                    ),
                    colors: colors,
                  ),
                ],
              ),
      );
    });
  }

  @override
  void dispose() {
    // Let the server hold go now rather than at its expiry, so the seats are
    // back on sale for the next passenger at once.
    _releaseHold(_activeHold);
    for (final controller in _passengerNames.values) {
      controller.dispose();
    }
    _seatController.dispose();
    super.dispose();
  }

  void _releaseHold(TransitHoldSuccess? hold) {
    final gateway = _holdGateway;
    if (hold == null || gateway is! TransitHoldReleaser) return;
    (gateway as TransitHoldReleaser).release(hold.holdId);
  }

  /// The cedi fare of the selection before the server's quote lands
  /// ("300.00"), or null on a trip still priced in USDC.
  String? _totalFareGhs(SeatAvailability? availability, Set<String> selected) {
    if (availability == null || !availability.isCedi) return null;
    var pesewas = 0;
    for (final id in selected) {
      final seat = availability.seats.where((s) => s.seatId == id).firstOrNull;
      final p = ghsToPesewas(seat?.fareGhs ?? availability.fareGhs);
      if (p == null) return null;
      pesewas += p;
    }
    return pesewasToGhs(pesewas);
  }

  double _totalFare(SeatAvailability? availability, Set<String> selected) {
    if (availability == null) return 0;
    return selected.fold<double>(0, (total, id) {
      final seat = availability.seats.where((s) => s.seatId == id).firstOrNull;
      return total + (seat?.fare ?? availability.fareUsdc);
    });
  }

  /// One seat's price as the trip states it; "—" when the server sent none.
  String _seatPriceLabel(SeatAvailability availability, String seatId) {
    final seat = availability.seats
        .where((s) => s.seatId == seatId)
        .firstOrNull;
    if (availability.isCedi) {
      return AzMoney.ghsExact(seat?.fareGhs ?? availability.fareGhs) ?? '—';
    }
    if (widget.sharedPreview || ref.read(payDirectOnlyProvider)) {
      return '\u2014';
    }
    final fare = seat?.fare ?? availability.fareUsdc;
    return fare > 0 ? transitFareLabel(fare) : '—';
  }

  void _syncSelection(Set<String> selected) {
    // Selection callbacks can arrive while the selector rebuilds its layout.
    // Always cross the frame boundary before writing shared Riverpod state.
    final next = Set<String>.from(selected);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final current = ref.read(selectedSeatsProvider);
      if (current.length != next.length || !current.every(next.contains)) {
        ref.read(selectedSeatsProvider.notifier).state = next;
        // Every selection transition — including clearing to empty —
        // invalidates the previous generation, and the currently
        // displayed hold drops immediately. A hold belongs to exactly
        // one selection generation (corrigendum §7).
        final generation = ++_holdGeneration;
        final previous = _activeHold;
        setState(() => _activeHold = null);
        _activeHoldGeneration = null;
        if (next.isNotEmpty &&
            !(widget.sharedPreview || ref.read(payDirectOnlyProvider))) {
          // The server replaces this passenger's earlier hold on the trip.
          _placeHold(next, generation);
        } else {
          _releaseHold(previous);
        }
      }
      _passengerNames.removeWhere((id, controller) {
        if (next.contains(id)) return false;
        controller.dispose();
        return true;
      });
    });
  }

  /// Places a screen-local seat hold. Best-effort: a hold failure never
  /// blocks selection — the user retries by changing the selection.
  /// The generation token ensures a stale async result can never re-arm
  /// the ring for a selection the user has already replaced (§7).
  Future<void> _placeHold(Set<String> selected, int generation) async {
    final trip = ref.read(tripDetailProvider(widget.tripId)).valueOrNull;
    if (trip == null) return;

    try {
      final controller = TransitHoldController(_holdGateway);
      final result = await controller.hold(
        TransitSeatSelection(
          trip: transitExperienceTripFromBooking(trip),
          seatIds: selected.toList(growable: false),
        ),
      );
      // Only the still-current generation may mutate the displayed hold:
      // the user has not changed anything since this hold was placed.
      if (!mounted || generation != _holdGeneration) return;
      setState(() {
        _activeHold = result is TransitHoldSuccess ? result : null;
        _activeHoldGeneration = result is TransitHoldSuccess
            ? generation
            : null;
      });
      if (result is TransitHoldFailure) {
        final colors = ref.read(themeProvider.select((t) => t.colors));
        if (result.seatGone) {
          // Another passenger has one of these seats: show the map as it is
          // now and let go of exactly those seats.
          ref.invalidate(seatAvailabilityProvider(widget.tripId));
          final gone = result.seats.toSet();
          if (gone.isEmpty) {
            ref.read(selectedSeatsProvider.notifier).state = <String>{};
            _seatController.clearSelection();
          } else {
            for (final id in gone) {
              _seatController.deselectSeat(id);
            }
            ref.read(selectedSeatsProvider.notifier).state = selected
                .where((id) => !gone.contains(id))
                .toSet();
          }
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result.message),
            backgroundColor: colors.warning,
          ),
        );
      }
    } catch (e) {
      // Treated as a transient hold failure — selection is unaffected.
      // Do NOT fabricate a hold expiry; the selection stays retryable.
    }
  }

  /// The hold ring reached zero: warn, release the selection, explain.
  ///
  /// Generation-scoped: an old ring's expiry callback returns immediately
  /// unless its generation is still the active one — a stale expiry can
  /// never clear a newer selection (corrigendum §7).
  void _onHoldExpired(int expectedGeneration) {
    if (!mounted || expectedGeneration != _holdGeneration) return;
    if (_activeHold == null) return;
    AzamanHaptics.warning();
    setState(() => _activeHold = null);
    ref.read(selectedSeatsProvider.notifier).state = <String>{};
    _seatController.clearSelection();
    final colors = ref.read(themeProvider.select((t) => t.colors));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Seat hold expired — select your seats again.'),
        backgroundColor: colors.warning,
      ),
    );
  }

  Future<void> _editPassengerNames(
    Set<String> selected,
    AzamanColors colors,
  ) async {
    for (final id in selected) {
      _passengerNames.putIfAbsent(id, TextEditingController.new);
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.background,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            MediaQuery.viewInsetsOf(sheetContext).bottom + 16,
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Passenger details',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(sheetContext),
                      icon: Icon(
                        HugeIconsStroke.cancel01,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
                Text(
                  'Optional. Add a name only when the ticket needs passenger identification.',
                  style: TextStyle(color: colors.textTertiary, fontSize: 12),
                ),
                const SizedBox(height: 14),
                for (final id in selected) ...[
                  TextField(
                    controller: _passengerNames[id],
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(
                      labelText: 'Seat $id · passenger name',
                      filled: true,
                      fillColor: colors.surface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: colors.divider),
                      ),
                    ),
                    style: TextStyle(color: colors.textPrimary),
                  ),
                  const SizedBox(height: 10),
                ],
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(sheetContext),
                    child: const Text('Done'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Books AND pays for the selection from the wallet. The second factor is
  /// asked once ([withSecondFactor] follows the server if the account needs
  /// the other one); the result or the failure lands in the booking state.
  Future<void> _pay(TransitPaymentQuote quote) async {
    if (widget.sharedPreview || ref.read(payDirectOnlyProvider)) return;
    final selected = ref.read(selectedSeatsProvider);
    if (selected.isEmpty) return;
    final names = selected
        .map((id) => _passengerNames[id]?.text.trim() ?? '')
        .toList(growable: false);
    final total = quote.isCedi
        ? (AzMoney.ghsExact(quote.totalGhs) ?? '')
        : usdcExactLabel(quote.totalUsdc);
    // Only a server hold is sent with the booking (which uses it up).
    final holdId = _holdGateway is TransitHoldReleaser
        ? _activeHold?.holdId
        : null;
    await withSecondFactor<void>(
      context,
      initial: secondFactorKindFor(ref.read(authProvider).user),
      title: 'Pay $total',
      actionLabel: 'Pay $total',
      ask: widget.secondFactorPrompt,
      attempt: (factor) => ref
          .read(bookingActionProvider.notifier)
          .payForSeats(
            tripId: widget.tripId,
            seatIds: selected.toList(growable: false),
            passengerNames: names.any((name) => name.isNotEmpty) ? names : null,
            secondFactor: factor,
            expectedTotalUsdc: quote.isCedi ? null : quote.totalUsdc,
            expectedTotalGhs: quote.isCedi ? quote.totalGhs : null,
            holdId: holdId,
            operationType: _bookingActionId,
            ref: _bookingRef,
          ),
    );
  }

  /// Reserves the seats with no payment in the request. They are shown as
  /// reserved only when the server answers with the booking.
  Future<void> _reserve() async {
    if (widget.sharedPreview || !ref.read(payDirectOnlyProvider)) return;
    final selected = ref.read(selectedSeatsProvider);
    if (selected.isEmpty || ref.read(bookingActionProvider).isLoading) return;
    AzamanHaptics.selection();
    final names = selected
        .map((id) => _passengerNames[id]?.text.trim() ?? '')
        .toList(growable: false);
    await ref
        .read(bookingActionProvider.notifier)
        .bookSeats(
          tripId: widget.tripId,
          seatIds: selected.toList(growable: false),
          passengerNames: names.any((name) => name.isNotEmpty) ? names : null,
          operationType: _bookingActionId,
          ref: _bookingRef,
        );
  }

  /// Why the seats are not reserved, or that nobody knows yet. Never money
  /// wording: no payment was part of the request.
  void _showNotReserved(BookingActionState state) {
    final colors = ref.read(themeProvider.select((t) => t.colors));
    final code = state.errorCode;
    final said = state.error!.replaceFirst('MarketplaceBookingException: ', '');
    // Closing the check, or not passing it, stops before anything is sent.
    final stopped =
        said == const SecondFactorCancelled().message ||
        code == SecondFactorCodes.passwordRequired ||
        code == SecondFactorCodes.authenticatorRequired;
    final String message;
    if (stopped) {
      message = 'Your seats are not reserved. The check was not finished.';
    } else {
      switch (state.failureClass) {
        case TransitBookingFailureClass.definitivePreEconomic:
        case TransitBookingFailureClass.domainConflict:
          if (_reserveRefusals.contains(code)) {
            // The seats are free; this passenger may not reserve them now.
            // The server's sentence says why and what to do.
            message = said;
            break;
          }
          // Someone else has a seat, or the trip changed: show the seats as
          // they are now.
          ref.invalidate(seatAvailabilityProvider(widget.tripId));
          ref.read(selectedSeatsProvider.notifier).state = <String>{};
          _seatController.clearSelection();
          message = 'Your seats are not reserved. $said';
        case TransitBookingFailureClass.rateLimited:
          message = 'Too many tries. Wait a moment, then reserve again.';
        case TransitBookingFailureClass.authenticationRequired:
          message = 'Your seats are not reserved. Sign in again, then retry.';
        case TransitBookingFailureClass.ambiguousOrUnknown:
        case null:
          message =
              'We could not tell if your seats are reserved. Check your trips, '
              'or reserve the same seats again. You will not get two bookings.';
      }
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: colors.danger),
    );
  }

  void _addMoney() {
    if (!mounted) return;
    context.push('/deposit');
  }

  @override
  Widget build(BuildContext context) => AzLeaveGuard(
    sending: ref.watch(bookingActionProvider.select((s) => s.isLoading)),
    sendingMessage: 'Still reserving. Wait a moment for the answer.',
    child: _page(context),
  );

  Widget _page(BuildContext context) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    final tripState = ref.watch(tripDetailProvider(widget.tripId));
    final trip = tripState.valueOrNull;
    final availabilityAsync = ref.watch(
      seatAvailabilityProvider(widget.tripId),
    );
    final catalogue = ref.watch(seat3dCatalogueProvider);
    final seat3dCatalogue = catalogue.valueOrNull ?? Seat3dCatalogue.empty;
    final selected = ref.watch(selectedSeatsProvider);
    final booking = ref.watch(bookingActionProvider);
    final previewOnly =
        widget.sharedPreview || ref.watch(payDirectOnlyProvider);
    final live = availabilityAsync.asData?.value;
    final share =
        trip == null ||
            trip.id != widget.tripId ||
            trip.status != TripStatus.scheduled ||
            live == null ||
            live.tripId != widget.tripId
        ? null
        : MarketplaceShare.departure(
            id: trip.id,
            origin: trip.origin,
            destination: trip.destination,
            operatorName: trip.operatorName,
            departureAt: trip.departureAt,
            status: live.tripStatus,
            fareGhs: availableSeatFareGhs(live),
          );
    final quote = selected.isEmpty || previewOnly
        ? null
        : ref.watch(
            transitPaymentQuoteProvider(
              transitQuoteKey(widget.tripId, selected),
            ),
          );

    // Snapshot the hold generation for THIS build. The dock's expiry
    // closure must capture the generation of the hold it displays by
    // VALUE: reading the field at invocation time would let a stale
    // ring's callback clear a newer selection's hold (corrigendum §7).
    final holdGenerationAtBuild = _activeHoldGeneration;

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        // A link opened outside the app may be the first route in the stack.
        leading: widget.sharedPreview && !Navigator.of(context).canPop()
            ? IconButton(
                tooltip: 'Browse departures',
                icon: const Icon(HugeIconsStroke.arrowLeft01),
                onPressed: () => context.go(
                  Uri(
                    path: '/marketplace/transit',
                    queryParameters: trip == null || trip.id != widget.tripId
                        ? null
                        : {'from': trip.origin, 'to': trip.destination},
                  ).toString(),
                ),
              )
            : null,
        // The strip under the bar carries the route; the bar says what
        // this screen is for.
        title: Text(
          'Choose your seat',
          style: TextStyle(color: colors.textPrimary),
        ),
        actions: [
          if (!widget.sharedPreview &&
              trip != null &&
              canAskOperator(
                businessId: trip.businessProfileId,
                tripId: trip.id,
                operatorName: trip.operatorName,
              ))
            IconButton(
              key: const ValueKey('ride-ask-operator'),
              tooltip: 'Ask the operator',
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              onPressed: () => askOperator(
                context,
                businessId: trip.businessProfileId,
                tripId: trip.id,
                operatorName: trip.operatorName!,
                origin: trip.origin,
                destination: trip.destination,
                departureAt: trip.departureAt,
              ),
              icon: const Icon(HugeIconsStroke.message01),
            ),
          // Only a public preview can be shared. Keep an active checkout private.
          if (previewOnly && share != null)
            IconButton(
              tooltip: 'Share departure',
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              onPressed: () => showMarketplaceShareSheet(context, share),
              icon: const Icon(HugeIconsStroke.share01),
            ),
        ],
        backgroundColor: colors.surface,
        iconTheme: IconThemeData(color: colors.textPrimary),
      ),
      body: availabilityAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _errorState(colors, error),
        data: (availability) {
          // Availability can beat both the packaged geometry and trip metadata.
          // Only a resolved vehicle can choose between its body and a drawn
          // cabin.
          if ((catalogue.isLoading && !catalogue.hasValue) ||
              (tripState.isLoading && !tripState.hasValue)) {
            return const Center(
              key: ValueKey('seat-plan-loading'),
              child: CircularProgressIndicator(
                semanticsLabel: 'Preparing seat map',
              ),
            );
          }
          if (widget.sharedPreview && share == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tripState.hasError
                          ? 'Could not check this departure.'
                          : 'This departure is no longer available.',
                      textAlign: TextAlign.center,
                    ),
                    if (tripState.hasError)
                      TextButton(
                        onPressed: () =>
                            ref.invalidate(tripDetailProvider(widget.tripId)),
                        child: const Text('Try again'),
                      ),
                    FilledButton(
                      onPressed: () =>
                          context.pushReplacement('/marketplace/transit'),
                      child: const Text('Find another departure'),
                    ),
                  ],
                ),
              ),
            );
          }
          final layout = vehicleLayoutFromSeats(
            layoutId: trip?.vehicleId ?? widget.tripId,
            seats: availability.seats,
            vehicleType: trip?.vehicleType,
            vehicleMake: trip?.vehicleMake,
            vehicleModel: trip?.vehicleModel,
          );

          final seatBody = seat3dCatalogue.bodyFor(
            make: trip?.vehicleMake,
            model: trip?.vehicleModel,
            passengerSeats: layout.totalSeats,
          );
          final hasBody = seatBody != null;
          final viewport = MediaQuery.sizeOf(context);
          final screen = viewport.isEmpty
              ? MediaQueryData.fromView(View.of(context)).size
              : viewport;
          // Every point of a narrow phone's width goes to the seats.
          final narrow = screen.width < 360;
          final largeText = MediaQuery.textScalerOf(context).scale(16) > 21;
          final totalGhs = AzMoney.ghsExact(
            _totalFareGhs(availability, selected),
          );

          return Column(
            children: [
              _JourneyStrip(
                previewOnly: previewOnly,
                // The plan of a real body states its own prices.
                showFare: !hasBody && !largeText,
                trip: trip,
                availability: availability,
                colors: colors,
              ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    narrow ? 0 : 8,
                    8,
                    narrow ? 0 : 8,
                    previewOnly && selected.isEmpty
                        ? MediaQuery.paddingOf(context).bottom
                        : 0,
                  ),
                  child: RideSeatFlow(
                    body: seatBody,
                    layout: layout,
                    controller: _seatController,
                    tier: azTierOf(context, ref),
                    onSelectionChanged: _syncSelection,
                    onConfirmedChanged: (v) {
                      if (mounted && v != _flowConfirmed) {
                        setState(() => _flowConfirmed = v);
                      }
                    },
                    colors: RideSeatPickerColors(
                      accent: colors.accent,
                      onAccent: colors.accent.computeLuminance() > 0.5
                          ? Colors.black
                          : Colors.white,
                      surface: colors.surface,
                      card: colors.card,
                      divider: colors.divider,
                      textPrimary: colors.textPrimary,
                      textSecondary: colors.textSecondary,
                      textTertiary: colors.textTertiary,
                    ),
                    priceFor: (id) => _seatPriceLabel(availability, id),
                    totalLabel: totalGhs ?? (previewOnly ? '\u2014' : null),
                    // The strip above states the fare of a drawn cabin.
                    pricesInHeader: hasBody || largeText,
                  ),
                ),
              ),
              if (selected.isNotEmpty && (!hasBody || _flowConfirmed))
                if (previewOnly)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: screen.height * .4),
                    child: SingleChildScrollView(
                      child: SafeArea(
                        top: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SeatTotalRow(
                                selected: selected,
                                total: totalGhs ?? '\u2014',
                                ink: colors.textPrimary,
                                muted: colors.textSecondary,
                              ),
                              const SizedBox(height: 6),
                              if (widget.sharedPreview)
                                _SharedPreviewNote(
                                  colors: colors,
                                  onOpen: () => context.push(
                                    '/marketplace/transit/${widget.tripId}/seats',
                                  ),
                                )
                              else
                                _ReserveActions(
                                  colors: colors,
                                  seats: selected.length,
                                  priced: totalGhs != null,
                                  busy: booking.isLoading,
                                  onReserve: _reserve,
                                  onNames: () =>
                                      _editPassengerNames(selected, colors),
                                  operatorId: trip?.businessProfileId,
                                  operatorName: trip?.operatorName,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: screen.height * .44),
                    child: SingleChildScrollView(
                      child: _BookingDock(
                        selected: selected,
                        fare: _totalFare(availability, selected),
                        fareGhs: _totalFareGhs(availability, selected),
                        quote: quote,
                        colors: colors,
                        busy: booking.isLoading,
                        onNames: () => _editPassengerNames(selected, colors),
                        onPay: _pay,
                        onAddMoney: _addMoney,
                        onRetryQuote: () => ref.invalidate(
                          transitPaymentQuoteProvider(
                            transitQuoteKey(widget.tripId, selected),
                          ),
                        ),
                        holdExpiresAt: _activeHold?.expiresAt,
                        holdWindow: _activeHold?.window ?? transitHoldWindow,
                        holdClock: widget.holdClock,
                        onHoldExpired: holdGenerationAtBuild == null
                            ? null
                            : () => _onHoldExpired(holdGenerationAtBuild),
                      ),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }

  Widget _errorState(AzamanColors colors, Object error) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            HugeIconsStroke.seatSelector,
            size: 44,
            color: colors.textTertiary,
          ),
          const SizedBox(height: 12),
          Text(
            'We could not load the seat map.',
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            plainError(error),
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () =>
                ref.invalidate(seatAvailabilityProvider(widget.tripId)),
            child: const Text('Retry seat availability'),
          ),
        ],
      ),
    ),
  );
}

/// A seat plan opened from a shared link never reserves. It says so and leads
/// to the trip itself.
class _SharedPreviewNote extends StatelessWidget {
  const _SharedPreviewNote({required this.colors, required this.onOpen});

  final AzamanColors colors;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Seat preview only. This seat is not reserved.',
        key: const ValueKey('ride-seat-preview'),
        style: TextStyle(color: colors.textSecondary, fontSize: 13),
      ),
      const SizedBox(height: 10),
      SizedBox(
        width: double.infinity,
        height: 48,
        child: FilledButton(
          key: const ValueKey('ride-open-trip'),
          onPressed: onOpen,
          child: const Text('Open the trip to reserve'),
        ),
      ),
    ],
  );
}

/// The phone number the operator publishes. A trip carries only the
/// operator's profile id and name, so their public entry is found by name and
/// taken only when the id matches.
final _operatorPhoneProvider = FutureProvider.autoDispose
    .family<String?, (String, String)>((ref, operator) async {
      final (id, name) = operator;
      final found = await ref
          .watch(businessServiceProvider)
          .searchBusinesses(q: name);
      for (final business in found.businesses) {
        if (business.id == id) return business.phoneNumber?.trim();
      }
      return null;
    });

/// Reserve now, pay the operator.
class _ReserveActions extends ConsumerWidget {
  const _ReserveActions({
    required this.colors,
    required this.seats,
    required this.priced,
    required this.busy,
    required this.onReserve,
    required this.onNames,
    required this.operatorId,
    required this.operatorName,
  });

  final AzamanColors colors;
  final int seats;

  /// Whether every chosen seat has a cedi fare. Without one the passenger
  /// would reserve at an unknown price.
  final bool priced;
  final bool busy;
  final VoidCallback onReserve;
  final VoidCallback onNames;
  final String? operatorId;
  final String? operatorName;

  Future<void> _call(BuildContext context, String phone) async {
    var opened = false;
    try {
      opened = await launchUrl(
        Uri(scheme: 'tel', path: phone.replaceAll(RegExp(r'[^0-9+]'), '')),
      );
    } catch (_) {
      // No dialler on this device: the number is shown below.
    }
    if (opened || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Could not open the dialler. Call $phone')),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = operatorId ?? '';
    final name = operatorName?.trim() ?? '';
    final phone = id.isEmpty || name.isEmpty
        ? null
        : ref.watch(_operatorPhoneProvider((id, name))).valueOrNull;
    // Kept to one short note and one row, so the seats stay in reach on a
    // small phone.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          priced
              ? 'Not reserved yet. You pay the operator, not Azaman.'
              : 'No cedi fare yet. Ask the operator for the price.',
          key: const ValueKey('ride-seat-preview'),
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            if (priced)
              Expanded(
                child: FilledButton(
                  key: const ValueKey('ride-reserve'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: busy ? null : onReserve,
                  child: Text(
                    busy
                        ? 'Reserving…'
                        : seats == 1
                        ? 'Reserve seat'
                        : 'Reserve $seats seats',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            if (priced)
              IconButton(
                tooltip: 'Passenger names',
                constraints: const BoxConstraints.tightFor(
                  width: 48,
                  height: 48,
                ),
                onPressed: busy ? null : onNames,
                icon: Icon(HugeIconsStroke.user, color: colors.textPrimary),
              ),
            if (phone != null && phone.isNotEmpty)
              IconButton(
                key: const ValueKey('ride-call-operator'),
                tooltip: 'Call the operator',
                constraints: const BoxConstraints.tightFor(
                  width: 48,
                  height: 48,
                ),
                onPressed: () => _call(context, phone),
                icon: Icon(HugeIconsStroke.call, color: colors.textPrimary),
              ),
          ],
        ),
      ],
    );
  }
}

/// The trip in two lines: the route once, then who runs it, on what and when.
class _JourneyStrip extends StatelessWidget {
  final bool previewOnly;
  final bool showFare;
  final TransitTrip? trip;
  final SeatAvailability availability;
  final AzamanColors colors;

  const _JourneyStrip({
    required this.previewOnly,
    required this.showFare,
    required this.trip,
    required this.availability,
    required this.colors,
  });

  /// The cheapest seat still on sale. A preview never quotes USDC.
  String get _fare {
    if (availability.isCedi) {
      return AzMoney.ghsExact(
            availableSeatFareGhs(availability) ?? availability.fareGhs,
          ) ??
          '\u2014';
    }
    return previewOnly ? '\u2014' : transitFareLabel(availability.fareUsdc);
  }

  /// Whether every seat on sale costs the same.
  bool get _oneFare =>
      {
        for (final s in availability.seats)
          if (!s.isSpace && s.status == SeatStatus.available && !s.heldByYou)
            availability.isCedi
                ? s.fareGhs ??
                      availability.tierFaresGhs[s.tier.name.toUpperCase()] ??
                      availability.fareGhs
                : '${s.fare}',
      }.length <=
      1;

  @override
  Widget build(BuildContext context) {
    final trip = this.trip;
    final photo = Uri.tryParse(trip?.vehicleImageUrl ?? '');
    final hasPhoto =
        photo != null && photo.scheme == 'https' && photo.host.isNotEmpty;
    final String when;
    if (trip == null) {
      when =
          '${availability.availableCount} of ${availability.totalSeats} open';
    } else if (previewOnly) {
      // The trip page is opened from the next departure, so it must name the
      // same Ghana day and time, whatever time zone the phone is set to.
      when = rideGhanaTimeText(trip.departureAt);
    } else {
      final words = MaterialLocalizations.of(context);
      final at = trip.departureAt.toLocal();
      when =
          '${words.formatMediumDate(at)} · ${words.formatTimeOfDay(TimeOfDay.fromDateTime(at))}';
    }
    final runBy = trip?.operatorName?.trim() ?? '';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      color: colors.surface,
      child: Row(
        children: [
          // Only the operator's own photo. The seat plan below already draws
          // the vehicle, so there is never an empty picture box here.
          if (trip != null &&
              hasPhoto &&
              MediaQuery.textScalerOf(context).scale(16) <= 21) ...[
            RideVehicle(
              staticThumbnail: true,
              type: trip.vehicleType,
              make: trip.vehicleMake,
              model: trip.vehicleModel,
              photo: trip.vehicleImageUrl,
              name: trip.operatorName,
              shortName: trip.operatorLiveryName,
              accent: RideDeparture.parseOperatorAccent(trip.operatorAccentHex),
              ink: colors.textPrimary,
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trip == null
                      ? 'Select your seats'
                      : '${trip.origin} → ${trip.destination}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (runBy.isNotEmpty) runBy,
                    if (trip != null) trip.vehicleLabel,
                    when,
                  ].join(' · '),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
                ),
                if (trip?.isTesting == true) ...[
                  const SizedBox(height: 4),
                  TestingTag(ink: colors.textPrimary),
                ],
              ],
            ),
          ),
          if (showFare) ...[
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  _fare,
                  style: TextStyle(
                    color: colors.accent,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    fontFeatures: AzText.tabular,
                  ),
                ),
                if (_fare != '\u2014')
                  Text(
                    _oneFare
                        ? 'per seat'
                        : availability.isCedi
                        ? 'lowest fare'
                        : 'base fare',
                    style: TextStyle(color: colors.textSecondary, fontSize: 12),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// A fare as the trip states it: whole amounts without cents ("$18"),
/// anything else to the cent ("$0.60") — never rounded up to a whole unit.
String transitFareLabel(double v) => v == v.roundToDouble()
    ? '\$${v.toStringAsFixed(0)}'
    : '\$${v.toStringAsFixed(2)}';

/// A USDC amount exactly as it is charged: at least two decimals, up to six,
/// trailing zeros trimmed ("$0.60", "$0.603", "$7.035"). A booking fee of a
/// fraction of a cent is shown as charged, never rounded to "$0.00".
String usdcExactLabel(double v) {
  var s = v.toStringAsFixed(6);
  s = s.replaceFirst(RegExp(r'0+$'), '');
  if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  final dot = s.indexOf('.');
  if (dot < 0) {
    s = '$s.00';
  } else if (s.length - dot - 1 == 1) {
    s = '${s}0';
  }
  return '\$$s';
}

/// The booking dock: your seats, how long they are held, what paying from the
/// wallet charges (fare + Azaman fee, from the server's quote) and the one
/// commitment, "Pay".
///
/// It says what the backend does. Pay books AND pays in one transaction
/// (payWith: WALLET): the fare is debited from the wallet with the fee,
/// held for the operator and released to them when the trip completes. A
/// wallet that cannot cover it offers Add money instead of a failing Pay.
class _BookingDock extends StatelessWidget {
  final Set<String> selected;
  final double fare;

  /// The selection's cedi fare before the quote lands, on a cedi trip.
  final String? fareGhs;
  final AsyncValue<TransitPaymentQuote>? quote;
  final AzamanColors colors;
  final bool busy;
  final VoidCallback onNames;
  final void Function(TransitPaymentQuote quote) onPay;
  final VoidCallback onAddMoney;
  final VoidCallback onRetryQuote;
  final DateTime? holdExpiresAt;
  final Duration holdWindow;
  final VoidCallback? onHoldExpired;
  final DateTime Function()? holdClock;

  const _BookingDock({
    required this.selected,
    required this.fare,
    this.fareGhs,
    required this.quote,
    required this.colors,
    required this.busy,
    required this.onNames,
    required this.onPay,
    required this.onAddMoney,
    required this.onRetryQuote,
    this.holdExpiresAt,
    this.holdWindow = transitHoldWindow,
    this.onHoldExpired,
    this.holdClock,
  });

  @override
  Widget build(BuildContext context) {
    final count = selected.length;
    final seats = (selected.toList()..sort());
    final q = quote?.valueOrNull;
    final quoteFailed = quote?.hasError == true && q == null;
    final cedi = q?.isCedi ?? fareGhs != null;
    String ghs(String? v) => AzMoney.ghsExact(v) ?? '…';
    final short = q == null
        ? false
        : (q.isCedi ? q.shortfallPesewas > 0 : q.shortfallUsdc > 0);
    final fareText = q == null
        ? (cedi ? ghs(fareGhs) : usdcExactLabel(fare))
        : (q.isCedi ? ghs(q.fareGhs) : usdcExactLabel(q.fareUsdc));
    final feeText = q == null
        ? '…'
        : (q.isCedi ? ghs(q.feeGhs) : usdcExactLabel(q.feeUsdc));
    final totalText = q == null
        ? '…'
        : (q.isCedi ? ghs(q.totalGhs) : '${usdcExactLabel(q.totalUsdc)} USDC');
    final onAccent = colors.accent.computeLuminance() > 0.5
        ? Colors.black
        : Colors.white;
    TextStyle line(
      Color c, {
      FontWeight w = FontWeight.w500,
      double size = 13,
    }) => TextStyle(
      color: c,
      fontSize: size,
      fontWeight: w,
      fontFeatures: AzText.tabular,
    );

    // The commitment, by what the wallet can do.
    final String ctaLabel;
    final VoidCallback? ctaAction;
    final IconData? ctaIcon;
    if (busy) {
      ctaLabel = 'Paying…';
      ctaAction = null;
      ctaIcon = null;
    } else if (quoteFailed) {
      ctaLabel = 'Try again';
      ctaAction = onRetryQuote;
      ctaIcon = HugeIconsStroke.refresh;
    } else if (q == null) {
      ctaLabel = 'Working out the total…';
      ctaAction = null;
      ctaIcon = null;
    } else if (q.canPay) {
      ctaLabel =
          'Pay ${q.isCedi ? ghs(q.totalGhs) : usdcExactLabel(q.totalUsdc)}';
      ctaAction = () => onPay(q);
      ctaIcon = null;
    } else if (q.isCedi && !q.cediPayEnabled) {
      ctaLabel = 'Cedi payments are paused';
      ctaAction = null;
      ctaIcon = null;
    } else if (short) {
      ctaLabel = 'Add money';
      ctaAction = onAddMoney;
      ctaIcon = HugeIconsStroke.add01;
    } else {
      ctaLabel = 'This trip cannot be paid';
      ctaAction = null;
      ctaIcon = null;
    }

    final walletLine = q == null
        ? (quoteFailed
              ? 'We could not work out the total. Nothing was charged.'
              : 'Paid from your Azaman wallet.')
        : q.isCedi
        ? (short
              ? 'Your cedi wallet has ${ghs(q.availableGhs)}. Add ${ghs(pesewasToGhs(q.shortfallPesewas))} to pay.'
              : q.availableGhs == null
              ? 'From your cedi wallet. Held for the operator until the trip.'
              : 'From your cedi wallet · ${ghs(q.availableGhs)} available. Held for the operator until the trip.')
        : short
        ? 'Your wallet has ${usdcExactLabel(q.availableUsdc)}. Add ${usdcExactLabel(q.shortfallUsdc)} to pay.'
        : 'From your wallet · ${usdcExactLabel(q.availableUsdc)} available. Held for the operator until the trip.';

    return Container(
      key: const ValueKey('transit-booking-dock'),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: colors.divider, width: 0.6)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 24,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final id in seats)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: colors.accent,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              id,
                              style: line(
                                onAccent,
                                w: FontWeight.w700,
                                size: 12.5,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (holdExpiresAt != null) ...[
                    const SizedBox(width: 8),
                    // Only ever built from a hold the server confirmed
                    // (holdExpiresAt comes from TransitHoldSuccess), so the
                    // bus never arrives for seats that are not kept.
                    TransitBusPullsIn(
                      key: ValueKey(holdExpiresAt),
                      color: colors.textSecondary,
                    ),
                    const SizedBox(width: 6),
                    TransitHoldRing(
                      expiresAt: holdExpiresAt,
                      window: holdWindow,
                      accentColor: colors.accent,
                      warningColor: colors.warning,
                      dangerColor: colors.danger,
                      trackColor: colors.divider,
                      clock: holdClock,
                      onExpired: onHoldExpired,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Held for you',
                        style: line(colors.textTertiary, size: 11.5),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              // Fare and fee share a line when they fit and wrap when they
              // don't (large text, narrow phones).
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 16,
                  runSpacing: 4,
                  children: [
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text:
                                'Fare · $count seat${count == 1 ? '' : 's'}  ',
                            style: line(colors.textSecondary),
                          ),
                          TextSpan(
                            text: fareText,
                            style: line(colors.textPrimary, w: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                    Text.rich(
                      key: const ValueKey('transit-dock-fee'),
                      TextSpan(
                        children: [
                          TextSpan(
                            text: 'Azaman fee  ',
                            style: line(colors.textSecondary),
                          ),
                          TextSpan(
                            text: feeText,
                            style: line(colors.textPrimary, w: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Divider(
                  height: 1,
                  thickness: 0.6,
                  color: colors.divider,
                ),
              ),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Text(
                      'Total',
                      style: line(
                        colors.textPrimary,
                        w: FontWeight.w700,
                        size: 15,
                      ),
                    ),
                    Text(
                      totalText,
                      key: const ValueKey('transit-dock-total'),
                      style: line(
                        colors.textPrimary,
                        w: FontWeight.w800,
                        size: 18,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  walletLine,
                  key: const ValueKey('transit-dock-wallet'),
                  style: line(
                    short ? colors.warning : colors.textTertiary,
                    size: 11.5,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Tooltip(
                    message: 'Passenger names',
                    child: Material(
                      color: colors.surface,
                      shape: CircleBorder(
                        side: BorderSide(color: colors.divider),
                      ),
                      child: InkWell(
                        key: const ValueKey('transit-dock-names'),
                        customBorder: const CircleBorder(),
                        onTap: onNames,
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: Icon(
                            HugeIconsStroke.identityCard,
                            size: 21,
                            color: colors.textSecondary,
                            semanticLabel: 'Names',
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  // Owner decision 2026-10-31: the seat map, the fare and the
                  // selection stay browsable while money is locked, because
                  // they are catalogue. Paying is not, so only the commitment
                  // is gated. The guard replaces the button, so a locked tap
                  // cannot pay or hold a seat.
                  Expanded(
                    child: MoneyLockGate(
                      compact: true,
                      message: 'Unlock to pay',
                      child: SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: FilledButton(
                          key: const ValueKey('transit-dock-pay'),
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.accent,
                            foregroundColor: onAccent,
                            shape: const StadiumBorder(),
                          ),
                          onPressed: ctaAction,
                          child: busy
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: onAccent,
                                  ),
                                )
                              : Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (ctaIcon != null) ...[
                                      Icon(ctaIcon, size: 18),
                                      const SizedBox(width: 6),
                                    ],
                                    Flexible(
                                      child: Text(
                                        ctaLabel,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 15,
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
                ],
              ),
            ],
          ),
        ),
      ),
    ).animate().slideY(begin: 0.12, end: 0, duration: 220.ms);
  }
}

/// A small coach that pulls in from the right and settles, played once when
/// the server confirms a seat hold (rebuilt with a new key for each new
/// hold). Reduced motion shows it parked, with no travel.
class TransitBusPullsIn extends StatelessWidget {
  final Color color;

  const TransitBusPullsIn({super.key, required this.color});

  @override
  Widget build(BuildContext context) {
    final tokens = AzMotion.tokens(context);
    final icon = Icon(HugeIconsStroke.bus01, size: 18, color: color);
    final travel = AzMotion.duration(context, tokens.page);
    if (travel == Duration.zero) {
      return KeyedSubtree(key: const Key('transit-bus-parked'), child: icon);
    }
    return TweenAnimationBuilder<double>(
      key: const Key('transit-bus-pulls-in'),
      tween: Tween(begin: 0, end: 1),
      duration: travel,
      curve: tokens.overshoot,
      child: icon,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(28 * (1 - t), 0),
          child: child,
        ),
      ),
    );
  }
}
