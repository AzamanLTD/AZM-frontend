// =============================================================================
// SERVER SEAT HOLD
//
// The seat hold the passenger sees is the server's: POST
// /marketplace/transit/trips/:id/holds keeps the seats for this passenger
// until the hold expires, and nobody else can hold or book them meanwhile,
// in the app or at the station counter. A refused hold names the seats that
// went to someone else, so the screen can let go of exactly those.
//
// Transport trouble (no signal, a timeout) is not a refusal: the screen keeps
// the selection and the booking itself stays the authority (it refuses a
// seat someone else holds, and charges nothing).
// =============================================================================

import 'package:azaman/marketplace/experiences/transit/transit_experience.dart';
import 'package:azaman/services/ride_service.dart';

class ServerTransitHoldGateway
    implements TransitHoldGateway, TransitHoldReleaser {
  final RideService service;
  const ServerTransitHoldGateway(this.service);

  @override
  Future<TransitHoldResult> hold(TransitSeatSelection selection) async {
    try {
      final hold = await service.hold(
        tripId: selection.trip.id,
        seatIds: selection.seatIds,
      );
      return TransitHoldSuccess(
        holdId: hold.id,
        expiresAt: hold.expiresAt,
        window: hold.window,
      );
    } on RideHoldRefused catch (e) {
      return TransitHoldFailure(
        message: e.seatGone
            ? (e.seats.isEmpty
                  ? 'Someone else just took one of these seats. Pick again.'
                  : 'Seat ${e.seats.join(', ')} just went to another passenger. Pick again.')
            : e.message,
        retryable: !e.seatGone,
        seatGone: e.seatGone,
        seats: e.seats,
      );
    }
  }

  @override
  Future<void> release(String holdId) => service.release(holdId);
}
