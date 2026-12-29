import 'dart:async';
import 'dart:convert';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Only unconditional, automatic rules can be advertised on the shelf.
/// Checkout still compares the available discounts for the exact cart.
({String copy, DateTime until})? quantityTerms(Object? body, DateTime now) {
  if (body is! Map || body['success'] != true || body['promotions'] is! List) {
    return null;
  }
  final tiers = <int, double>{};
  DateTime? until;
  for (final p in body['promotions'] as List) {
    if (p is! Map ||
        p['scope'] != 'MIN_QUANTITY' ||
        p['discountType'] != 'PERCENT' ||
        p['automatic'] != true ||
        p['code'] != null ||
        p['minSpendGhs'] != null ||
        p['perCustomerLimit'] != null ||
        p['applicableProductIds'] is! List ||
        (p['applicableProductIds'] as List).isNotEmpty) {
      continue;
    }
    final count = p['buyQuantity'];
    final pct = double.tryParse('${p['discountValue']}');
    final start = DateTime.tryParse('${p['startDate']}');
    final end = DateTime.tryParse('${p['endDate']}');
    if (count is! int ||
        count < 2 ||
        count > 1000 ||
        pct == null ||
        !pct.isFinite ||
        pct < 1 ||
        pct > 99 ||
        start == null ||
        start.isAfter(now) ||
        end == null ||
        !end.isAfter(now)) {
      continue;
    }
    if (until == null || end.isBefore(until)) until = end;
    if (pct > (tiers[count] ?? 0)) tiers[count] = pct;
  }
  if (until == null) return null;
  final labels = <String>[];
  var best = 0.0;
  for (final count in tiers.keys.toList()..sort()) {
    final pct = tiers[count]!;
    if (pct <= best) continue;
    best = pct;
    labels.add('${pct == pct.round() ? pct.round() : pct}% off $count+ items');
    if (labels.length == 3) break;
  }
  return (copy: labels.join('  ·  '), until: until);
}

final _deals = FutureProvider.autoDispose.family<String?, String>((
  ref,
  bizId,
) async {
  var disposed = false;
  Timer? timer;
  ref.onDispose(() {
    disposed = true;
    timer?.cancel();
  });
  try {
    final response = await ref
        .watch(apiClientProvider)
        .get('/business/${Uri.encodeComponent(bizId)}/promotions');
    if (disposed || response.statusCode != 200) return null;
    final now = DateTime.now();
    final deal = quantityTerms(jsonDecode(response.body), now);
    if (deal == null) return null;
    final remaining = deal.until.difference(now);
    const maxWait = Duration(hours: 6);
    timer = Timer(
      remaining < maxWait ? remaining : maxWait,
      ref.invalidateSelf,
    );
    return deal.copy;
  } catch (_) {
    // A store should still open if its optional promotions are unavailable.
    return null;
  }
});

class CartDeals extends ConsumerWidget {
  const CartDeals({super.key, required this.bizId, required this.color});
  final String bizId;
  final Color color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(moneyAccessProvider.select((m) => m.canViewMoney))) {
      return const SizedBox.shrink();
    }
    final deals = ref.watch(_deals(bizId));
    final text = deals.asData?.value;
    if (deals.isLoading || text == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Text(
        text,
        style: TextStyle(color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}
