// =============================================================================
// AZAMAN — STORE REWARDS: WHAT THE SERVER SENDS
//
// Plain, defensive readers for the /store-rewards/me/* answers. The rules:
//
//   * the app never invents a count, a streak or a voucher: a field the
//     server did not send (or sent as null) is null here, and the screens show
//     "—" for it, never 0;
//   * cedi amounts arrive as decimal strings ("12.50"); they are kept as the
//     server wrote them and only parsed when a ring needs a fraction;
//   * nothing here is money held for the member. A voucher is a discount
//     entitlement.
// =============================================================================

import 'package:flutter/foundation.dart';

String? _str(Object? v) {
  if (v == null) return null;
  final s = v.toString();
  return s.isEmpty ? null : s;
}

int? _int(Object? v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v);
  return null;
}

double? _num(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v);
  return null;
}

DateTime? _date(Object? v) {
  if (v is! String || v.isEmpty) return null;
  return DateTime.tryParse(v)?.toLocal();
}

Map<String, dynamic>? _map(Object? v) =>
    v is Map ? Map<String, dynamic>.from(v) : null;

/// The reward a rule hands out, as the progress answer names it.
@immutable
class RewardRef {
  const RewardRef({this.id, this.title, this.type, this.validDays});

  final String? id;
  final String? title;
  final String? type;
  final int? validDays;

  static RewardRef? fromJson(Object? raw) {
    final m = _map(raw);
    if (m == null) return null;
    return RewardRef(
      id: _str(m['id']),
      title: _str(m['title']),
      type: _str(m['type']),
      validDays: _int(m['validDays']),
    );
  }
}

/// Where the member stands on one rule. `unit` is orders, cedi, days or weeks.
@immutable
class RuleProgress {
  const RuleProgress({
    this.ruleId,
    this.kind,
    this.repeatable,
    this.reward,
    this.unit,
    this.current,
    this.target,
    this.remaining,
    this.streakCurrent,
    this.streakLongest,
  });

  final String? ruleId;
  final String? kind;
  final bool? repeatable;
  final RewardRef? reward;
  final String? unit;
  final double? current;
  final double? target;
  final double? remaining;

  /// Null unless the server sent a streak for this rule.
  final int? streakCurrent;
  final int? streakLongest;

  /// How far along, 0..1, or null when the server could not say. A target of
  /// zero or less is unknown, not full.
  double? get fraction {
    final t = target;
    if (t == null || t <= 0) return null;
    // `remaining` is the server's own cycle position (a streak of 5 on a
    // target of 4 is one into the next cycle), so it wins over `current`.
    final r = remaining;
    if (r != null) return ((t - r) / t).clamp(0.0, 1.0);
    final c = current;
    if (c == null) return null;
    return (c / t).clamp(0.0, 1.0);
  }

  static RuleProgress fromJson(Object? raw) {
    final m = _map(raw) ?? const <String, dynamic>{};
    final p = _map(m['progress']) ?? const <String, dynamic>{};
    final streak = _map(p['streak']);
    return RuleProgress(
      ruleId: _str(m['ruleId']),
      kind: _str(m['kind']),
      repeatable: m['repeatable'] is bool ? m['repeatable'] as bool : null,
      reward: RewardRef.fromJson(m['reward']),
      unit: _str(p['unit']),
      current: _num(p['current']),
      target: _num(p['target']),
      remaining: _num(p['remaining']),
      streakCurrent: streak == null ? null : _int(streak['current']),
      streakLongest: streak == null ? null : _int(streak['longest']),
    );
  }
}

/// One store's progress for the member. `programState` is one of NONE, ACTIVE,
/// PAUSED, NOT_STARTED, ENDED, PLATFORM_OFF (anything else is treated as
/// unknown and shown as "—").
@immutable
class StoreProgress {
  const StoreProgress({
    required this.businessProfileId,
    this.businessName,
    this.programState,
    this.excluded,
    this.orderCount,
    this.lastOrderAt,
    this.vouchersAvailable,
    this.rules = const <RuleProgress>[],
  });

