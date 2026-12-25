// lib/business_invoices/invoice_data.dart
// =============================================================================
// WHAT PEOPLE OWE THIS BUSINESS, for whoever looks after its invoices.
//
//   GET    /business/invoices?status=&q=&cursor=        the list, newest first
//   GET    /business-os/invoices/stats                  what waits, what is late
//   GET    /business/invoices/:id                       one, and what may be done
//   GET    /business/invoices/people?q=                 who was served before
//   GET    /business/customers/lookup?azamanId=         somebody by their AZM-ID
//   POST   /business/invoices                           made, not sent yet
//   POST   /business/invoices/:id/send · remind · void
//   POST   /business/invoices/:id/mark-paid · undo-paid
//   POST   /business-os/invoices/:id/enable-recurring · disable-recurring
//
// Amounts are cedis. The server adds up, adds the tax and says what may be
// done; nothing here works that out again. Azaman moves no money here: "paid"
// is what the business says it was given.
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/services/api_client.dart';

enum InvoiceState {
  draft('DRAFT'),
  waiting('SENT'),
  paid('PAID'),
  cancelled('VOIDED'),
  other('');

  const InvoiceState(this.wire);
  final String wire;
}

/// How often an invoice makes the next one, as the server and as we say it.
const repeatWords = <String, String>{
  'DAILY': 'Every day',
  'WEEKLY': 'Every week',
  'MONTHLY': 'Every month',
  'QUARTERLY': 'Every three months',
  'YEARLY': 'Every year',
};

/// How somebody paid the business, as the server and as we say it.
const paidWords = <String, String>{
  'CASH': 'in cash',
  'MOMO': 'by MoMo',
  'BANK': 'by bank transfer',
};

@immutable
class Billed {
  const Billed({required this.id, required this.name, this.picture});

  final int id;
  final String name;
  final String? picture;

  static Billed? read(Json j) {
    final id = readInt(j['id']);
    if (id == null) return null;
    return Billed(
      id: id,
      name:
          readText(j['name']) ??
          readText(j['displayName']) ??
          readText(j['username']) ??
          '—',
      picture: readText(j['profilePictureUrl']),
    );
  }
}

