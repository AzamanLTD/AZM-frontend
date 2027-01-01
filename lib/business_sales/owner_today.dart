import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_sales/sales_data.dart';
import 'package:azaman/business_place/place_data.dart' show branchesProvider;
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;

/// The ledger and receipt check share the server's single snapshot. A receipt
/// verifies a posting. Adding its amount to takings would count it twice.
class OwnerDay {
  OwnerDay(this.sales, this.asOf, this.testing, this.outlets);
  final Sales sales;
  final DateTime asOf;
  final bool testing;
  final List<OutletReview> outlets;

  factory OwnerDay.read(Json response, DateTime day) {
    final raw = readMap(response['takings']);
    final sales = Sales.read(response);
    final at = DateTime.tryParse('${raw['asOf']}');
    final rows = raw['receiptReview'];
    if (raw['currency'] != 'GHS' ||
        sales.days != 1 ||
        sales.last != day ||
        at == null ||
        !at.isUtc ||
        raw['testing'] is! bool ||
        rows is! List) {
      throw const FormatException('Daily statement unavailable.');
    }
    return OwnerDay(sales, at, raw['testing'] as bool, [
      for (final row in rows) OutletReview.read(readMap(row)),
    ]);
  }
}

typedef ReceiptTotal = ({int count, String amount});

class OutletReview {
  OutletReview(
    this.outlet,
    this.waiting,
    this.problem,
    this.unmatched,
    this.confirmed,
  );
  final String? outlet;
  final ReceiptTotal waiting, problem, unmatched, confirmed;
  factory OutletReview.read(Json data) {
    ReceiptTotal total(String key) {
      final group = readMap(data[key]);
      final count = group['count'];
      final amount = readCedis(group['amountGhs']);
      if (count is! int || count < 0 || amount == null) {
        throw const FormatException('Incomplete receipt check.');
      }
      return (count: count, amount: amount);
    }

    final confirmed = total('confirmed');
    final unmatched = total('unmatchedBills');
    if (unmatched.count > confirmed.count) {
      throw const FormatException('Invalid receipt comparison.');
    }
    return OutletReview(
      readText(data['outlet']),
      total('waiting'),
      total('problem'),
      unmatched,
      confirmed,
    );
  }
}

final ownerDayProvider = FutureProvider.autoDispose.family<OwnerDay, String>((
  ref,
  business,
) async {
  final user = ref.watch(authProvider.select((a) => a.user?.id));
  if (user == null || business.trim().isEmpty) {
    throw StateError('Missing owner');
  }
  final now = ref.watch(azClockProvider)();
  final day = ghanaDay(now);
  // An owner may leave the desk open during an overnight shift.
  final midnight = day.add(const Duration(days: 1));
  final rollover = Timer(midnight.difference(now), () => ref.invalidateSelf());
  ref.onDispose(rollover.cancel);
  final date = day.toIso8601String().substring(0, 10);
  final api = BusinessApi(ref.watch(apiClientProvider), business);
  final data = await api.read(
    '/business-os/finance/takings?date=$date&days=1&reconcile=1',
  );
  return OwnerDay.read(data, day);
});

/// Only mount on the signed-in owner's desk. The server independently
/// verifies ownership and finance access before reading any outlet.
class OwnerToday extends ConsumerStatefulWidget {
  const OwnerToday({super.key, required this.business, required this.owner});
  final String business;
  final int owner;
  @override
  ConsumerState<OwnerToday> createState() => _OwnerTodayState();
}

class _OwnerTodayState extends ConsumerState<OwnerToday> {
  bool details = false;
  late final AppLifecycleListener lifecycle;
  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(
      onResume: () {
        if (mounted) ref.invalidate(ownerDayProvider(widget.business));
      },
    );
  }

  @override
  void dispose() {
    lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final id = ref.watch(authProvider.select((a) => a.user?.id));
    if (id != widget.owner.toString() || widget.owner <= 0) {
      return const SizedBox.shrink();
    }
    final colors = ref.watch(themeProvider).colors;
    final provider = ownerDayProvider(widget.business);
    final value = ref.watch(provider).unwrapPrevious();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Material(
        color: colors.card,
        borderRadius: BorderRadius.circular(20),
        child: value.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(18),
            child: Text('Checking today’s figures…'),
          ),
          error: (_, _) => TextButton(
            onPressed: () => ref.invalidate(provider),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            child: const Text('Daily figures unavailable. Retry'),
          ),
          data: (day) {
            final s = day.sales;
            // Resolve the branch only on expansion. Closed outlets can still
            // have receipts, so retain their historical labels too.
            final names = <String, String>{};
            if (details && day.outlets.any((row) => row.outlet != null)) {
              final branches = ref
                  .watch(branchesProvider(widget.business))
                  .unwrapPrevious()
                  .asData
                  ?.value;
              for (final branch in branches ?? const []) {
                names[branch.id] = branch.name;
              }
            }
            final stamp = DateFormat('d MMM, HH:mm').format(day.asOf);
            Widget line(String label, String? amount) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                children: [
                  Text(label, style: TextStyle(color: colors.textSecondary)),
                  Text(
                    signedCedis(amount),
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            );
            Widget receipt(String label, ReceiptTotal total) =>
                line('$label (${total.count})', total.amount);
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    day.testing ? 'Test figures · $stamp GMT' : '$stamp GMT',
                    style: TextStyle(color: colors.textSecondary),
                  ),
                  line('Recorded sales', s.taken),
                  line('Expenses', s.spent),
                  line('Refunds', s.givenBack),
                  if (s.notInCedis > 0)
                    Text('Excludes ${s.notInCedis} non-cedi entries.'),
                  if (day.outlets.isNotEmpty) ...[
                    TextButton.icon(
                      key: const ValueKey('owner-review'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () => setState(() => details = !details),
                      icon: Icon(
                        details
                            ? HugeIconsStroke.arrowUp01
                            : HugeIconsStroke.arrowDown01,
                        size: 18,
                      ),
                      label: Text(
                        details
                            ? 'Hide receipt checks'
                            : 'Check receipts by outlet',
                      ),
                    ),
                    if (details) ...[
                      const Text(
                        'Bills updated today. Pending and disputed amounts are not sales.',
                      ),
                      for (final row in day.outlets) ...[
                        const Divider(),
                        Text(
                          row.outlet == null
                              ? 'No outlet assigned'
                              : names[row.outlet] ?? 'Outlet —',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                        receipt('Confirmed', row.confirmed),
                        receipt('Awaiting review', row.waiting),
                        receipt('Disputed', row.problem),
                        if (row.unmatched.count > 0)
                          receipt('Confirmed without a match', row.unmatched),
                      ],
                    ],
                  ],
                  TextButton(
                    onPressed: () =>
                        context.push(AzRoutes.businessSales(widget.business)),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    child: const Text('View sales breakdown'),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