  final String businessProfileId;
  final String? businessName;
  final String? programState;

  /// Why the member cannot earn here (a code from the server), or null.
  final String? excluded;
  final int? orderCount;
  final DateTime? lastOrderAt;
  final int? vouchersAvailable;
  final List<RuleProgress> rules;

  bool get isActive => programState == 'ACTIVE' && excluded == null;

  /// The rule the member is closest to finishing, or null when no rule has a
  /// known fraction.
  RuleProgress? get closestRule {
    RuleProgress? best;
    for (final r in rules) {
      final f = r.fraction;
      if (f == null) continue;
      if (best == null || f > best.fraction!) best = r;
    }
    return best;
  }

  /// The longest current streak the server reported across rules, or null.
  int? get streak {
    int? best;
    for (final r in rules) {
      final s = r.streakCurrent;
      if (s == null) continue;
      if (best == null || s > best) best = s;
    }
    return best;
  }

  static StoreProgress? fromJson(Object? raw) {
    final m = _map(raw);
    if (m == null) return null;
    final id = _str(m['businessProfileId']);
    if (id == null) return null;
    final rules = m['rules'];
    return StoreProgress(
      businessProfileId: id,
      businessName: _str(m['businessName']),
      programState: _str(m['programState']),
      excluded: _str(m['excluded']),
      orderCount: _int(m['orderCount']),
      lastOrderAt: _date(m['lastOrderAt']),
      vouchersAvailable: _int(m['vouchersAvailable']),
      rules: rules is List
          ? [for (final r in rules) RuleProgress.fromJson(r)]
          : const <RuleProgress>[],
    );
  }
}

/// What a voucher gives, from the reward fields the server sends.
@immutable
class VoucherReward {
  const VoucherReward({
    this.id,
    this.type,
    this.title,
    this.description,
    this.percentOff,
    this.amountOffCedi,
    this.minSpendCedi,
    this.itemName,
  });

  final String? id;
  final String? type;
  final String? title;
  final String? description;
  final String? percentOff;
  final String? amountOffCedi;
  final String? minSpendCedi;
  final String? itemName;

  static VoucherReward? fromJson(Object? raw) {
    final m = _map(raw);
    if (m == null) return null;
    return VoucherReward(
      id: _str(m['id']),
      type: _str(m['type']),
      title: _str(m['title']),
      description: _str(m['description']),
      percentOff: _str(m['percentOff']),
      amountOffCedi: _str(m['amountOffCedi']),
      minSpendCedi: _str(m['minSpendCedi']),
      itemName: _str(m['itemName']),
    );
  }
}

/// One voucher in the wallet. `status` is AVAILABLE, REDEEMED, EXPIRED or
/// REVOKED, exactly as the server decided it.
@immutable
class Voucher {
  const Voucher({
    required this.id,
    this.status,
    this.businessProfileId,
    this.businessName,
    this.reward,
    this.grantedAt,
    this.expiresAt,
    this.redeemedAt,
    this.daysLeft,
    this.appliedOrderId,
    this.inUse,
  });

  final String id;
  final String? status;
  final String? businessProfileId;
  final String? businessName;
  final VoucherReward? reward;
  final DateTime? grantedAt;
  final DateTime? expiresAt;
  final DateTime? redeemedAt;
  final int? daysLeft;

  /// The unpaid order this voucher is applied to at checkout, or null.
  final String? appliedOrderId;

  /// True only when the server says the voucher is held by an order.
  final bool? inUse;

  bool get isAvailable => status == 'AVAILABLE';
  bool get isUsed => status == 'REDEEMED';

  static Voucher? fromJson(Object? raw) {
    final m = _map(raw);
    if (m == null) return null;
    final id = _str(m['id']);
    if (id == null) return null;
    return Voucher(
      id: id,
      status: _str(m['status']),
      businessProfileId: _str(m['businessProfileId']),
      businessName: _str(m['businessName']),
      reward: VoucherReward.fromJson(m['reward']),
      grantedAt: _date(m['grantedAt']),
      expiresAt: _date(m['expiresAt']),
      redeemedAt: _date(m['redeemedAt']),
      daysLeft: _int(m['daysLeft']),
      appliedOrderId: _str(m['appliedOrderId']),
      inUse: m['inUse'] is bool ? m['inUse'] as bool : null,
    );
  }
}

