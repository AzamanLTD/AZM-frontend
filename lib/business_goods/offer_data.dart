// lib/business_goods/offer_data.dart
// =============================================================================
// AN OFFER ON ONE PRODUCT: a percent off its price, or an amount in cedis off
// the order it is in, from one moment until another.
//
//   GET    /business-os/marketing/promotions        every offer of the shop
//   POST   /business-os/marketing/promotions        start one
//   DELETE /business-os/marketing/promotions/:id    end it now
//
// A percent changes what each piece costs, and customers see the old price and
// the new one. An amount comes off once in an order, so no new price is said
// for one piece. Shops only: a dish is also sold on a table's bill, which
// takes no offers.
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_goods/goods_data.dart';
import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_people/people_data.dart';
import 'package:azaman/utils/offer_words.dart';

bool maySeeOffers(Hands? h) =>
    h?.kind == 'RETAIL' &&
    (h!.can('marketing.view') || h.can('marketing.promotions.manage'));

bool mayMakeOffers(Hands? h) =>
    h?.kind == 'RETAIL' &&
    (h!.can('marketing.publish') || h.can('marketing.promotions.manage'));

@immutable
class GoodOffer {
  const GoodOffer({
    required this.id,
    this.percent,
    this.amount,
    this.code,
    this.from,
    this.until,
    this.goods = const [],
    this.plain = true,
    this.name,
    this.on = true,
  });

  final String id;

  /// "20", when it is a percent.
  final String? percent;

  /// "15.00", when it is an amount off the order.
  final String? amount;

  /// The word a customer types to have it. Null when everybody has it.
  final String? code;
  final DateTime? from;
  final DateTime? until;

  /// The products it is on; more than one when it was made for several.
  final List<String> goods;

  /// Made for products alone, with nothing else asked of the customer.
  final bool plain;
  final String? name;
  final bool on;

  factory GoodOffer.fromJson(Json j) => GoodOffer(
    id: readText(j['id']) ?? '',
    percent: j['discountType'] == 'PERCENT'
        ? readText(j['discountValue'])
        : null,
    amount: j['discountType'] == 'FLAT' ? readCedis(j['amountOffGhs']) : null,
    code: readText(j['code']),
    from: readTime(j['startDate']),
    until: readTime(j['endDate']),
    goods: readTexts(j['applicableProductIds']),
    plain: j['scope'] == 'PRODUCT',
    name: readText(j['name']),
    on: j['isActive'] != false,
  );

  bool overAt(DateTime now) => !on || (until != null && !until!.isAfter(now));
  bool startedAt(DateTime now) => from == null || !from!.isAfter(now);

  /// "20% off", "GH₵ 15.00 off", or the name it was given.
  String get words =>
      offPercentWords(percent) ?? offAmountWords(amount) ?? name ?? 'An offer';
}

extension Offers on GoodsApi {
  static const _root = '/business-os/marketing/promotions';

  Future<List<GoodOffer>> offers() async {
    final body = await read(_root);
    if (body['data'] is! List) {
      throw const FormatException('The offers did not come.');
    }
    return readList(body['data'], GoodOffer.fromJson);
  }

  /// [percent] or [amount], never both.
  Future<void> startOffer(
    Good good, {
    String? percent,
    String? amount,
    required DateTime from,
    required DateTime until,
  }) => post(_root, {
    'name':
        '${offPercentWords(percent) ?? offAmountWords(amount)}: ${good.name}',
    'discountType': amount == null ? 'PERCENT' : 'FLAT',
    'discountValue': ?percent,
    'amountOffGhs': ?amount,
    'scope': 'PRODUCT',
    'applicableProductIds': [good.id],
    'startDate': from.toUtc().toIso8601String(),
    'endDate': until.toUtc().toIso8601String(),
  });

  Future<void> endOffer(String id) => remove('$_root/${inPath(id)}');
}

/// The offers of one business that are on now or still to come.
final offersProvider = FutureProvider.autoDispose
    .family<List<GoodOffer>, String>((ref, businessId) async {
      final now = DateTime.now();
      return [
        for (final o in await ref.watch(goodsApiProvider(businessId)).offers())
          if (!o.overAt(now)) o,
      ];
    });
