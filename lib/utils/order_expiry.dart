// Order and booking expiry, as the server reports it.
//
// The server sends `expiresAt` (ISO time or null) on an unpaid order or
// booking, and `cancelReason` ('UNPAID_TIMEOUT' or 'NOT_ACCEPTED_TIMEOUT' or
// null) next to status CANCELLED. Both may be missing (an older server, or a
// row from before the rule): then the app shows no countdown and no reason,
// and never invents a deadline.

/// Notification type names the server sends in `actionPayload.type`.
const String kNotifOrderExpired = 'ORDER_EXPIRED';
const String kNotifBookingReleased = 'BOOKING_RELEASED';

/// How far the demo clock has been moved forward. Always zero outside demo.
Duration orderExpiryClockSkew = Duration.zero;

/// "Now" for expiry maths. Tests and the demo fast-forward move it.
DateTime Function() orderExpiryNow = () =>
    DateTime.now().add(orderExpiryClockSkew);

/// The deadline in [json] (`expiresAt`), or null when absent or unreadable.
DateTime? readExpiresAt(Map<dynamic, dynamic>? json) {
  final raw = json?['expiresAt'];
  if (raw == null) return null;
  return DateTime.tryParse('$raw')?.toLocal();
}

/// The cancel reason in [json], upper-cased, or null.
String? readCancelReason(Map<dynamic, dynamic>? json) {
  final raw = json?['cancelReason']?.toString().trim().toUpperCase();
  return (raw == null || raw.isEmpty) ? null : raw;
}

/// "12:00" for 12 minutes, "1:05:00" from an hour up. Never negative.
String formatRemaining(Duration d) {
  final s = d.isNegative ? 0 : d.inSeconds;
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = s % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(sec)}' : '${two(m)}:${two(sec)}';
}

/// Plain words for a cancelled order or booking. Null when the server gave
/// no reason (the card then says only "Cancelled").
String? cancelReasonText(String? reason, {bool booking = false}) {
  switch (reason) {
    case 'UNPAID_TIMEOUT':
      return booking
          ? 'We released this booking because it was not paid in time.'
          : 'Cancelled because it was not paid in time.';
    case 'NOT_ACCEPTED_TIMEOUT':
      return booking
          ? 'We released this booking because the business did not confirm it in time. You have not been charged.'
          : 'Cancelled because the business did not accept it in time. You have not been charged.';
  }
  return null;
}