/// What a voucher would take off one unpaid cedi order, as the server worked
/// it out (GET .../quote). Nothing here is computed by the app: a figure the
/// server did not send is null and shown as "—".
@immutable
class VoucherQuote {
  const VoucherQuote({
    required this.grantId,
    required this.orderId,
    this.applicable,
    this.reason,
    this.applied,
    this.orderTotalCedi,
    this.discountCedi,
    this.totalAfterCedi,
    this.minSpendCedi,
    this.expiresAt,
    this.reward,
  });

  final String grantId;
  final String orderId;

  /// True only when the server says the voucher can be applied now.
  final bool? applicable;

  /// Why it cannot be (AT_THE_TILL, BELOW_MINIMUM, ORDER_TOO_SMALL,
  /// ALREADY_APPLIED), or null.
  final String? reason;

  /// True when the voucher is already applied to this order.
  final bool? applied;
  final String? orderTotalCedi;
  final String? discountCedi;
  final String? totalAfterCedi;
  final String? minSpendCedi;
  final DateTime? expiresAt;
  final VoucherReward? reward;

  static VoucherQuote? fromJson(Object? raw) {
    final m = _map(raw);
    if (m == null) return null;
    final grantId = _str(m['grantId']);
    final orderId = _str(m['orderId']);
    if (grantId == null || orderId == null) return null;
    return VoucherQuote(
      grantId: grantId,
      orderId: orderId,
      applicable: m['applicable'] is bool ? m['applicable'] as bool : null,
      reason: _str(m['reason']),
      applied: m['applied'] is bool ? m['applied'] as bool : null,
      orderTotalCedi: _str(m['orderTotalCedi']),
      discountCedi: _str(m['discountCedi']),
      totalAfterCedi: _str(m['totalAfterCedi']),
      minSpendCedi: _str(m['minSpendCedi']),
      expiresAt: _date(m['expiresAt']),
      reward: VoucherReward.fromJson(m['reward']),
    );
  }
}

/// The server's confirmation that a voucher is now on an order (POST .../apply).
@immutable
class VoucherApplied {
  const VoucherApplied({
    required this.grantId,
    required this.orderId,
    this.replayed,
    this.discountCedi,
    this.orderTotalBeforeCedi,
    this.orderTotalCedi,
    this.escrowFeeCedi,
    this.status,
    this.reward,
  });

  final String grantId;
  final String orderId;
  final bool? replayed;
  final String? discountCedi;
  final String? orderTotalBeforeCedi;

  /// The order's cedi total now, after the discount.
  final String? orderTotalCedi;

  /// The escrow fee on that total, when the server priced one.
  final String? escrowFeeCedi;
  final String? status;
  final VoucherReward? reward;

  /// Null unless the server said `applied: true`: only then is it done.
  static VoucherApplied? fromJson(Object? raw) {
    final m = _map(raw);
    if (m == null || m['applied'] != true) return null;
    final grantId = _str(m['grantId']);
    final orderId = _str(m['orderId']);
    if (grantId == null || orderId == null) return null;
    return VoucherApplied(
      grantId: grantId,
      orderId: orderId,
      replayed: m['replayed'] is bool ? m['replayed'] as bool : null,
      discountCedi: _str(m['discountCedi']),
      orderTotalBeforeCedi: _str(m['orderTotalBeforeCedi']),
      orderTotalCedi: _str(m['orderTotalCedi']),
      escrowFeeCedi: _str(m['escrowFeeCedi']),
      status: _str(m['status']),
      reward: VoucherReward.fromJson(m['reward']),
    );
  }
}

/// The server's confirmation that a voucher was let go (DELETE .../apply).
@immutable
class VoucherReleased {
  const VoucherReleased({
    required this.grantId,
    required this.orderId,
    this.orderTotalCedi,
    this.escrowFeeCedi,
  });

