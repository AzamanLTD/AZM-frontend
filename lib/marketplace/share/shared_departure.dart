import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/router/pending_deep_link.dart';
import 'package:azaman/screens/marketplace/transit_seat_selection_screen.dart';
import 'package:azaman/services/marketplace_booking_service.dart';

/// Each incoming link gets fresh trip data and its own seat selection.
/// Nothing chosen in this route can change a seat plan beneath it.
class SharedDeparture extends StatelessWidget {
  const SharedDeparture({super.key, required this.tripId});
  final String tripId;
  @override
  Widget build(BuildContext context) {
    if (!validDepartureId(tripId)) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Invalid departure link.')),
      );
    }
    return ProviderScope(
      key: ValueKey(tripId),
      overrides: [
        selectedSeatsProvider.overrideWith((ref) => <String>{}),
        tripDetailProvider(tripId).overrideWith(
          (ref) => ref.watch(marketplaceBookingServiceProvider).getTrip(tripId),
        ),
        seatAvailabilityProvider(tripId).overrideWith(
          (ref) =>
              ref.watch(marketplaceBookingServiceProvider).getTripSeats(tripId),
        ),
      ],
      child: TransitSeatSelectionScreen(tripId: tripId, sharedPreview: true),
    );
  }
}
