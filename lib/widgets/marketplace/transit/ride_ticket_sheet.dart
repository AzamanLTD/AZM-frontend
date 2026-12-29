// =============================================================================
// RIDE TICKET SHEET
//
// Opens from a trip in Your trips. The upper tone is the vehicle: the real
// make and model picture when the catalogue has one (a Toyota Voxy shows a
// Voxy), otherwise a neutral placeholder, never a near miss. Below it, in the
// lower tone: the route, where the coach is (RideTripStatusStrip), the fare in
// cedis (RideFareBreakdown) and the way to the boarding QR.
//
// Everything shown is what the server sent for this booking; a missing value
// reads "—".
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/providers/ride_memory.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/pay_outside/outside_payment_api.dart';
import 'package:azaman/pay_outside/pay_shop_button.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/held_until.dart';
import 'package:azaman/visual/az_vehicle_image.dart';
import 'package:azaman/widgets/marketplace/transit/ask_operator.dart';
import 'package:azaman/widgets/marketplace/transit/ride_ticket_widgets.dart';
import 'package:azaman/widgets/marketplace/transit/trip_changed_note.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';

/// Opens the ticket for [trip]. [onBoardingQr] runs after the sheet closes.
Future<void> showRideTicketSheet(
  BuildContext context, {
  required TransitBookingSummary trip,
  required AzamanColors colors,
  VoidCallback? onBoardingQr,
  VoidCallback? onPaid,
  ValueChanged<TransitBookingSummary>? onGiveUp,
  DateTime? was,
}) {
  final member = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(authProvider).user?.id;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: colors.background,
    shape: rideSquircle(26),
    clipBehavior: Clip.antiAlias,
    builder: (sheetContext) => _JourneyUpdates(
      original: trip,
      member: member,
      builder: (current, previous, refresh) => RideTicketSheet(
        trip: current,
        refreshJourney: refresh,
        colors: colors,
        was: previous ?? was,
        onPaid: onPaid,
        onGiveUp: onGiveUp == null
            ? null
            : () {
                Navigator.of(sheetContext).pop();
                onGiveUp(current);
              },
        onBoardingQr: onBoardingQr == null
            ? null
            : () {
                Navigator.of(sheetContext).pop();
                onBoardingQr();
              },
      ),
    ),
  );
}

/// Only the visible, open ticket needs recurring crew updates. The trips list,
/// changes note and boarding code screen share the same passenger read.
class _JourneyUpdates extends ConsumerStatefulWidget {
  const _JourneyUpdates({
    required this.original,
    required this.member,
    required this.builder,
  });

  final TransitBookingSummary original;
  final String? member;
  final Widget Function(TransitBookingSummary, DateTime?, Widget) builder;

  @override
  ConsumerState<_JourneyUpdates> createState() => _JourneyUpdatesState();
}

class _JourneyUpdatesState extends ConsumerState<_JourneyUpdates>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refresh();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  bool get _current =>
      mounted && !_changed && widget.member == ref.read(authProvider).user?.id;

  void _refresh() {
    if (!_current ||
        ModalRoute.of(context)?.isCurrent != true ||
        ref.read(myTransitBookingsProvider).isLoading) {
      return;
    }
    ref.invalidate(myTransitBookingsProvider);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authProvider.select((account) => account.user?.id), (_, next) {
      if (next != widget.member) setState(() => _changed = true);
    });
    if (!_current) {
      _timer?.cancel();
      return const SafeArea(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('Open Your trips again for this account.'),
        ),
      );
    }
    final state = ref.watch(myTransitBookingsProvider);
    final target = widget.original;
    final matches = state.valueOrNull
        ?.where((row) => row.id == target.id)
        .toList();
    final item = matches != null && matches.length == 1 ? matches.single : null;
    final verified =
        !state.hasError &&
            item != null &&
            item.bookingRef == target.bookingRef &&
            item.businessProfileId == target.businessProfileId &&
            item.tripId == target.tripId
        ? item
        : null;
    if (verified == null ||
        !verified.isLive ||
        verified.tripCancelled ||
        verified.journey?.step == 3) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer.periodic(const Duration(minutes: 1), (_) {
        final lifecycle = WidgetsBinding.instance.lifecycleState;
        if (lifecycle == AppLifecycleState.resumed) {
          _refresh();
        }
      });
    }
    final refresh = TextButton.icon(
      key: const ValueKey('ride-journey-refresh'),
      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
      onPressed: state.isLoading ? null : _refresh,
      icon: const Icon(HugeIconsStroke.refresh, size: 18),
      label: Text(state.isLoading ? 'Checking journey…' : 'Refresh journey'),
    );
    if (verified == null) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!state.isLoading)
                const Text(
                  'We could not verify this ticket. Refresh or reopen it from Your trips.',
                ),
              refresh,
            ],
          ),
        ),
      );
    }
    final previous = ref.watch(movedTripsProvider).valueOrNull?[verified.id];
    return widget.builder(verified, previous, refresh);
  }
}

class RideTicketSheet extends StatelessWidget {
  const RideTicketSheet({
    super.key,
    required this.trip,
    required this.colors,
    this.refreshJourney,
    this.onBoardingQr,
    this.onPaid,
    this.onGiveUp,
    this.was,
  });

  final TransitBookingSummary trip;
  final AzamanColors colors;
  final Widget? refreshJourney;
  final VoidCallback? onBoardingQr;

