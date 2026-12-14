// =============================================================================
// AZAMAN — STORE REWARDS: PLAIN WORDS
//
// Every sentence the Rewards screens say about a number lives here, so the
// "never 0, never a guess" rule can be tested in one place. An unknown value
// is "—".
// =============================================================================

import 'package:intl/intl.dart';

import 'package:azaman/rewards/rewards_models.dart';

const String kUnknown = '—';

/// "GHS 12.50" from the server's decimal string, or "—".
String cediFromString(String? value) {
  if (value == null) return kUnknown;
  final n = double.tryParse(value);
  if (n == null) return kUnknown;
  return 'GHS ${n.toStringAsFixed(2)}';
}

String cediFromNumber(double? value) =>
    value == null ? kUnknown : 'GHS ${value.toStringAsFixed(2)}';

String _plural(int n, String one, String many) => n == 1 ? one : many;

String _percent(String? raw) {
  final n = raw == null ? null : double.tryParse(raw);
  if (n == null) return kUnknown;
  return n == n.roundToDouble() ? '${n.round()}%' : '${n.toStringAsFixed(1)}%';
}

/// What the member has to do next on one rule, in plain words. "—" when the
/// server could not say.
String ruleHeadline(RuleProgress rule) {
  final reward = rule.reward?.title ?? 'your next reward';
  final remaining = rule.remaining;
  if (remaining == null) return kUnknown;
  switch (rule.unit) {
    case 'orders':
      final n = remaining.round();
      return '$n more ${_plural(n, 'order', 'orders')} to $reward';
    case 'cedi':
      return '${cediFromNumber(remaining)} more to $reward';
    case 'days':
      final n = remaining.round();
      return '$n more ${_plural(n, 'day', 'days')} in a row to $reward';
    case 'weeks':
      final n = remaining.round();
      return '$n more ${_plural(n, 'week', 'weeks')} in a row to $reward';
    default:
      return kUnknown;
  }
}

/// "3 of 5 orders" style detail, or null when either side is unknown.
String? ruleDetail(RuleProgress rule) {
  final current = rule.current;
  final target = rule.target;
  if (current == null || target == null) return null;
  switch (rule.unit) {
    case 'orders':
      return '${current.round()} of ${target.round()} orders';
    case 'cedi':
      return '${cediFromNumber(current)} of ${cediFromNumber(target)}';
    default:
      return null;
  }
}

/// "3-week streak", or null when the server sent no streak (or a streak of
/// nothing). Never "0".
String? streakLabel(StoreProgress store) {
  RuleProgress? withStreak;
  for (final r in store.rules) {
    final s = r.streakCurrent;
    if (s == null || s <= 0) continue;
    if (withStreak == null || s > withStreak.streakCurrent!) withStreak = r;
  }
  if (withStreak == null) return null;
  final n = withStreak.streakCurrent!;
  final unit = withStreak.unit == 'days' ? 'day' : 'week';
  return '$n-$unit streak';
}

/// What a voucher is worth, in words, from the fields the server sent. Null
/// when there is nothing sensible to add to the title.
String? voucherCondition(VoucherReward? reward) {
  if (reward == null) return null;
  final min = reward.minSpendCedi == null
      ? null
      : double.tryParse(reward.minSpendCedi!);
  final minText = (min != null && min > 0)
      ? ' on ${cediFromNumber(min)} or more'
      : '';
  switch (reward.type) {
    case 'DISCOUNT_PERCENT':
      return '${_percent(reward.percentOff)} off your next order$minText';
    case 'DISCOUNT_FIXED':
      return '${cediFromString(reward.amountOffCedi)} off your next order'
          '$minText';
    case 'FREE_ITEM':
      return reward.itemName == null ? null : 'Free ${reward.itemName}';
    default:
      return reward.description;
  }
}

final DateFormat _dayFormat = DateFormat('EEE d MMM');
final DateFormat _timeFormat = DateFormat('HH:mm');

String dayText(DateTime? when) =>
    when == null ? kUnknown : _dayFormat.format(when);

String timeText(DateTime? when) =>
    when == null ? kUnknown : _timeFormat.format(when);

/// "Until Thu 18 Dec, 3 days left" for an available voucher.
String validity(Voucher v) {
  final until = v.expiresAt;
  if (until == null) return 'Valid until $kUnknown';
  final left = v.daysLeft;
  final base = 'Until ${dayText(until)}';
  if (left == null) return base;
  if (left <= 0) return '$base, ends today';
  return '$base, $left ${_plural(left, 'day', 'days')} left';
}

/// The business's first letter for a squircle avatar, or a store mark when no
/// name is known.
String initialOf(String? name) {
  final t = name?.trim() ?? '';
  if (t.isEmpty) return kUnknown;
  return String.fromCharCode(t.runes.first).toUpperCase();
}

/// "ABCDEFGH" -> "ABCD EFGH" so a code can be read out and typed at a till.
String groupCode(String code) {
  final buf = StringBuffer();
  for (var i = 0; i < code.length; i++) {
    if (i > 0 && i % 4 == 0) buf.write(' ');
    buf.write(code[i]);
  }
  return buf.toString();
}
