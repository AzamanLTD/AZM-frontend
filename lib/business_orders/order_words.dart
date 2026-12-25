// lib/business_orders/order_words.dart
// How the shop says what happened to an order, and when.

import 'package:flutter/widgets.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/marketplace/shop/shop_order_parts.dart';

extension Said on String {
  /// Null instead of nothing, for a line that may be left out.
  String? get ifSaid => trim().isEmpty ? null : this;
}

/// "Placed" is the customer's word; for the shop it is new.
String stageForShop(ShopOrderView o) => o.stage == null || o.stage == 'PLACED'
    ? 'New order'
    : shopStageWord(o.stage);

String eventWords(ShopOrderEvent e) => switch (e.step) {
  'TAKEN_BACK' => 'Taken back to “${shopStageWord(e.backTo)}”',
  'CANCELLED' => 'Cancelled',
  final step => shopStageWord(step),
};

IconData eventIcon(String step) => switch (step) {
  'TAKEN_BACK' => HugeIconsStroke.arrowTurnBackward,
  'CANCELLED' => HugeIconsStroke.cancelCircle,
  'OUT_FOR_DELIVERY' => HugeIconsStroke.deliveryTruck01,
  'HANDED_OVER' => HugeIconsStroke.checkmarkCircle02,
  _ => HugeIconsStroke.tick02,
};

/// "14:05", "Yesterday, 14:05" or "3 Dec, 14:05".
String? whenWords(DateTime? at, {DateTime? now}) {
  if (at == null) return null;
  String two(int n) => '$n'.padLeft(2, '0');
  final time = '${two(at.hour)}:${two(at.minute)}';
  final today = now ?? DateTime.now();
  final days = DateTime(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime(at.year, at.month, at.day)).inDays;
  if (days == 0) return time;
  if (days == 1) return 'Yesterday, $time';
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${at.day} ${months[at.month - 1]}, $time';
}
