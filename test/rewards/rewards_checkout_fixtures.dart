// The exact JSON the backend sends for the checkout routes
// (GET .../quote, POST .../apply, DELETE .../apply), as written by
// services/storeRewards/redemptionService.js and checkoutService.js.

import 'package:azaman/rewards/rewards_models.dart';

Map<String, dynamic> _reward() => {
  'id': 'rw1',
  'type': 'DISCOUNT_PERCENT',
  'title': '20% off your next order',
  'description': null,
  'percentOff': '20.00',
  'amountOffCedi': null,
  'minSpendCedi': '50.00',
  'itemName': null,
  'productId': null,
  'bundleItems': null,
  'bundlePriceCedi': null,
};

/// GET /store-rewards/me/grants/:id/quote?orderId= -> { success, quote }.
Map<String, dynamic> quoteJson({
  bool applicable = true,
  String? reason,
  bool? applied,
  String? orderTotal = '100.00',
  String? discount = '20.00',
  String? totalAfter = '80.00',
}) => {
  'grantId': 'g1',
  'orderId': 'ord-1',
  'orderRef': 'ORD-1A2B',
  'currency': 'GHS',
  'applicable': applicable,
  'reason': reason,
  if (applied != null) 'applied': applied,
  'orderTotalCedi': orderTotal,
  'discountCedi': discount,
  'totalAfterCedi': totalAfter,
  'minSpendCedi': '50.00',
  'expiresAt': '2026-12-18T12:00:00.000Z',
  'reward': _reward(),
};

VoucherQuote quoteFromJson(Map<String, dynamic> json) =>
    VoucherQuote.fromJson(json)!;

/// POST .../apply -> 201 { success, applied }.
Map<String, dynamic> appliedJson({
  String discount = '20.00',
  String before = '100.00',
  String total = '80.00',
  String? fee = '0.80',
  bool replayed = false,
}) => {
  'grantId': 'g1',
  'orderId': 'ord-1',
  'orderRef': 'ORD-1A2B',
  'applied': true,
  'replayed': replayed,
  'currency': 'GHS',
  'discountCedi': discount,
  'orderTotalBeforeCedi': before,
  'orderTotalCedi': total,
  'escrowFeeCedi': fee,
  'appliedAt': '2026-12-15T12:00:00.000Z',
  'status': 'RESERVED',
  'reward': _reward(),
};

/// DELETE .../apply -> 200 { success, released }.
Map<String, dynamic> releasedJson({
  String total = '100.00',
  String? fee = '1.00',
}) => {
  'grantId': 'g1',
  'orderId': 'ord-1',
  'applied': false,
  'orderTotalCedi': total,
  'escrowFeeCedi': fee,
};
