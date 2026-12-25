// lib/business_money/money_data.dart
// =============================================================================
// THE MONEY OF ONE MONTH, and what it went to, for whoever may see it.
//
//   GET    /business-os/finance/month?month=YYYY-MM         in, out, left
//   GET    /business-os/finance/spending?month=&after=      what went out
//   POST   /business-os/finance/spending                    one written down
//   DELETE /business-os/finance/spending/:id                taken back
//   GET, POST /business-os/finance/spending/:id/photo       its paper
//
// The server adds up; this page only shows. What is left is what came in less
// what went out, never what an account holds. Months are Ghana's, which are
// UTC's, whatever the clock of this phone says.
//
// Writing down is sent with an id of its own: a second try after a lost answer
// is the same expense, never another one. A paper is private: it is asked for
// when somebody looks, and never kept on the phone.
// =============================================================================

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/receipt_request.dart';

/// "2026-12", for the month [at] stands in.
String monthKey(DateTime at) => DateFormat('yyyy-MM').format(at);

typedef InOut = ({String? came, String? went, String? left});
typedef SpentOn = ({String name, String amount});

@immutable
class MonthMoney {
  const MonthMoney({
    required this.running,
    required this.now,
    required this.before,
    required this.spentOn,
    this.notInCedis = 0,
  });

  /// It is not over yet, so [before] counts only up to the same moment.
  final bool running;
  final InOut now;

  /// The month before.
  final InOut before;
  final List<SpentOn> spentOn;
  final int notInCedis;

  static InOut _of(Json j) => (
    came: readSigned(j['inGhs']),
    went: readSigned(j['outGhs']),
    left: readSigned(j['leftGhs']),
  );

  static MonthMoney read(Json body) {
    final j = readMap(body['money']);
    if (readText(j['month']) == null) {
      throw const FormatException('The money could not be read.');
    }
    return MonthMoney(
      running: j['inProgress'] == true,
      now: _of(j),
      before: _of(readMap(j['before'])),
      spentOn: [
        for (final row in readList(j['spentOn'], (r) => r))
          if ((readText(row['name']), readSigned(row['amountGhs'])) case (
            final name?,
            final amount?,
          ))
            (name: name, amount: amount),
      ],
      notInCedis: readInt(j['notInCedis']) ?? 0,
    );
  }
}

@immutable
class Expense {
  const Expense({
    required this.id,
    required this.at,
    required this.name,
    required this.amount,
    this.note,
    this.by,
    this.byHand = false,
    this.hasPhoto = false,
    this.takenBack = false,
  });

  final String id;

  /// In Ghana, where the day was written down.
  final DateTime at;
  final String name;
  final String? amount;
  final String? note;

  /// Who wrote it down, when somebody did.
  final String? by;
  final bool byHand;
  final bool hasPhoto;
  final bool takenBack;

  static Expense? read(Json j) {
    final id = readText(j['id']);
    final at = DateTime.tryParse('${j['at']}')?.toUtc();
    if (id == null || at == null) return null;
    return Expense(
      id: id,
      at: at,
      name: readText(j['name']) ?? 'Expense',
      amount: readSigned(j['amountGhs']),
      note: readText(j['note']),
      by: readText(j['by']),
      byHand: j['byHand'] == true,
      hasPhoto: j['hasPhoto'] == true,
      takenBack: j['takenBack'] == true,
    );
  }
}

/// What money can go to, as the server names it.
typedef SpendKind = ({String key, String name});

typedef Spending = ({List<Expense> all, List<SpendKind> kinds, bool more});

/// What is asked of the server for one new expense.
@immutable
class NewExpense {
  const NewExpense({
    required this.localId,
    required this.amount,
    required this.kind,
    required this.day,
    this.note,
  });

  final String localId;
  final String amount;
  final String kind;
  final DateTime day;
  final String? note;
}

class MoneyApi extends BusinessApi {
  MoneyApi(super.client, super.businessId);

  static const _spending = '/business-os/finance/spending';
  String _photo(String id) => '$_spending/${inPath(id)}/photo';

  Future<MonthMoney> month(DateTime of) async => MonthMoney.read(
    await read('/business-os/finance/month?month=${monthKey(of)}'),
  );

  Future<Spending> spending(DateTime of, {String? after}) async {
    final body = await read(
      '$_spending?month=${monthKey(of)}'
      '${after == null ? '' : '&after=${Uri.encodeQueryComponent(after)}'}',
    );
    return (
      all: [...readList(body['spending'], Expense.read).nonNulls],
      kinds: [
        for (final k in readList(body['kinds'], (k) => k))
          if ((readText(k['key']), readText(k['name'])) case (
            final key?,
            final name?,
          ))
            (key: key, name: name),
      ],
      more: body['more'] == true,
    );
  }

  /// What the server wrote down, which is the first try when this is a second.
  Future<Expense> write(NewExpense e) async {
    final body = await post(_spending, {
      'localId': e.localId,
      'amountGhs': e.amount,
      'kind': e.kind,
      'date': DateFormat('yyyy-MM-dd').format(e.day),
      'note': ?e.note,
    });
    return Expense.read(readMap(body['expense'])) ??
        (throw const FormatException('The server did not confirm this.'));
  }

  Future<void> takeBack(String id) => remove('$_spending/${inPath(id)}');

  Future<void> sendPhoto(String id, Uint8List bytes) async {
    final subtype = receiptSubtype(bytes);
    if (subtype == null) {
      throw const FormatException('Choose a JPEG or PNG picture up to 3 MB.');
    }
    final path = _photo(id);
    confirmed(
      await client.multipart(
        path,
        ReceiptRequest(
          Uri.parse('${ApiClient.baseUrl}$path'),
          bytes,
          subtype,
          field: 'photo',
        )..headers.addAll(headers ?? const {}),
      ),
    );
  }

  Future<Uint8List> photo(String id) async {
    final bytes = base64Decode('${(await read(_photo(id)))['image'] ?? ''}');
    if (receiptSubtype(bytes) == null) {
      throw const FormatException('The picture could not be read.');
    }
    return bytes;
  }
}

final moneyApiProvider = Provider.autoDispose.family<MoneyApi, String>(
  (ref, id) => MoneyApi(ref.watch(apiClientProvider), id),
);

/// Which business, and the first day of which month.
typedef MonthOf = ({String business, DateTime month});

final monthMoneyProvider = FutureProvider.autoDispose
    .family<MonthMoney, MonthOf>(
      (ref, of) => ref.watch(moneyApiProvider(of.business)).month(of.month),
    );

/// The newest of a month.
final spendingProvider = FutureProvider.autoDispose.family<Spending, MonthOf>(
  (ref, of) => ref.watch(moneyApiProvider(of.business)).spending(of.month),
);

/// Kept only while somebody looks at it.
final expensePhotoProvider = FutureProvider.autoDispose
    .family<Uint8List, ({String business, String expense})>(
      (ref, of) => ref.watch(moneyApiProvider(of.business)).photo(of.expense),
    );
