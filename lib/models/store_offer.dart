// lib/models/store_offer.dart
// =============================================================================
// THE OFFER A SHOP HAS ON A PRODUCT, as every public product read sends it.
//
// [now] is a promise: what one piece costs in the basket and on the order. It
// is there only when the offer changes the price of each piece. Otherwise the
// offer depends on the rest of the basket or on who buys, and only its words
// are said, never a price.
// =============================================================================

import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/offer_words.dart';
import 'package:flutter/material.dart';

@immutable
class StoreOffer {
  const StoreOffer({
    required this.id,
    this.name,
    this.percent,
    this.amount,
    this.buy,
    this.get,
    this.minSpend,
    this.firstOrderOnly = false,
    this.was,
    this.now,
    this.endsAt,
  });

  final String id;
  final String? name;

  /// "20", when it is a percent.
  final String? percent;

  /// "15.00", taken off the order once.
  final String? amount;
  final int? buy;
  final int? get;
  final String? minSpend;
  final bool firstOrderOnly;
  final String? was;
  final String? now;
  final DateTime? endsAt;

  static StoreOffer? read(Object? v) {
    if (v is! Map) return null;
    String? money(Object? m) =>
        m is String && AzMoney.ghsExact(m) != null ? m.trim() : null;
    String? text(Object? t) {
      final s = '${t ?? ''}'.trim();
      return s.isEmpty ? null : s;
    }

    final was = money(v['wasGhs']);
    final now = money(v['nowGhs']);
    final offer = StoreOffer(
      id: text(v['id']) ?? '',
      name: text(v['name']),
      percent: text(v['percentOff']),
      amount: money(v['amountOffGhs']),
      buy: v['buy'] is num ? (v['buy'] as num).toInt() : null,
      get: v['get'] is num ? (v['get'] as num).toInt() : null,
      minSpend: money(v['minSpendGhs']),
      firstOrderOnly: v['firstOrderOnly'] == true,
      was: now == null ? null : was,
      now: was == null ? null : now,
      endsAt: DateTime.tryParse('${v['endsAt'] ?? ''}')?.toLocal(),
    );
    return offer.what == null ? null : offer;
  }

  bool overAt(DateTime now) => endsAt != null && !endsAt!.isAfter(now);

  /// "20% off", "GH₵ 15.00 off your order", "Buy 2, get 1 free".
  String? get what {
    if (buy != null && get != null) return 'Buy $buy, get $get free';
    final off = offAmountWords(amount);
    return offPercentWords(percent) ?? (off == null ? name : '$off your order');
  }

  /// What it asks for: "from GH₵ 100.00", "first order only".
  List<String> get asks => [
    if (minSpend != null) 'from ${AzMoney.ghsExact(minSpend)}',
    if (firstOrderOnly) 'first order only',
  ];

  /// The line under the price: "Was GH₵ 45.00, until 3 Jan".
  String line({DateTime? at}) => [
    if (now != null) 'Was ${AzMoney.ghsExact(was)}' else ?what,
    ...asks,
    ?untilWords(endsAt, now: at),
  ].join(', ');

  /// What a piece costs at [unit], a price with the chosen sizes in it. The
  /// percent is taken off each piece whatever size it is.
  String? priceFor(String? unit) =>
      now == null || percent == null ? null : withPercentOff(unit, percent!);
}

/// What stands under a price while an offer is on.
class OfferNote extends StatelessWidget {
  const OfferNote(
    this.offer, {
    super.key,
    required this.color,
    this.fontSize = 12,
  });

  final StoreOffer offer;
  final Color color;
  final double fontSize;

  @override
  Widget build(BuildContext context) => Text(
    offer.line(),
    maxLines: 3,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      color: color,
      fontSize: fontSize,
      fontWeight: FontWeight.w600,
      height: 1.3,
    ),
  );
}