  final String grantId;
  final String orderId;

  /// The order's cedi total once the voucher is off it.
  final String? orderTotalCedi;
  final String? escrowFeeCedi;

  /// Null unless the server said `applied: false` (the voucher is off).
  static VoucherReleased? fromJson(Object? raw) {
    final m = _map(raw);
    if (m == null || m['applied'] != false) return null;
    final grantId = _str(m['grantId']);
    final orderId = _str(m['orderId']);
    if (grantId == null || orderId == null) return null;
    return VoucherReleased(
      grantId: grantId,
      orderId: orderId,
      orderTotalCedi: _str(m['orderTotalCedi']),
      escrowFeeCedi: _str(m['escrowFeeCedi']),
    );
  }
}

/// The short-lived code the server issued for one voucher. Shown once; never
/// stored by the app.
@immutable
class VoucherCode {
  const VoucherCode({
    required this.grantId,
    required this.code,
    required this.codeExpiresAt,
  });

  final String grantId;
  final String code;
  final DateTime codeExpiresAt;

  static VoucherCode? fromJson(Object? raw) {
    final m = _map(raw);
    if (m == null) return null;
    final grantId = _str(m['grantId']);
    final code = _str(m['code']);
    final expires = _date(m['codeExpiresAt']);
    if (grantId == null || code == null || expires == null) return null;
    return VoucherCode(grantId: grantId, code: code, codeExpiresAt: expires);
  }
}

/// The result of the most recent weekly draw at a store. There is never a list
/// of entrants; named winners are only those who chose to be named.
@immutable
class LastDraw {
  const LastDraw({
    this.weekKey,
    this.status,
    this.youWon,
    this.winnersDrawn,
    this.namedWinners = const <String>[],
  });

  final String? weekKey;
  final String? status;

  /// True only when the server says so. Null or false is never shown as a win.
  final bool? youWon;
  final int? winnersDrawn;
  final List<String> namedWinners;

  static LastDraw? fromJson(Object? raw) {
    final m = _map(raw);
    if (m == null) return null;
    final named = m['namedWinners'];
    return LastDraw(
      weekKey: _str(m['weekKey']),
      status: _str(m['status']),
      youWon: m['youWon'] is bool ? m['youWon'] as bool : null,
      winnersDrawn: _int(m['winnersDrawn']),
      namedWinners: named is List
          ? [
              for (final n in named)
                if (_str(n) != null) _str(n)!,
            ]
          : const <String>[],
    );
  }
}

/// This week's draw at one store, for this member only.
@immutable
class DrawStatus {
  const DrawStatus({
    required this.drawActive,
    this.weekKey,
    this.closesAt,
    this.myEntries,
    this.excluded,
    this.lastDraw,
  });

  final bool drawActive;
  final String? weekKey;
  final DateTime? closesAt;
  final int? myEntries;
  final String? excluded;
  final LastDraw? lastDraw;

  static DrawStatus fromJson(Object? raw) {
    final m = _map(raw) ?? const <String, dynamic>{};
    return DrawStatus(
      drawActive: m['drawActive'] == true,
      weekKey: _str(m['weekKey']),
      closesAt: _date(m['closesAt']),
      myEntries: _int(m['myEntries']),
      excluded: _str(m['excluded']),
      lastDraw: LastDraw.fromJson(m['lastDraw']),
    );
  }
}

/// The member's reward preferences. Both default to what the server says; the
/// app does not assume.
@immutable
class RewardPreferences {
  const RewardPreferences({this.nameInDraw, this.notify});

  /// Whether the member agreed to be named (by username) when they win.
  final bool? nameInDraw;
  final bool? notify;

  static RewardPreferences fromJson(Object? raw) {
    final m = _map(raw) ?? const <String, dynamic>{};
    return RewardPreferences(
      nameInDraw: m['nameInDraw'] is bool ? m['nameInDraw'] as bool : null,
      notify: m['notify'] is bool ? m['notify'] as bool : null,
    );
  }
}
