// lib/pay_outside/money_back.dart
// =============================================================================
// Money a shop gives back for a payment made outside Azaman. The shop and the
// customer read the same record: every sending, and whether it arrived.
// =============================================================================

import 'package:flutter/foundation.dart';

import 'package:azaman/pay_outside/outside_payment_api.dart' show BillJson;
import 'package:azaman/utils/az_money.dart';

/// Exact cedis for people. An amount nobody knows is a dash, never a zero.
String cedis(String? amount) => AzMoney.ghsExact(amount) ?? '—';

/// `1788.00` as 178800, or null.
int? pesewas(String? amount) {
  final m = RegExp(r'^(\d{1,12})\.(\d{2})$').firstMatch(amount ?? '');
  return m == null ? null : int.parse('${m[1]}${m[2]}');
}

/// `178800` as `1788.00`.
String fromPesewas(int amount) =>
    '${amount ~/ 100}.${(amount % 100).toString().padLeft(2, '0')}';

const monthNames = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// `2026-12-25` as `25 Dec 2026`.
String dayWords(String iso) {
  final at = DateTime.tryParse(iso);
  return at == null ? iso : '${at.day} ${monthNames[at.month - 1]} ${at.year}';
}

enum PayMethod {
  momo('MOMO', 'Mobile money', 'MoMo', ' by mobile money'),
  bank('BANK', 'Bank', 'Bank', ' by bank'),
  cash('CASH', 'Cash', 'Cash', ' in cash');

  const PayMethod(this.wire, this.label, this.short, this.way);
  final String wire;
  final String label;
  final String short;

  /// Ends "The money came".
  final String way;

  static PayMethod? of(Object? wire) =>
      values.where((m) => m.wire == wire).firstOrNull;
}

String? _text(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

/// One sending of money back to the customer.
@immutable
class MoneySentBack {
  const MoneySentBack({
    required this.number,
    required this.amount,
    required this.state,
    this.method,
    this.sentOn,
    this.reference,
  });

  factory MoneySentBack.fromJson(BillJson json) => MoneySentBack(
    number: json['number'] as int,
    amount: json['amount'] as String?,
    state: json['state'] as String?,
    method: PayMethod.of(json['method']),
    sentOn: _text(json['sentOn']),
    reference: _text(json['reference']),
  );

  final int number;
  final String? amount;

  /// SENT, RECEIVED or MISSING.
  final String? state;
  final PayMethod? method;

  /// The day, as `2026-12-25`.
  final String? sentOn;
  final String? reference;
}

@immutable
class MoneyBack {
  const MoneyBack({
    required this.state,
    required this.amount,
    required this.left,
    required this.missing,
    required this.sent,
  });

  static MoneyBack? of(BillJson? json) => json == null
      ? null
      : MoneyBack(
          state: json['state'] as String?,
          amount: json['amount'] as String?,
          left: json['left'] as String?,
          missing: json['missing'] == true,
          sent: [
            for (final one in json['sent'] as List? ?? const [])
              MoneySentBack.fromJson(one as BillJson),
          ],
        );

  /// OWED, SENT or RECEIVED.
  final String? state;
  final String? amount;

  /// What still has to be sent.
  final String? left;

  /// The customer says the last sending did not arrive.
  final bool missing;
  final List<MoneySentBack> sent;

  bool get owed => state == 'OWED';
  bool get onItsWay => state == 'SENT';

  /// What the shop says it sent and the customer has not answered yet.
  Iterable<MoneySentBack> get travelling =>
      sent.where((one) => one.state == 'SENT');

  /// What the customer has when they say now that it arrived: all that is on
  /// its way, else the sending that was lost, else all that is owed. The server
  /// counts it the same way. Null when an amount is not known.
  String? get asked {
    if (travelling.isEmpty) return missing ? sent.lastOrNull?.amount : left;
    var sum = 0;
    for (final one in travelling) {
      final minor = pesewas(one.amount);
      if (minor == null) return null;
      sum += minor;
    }
    return fromPesewas(sum);
  }
}