  /// The passenger came back from paying the operator.
  final VoidCallback? onPaid;

  /// Opens the page to give the seats up. Null hides it.
  final VoidCallback? onGiveUp;

  /// When it left before the operator moved it.
  final DateTime? was;

  String get _vehicleName {
    final parts = [
      trip.vehicleMake,
      trip.vehicleModel,
    ].whereType<String>().toList();
    return parts.isEmpty ? 'Vehicle —' : parts.join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final loc = MaterialLocalizations.of(context);
    final when = trip.departureAt == null
        ? '—'
        : '${loc.formatMediumDate(trip.departureAt!.toLocal())} · '
              '${loc.formatTimeOfDay(TimeOfDay.fromDateTime(trip.departureAt!.toLocal()))}';
    final details = [
      'Plate ${trip.licensePlate ?? '—'}',
      'Driver ${trip.driverName ?? '—'}',
    ].join(' · ');

    return SingleChildScrollView(
      key: const ValueKey('ride-ticket-sheet'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Upper tone: the vehicle.
          Container(
            color: colors.accentSurface,
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
            child: Column(
              children: [
                Container(
                  width: 36,
                  height: 4,
                  decoration: ShapeDecoration(
                    color: colors.textTertiary.withValues(alpha: 0.5),
                    shape: const StadiumBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 150,
                  child: AzVehicleImage.real(
                    make: trip.vehicleMake,
                    model: trip.vehicleModel,
                    height: 150,
                    placeholderColor: colors.textTertiary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _vehicleName,
                  key: const ValueKey('ride-ticket-vehicle'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  details,
                  key: const ValueKey('ride-ticket-vehicle-details'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
                ),
              ],
            ),
          ),
          // Lower tone: the trip.
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${trip.origin} → ${trip.destination}',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  [when, trip.operatorName ?? '—'].join(' · '),
                  style: TextStyle(color: colors.textSecondary, fontSize: 13),
                ),
                if (trip.isTesting) ...[
                  const SizedBox(height: 6),
                  TestingTag(ink: colors.textPrimary),
                ],
                const SizedBox(height: 4),
                Text(
                  trip.bookingRef,
                  style: TextStyle(
                    color: colors.textTertiary,
                    fontSize: 12,
                    fontFeatures: AzText.tabular,
                  ),
                ),
                TripChangedNote(
                  key: const ValueKey('ride-ticket-changed'),
                  trip: trip,
                  was: was,
                  colors: colors,
                ),
                const SizedBox(height: 14),
                RideTripStatusStrip(
                  journey: trip.journey,
                  colors: colors,
                  keyPrefix: 'ride-ticket-status',
                ),
                if (refreshJourney != null) refreshJourney!,
                const SizedBox(height: 12),
                RideFareBreakdown(trip: trip, colors: colors),
                if (trip.canPayOperator) ...[
                  const SizedBox(height: 12),
                  PayShopButton(
                    key: const ValueKey('ride-ticket-pay'),
                    kind: BillKind.seat,
                    id: trip.id,
                    label: 'Pay the operator',
                    colors: colors,
                    // What the ticket shows is from before the payment.
                    onBack: () {
                      if (context.mounted) Navigator.of(context).maybePop();
                      onPaid?.call();
                    },
                  ),
                ],
                if (trip.status.toUpperCase() == 'PENDING' &&
                    trip.expiresAt != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    '${heldUntilText(context, trip.expiresAt!)}. If the '
                    'operator has not confirmed by then, the seats go back '
                    'on sale.',
                    key: const ValueKey('ride-ticket-held'),
                    style: TextStyle(color: colors.textSecondary, fontSize: 13),
                  ),
                ],
                if (trip.canShowBoardingQr && onBoardingQr != null) ...[
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 52,
                    child: FilledButton.icon(
                      key: const ValueKey('ride-ticket-qr'),
                      style: FilledButton.styleFrom(
                        shape: const StadiumBorder(),
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: onBoardingQr,
                      icon: const Icon(HugeIconsStroke.qrCode, size: 20),
                      label: const Text('Show boarding QR'),
                    ),
                  ),
                ],
                if (canAskOperator(
                  businessId: trip.businessProfileId,
                  tripId: trip.tripId,
                  operatorName: trip.operatorName,
                )) ...[
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    key: const ValueKey('ride-ticket-ask'),
                    style: OutlinedButton.styleFrom(
                      shape: const StadiumBorder(),
                      minimumSize: const Size(48, 48),
                      foregroundColor: colors.textPrimary,
                    ),
                    onPressed: () => askOperator(
                      context,
                      businessId: trip.businessProfileId!,
                      tripId: trip.tripId!,
                      operatorName: trip.operatorName!,
                      origin: trip.origin,
                      destination: trip.destination,
                      departureAt: trip.departureAt,
                    ),
                    icon: const Icon(HugeIconsStroke.message01, size: 20),
                    label: const Text('Ask the operator'),
                  ),
                ],
                if (trip.canGiveUp && onGiveUp != null) ...[
                  const SizedBox(height: 4),
                  TextButton(
                    key: const ValueKey('ride-ticket-give-up'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      foregroundColor: colors.danger,
                    ),
                    onPressed: onGiveUp,
                    child: const Text('Give up the seat'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
