import 'package:flutter/material.dart';

import 'package:azaman/utils/order_expiry.dart';

/// "Held until 5:38 AM", with the date when that is not today:
/// "Held until Fri, Dec 25, 5:38 AM". The moment is the server's.
String heldUntilText(BuildContext context, DateTime until) {
  final words = MaterialLocalizations.of(context);
  final at = until.toLocal();
  final time = TimeOfDay.fromDateTime(at).format(context);
  return DateUtils.isSameDay(at, orderExpiryNow())
      ? 'Held until $time'
      : 'Held until ${words.formatMediumDate(at)}, $time';
}
