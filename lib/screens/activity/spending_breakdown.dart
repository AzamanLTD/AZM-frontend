// =============================================================================
// AZAMAN — spending breakdown (honest, cedi first, loaded records only)
//
// Everything on the Spending page is built here from completed outgoing
// records the Activity list has loaded. A figure is only given when every
// record behind it has a recorded cedi value; otherwise it is null and the
// page shows "—". Older records that have not been loaded make a figure
// "so far", never a total, and never a comparison.
// =============================================================================

import 'package:azaman/screens/activity/activity_entry.dart';

/// One kind of outgoing money and what it added up to this month.
class SpendingLine {
  const SpendingLine({
    required this.rawType,
    required this.label,
    required this.ghs,
    required this.share,
  });

  final String rawType;
  final String label;

  /// Cedi spent on this kind this month, null when a record lacks its figure.
  final double? ghs;

  /// 0..1 of the known month total, null when [ghs] or the total is unknown.
  final double? share;
}

class SpendingBreakdown {
  const SpendingBreakdown({
    required this.spent,
    required this.received,
    required this.lastMonthSpent,
    required this.lines,
    required this.weeks,
    required this.weekLabels,
    required this.partial,
    required this.counted,
  });

  /// Cedi spent this month, or null when not every record has its figure.
  final double? spent;
  final double? received;

  /// Cedi spent last month. Null unless the loaded records reach back past
  /// the start of last month (or there is nothing older to load).
  final double? lastMonthSpent;

  final List<SpendingLine> lines;

  /// Cedi spent in each of the last eight weeks (Monday start), oldest first;
  /// null for a week whose figures are not all known.
  final List<double?> weeks;
  final List<String> weekLabels;

  /// True when older records exist that have not been loaded.
  final bool partial;

  /// Records this month's figures are built from.
  final int counted;

  bool get hasSpend => lines.isNotEmpty;

  /// Whole cedi difference against last month, or null when either side is
  /// unknown. Positive means more was spent this month.
  double? get changeFromLastMonth {
    final a = spent;
    final b = lastMonthSpent;
    if (a == null || b == null) return null;
    return a - b;
  }

  static DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

  static SpendingBreakdown from(
    List<ActivityEntry> entries, {
    required bool hasMore,
    DateTime? now,
  }) {
    final n = now ?? DateTime.now();
    final monthStart = DateTime(n.year, n.month);
    final lastStart = DateTime(n.year, n.month - 1);
    final monday = _day(n).subtract(Duration(days: n.weekday - 1));
    final weekStarts = [
      for (var i = 7; i >= 0; i--) monday.subtract(Duration(days: 7 * i)),
    ];

    DateTime? oldest;
    for (final e in entries) {
      final at = e.record.createdAt.toLocal();
      if (oldest == null || at.isBefore(oldest)) oldest = at;
    }
    final reachesLastMonth =
        !hasMore || (oldest != null && oldest.isBefore(lastStart));

    double spent = 0, received = 0, last = 0;
    var spentUnknown = false, receivedUnknown = false, lastUnknown = false;
    var spentAny = false, receivedAny = false, lastAny = false;
    var counted = 0;
    final byType = <String, double>{};
    final byTypeUnknown = <String>{};
    final weeks = List<double>.filled(8, 0);
    final weeksUnknown = List<bool>.filled(8, false);

    for (final e in entries) {
      if (e.status != ActivityStatus.completed) continue;
      final at = e.record.createdAt.toLocal();
      final v = e.ghs;
      if (!at.isBefore(monthStart)) {
        counted++;
        if (e.outbound) {
          final t = e.record.rawType.toUpperCase();
          if (v == null) {
            spentUnknown = true;
            byTypeUnknown.add(t);
          } else {
            spent += v;
            spentAny = true;
            byType[t] = (byType[t] ?? 0) + v;
          }
        } else {
          if (v == null) {
            receivedUnknown = true;
          } else {
            received += v;
            receivedAny = true;
          }
        }
      } else if (!at.isBefore(lastStart) && e.outbound) {
        if (v == null) {
          lastUnknown = true;
        } else {
          last += v;
          lastAny = true;
        }
      }
      if (e.outbound) {
        for (var i = weekStarts.length - 1; i >= 0; i--) {
          if (!at.isBefore(weekStarts[i])) {
            if (v == null) {
              weeksUnknown[i] = true;
            } else {
              weeks[i] += v;
            }
            break;
          }
        }
      }
    }

    final knownTotal = spentUnknown ? null : spent;
    final types = {...byType.keys, ...byTypeUnknown}.toList()
      ..sort((a, b) => (byType[b] ?? 0).compareTo(byType[a] ?? 0));
    final lines = [
      for (final t in types)
        SpendingLine(
          rawType: t,
          label: activityTypeLabel(t),
          ghs: byTypeUnknown.contains(t) ? null : byType[t],
          share:
              byTypeUnknown.contains(t) || knownTotal == null || knownTotal <= 0
              ? null
              : byType[t]! / knownTotal,
        ),
    ];

    final trueZero = !hasMore && entries.isNotEmpty;
    return SpendingBreakdown(
      spent: spentUnknown ? null : (spentAny ? spent : (trueZero ? 0 : null)),
      received: receivedUnknown
          ? null
          : (receivedAny ? received : (trueZero ? 0 : null)),
      lastMonthSpent: !reachesLastMonth || lastUnknown
          ? null
          : (lastAny ? last : (trueZero ? 0 : null)),
      lines: lines,
      weeks: [
        for (var i = 0; i < weeks.length; i++)
          weeksUnknown[i] ? null : weeks[i],
      ],
      weekLabels: [for (final d in weekStarts) '${d.day}/${d.month}'],
      partial: hasMore,
      counted: counted,
    );
  }
}
