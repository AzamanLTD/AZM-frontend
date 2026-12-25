// lib/business_sales/dishes_screen.dart
// =============================================================================
// DISHES AND TABLES: what a restaurant sells most and least, how long a table
// is taken, and what each waiter served, for the days the Sales page showed.
//
//   GET /dine-in/reports?from=&to=
//
// Paid table bills only, in cedis. A bill kept in another currency is counted
// apart and never converted; a figure the server cannot give is a dash.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_sales/sales_data.dart' show SalesOf;
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// A dish. [sales] is null when part of it had no price.
typedef DishLine = ({String name, int sold, String? sales});
typedef WaiterLine = ({String? name, int bills, int guests, String? sales});

@immutable
class TableReport {
  const TableReport({
    required this.bills,
    required this.guests,
    required this.most,
    required this.least,
    required this.waiters,
    this.perBill,
    this.tables,
    this.perTable,
    this.minutes,
    this.notInCedis = 0,
    this.cut = false,
  });

  final int bills;
  final int guests;
  final String? perBill;
  final List<DishLine> most;
  final List<DishLine> least;
  final List<WaiterLine> waiters;

  final int? tables;

  /// Bills for each table, on average.
  final num? perTable;

  /// From sitting down to paying, on average.
  final int? minutes;
  final int notInCedis;

  /// There were more bills than the server adds up at once.
  final bool cut;

  static List<DishLine> _dishes(Object? v) => readList(
    v,
    (j) => (
      name: readText(j['name']) ?? '—',
      sold: readInt(j['quantity']) ?? 0,
      sales: (readInt(j['unpricedQuantity']) ?? 0) > 0
          ? null
          : readCedis(j['salesGhs']),
    ),
  );

  static TableReport read(Json body) {
    final j = readMap(body['report']);
    final bills = readInt(j['bills']), guests = readInt(j['covers']);
    if (bills == null || guests == null) {
      throw const FormatException('The report could not be read.');
    }
    final turns = readMap(j['turns']), sellers = readMap(j['sellers']);
    return TableReport(
      bills: bills,
      guests: guests,
      perBill: readCedis(j['averageBillGhs']),
      most: _dishes(sellers['best']),
      least: _dishes(sellers['worst']),
      waiters: readList(
        j['waiters'],
        (w) => (
          name: w['userId'] == null ? 'No waiter' : readText(w['name']),
          bills: readInt(w['bills']) ?? 0,
          guests: readInt(w['covers']) ?? 0,
          sales: (readInt(w['billsWithoutCediAmount']) ?? 0) > 0
              ? null
              : readCedis(w['salesGhs']),
        ),
      ),
      tables: readInt(turns['tables']),
      perTable: turns['perTable'] is num ? turns['perTable'] as num : null,
      minutes: readInt(turns['averageMinutes']),
      notInCedis: readInt(j['billsNotInCedi']) ?? 0,
      cut: j['truncated'] == true,
    );
  }
}

final tableReportProvider = FutureProvider.autoDispose
    .family<TableReport, SalesOf>((ref, of) async {
      final api = BusinessApi(ref.watch(apiClientProvider), of.business);
      final from = of.day.subtract(Duration(days: of.days - 1));
      final to = of.day.add(const Duration(days: 1));
      return TableReport.read(
        await api.read(
          '/dine-in/reports?from=${from.toIso8601String()}'
          '&to=${to.toIso8601String()}',
        ),
      );
    });

class DishesScreen extends ConsumerWidget {
  const DishesScreen({super.key, required this.of, required this.days});

  final SalesOf of;

  /// The days in words, as the Sales page said them.
  final String days;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final report = ref.watch(tableReportProvider(of));
    Future<void> refresh() async {
      ref.invalidate(tableReportProvider(of));
      try {
        await ref.read(tableReportProvider(of).future);
      } catch (_) {
        // The page says it.
      }
    }

