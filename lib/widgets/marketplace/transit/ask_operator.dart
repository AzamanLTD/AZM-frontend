import 'package:flutter/material.dart';

import 'package:azaman/marketplace/shop/product_question_screen.dart';

/// Whether there is enough to ask: the operator, their name and the trip.
bool canAskOperator({
  required String? businessId,
  required String? tripId,
  required String? operatorName,
}) => [
  businessId,
  tripId,
  operatorName,
].every((value) => value != null && value.trim().isNotEmpty);

/// Opens the conversation with a coach operator, about one trip.
Future<void> askOperator(
  BuildContext context, {
  required String businessId,
  required String tripId,
  required String operatorName,
  required String origin,
  required String destination,
  required DateTime? departureAt,
}) {
  final words = MaterialLocalizations.of(context);
  final at = departureAt?.toLocal();
  final when = at == null
      ? ''
      : ', ${words.formatMediumDate(at)}, '
            '${words.formatTimeOfDay(TimeOfDay.fromDateTime(at))}';
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ProductQuestionScreen.trip(
        businessId: businessId,
        name: operatorName,
        tripId: tripId,
        tripLabel: '$origin → $destination$when',
      ),
    ),
  );
}
