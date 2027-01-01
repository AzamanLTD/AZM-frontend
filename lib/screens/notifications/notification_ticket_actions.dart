/// What happens when a ticket's button is pressed.
///
/// Each action asks the server and completes with the sentence to show only
/// when the server said yes. When it did not, it throws, and the ticket stays
/// where it is with the reason in plain words.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/providers/notification_swipe_provider.dart';
import 'package:azaman/screens/notifications/notification_feed.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/marketplace_booking_service.dart';
import 'package:azaman/utils/plain_error.dart';

typedef TicketAnswer =
    Future<String> Function(NeedsYouItem item, NeedsYouVerb verb);

/// A refusal whose words are already meant for people.
class TicketRefusal implements Exception {
  const TicketRefusal(this.message);
  final String message;

  @override
  String toString() => message;
}

/// What the ticket says when an answer did not go through.
String ticketFailure(Object error) => error is TicketRefusal
    ? error.message
    : error is MarketplaceBookingException
    ? plainError(error.message)
    : plainError(error, fallback: 'That did not go through. Try again.');

/// Declining a payment request keeps one operation per request for as long as
/// the app runs, so pressing again after a lost connection repeats the same
/// operation and can never do it twice.
final _declineOperationsProvider = Provider<Map<String, FinancialOperationRef>>(
  (ref) {
    ref.watch(authProvider.select((a) => a.user?.id));
    return {};
  },
);

final ticketAnswerProvider = Provider<TicketAnswer>((ref) {
  Future<String> declineRequest(String id) async {
    final operations = ref.read(_declineOperationsProvider);
    final operation = operations.putIfAbsent(id, FinancialOperationRef.new);
    try {
      final response = await ref
          .read(apiClientProvider)
          .postFinancial(
            '/payment-requests/$id/decline',
            {},
            operationType: 'payment.request.decline',
            ref: operation,
          );
      final root = jsonDecode(response.body);
      final data = root is Map ? root['data'] ?? root : null;
      final request = data is Map ? data['request'] : null;
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          root is! Map ||
          root['success'] == false ||
          request is! Map ||
          request['id'] != id ||
          request['status'] != 'DECLINED') {
        throw const FormatException('Unconfirmed decline');
      }
    } on ApiException catch (e) {
      final unknown =
          e.statusCode == 0 ||
          e.statusCode >= 500 ||
          e.statusCode == 401 ||
          e.statusCode == 429;
      if (!unknown) {
        // A real refusal. It may have been cancelled or have run out, so the
        // list is read again.
        operations.remove(id);
        ref.invalidate(moneyAsksProvider);
        rethrow;
      }
      throw const TicketRefusal(
        'We could not confirm that. Pressing it again is safe.',
      );
    } catch (_) {
      throw const TicketRefusal(
        'We could not confirm that. Pressing it again is safe.',
      );
    }
    operations.remove(id);
    ref.invalidate(moneyAsksProvider);
    return 'Request declined';
  }

  return (item, verb) async {
    final bookings = ref.read(marketplaceBookingServiceProvider);
    switch (verb) {
      case NeedsYouVerb.open:
        throw StateError('A ticket that opens a page asks the server nothing');
      case NeedsYouVerb.acceptFriend:
      case NeedsYouVerb.declineFriend:
        final accept = verb == NeedsYouVerb.acceptFriend;
        final friends = ref.read(friendProvider);
        try {
          await friends.answerRequest(item.id, accept: accept);
        } on ApiException {
          // It may have been taken back: read the list again.
          friends.fetchPendingRequests();
          rethrow;
        }
        if (!accept) return 'Request declined';
        return item.name == null
            ? 'You are now connected'
            : 'You and ${item.name} are now connected';
      case NeedsYouVerb.declineRequest:
        return declineRequest(item.id);
      case NeedsYouVerb.declineTransfer:
        await ref.read(declineTransferProvider)(item.id);
        ref.invalidate(moneyAsksProvider);
        return 'Request declined';
      case NeedsYouVerb.confirmBoarding:
        await bookings.confirmIdCheckBoarding(item.id);
        ref.invalidate(myTransitBookingsProvider);
        return 'Thanks for confirming that you boarded.';
      case NeedsYouVerb.reportBoarding:
        final already = await bookings.reportIdCheckBoarding(item.id);
        ref.invalidate(myTransitBookingsProvider);
        return already
            ? 'Already reported. We are looking into it.'
            : 'Reported. We will review the boarding record.';
      case NeedsYouVerb.confirmCheckIn:
        await bookings.confirmStayIdCheckIn(item.id);
        ref.invalidate(myReservationsProvider);
        return 'Thanks for confirming that you checked in.';
      case NeedsYouVerb.acceptDates:
      case NeedsYouVerb.declineDates:
        final yes = verb == NeedsYouVerb.acceptDates;
        try {
          await bookings.answerOtherDates(item.id, accept: yes);
        } on ApiException {
          // The offer may be over or changed: read it again.
          ref.invalidate(myReservationsProvider);
          rethrow;
        }
        ref.invalidate(myReservationsProvider);
        return yes
            ? 'Booked. The new dates are in your bookings.'
            : 'Declined. Your own booking stays as it was.';
      case NeedsYouVerb.reportCheckIn:
        final already = await bookings.reportStayIdCheckIn(item.id);
        ref.invalidate(myReservationsProvider);
        return already
            ? 'Already reported. The payment stays held for review.'
            : 'Reported. The payment stays held while Azaman reviews it.';
    }
  };
});