    return SettingsPage(
      title: 'Dishes and tables',
      onRefresh: refresh,
      upper: (context, tone, look) => _upper(tone, look, report.valueOrNull),
      lower: (context, tone, look) => report.when(
        skipLoadingOnRefresh: true,
        skipError: true,
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 60),
          child: Center(child: AzTurning(size: 26)),
        ),
        error: (e, _) => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: SettingsProblem(
            tone: tone,
            text: plainError(e),
            onRetry: refresh,
          ),
        ),
        data: (r) => _lists(tone, look, r),
      ),
    );
  }

  Widget _upper(AzTwoTone tone, SettingsLook look, TableReport? r) => Column(
    children: [
      Text(
        days,
        style: TextStyle(
          color: tone.upper.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 4),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          r == null ? '—' : _many(r.guests, 'guest'),
          key: const ValueKey('dishes-guests'),
          semanticsLabel: r == null ? 'Not known' : null,
          style: TextStyle(
            color: tone.upper.textPrimary,
            fontSize: 34,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      const SizedBox(height: 2),
      Text(
        r == null
            ? ' '
            : [
                _many(r.bills, 'bill'),
                if (r.perBill != null) '${cedis(r.perBill)} a bill',
              ].join(', '),
        key: const ValueKey('dishes-bills'),
        textAlign: TextAlign.center,
        style: TextStyle(color: look.upperQuietInk, fontSize: 14),
      ),
    ],
  );

  Widget _lists(AzTwoTone tone, SettingsLook look, TableReport r) {
    List<Widget> dishes(String key, String title, List<DishLine> all) => [
      if (all.isNotEmpty) ...[
        SettingsGroupTitle(title, look: look),
        SettingsCard(
          key: ValueKey(key),
          tone: tone,
          children: [
            for (final d in all)
              SettingsRow(
                look: look,
                icon: HugeIconsStroke.restaurant01,
                title: d.name,
                subtitle: d.sold == 0 ? 'Not ordered' : '${d.sold} sold',
                value: d.sold == 0 ? null : cedis(d.sales),
              ),
          ],
        ),
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (r.bills == 0)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: SettingsNote('No table has paid a bill.', look: look),
          )
        else ...[
          ...dishes('sells-most', 'Sells most', r.most),
          ...dishes('sells-least', 'Sells least', r.least),
          if ((r.tables ?? 0) > 0) ...[
            SettingsGroupTitle('Tables', look: look),
            SettingsCard(
              tone: tone,
              children: [
                SettingsRow(
                  look: look,
                  icon: HugeIconsStroke.clock01,
                  title: 'A table is taken for',
                  value: _long(r.minutes),
                ),
                SettingsRow(
                  look: look,
                  icon: HugeIconsStroke.restaurantTable,
                  title: 'Bills for each table',
                  value: r.perTable == null ? '—' : _short(r.perTable!),
                ),
              ],
            ),
          ],
          if (r.waiters.isNotEmpty) ...[
            SettingsGroupTitle('Waiters', look: look),
            SettingsCard(
              tone: tone,
              children: [
                for (final w in r.waiters)
                  SettingsRow(
                    look: look,
                    icon: HugeIconsStroke.user,
                    title: w.name ?? '—',
                    subtitle:
                        '${_many(w.bills, 'bill')}, ${_many(w.guests, 'guest')}',
                    value: cedis(w.sales),
                  ),
              ],
            ),
          ],
        ],
        if (r.notInCedis > 0)
          SettingsNote(
            '${_many(r.notInCedis, 'bill')} not written in cedis '
            '${r.notInCedis == 1 ? 'is' : 'are'} not counted here.',
            look: look,
          ),
        if (r.cut)
          SettingsNote(
            'There were more bills than can be added up at once. Choose fewer '
            'days.',
            look: look,
          ),
        const SizedBox(height: 12),
      ],
    );
  }
}

String _many(int n, String one) => n == 1 ? '1 $one' : '$n ${one}s';

String _short(num n) =>
    n == n.roundToDouble() ? '${n.round()}' : n.toStringAsFixed(1);

String _long(int? minutes) => switch (minutes) {
  null => '—',
  < 60 => '$minutes min',
  _ => '${minutes ~/ 60} h ${minutes % 60} min',
};
