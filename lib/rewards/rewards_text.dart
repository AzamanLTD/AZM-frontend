// =============================================================================
// AZAMAN — STORE REWARDS: PLAIN WORDS
//
// Every sentence the Rewards screens say about a number lives here, so the
// "never 0, never a guess" rule can be tested in one place. An unknown value
// is "—".
// =============================================================================

import 'package:intl/intl.dart';

import 'package:azaman/marketplace/store_price.dart'
    show cediPesewas, pesewasToGhsString;
import 'package:azaman/rewards/rewards_models.dart';
import 'package:azaman/rewards/rewards_repository.dart';
import 'package:azaman/utils/az_money.dart';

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

// ── At checkout ─────────────────────────────────────────────────────────────

/// "GH₵ 12.50" from the server's decimal string, or "—" when it is missing or
/// not a plain amount. Never 0.
String checkoutCedi(String? value) {
  final p = cediPesewas(value);
  final exact = p == null ? null : pesewasToGhsString(p);
  return AzMoney.ghsExact(exact) ?? kUnknown;
}

/// True when the server's own "total after" is the GHS 1.00 minimum payable:
/// the voucher was held back to that floor (or only just reaches it).
bool quoteHitsMinimum(VoucherQuote q) => cediPesewas(q.totalAfterCedi) == 100;

/// The plain note shown beside a quote that lands on the GHS 1.00 floor.
String minimumPayableNote(VoucherQuote q) =>
    'You always pay at least GH₵ 1.00, so this voucher may take off less '
    'than its full value. It takes off ${checkoutCedi(q.discountCedi)}.';

/// Why a voucher cannot be applied to this order, in plain words, from the
/// server's own reason. Null when it can be.
String? quoteBlockedText(VoucherQuote q) {
  if (q.applicable == true) return null;
  switch (q.reason) {
    case 'ALREADY_APPLIED':
      return 'This voucher is already on this order.';
    case 'BELOW_MINIMUM':
      final min = q.minSpendCedi == null ? null : checkoutCedi(q.minSpendCedi);
      return min == null || min == kUnknown
          ? "This order is below the voucher's minimum spend."
          : 'Spend $min or more to use this voucher.';
    case 'ORDER_TOO_SMALL':
      return 'This order is too small to take a voucher off.';
    case 'AT_THE_TILL':
      return 'This voucher is worked out at the till, not online.';
    default:
      return 'This voucher cannot be used on this order.';
  }
}

/// Server codes that mean "the order or its price moved: read it again".
bool rewardsNeedsReread(RewardsFailure f) {
  if (f is! RewardsRefused) return false;
  switch (f.code) {
    case 'ORDER_PRICE_CHANGED':
    case 'ESCROW_PRICE_CHANGED':
    case 'ORDER_NOT_OPEN':
    case 'ORDER_HAS_VOUCHER':
    case 'DISCOUNT_ALREADY_ON_ORDER':
    case 'VOUCHER_UNAVAILABLE':
    case 'VOUCHER_IN_USE':
      return true;
  }
  return false;
}

/// A calm, plain sentence for a refused or failed voucher action. Names the
/// server's code where it has a better sentence than the server's own.
String rewardsCheckoutFailureText(Object failure) {
  if (failure is RewardsNotAvailable) return 'Vouchers are not available yet.';
  if (failure is RewardsOffline) {
    return 'No connection. Nothing was changed. Try again.';
  }
  if (failure is RewardsRefused) {
    switch (failure.code) {
      case 'ORDER_PRICE_CHANGED':
      case 'ESCROW_PRICE_CHANGED':
        return 'The price of this order changed. We read it again, so check '
            'the new total before you pay. Nothing was charged.';
      case 'IDEMPOTENCY_KEY_REUSED':
        return 'That request was already used. Tap again to try once more.';
      case 'ORDER_HAS_VOUCHER':
        return 'This order already has a voucher. One voucher per order.';
      case 'DISCOUNT_ALREADY_ON_ORDER':
        return 'This order already has a discount. One discount per order.';
      case 'VOUCHER_EXPIRED':
        return 'This voucher has expired.';
      case 'VOUCHER_REDEEMED':
      case 'ALREADY_REDEEMED':
        return 'This voucher has already been used.';
      case 'VOUCHER_REVOKED':
        return 'The store cancelled this voucher.';
      case 'REWARDS_DISABLED':
        return 'Vouchers are switched off for now. Your order is unchanged.';
      case 'VOUCHER_IN_USE':
        return 'This voucher is already on another order.';
      case 'VOUCHER_UNAVAILABLE':
        return 'This voucher can no longer be used.';
      case 'ORDER_NOT_OPEN':
        return 'This order is already being paid, so vouchers can no longer '
            'be changed on it.';
      case 'ORDER_NOT_CEDI':
        return 'Vouchers work on cedi orders only.';
      case 'BELOW_MINIMUM':
        return "This order is below the voucher's minimum spend.";
      case 'ORDER_TOO_SMALL':
        return 'This order is too small to take a voucher off.';
      case 'VOUCHER_AT_THE_TILL':
        return 'This voucher is worked out at the till, not online.';
      case 'NOT_APPLIED':
        return 'This voucher is not on the order.';
      case 'GRANT_NOT_FOUND':
        return 'We could not find this voucher.';
    }
    final m = failure.message.trim();
    return m.isEmpty ? 'The voucher could not be changed. Try again.' : m;
  }
  return 'The voucher could not be changed. Try again.';
}
