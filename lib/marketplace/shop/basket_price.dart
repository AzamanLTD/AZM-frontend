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
    show
        Json,
        pesewasOf,
        readCedis,
        readInt,
        readList,
        readMap,
        readText,
        readTime;
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/cart_provider.dart';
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

typedef CartOffer = ({
  String id,
  String subtotal,
  String total,
  DateTime expiresAt,
  bool accepted,
});
typedef QuantityDeal = ({int minQuantity, num percent});

CartOffer? _offer(Json basket) {
  final offer = readMap(basket['cartOffer']);
  final id = offer['id'];
  final value = offer['offeredTotalGhs'];
  final expiresAt = DateTime.tryParse('${offer['expiresAt']}');
  final subtotal = readCedis(basket['subtotalGhs']);
  final total = readCedis(basket['totalGhs']);
  final off = readCedis(basket['discountGhs']);
  final accepted = offer['accepted'] == true;
  if (id is! String ||
      id.trim().isEmpty ||
      value is! String ||
      !RegExp(r'^\d{1,12}\.\d{2}$').hasMatch(value) ||
      pesewasOf(value)! <= 0 ||
      subtotal == null ||
      total == null ||
      off == null ||
      offer['accepted'] is! bool ||
      basket['canOrder'] != true ||
      pesewasOf(subtotal)! - pesewasOf(off)! != pesewasOf(total) ||
      (accepted
          ? value != total || pesewasOf(off)! <= 0
          : pesewasOf(value)! >= pesewasOf(total)!) ||
      expiresAt == null ||
      !expiresAt.isUtc ||
      !expiresAt.isAfter(DateTime.now())) {
    return null;
  }
  return (
    id: id,
    total: value,
    subtotal: subtotal,
    expiresAt: expiresAt.toLocal(),
    accepted: accepted,
  );
}

QuantityDeal? _deal(Json j) {
  final q = readMap(j['quantityDeal']);
  final n = q['minQuantity'];
  final percent = q['percent'];
  if (n is! int ||
      n < 2 ||
      n > 1000 ||
      percent is! num ||
      !percent.isFinite ||
      percent < 1 ||
      percent > 99) {
    return null;
  }
  return (minQuantity: n, percent: percent);
}

/// The exact lines both endpoints price. Personal notes and directions are
/// deliberately absent from a conversation about a cart.
String basketLines(CartState cart) => jsonEncode([
  for (final i in cart.items)
    {
      'productId': i.productId,
      'quantity': i.quantity,
      if (i.variants.isNotEmpty) 'variants': i.variants,
    },
]);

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
    this.cartOffer,
    this.quantityDeal,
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
  final CartOffer? cartOffer;
  final QuantityDeal? quantityDeal;

  bool get hasOffer => offers.isNotEmpty || cartOffer?.accepted == true;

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
      cartOffer: _offer(j),
      quantityDeal: _deal(j),
    );
  }
}

/// One question to the server. [items] is the basket as it would be ordered,
/// written out, so the same basket is asked about once.
typedef BasketAsk = ({
  String shop,
  String? owner,
  String items,
  String? code,
  CartOffer? selected,
});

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
      final items = jsonDecode(ask.items) as List;
      final res = await ref
          .read(apiClientProvider)
          .post('/storefront/${Uri.encodeComponent(ask.shop)}/basket', {
            'items': items,
            'promotionCode': ?ask.code,
            'cartOfferId': ?ask.selected?.id,
          });
      final body = readMap(jsonDecode(res.body));
      if (body['success'] != true || body['basket'] is! Map) {
        throw const FormatException('The basket was not counted.');
      }
      final basket = readMap(body['basket']);
      final price = BasketPrice.fromJson(basket);
      final selected = ask.selected;
      final offer = price.cartOffer;
      // A price alone cannot establish that the server counted this basket.
      // The storefront returns the product and quantity in request order.
      if (offer != null) {
        final lines = basket['lines'];
        if (lines is! List || lines.length != items.length) {
          throw const FormatException('The quoted basket changed.');
        }
        for (var i = 0; i < items.length; i++) {
          final line = readMap(lines[i]);
          final item = readMap(items[i]);
          if (line['productId'] != item['productId'] ||
              line['quantity'] != item['quantity'] ||
              line['problem'] != null) {
            throw const FormatException('The quoted items changed.');
          }
        }
      }
      if (selected != null) {
        if (ask.code != null ||
            price.code != null ||
            offer == null ||
            offer.id != selected.id ||
            !offer.accepted ||
            offer.total != selected.total ||
            offer.subtotal != selected.subtotal ||
            price.offers.isNotEmpty ||
            !offer.expiresAt.isAtSameMomentAs(selected.expiresAt) ||
            price.total != selected.total ||
            !price.canOrder ||
            !selected.expiresAt.isAfter(DateTime.now())) {
          throw const FormatException('This offer is no longer available.');
        }
      } else if (readMap(basket['cartOffer'])['accepted'] == true) {
        throw const FormatException('Review the offered price first.');
      }
      if (offer != null) {
        final duration = offer.expiresAt.difference(DateTime.now());
        // Expiry must not silently switch checkout to the ordinary price.
        final expiry = Timer(duration, () => ref.invalidateSelf());
        ref.onDispose(expiry.cancel);
      }
      return price;
    });
