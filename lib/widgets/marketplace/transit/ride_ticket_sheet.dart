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

import 'package:flutter/material.dart';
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
  VoidCallback? onGiveUp,
  DateTime? was,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: colors.background,
    shape: rideSquircle(26),
    clipBehavior: Clip.antiAlias,
    builder: (sheetContext) => RideTicketSheet(
      trip: trip,
      colors: colors,
      was: was,
      onPaid: onPaid,
      onGiveUp: onGiveUp == null
          ? null
          : () {
              Navigator.of(sheetContext).pop();
              onGiveUp();
            },
      onBoardingQr: onBoardingQr == null
          ? null
          : () {
              Navigator.of(sheetContext).pop();
              onBoardingQr();
            },
    ),
  );
}

class RideTicketSheet extends StatelessWidget {
  const RideTicketSheet({
    super.key,
    required this.trip,
    required this.colors,
    this.onBoardingQr,
    this.onPaid,
    this.onGiveUp,
    this.was,
  });

  final TransitBookingSummary trip;
  final AzamanColors colors;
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
