// lib/marketplace/shop/basket_price.dart
// =============================================================================
// WHAT A BASKET COSTS, asked of the server before it is ordered:
//
//   POST /storefront/:id/basket { items, promotionCode? }
//
// The same prices, offers and stock as the order itself, so its total is the
// one the customer agrees to. The app adds nothing up: a total that did not
// come is not shown as if it had.
// =============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:azaman/business_kit/business_api.dart'
    show Json, readCedis, readInt, readList, readMap, readText, readTime;
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

@immutable
class BasketLine {
  const BasketLine({
    required this.name,
    this.unit,
    this.now,
    this.line,
    this.offerName,
    this.offerEnds,
    this.problem,
    this.available,
  });

  final String name;

  /// The price of one, sizes and extras included.
  final String? unit;

  /// The price of one with its offer.
  final String? now;
  final String? line;
  final String? offerName;
  final DateTime? offerEnds;

  /// Why it cannot be ordered as it is, in the server's words.
  final String? problem;

  /// How many could be ordered instead.
  final int? available;

  /// While another count is on its way: the price of one still holds, what
  /// the line costs does not.
  BasketLine get uncounted => BasketLine(
    name: name,
    unit: unit,
    now: now,
    offerName: offerName,
    offerEnds: offerEnds,
  );

  factory BasketLine.fromJson(Json j) {
    final offer = readMap(j['offer']);
    final problem = readMap(j['problem']);
    return BasketLine(
      name: readText(j['name']) ?? '—',
      unit: readCedis(j['unitGhs']),
      now: readCedis(j['nowGhs']),
      line: readCedis(j['lineGhs']),
      offerName: readText(offer['name']),
      offerEnds: readTime(offer['endsAt']),
      problem: problem.isEmpty
          ? null
          : readText(problem['message']) ?? 'This cannot be ordered now.',
      available: readInt(problem['available']),
    );
  }
}

typedef BasketOffer = ({String name, String? off, DateTime? endsAt});

/// A word the customer typed: used, or why not.
typedef BasketCode = ({String code, bool applied, String? message});

@immutable
class BasketPrice {
  const BasketPrice({
    required this.lines,
    this.subtotal,
    this.off,
    this.total,
    this.offers = const [],
    this.code,
    this.canOrder = false,
  });

  /// In the order they were sent.
  final List<BasketLine> lines;
  final String? subtotal;
  final String? off;

  /// Null while a line has a problem.
  final String? total;
  final List<BasketOffer> offers;
  final BasketCode? code;
  final bool canOrder;

  bool get hasOffer => offers.isNotEmpty;

  factory BasketPrice.fromJson(Json j) {
    final code = readMap(j['code']);
    return BasketPrice(
      lines: readList(j['lines'], BasketLine.fromJson),
      subtotal: readCedis(j['subtotalGhs']),
      off: readCedis(j['discountGhs']),
      total: readCedis(j['totalGhs']),
      offers: readList(
        j['offers'],
        (o) => (
          name: readText(o['name']) ?? 'Offer',
          off: readCedis(o['discountGhs']),
          endsAt: readTime(o['endsAt']),
        ),
      ),
      code: code.isEmpty
          ? null
          : (
              code: readText(code['code']) ?? '',
              applied: code['applied'] == true,
              message: readText(code['message']),
            ),
      canOrder: j['canOrder'] == true,
    );
  }
}

/// One question to the server. [items] is the basket as it would be ordered,
/// written out, so the same basket is asked about once.
typedef BasketAsk = ({String shop, String items, String? code});

/// Whether somebody is signed in: only then is there a basket to ask about.
final basketOwnerProvider = Provider<bool>(
  (ref) => ref.watch(authProvider.select((a) => a.isAuthenticated)),
);

/// How long the basket has to stand still before it is asked about, so a
/// quick run of taps on "one more" is one question.
const basketRest = Duration(milliseconds: 250);

final basketPriceProvider = FutureProvider.autoDispose
    .family<BasketPrice, BasketAsk>((ref, ask) async {
      final rest = Completer<void>();
      final timer = Timer(basketRest, rest.complete);
      ref.onDispose(timer.cancel);
      await rest.future;
      final res = await ref.read(apiClientProvider).post(
        '/storefront/${Uri.encodeComponent(ask.shop)}/basket',
        {'items': jsonDecode(ask.items), 'promotionCode': ?ask.code},
      );
      final body = readMap(jsonDecode(res.body));
      if (body['success'] != true || body['basket'] is! Map) {
        throw const FormatException('The basket was not counted.');
      }
      return BasketPrice.fromJson(readMap(body['basket']));
    });
