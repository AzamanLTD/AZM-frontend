// lib/business_sales/sales_data.dart
// =============================================================================
// WHAT CAME IN, on one day or in seven, for whoever may see the money.
//
//   GET /business-os/finance/takings?date=YYYY-MM-DD&days=1|7
//
// Every kind of sale together: till, tables, orders, rooms, trips, invoices.
// The server adds it up; this page only shows it. Days are Ghana days, which
// are UTC days, whatever the clock of this phone says. A figure the server
// does not know is null here and a dash on the page.
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/services/api_client.dart';

/// The day it is in Ghana, as a date without a clock.
DateTime ghanaDay(DateTime now) {
  final at = now.toUtc();
  return DateTime.utc(at.year, at.month, at.day);
}

/// One line of a list: what it was, how much, and how often.
typedef SalesLine = ({String key, String amount, int? count});

/// One bar: from when, and how much. Null when that time has not come.
typedef SalesStep = ({DateTime at, int? pesewas});

/// Which way it went beside the time before.
enum SalesTurn { more, less, same }

@immutable
class Sales {
  const Sales({
    required this.last,
    required this.days,
    required this.running,
    required this.taken,
    required this.payments,
    required this.before,
    required this.parts,
    required this.methods,
    required this.steps,
    this.corrected,
    this.givenBack,
    this.spent,
    this.notInCedis = 0,
  });

  /// The day asked for, or the last of the seven.
  final DateTime last;
  final int days;

  /// It is not over yet, so [before] counts only up to the same moment.
  final bool running;
  final String? taken;
  final int? payments;

  /// The same weekday a week earlier, or the seven days before.
  final String? before;

  /// What was taken back now for sales of an earlier time. It is in [taken].
  final String? corrected;
  final String? givenBack;
  final String? spent;
  final List<SalesLine> parts;
  final List<SalesLine> methods;
  final List<SalesStep> steps;

  /// Payments kept in another currency, which are not added here.
  final int notInCedis;

  /// Null when one of the two is not known.
  ({SalesTurn turn, String by})? get beside {
    final now = pesewasOf(taken), then = pesewasOf(before);
    if (now == null || then == null) return null;
    return (
      turn: now == then
          ? SalesTurn.same
          : now > then
          ? SalesTurn.more
          : SalesTurn.less,
      by: fromPesewas((now - then).abs()),
    );
  }

  /// Nothing at all happened with money.
  bool get nothing =>
      payments == 0 &&
      parts.isEmpty &&
      [taken, givenBack, spent].every((a) => (pesewasOf(a) ?? 0) == 0);

  static List<SalesLine> _lines(Object? v, String name) => [
    for (final row in readList(v, (j) => j))
      if ((readText(row[name]), readSigned(row['amountGhs'])) case (
        final key?,
        final amount?,
      ))
        (key: key, amount: amount, count: readInt(row['count'])),
  ];

  static Sales read(Json body) {
    final j = readMap(body['takings']);
    final last = DateTime.tryParse('${j['to']}T00:00:00Z');
    final days = readInt(j['days']);
    if (last == null || (days != 1 && days != 7)) {
      throw const FormatException('The sales could not be read.');
    }
    return Sales(
      last: last,
      days: days!,
      running: j['inProgress'] == true,
      taken: readSigned(j['takenGhs']),
      payments: readInt(j['payments']),
      before: readSigned(readMap(j['before'])['takenGhs']),
      corrected: readSigned(j['correctedGhs']),
      givenBack: readSigned(j['givenBackGhs']),
      spent: readSigned(j['spentGhs']),
      parts: _lines(j['parts'], 'kind'),
      methods: _lines(j['methods'], 'method'),
      steps: [
        for (final row in readList(j['steps'], (s) => s))
          if (DateTime.tryParse('${row['at']}') case final at?)
            (at: at.toUtc(), pesewas: pesewasOf(readSigned(row['amountGhs']))),
      ],
      notInCedis: readInt(j['notInCedis']) ?? 0,
    );
  }
}

/// Which business, which day, and how many days up to it.
typedef SalesOf = ({String business, DateTime day, int days});

final salesProvider = FutureProvider.autoDispose.family<Sales, SalesOf>((
  ref,
  of,
) async {
  final api = BusinessApi(ref.watch(apiClientProvider), of.business);
  return Sales.read(
    await api.read(
      '/business-os/finance/takings'
      '?date=${DateFormat('yyyy-MM-dd').format(of.day)}&days=${of.days}',
    ),
  );
});
