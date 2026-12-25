// lib/utils/offer_words.dart
// =============================================================================
// An offer in words, the same for the shop that makes it and the customer who
// has it: "20% off", "GH₵ 15.00 off", "until Friday 3 January".
// =============================================================================

import 'package:azaman/utils/az_money.dart';
import 'package:intl/intl.dart';

/// "20" and "12.50" as "20% off" and "12.5% off".
String? offPercentWords(String? percent) {
  final n = num.tryParse(percent ?? '');
  if (n == null || n <= 0) return null;
  final text = n.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  return '$text% off';
}

String? offAmountWords(String? amount) {
  final n = num.tryParse(amount ?? '');
  final text = n == null || n <= 0 ? null : AzMoney.ghsExact(amount);
  return text == null ? null : '$text off';
}

/// "today, 23:59", "tomorrow, 10:00", "3 Jan", on this phone's clock.
String dayAndMaybeTime(DateTime at, {DateTime? now}) {
  final here = at.toLocal();
  final today = (now ?? DateTime.now()).toLocal();
  final days = DateTime.utc(
    here.year,
    here.month,
    here.day,
  ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
  final time = DateFormat('HH:mm').format(here);
  return switch (days) {
    0 => 'today, $time',
    1 => 'tomorrow, $time',
    _ when here.year != today.year => DateFormat('d MMM yyyy').format(here),
    _ => DateFormat('d MMM').format(here),
  };
}

/// "until 3 Jan"; null when nobody said until when.
String? untilWords(DateTime? at, {DateTime? now}) =>
    at == null ? null : 'until ${dayAndMaybeTime(at, now: now)}';

/// What one piece costs with [percent] off [price], in the server's own
/// rounding: half a pesewa goes up. Null when there is no sum to do.
String? withPercentOff(String? price, String percent) {
  final cedis = RegExp(
    r'^(\d+)(?:\.(\d{1,2}))?$',
  ).firstMatch(price?.trim() ?? '');
  final p = RegExp(r'^(\d{1,3})(?:\.(\d{1,4}))?$').firstMatch(percent.trim());
  if (cedis == null || p == null) return null;
  final pesewas = BigInt.parse(
    '${cedis[1]}${(cedis[2] ?? '').padRight(2, '0')}',
  );
  // In ten-thousandths of a percent, as fine as the server keeps it.
  final off = BigInt.parse('${p[1]}${(p[2] ?? '').padRight(4, '0')}');
  final whole = BigInt.from(1000000);
  if (off <= BigInt.zero || off >= whole) return null;
  final now =
      (pesewas * (whole - off) * BigInt.two + whole) ~/ (whole * BigInt.two);
  if (now <= BigInt.zero || now >= pesewas) return null;
  final text = '$now'.padLeft(3, '0');
  final at = text.length - 2;
  return '${text.substring(0, at)}.${text.substring(at)}';
}