/// A day with no time, the same in every place.
DateTime? readDay(Object? v) {
  final m = RegExp(r'^(\d{4})-(\d\d)-(\d\d)').firstMatch(readText(v) ?? '');
  return m == null
      ? null
      : DateTime.utc(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
}

@immutable
class Invoice {
  const Invoice({
    required this.id,
    required this.number,
    required this.state,
    this.who,
    this.total,
    this.payBy,
    this.madeAt,
    this.sentAt,
    this.paidAt,
    this.paidHow,
    this.repeats,
    this.nextAt,
  });

  final String id;
  final String number;
  final InvoiceState state;
  final Billed? who;

  /// Null for one that was not written in cedis.
  final String? total;
  final DateTime? payBy;
  final DateTime? madeAt;
  final DateTime? sentAt;
  final DateTime? paidAt;

  /// CASH, MOMO, BANK, or how else it was paid.
  final String? paidHow;

  /// A key of [repeatWords]; null when it is sent only once.
  final String? repeats;
  final DateTime? nextAt;

  String get name => who?.name ?? 'the customer';

  /// Whole days past the day to pay by; 0 when it is not late.
  int late(DateTime today) =>
      state != InvoiceState.waiting || payBy == null || !today.isAfter(payBy!)
      ? 0
      : today.difference(payBy!).inDays;

  /// Where it stands, in a few words.
  String words(DateTime today) {
    String on(DateTime at) => DateFormat(
      at.year == today.year ? 'EEE d MMM' : 'd MMM yyyy',
    ).format(at);
    return switch (state) {
      InvoiceState.draft => 'Not sent yet',
      InvoiceState.cancelled => 'Cancelled',
      InvoiceState.paid => paidAt == null ? 'Paid' : 'Paid ${on(paidAt!)}',
      InvoiceState.waiting => switch (late(today)) {
        1 => 'Late by 1 day',
        > 1 && final days => 'Late by $days days',
        _ when payBy == today => 'To pay today',
        _ when payBy != null => 'To pay by ${on(payBy!)}',
        _ when sentAt != null => 'Sent ${on(sentAt!)}',
        _ => 'Sent',
      },
      InvoiceState.other => '—',
    };
  }

  static Invoice? read(Json j) {
    final id = readText(j['id']);
    if (id == null) return null;
    final status = readText(j['status']);
    return Invoice(
      id: id,
      number: readText(j['invoiceRef']) ?? '—',
      state: InvoiceState.values.firstWhere(
        (s) => s.wire == status,
        orElse: () => InvoiceState.other,
      ),
      who: Billed.read(readMap(j['customer'])),
      total: j['currency'] == 'GHS' ? readCedis(j['billTotalGhs']) : null,
      payBy: readDay(j['dueDate']),
      madeAt: readTime(j['createdAt']),
      sentAt: readTime(j['sentAt']),
      paidAt: readTime(j['paidAt']),
      paidHow: readText(j['paymentMethod']),
      repeats: j['isRecurring'] == true
          ? readText(j['recurringInterval'])
          : null,
      nextAt: j['isRecurring'] == true
          ? readTime(j['recurringNextDate'])
          : null,
    );
  }
}

/// One line of an invoice that is made.
typedef InvoiceLine = ({String what, int count, String? each, String? total});

typedef InvoiceTax = ({String name, String? amount});

/// One invoice with everything on it, and what the server lets be done.
@immutable
class WholeInvoice {
  const WholeInvoice({
    required this.invoice,
    required this.lines,
    required this.taxes,
    this.note,
    this.canMark = false,
    this.canUndo = false,
    this.paidBy,
    this.paidNote,
    this.canRemind = false,
    this.remindedAt,
    this.toCheck = false,
  });

  final Invoice invoice;
  final List<InvoiceLine> lines;
  final List<InvoiceTax> taxes;
  final String? note;
  final bool canMark;
  final bool canUndo;

  /// Who wrote down that it was paid, and what they added.
  final String? paidBy;
  final String? paidNote;
  final bool canRemind;
  final DateTime? remindedAt;

  /// The customer says it is paid and somebody here has to look.
  final bool toCheck;

  static WholeInvoice? read(Json body) {
    final j = readMap(body['invoice']);
    final invoice = Invoice.read(j);
    if (invoice == null) return null;
    final paid = readMap(body['outsidePayment']);
    final recorded = readMap(paid['recorded']);
    final reminder = readMap(body['reminder']);
    return WholeInvoice(
      invoice: invoice,
      lines: readList(
        j['lineItems'],
        (l) => (
          what: readText(l['description']) ?? '—',
          count: readInt(l['quantity']) ?? 1,
          each: readCedis(l['unitPriceGhs']),
          total: readCedis(l['lineTotalGhs']),
        ),
      ),
      taxes: readList(
        j['taxLines'],
        (t) => (
          name: readText(t['name']) ?? 'Tax',
          amount: readCedis(t['computedAmountGhs']),
        ),
      ),
      note: readText(j['businessNote']),
      canMark: paid['canMark'] == true,
      canUndo: paid['canUndo'] == true,
      paidBy: readText(recorded['by']),
      paidNote: readText(recorded['note']),
      canRemind: reminder['can'] == true,
      remindedAt: readTime(reminder['lastAt']),
      toCheck: reminder['toCheck'] == true,
    );
  }
}

/// What is still to be paid.
typedef Waiting = ({int? count, String? amount, int? late, String? lateAmount});

typedef InvoicesPage = ({List<Invoice> all, String? next});

/// Something put on an invoice that is being made.
@immutable
class Charge {
  const Charge({required this.what, required this.count, required this.each});

  final String what;
  final int count;

  /// Cedis for one, with two decimals.
  final String each;

  int get pesewas => (pesewasOf(each) ?? 0) * count;
}

class InvoicesApi extends BusinessApi {
  InvoicesApi(super.client, String super.businessId);

  static String _at(String id, [String act = '']) =>
      '/business/invoices/${inPath(id)}${act.isEmpty ? '' : '/$act'}';

  Future<InvoicesPage> list(
    InvoiceState? state, {
    String word = '',
    String? after,
  }) async {
    final body = await read(
      Uri(
        path: '/business/invoices',
        queryParameters: {
          'limit': '20',
          'status': ?state?.wire,
          if (word.isNotEmpty) 'q': word,
          'cursor': ?after,
        },
      ).toString(),
    );
    return (
      all: [for (final i in readList(body['invoices'], Invoice.read)) ?i],
      next: body['hasMore'] == true ? readText(body['nextCursor']) : null,
    );
  }

  Future<Waiting> waiting() async {
    final stats = readMap((await read('/business-os/invoices/stats'))['stats']);
    final j = readMap(stats['waiting']);
    return (
      count: readInt(j['count']),
      amount: readCedis(j['ghs']),
      late: readInt(j['late']),
      lateAmount: readCedis(j['lateGhs']),
    );
  }

  Future<WholeInvoice> one(String id) async {
    final whole = WholeInvoice.read(await read(_at(id)));
    if (whole == null) throw const FormatException('No invoice came back.');
    return whole;
  }

  Future<List<Billed>> people(String word) async => [
    for (final p in readList(
      (await read(
        Uri(
          path: '/business/invoices/people',
          queryParameters: word.isEmpty ? null : {'q': word},
        ).toString(),
      ))['people'],
      Billed.read,
    ))
      ?p,
  ];

  /// Null when nobody has that AZM-ID.
  Future<Billed?> byId(String azamanId) async {
    try {
      return Billed.read(
        readMap(
          (await read(
            '/business/customers/lookup?azamanId='
            '${Uri.encodeQueryComponent(azamanId)}',
          ))['customer'],
        ),
      );
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// Made and not sent. The business's own tax is added by the server.
  Future<String> make({
    required int customer,
    required List<Charge> charges,
    required String once,
    DateTime? payBy,
    String note = '',
  }) async {
    final body = await post('/business/invoices', {
      'customerId': customer,
      'currency': 'GHS',
      'lineItems': [
        for (final c in charges)
          {'description': c.what, 'quantity': c.count, 'unitPrice': c.each},
      ],
      if (payBy != null) 'dueDate': DateFormat('yyyy-MM-dd').format(payBy),
      if (note.isNotEmpty) 'businessNote': note,
    }, once);
    final id = readText(readMap(body['invoice'])['id']);
    if (id == null) throw const FormatException('No invoice came back.');
    return id;
  }

  Future<void> send(String id) => post(_at(id, 'send'));
  Future<void> remind(String id) => post(_at(id, 'remind'));
  Future<void> cancel(String id) => post(_at(id, 'void'));

  Future<void> paid(String id, String how, {String note = ''}) => post(
    _at(id, 'mark-paid'),
    {'method': how, if (note.isNotEmpty) 'note': note},
  );

  Future<void> notPaid(String id) => post(_at(id, 'undo-paid'));

  /// [every] is a key of [repeatWords]; null stops it.
  Future<void> again(String id, String? every) => every == null
      ? post('/business-os/invoices/${inPath(id)}/disable-recurring')
      : post('/business-os/invoices/${inPath(id)}/enable-recurring', {
          'interval': every,
        });
}

final invoicesApiProvider = Provider.autoDispose.family<InvoicesApi, String>(
  (ref, id) => InvoicesApi(ref.watch(apiClientProvider), id),
);

/// Which invoices: of one business, in one state, found by a word.
typedef Wanting = ({String business, InvoiceState? state, String word});

final invoicesProvider = FutureProvider.autoDispose
    .family<InvoicesPage, Wanting>(
      (ref, of) => ref
          .watch(invoicesApiProvider(of.business))
          .list(of.state, word: of.word),
    );

final waitingProvider = FutureProvider.autoDispose.family<Waiting, String>(
  (ref, id) => ref.watch(invoicesApiProvider(id)).waiting(),
);

final invoiceProvider = FutureProvider.autoDispose
    .family<WholeInvoice, (String, String)>(
      (ref, key) => ref.watch(invoicesApiProvider(key.$1)).one(key.$2),
    );

final billedPeopleProvider = FutureProvider.autoDispose
    .family<List<Billed>, (String, String)>(
      (ref, key) => ref.watch(invoicesApiProvider(key.$1)).people(key.$2),
    );

/// Everything that a change to one invoice can change.
void readInvoicesAgain(WidgetRef ref, String businessId, [String? id]) {
  ref
    ..invalidate(invoicesProvider)
    ..invalidate(waitingProvider(businessId));
  if (id != null) ref.invalidate(invoiceProvider((businessId, id)));
}

/// "351 000 692" and "azm-351000692" as an AZM-ID; null for anything else.
String? azamanIdOf(String typed) {
  final m = RegExp(
    r'^(?:AZM-?)?([0-9]{9})$',
  ).firstMatch(typed.toUpperCase().replaceAll(RegExp(r'\s'), ''));
  return m == null ? null : 'AZM-${m[1]}';
}
