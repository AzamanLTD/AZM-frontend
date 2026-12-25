// =============================================================================
// RIDE TICKET PIECES
//
// What a passenger sees about a booked trip, in three parts that share one
// source of truth (the server's booking and its trip journey):
//
//   RideVehicleAvatar     a squircle with the picture of the TYPE of transport
//                         (lists). The opened ticket shows the real make and
//                         model through AzVehicleImage.real instead.
//   RideTripStatusStrip   where the coach is: scheduled, boarding, late and
//                         why, on the road, arrived. Words come from the
//                         crew's taps (RideJourney); nothing is estimated here.
//                         An unknown status reads "Trip status —".
//   RideFareBreakdown     the fare and the Azaman fee in cedis, exactly as the
//                         server stored them, and where the money is now. A
//                         figure the server has not sent shows "—", never 0.
//                         A fare paid to the operator directly has no Azaman
//                         fee: it shows what is owed, or what they recorded.
//
// The only motion is the step track easing between steps, on Full. Lite and
// Still (and reduced motion) jump straight to the new step.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/store_price.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/visual/az_vehicle_image.dart';

/// A squircle clip of radius [radius * 2] (the app's avatar shape).
ShapeBorder rideSquircle(double radius) =>
    ContinuousRectangleBorder(borderRadius: BorderRadius.circular(radius * 2));

/// The squircle with the type-of-transport picture, for lists.
class RideVehicleAvatar extends StatelessWidget {
  const RideVehicleAvatar({
    super.key,
    required this.trip,
    required this.colors,
    this.size = 52,
  });

  final TransitBookingSummary trip;
  final AzamanColors colors;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: ShapeDecoration(
        color: colors.accentSurface,
        shape: rideSquircle(size * 0.3),
      ),
      padding: EdgeInsets.all(size * 0.1),
      child: AzVehicleImage.generic(
        type: trip.vehicleType,
        make: trip.vehicleMake,
        model: trip.vehicleModel,
        placeholderColor: colors.textTertiary,
      ),
    );
  }
}

/// Where the coach is, for one booking.
///
/// Shown for a trip that is still ahead or under way; the caller decides
/// (see [TransitBookingSummary.isLive]). A booking whose trip the server did
/// not describe shows "Trip status —".
class RideTripStatusStrip extends ConsumerWidget {
  const RideTripStatusStrip({
    super.key,
    required this.journey,
    required this.colors,
    this.keyPrefix = 'ride-status',
    this.showTrack = true,
  });

  final RideJourney? journey;
  final AzamanColors colors;
  final String keyPrefix;
  final bool showTrack;

