// lib/widgets/marketplace/transit/trip_changed_note.dart
// What the operator changed about somebody's trip, said plainly on the list
// and on the ticket: cancelled, moved to another time, or another coach, and
// what it means for their money. Nothing when nothing changed.

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_ride/trip_data.dart' show dayAndClock;
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/widgets/marketplace/transit/ride_ticket_widgets.dart';

/// What happened and what it means, or null when nothing changed. [was] is the
/// departure this phone showed before.
({String title, String words})? tripChange(
  TransitBookingSummary trip,
  DateTime? was,
) {
  final paid = AzMoney.ghsExact(trip.amountGhs);
  if (trip.tripCancelled) {
    return (
      title: 'The operator cancelled this trip',
      words: switch (trip.payment) {
        'PAID_DIRECT' =>
          'They have to give you back ${paid ?? 'what you paid'}. Ask them '
              'about it.',
        'REFUNDED' => 'Your fare came back to you.',
        'UNPAID' => 'You had not paid, so no money has to come back.',
        _ => 'Ask the operator about your money.',
      },
    );
  }
  if (trip.status.toUpperCase() == 'CANCELLED') {
    return trip.isPaidToOperator
        ? (
            title: 'This ticket is cancelled',
            words:
                'You had paid the operator ${paid ?? 'directly'}. Ask them '
                'about it.',
          )
        : null;
  }
  if (!trip.canGiveUp) return null;
  const way =
      'If it does not suit you, you can give the seat up on the ticket.';
  if (was != null) {
    return (
      title: 'The operator moved this trip',
      words:
          'It was ${dayAndClock(was.toLocal())}. Now it is '
          '${dayAndClock(trip.departureAt?.toLocal())}. $way',
    );
  }
  if (trip.coachChanged) {
    return (
      title: 'The operator changed the coach',
      words:
          'Look at the vehicle on the ticket. If your seat is another one, '
          'your notifications say which. $way',
    );
  }
  return null;
}

class TripChangedNote extends StatelessWidget {
  const TripChangedNote({
    super.key,
    required this.trip,
    required this.was,
    required this.colors,
  });

  final TransitBookingSummary trip;
  final DateTime? was;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    final change = tripChange(trip, was);
    if (change == null) return const SizedBox.shrink();
    return MergeSemantics(
      child: Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(12),
        decoration: ShapeDecoration(
          color: colors.textPrimary.withValues(alpha: 0.06),
          shape: rideSquircle(14),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              trip.status.toUpperCase() == 'CANCELLED' || trip.tripCancelled
                  ? HugeIconsStroke.cancelCircle
                  : HugeIconsStroke.alert02,
              size: 20,
              color: colors.textPrimary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    change.title,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    change.words,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