  static const _steps = ['Scheduled', 'Boarding', 'On the road', 'Arrived'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final j = journey;
    final step = j?.step;
    final late = j?.isLate ?? false;
    final tone = j == null || j.isCancelled
        ? colors.textTertiary
        : late
        ? colors.warning
        : step == 3
        ? colors.success
        : colors.accent;
    final icon = j == null
        ? HugeIconsStroke.helpCircle
        : j.isCancelled
        ? HugeIconsStroke.cancelCircle
        : late
        ? HugeIconsStroke.alert02
        : switch (step) {
            3 => HugeIconsStroke.checkmarkCircle02,
            2 => HugeIconsStroke.bus01,
            1 => HugeIconsStroke.userGroup,
            _ => HugeIconsStroke.clock01,
          };
    final animate = azTierOf(context, ref) == AzTier.full;
    final text = j?.statusText ?? 'Trip status —';
    final stepLabel = step == null ? null : _steps[step];

    return Semantics(
      container: true,
      label: stepLabel == null ? text : '$text. Step ${step! + 1} of 4.',
      child: Container(
        key: ValueKey('$keyPrefix-strip'),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: ShapeDecoration(
          color: tone.withValues(alpha: 0.10),
          shape: rideSquircle(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: ShapeDecoration(
                    color: tone.withValues(alpha: 0.16),
                    shape: rideSquircle(10),
                  ),
                  child: Icon(icon, size: 18, color: tone),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          text,
                          key: ValueKey('$keyPrefix-line'),
                          style: TextStyle(
                            color: late ? colors.warning : colors.textPrimary,
                            fontSize: 13,
                            height: 1.3,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (stepLabel != null && !(j?.isCancelled ?? false))
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              'Step ${step! + 1} of 4 · $stepLabel',
                              style: TextStyle(
                                color: colors.textTertiary,
                                fontSize: 11.5,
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
            if (showTrack && step != null) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  for (var i = 0; i < 4; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    Expanded(
                      child: AnimatedContainer(
                        key: ValueKey('$keyPrefix-step-$i'),
                        duration: animate
                            ? const Duration(milliseconds: 320)
                            : Duration.zero,
                        curve: Curves.easeOutCubic,
                        height: 4,
                        decoration: ShapeDecoration(
                          color: i <= step
                              ? tone
                              : colors.divider.withValues(alpha: 0.7),
                          shape: const StadiumBorder(),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The fare of a booking in cedis. Never converted on the phone: the figures
/// are the server's own, and a total is shown only when both parts are known.
class RideFareBreakdown extends StatelessWidget {
  const RideFareBreakdown({
    super.key,
    required this.trip,
    required this.colors,
  });

  final TransitBookingSummary trip;
  final AzamanColors colors;

  /// Where the money is now, in words; null when the server did not say.
  static String? paymentLine(String? payment) => switch (payment) {
    'HELD' => 'Held safely until you board and the trip ends',
    'PAID_OUT' => 'Paid to the operator',
    'REFUNDED' => 'Refunded to you',
    'REPORTED' => 'Held while we look into your report',
    'UNPAID' => 'Not paid yet',
    'PAID_DIRECT' => 'The operator recorded your payment to them',
    _ => null,
  };

  /// The fare plus the fee as exact cedis, or null unless both are known.
  static String? totalOf(String? fare, String? fee) {
    final a = cediPesewas(fare);
    final b = cediPesewas(fee);
    if (a == null || b == null) return null;
    return pesewasToGhsString(a + b);
  }

  @override
  Widget build(BuildContext context) {
    final cedi = trip.isCedi;
    final fare = cedi ? AzMoney.ghsExact(trip.amountGhs) : null;
    final fee = cedi ? AzMoney.ghsExact(trip.feeGhs) : null;
    final totalRaw = cedi ? totalOf(trip.amountGhs, trip.feeGhs) : null;
    final total = totalRaw == null ? null : AzMoney.ghsExact(totalRaw);
    // Azaman takes no fee and holds nothing when the operator is paid directly.
    final direct = cedi && (trip.isPaidToOperator || trip.owesOperator);
    final where = direct && trip.owesOperator
        ? 'Not paid yet. Pay the operator from your own MoMo or bank.'
        : paymentLine(trip.payment);

    Widget row(String label, String? value, {bool bold = false, Key? k}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: Text(
                  label,
                  style: TextStyle(
                    color: bold ? colors.textPrimary : colors.textSecondary,
                    fontSize: 13.5,
                    fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                flex: 4,
                child: Text(
                  value ?? '—',
                  key: k,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    color: value == null
                        ? colors.textTertiary
                        : colors.textPrimary,
                    fontSize: bold ? 15 : 13.5,
                    fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                    fontFeatures: AzText.tabular,
                  ),
                ),
              ),
            ],
          ),
        );

    return Container(
      key: const ValueKey('ride-fare-breakdown'),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: ShapeDecoration(
        color: colors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: colors.divider, width: 0.6),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Fare',
            style: TextStyle(
              color: colors.textTertiary,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 4),
          row('Seat fare', fare, k: const ValueKey('ride-fare-seat')),
          if (!direct)
            row('Azaman fee', fee, k: const ValueKey('ride-fare-fee')),
          Divider(height: 14, thickness: 0.6, color: colors.divider),
          if (direct)
            row(
              trip.isPaidToOperator
                  ? 'Paid to the operator'
                  : 'Still to pay the operator',
              fare,
              bold: true,
              k: const ValueKey('ride-fare-direct'),
            )
          else
            row(
              'Total',
              total,
              bold: true,
              k: const ValueKey('ride-fare-total'),
            ),
          if (!cedi)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'This booking was made before fares were set in cedis, so its '
                'cedi fare is not shown.',
                key: const ValueKey('ride-fare-legacy'),
                style: TextStyle(color: colors.textTertiary, fontSize: 12),
              ),
            )
          else if (fee == null && !direct)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'The fee and total appear once the fare is paid.',
                key: const ValueKey('ride-fare-pending'),
                style: TextStyle(color: colors.textTertiary, fontSize: 12),
              ),
            ),
          if (where != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                where,
                key: const ValueKey('ride-fare-where'),
                style: TextStyle(
                  color: trip.payment == 'REPORTED'
                      ? colors.warning
                      : colors.textSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
