// lib/business_payments/shop_payment.dart
// =============================================================================
// A payment a customer made to a shop outside Azaman, as the shop sees it.
//
// The server decides who may see it and what may be said about it (`next`,
// `then`). Nothing here works that out again. Amounts stay the exact strings
// the server sent.
// =============================================================================

import 'package:flutter/foundation.dart';

import 'package:azaman/pay_outside/outside_payment.dart' show ShopAccount;
import 'package:azaman/pay_outside/outside_payment_api.dart'
    show BillJson, BillKind;
import 'package:azaman/utils/az_money.dart';

/// What the shop can say, by the server's names.
abstract final class ShopMay {
  static const confirm = 'CONFIRM';
  static const problem = 'PROBLEM';
  static const refundSent = 'REFUND_SENT';
  static const giveBack = 'GIVE_BACK';

  /// For a bill that was closed before the money came.
  static const handOver = 'HAND_OVER';
  static const refund = 'REFUND';
}

enum PayMethod {
  momo('MOMO', 'Mobile money', 'MoMo', ' by mobile money'),
  bank('BANK', 'Bank', 'Bank', ' by bank'),
  cash('CASH', 'Cash', 'Cash', ' in cash');

  const PayMethod(this.wire, this.label, this.short, this.way);
  final String wire;
  final String label;
  final String short;

  /// Ends "The money came".
  final String way;

  static PayMethod? of(Object? wire) =>
      values.where((m) => m.wire == wire).firstOrNull;
}

DateTime? _time(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;

String? _text(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

/// Exact cedis for people. An amount nobody knows is a dash, never a zero.
String cedis(String? amount) => AzMoney.ghsExact(amount) ?? '—';

/// `1788.00` as 178800, or null.
int? pesewas(String? amount) {
  final m = RegExp(r'^(\d{1,12})\.(\d{2})$').firstMatch(amount ?? '');
  return m == null ? null : int.parse('${m[1]}${m[2]}');
}

/// `178800` as `1788.00`.
String fromPesewas(int amount) =>
    '${amount ~/ 100}.${(amount % 100).toString().padLeft(2, '0')}';

/// What a person typed, as the exact amount the server takes, or null.
String? typedCedis(String text) {
  final m = RegExp(
    r'^(\d{1,9})(?:\.(\d{0,2}))?$',
  ).firstMatch(text.replaceAll(RegExp(r'[,\s]'), ''));
  if (m == null) return null;
  final minor =
      int.parse(m[1]!) * 100 + int.parse((m[2] ?? '').padRight(2, '0'));
  return minor == 0 ? null : fromPesewas(minor);
}

/// Where a payment stands.
enum ShopPaymentState {
  waiting('WAITING'),
  problem('PROBLEM'),
  paid('PAID'),
  refund('REFUND'),
  refunded('REFUNDED'),
  other('');

  const ShopPaymentState(this.wire);
  final String wire;
}

/// What the shop said was wrong.
@immutable
class PaymentProblem {
  const PaymentProblem({required this.reason, this.received, this.note});

  static PaymentProblem? of(BillJson? json) => json == null
      ? null
      : PaymentProblem(
          reason: json['reason'] as String?,
          received: json['received'] as String?,
          note: _text(json['note']),
        );

  final String? reason;
  final String? received;
  final String? note;

  String get words => [
    switch (reason) {
      'NOT_RECEIVED' => 'The money did not come.',
      'LESS' => 'Only ${cedis(received)} came.',
      'MORE' => '${cedis(received)} came, which is more than was owed.',
      _ => 'Something was not right.',
    },
    ?note,
  ].join(' ');
}

/// Another bill where the same transaction ID or picture came first.
@immutable
class UsedBefore {
  const UsedBefore({
    required this.sameId,
    required this.elsewhere,
    required this.confirmed,
    required this.sameCustomer,
    this.reference,
    this.sentAt,
  });

  factory UsedBefore.fromJson(BillJson json) => UsedBefore(
    sameId: json['same'] == 'TRANSACTION_ID',
    elsewhere: json['elsewhere'] == true,
    confirmed: json['confirmed'] == true,
    sameCustomer: json['sameCustomer'] == true,
    reference: _text(json['reference']),
    sentAt: _time(json['sentAt']),
  );

  final bool sameId;
  final bool elsewhere;
  final bool confirmed;
  final bool sameCustomer;
  final String? reference;
  final DateTime? sentAt;
}

/// One proof, and what was said about it.
@immutable
class PaymentProof {
  const PaymentProof({
    required this.number,
    this.sentAt,
    this.due,
    this.amount,
    this.transactionId,
    this.reference,
    this.senderName,
    this.senderNumber,
    this.paidAt,
    this.typed = const [],
    this.missing = const [],
    this.pictures = const [],
    this.paidToOldDetails = false,
    this.paidTo,
    this.paidToInUse = true,
    this.reviewedAt,
    this.reviewedBy,
    this.reviewedByName,
    this.received,
    this.method,
    this.problem,
    this.usedBefore = const [],
  });

  factory PaymentProof.fromJson(BillJson json) {
    final to = json['paidTo'] as BillJson?;
    final by = json['reviewedBy'] as BillJson?;
    List<String> words(Object? list) => [
      for (final field in list as List? ?? const []) ?_fields[field],
    ];
    return PaymentProof(
      number: json['number'] as int,
      sentAt: _time(json['sentAt']),
      due: json['due'] as String?,
      amount: json['amount'] as String?,
      transactionId: _text(json['transactionId']),
      reference: _text(json['reference']),
      senderName: _text(json['senderName']),
      senderNumber: _text(json['senderNumber']),
      paidAt: _time(json['paidAt']),
      typed: words(json['typed']),
      missing: words(json['missing']),
      pictures: [
        for (final one in json['pictures'] as List? ?? const [])
          (one as BillJson)['number'] as int,
      ],
      paidToOldDetails: json['paidToOldDetails'] == true,
      paidToInUse: to?['inUse'] != false,
      paidTo: to == null
          ? null
          : ShopAccount(
              isBank: to['channel'] == 'BANK',
              provider: _text(to['provider']) ?? 'Mobile money',
              name: _text(to['accountName']) ?? 'Name not known',
              number: _text(to['accountNumber']) ?? '—',
            ),
      reviewedAt: _time(json['reviewedAt']),
      reviewedBy: (by?['id'] as num?)?.toInt(),
      reviewedByName: _text(by?['name']),
      received: json['received'] as String?,
      method: PayMethod.of(json['method']),
      problem: PaymentProblem.of(json['problem'] as BillJson?),
      usedBefore: [
        for (final one in json['usedBefore'] as List? ?? const [])
          UsedBefore.fromJson(one as BillJson),
      ],
    );
  }

  static const _fields = {
    'amount': 'the amount',
    'transactionId': 'the transaction ID',
    'reference': 'the reference',
    'senderName': 'the name',
    'senderNumber': 'the number they paid from',
    'receiverName': 'the name they paid',
    'receiverNumber': 'the number they paid',
    'network': 'the network',
    'paidAt': 'the time',
  };

  final int number;
  final DateTime? sentAt;

  /// What was still owed when it was sent.
  final String? due;

  /// What the customer says they sent. Null when they did not say.
  final String? amount;
  final String? transactionId;
  final String? reference;
  final String? senderName;
  final String? senderNumber;
  final DateTime? paidAt;

  /// What the customer wrote by hand, and what they did not have, in words.
  final List<String> typed;
  final List<String> missing;

  /// The numbers of its pictures.
  final List<int> pictures;

  final bool paidToOldDetails;

  /// Where the customer was told to pay, as it was then. Null when it was not
  /// kept.
  final ShopAccount? paidTo;
  final bool paidToInUse;

  final DateTime? reviewedAt;
  final int? reviewedBy;
  final String? reviewedByName;
  final String? received;
  final PayMethod? method;
  final PaymentProblem? problem;
  final List<UsedBefore> usedBefore;
}

/// One sending of money back to the customer.
@immutable
class MoneySentBack {
  const MoneySentBack({
    required this.number,
    required this.amount,
    required this.state,
    this.method,
    this.sentOn,
    this.reference,
  });

  factory MoneySentBack.fromJson(BillJson json) => MoneySentBack(
    number: json['number'] as int,
    amount: json['amount'] as String?,
    state: json['state'] as String?,
    method: PayMethod.of(json['method']),
    sentOn: _text(json['sentOn']),
    reference: _text(json['reference']),
  );

  final int number;
  final String? amount;

  /// SENT, RECEIVED or MISSING.
  final String? state;
  final PayMethod? method;

  /// The day, as `2026-12-25`.
  final String? sentOn;
  final String? reference;
}

@immutable
class MoneyBack {
  const MoneyBack({
    required this.state,
    required this.amount,
    required this.left,
    required this.missing,
    required this.sent,
  });

  static MoneyBack? of(BillJson? json) => json == null
      ? null
      : MoneyBack(
          state: json['state'] as String?,
          amount: json['amount'] as String?,
          left: json['left'] as String?,
          missing: json['missing'] == true,
          sent: [
            for (final one in json['sent'] as List? ?? const [])
              MoneySentBack.fromJson(one as BillJson),
          ],
        );

  /// OWED, SENT or RECEIVED.
  final String? state;
  final String? amount;

  /// What still has to be sent.
  final String? left;

  /// The customer says the last sending did not arrive.
  final bool missing;
  final List<MoneySentBack> sent;

  bool get owed => state == 'OWED';
  bool get onItsWay => state == 'SENT';
}

@immutable
class ShopPayment {
  const ShopPayment({
    required this.kind,
    required this.id,
    required this.shopId,
    required this.shopName,
    required this.customer,
    required this.state,
    required this.version,
    required this.title,
    this.shopAccent,
    this.customerPhoto,
    this.reference,
    this.amount,
    this.received,
    this.due,
    this.expected,
    this.canGiveBack,
    this.closed,
    this.refund,
    this.directMethod,
    this.isDirect = false,
    this.isTest = false,
    this.next = const {},
    this.then = const {},
    this.proofs = const [],
  });

  factory ShopPayment.fromJson(BillJson json) {
    final kind = BillKind.of(json['kind'] as String?);
    if (kind == null) throw const FormatException('Unknown bill');
    final shop = json['business'] as BillJson;
    final who = json['customer'] as BillJson?;
    final direct = json['direct'] as BillJson?;
    return ShopPayment(
      kind: kind,
      id: json['id'] as String,
      shopId: shop['id'] as String,
      shopName: shop['name'] as String,
      shopAccent: shop['accentColor'] as String?,
      customer:
          _text(who?['displayName']) ?? _text(who?['username']) ?? 'A customer',
      customerPhoto: _text(who?['profilePictureUrl']),
      reference: _text(json['reference']),
      // The server's title of a part is written for the customer.
      title: kind == BillKind.tableShare
          ? 'Part of a table bill'
          : _text(json['title']) ??
                switch (kind) {
                  BillKind.invoice => 'Invoice',
                  BillKind.table => 'Table bill',
                  BillKind.order => 'Order',
                  BillKind.stay => 'Booking',
                  _ => 'Seat',
                },
      amount: json['amount'] as String?,
      received: json['received'] as String?,
      due: json['due'] as String?,
      expected: json['expected'] as String?,
      canGiveBack: json['canGiveBack'] as String?,
      state: ShopPaymentState.values.firstWhere(
        (s) => s.wire == json['state'],
        orElse: () => ShopPaymentState.other,
      ),
      closed: (json['closed'] as BillJson?)?['reason'] as String?,
      refund: MoneyBack.of(json['refund'] as BillJson?),
      version: json['version'] as int,
      isTest: json['test'] == true,
      isDirect: direct != null,
      directMethod: PayMethod.of(direct?['method']),
      next: {...(json['next'] as List? ?? const []).cast<String>()},
      then: {...(json['then'] as List? ?? const []).cast<String>()},
      proofs: [
        for (final one in json['attempts'] as List? ?? const [])
          PaymentProof.fromJson(one as BillJson),
      ],
    );
  }

  final BillKind kind;
  final String id;
  final String shopId;
  final String shopName;
  final String? shopAccent;
  final String customer;
  final String? customerPhoto;

  /// The bill's own number.
  final String? reference;
  final String title;

  final String? amount;
  final String? received;
  final String? due;

  /// What must have arrived for the latest proof to settle the bill.
  final String? expected;

  /// The most that can still go back to the customer.
  final String? canGiveBack;
  final ShopPaymentState state;

  /// Why the bill was closed before the money came, else null.
  final String? closed;
  final MoneyBack? refund;
  final int version;
  final bool isTest;

  /// The shop wrote down itself that this was paid.
  final bool isDirect;
  final PayMethod? directMethod;

  /// What this person may say now, and what may happen with a closed bill.
  final Set<String> next;
  final Set<String> then;
  final List<PaymentProof> proofs;

  PaymentProof? get latest => proofs.lastOrNull;
  String get key => '${kind.wire}:$id';

  bool may(String what) => next.contains(what);
  bool get canReturn => may(ShopMay.refundSent) || may(ShopMay.giveBack);

  /// Everything that goes back is on its way: only the last entry about it can
  /// still be put right.
  bool get onlyCorrects => refund?.onItsWay == true && !may(ShopMay.giveBack);

  /// In a word or two. A part that goes back leaves it "Money came".
  String get stateWords {
    if (refund?.missing == true) return 'Did not arrive';
    if (state == ShopPaymentState.refund && refund?.onItsWay == true) {
      return 'Sent back';
    }
    return switch (state) {
      ShopPaymentState.waiting => 'To check',
      ShopPaymentState.problem => 'Not settled',
      ShopPaymentState.paid => 'Money came',
      ShopPaymentState.refund => 'Give money back',
      ShopPaymentState.refunded => 'Given back',
      ShopPaymentState.other => 'Changed',
    };
  }

  /// What was already said, and by whom, when somebody else got there first.
  String answeredBy(String? me, String Function(DateTime) clock) {
    final last = latest;
    if (last == null) {
      return 'This payment changed. Read it again before you answer.';
    }
    if (state == ShopPaymentState.waiting) {
      return 'The customer sent something new. Read it again before you '
          'answer.';
    }
    final who = me != null && me == last.reviewedBy?.toString()
        ? 'You'
        : last.reviewedByName ?? 'Someone at the business';
    final when = last.reviewedAt;
    final said = last.problem?.words ?? 'The money came.';
    return '$who already answered this'
        '${when == null ? '' : ', ${clock(when)}'}: $said';
  }
}

/// What waits for the shop.
@immutable
class ShopPaymentCounts {
  const ShopPaymentCounts({required this.waiting, required this.refundsOwed});

  factory ShopPaymentCounts.fromJson(BillJson json) => ShopPaymentCounts(
    waiting: json['waiting'] as int,
    refundsOwed: json['refundsOwed'] as int,
  );

  final int waiting;
  final int refundsOwed;

  int get all => waiting + refundsOwed;

  String get title => waiting == 0
      ? 'Money to give back'
      : waiting == 1
      ? '1 payment to check'
      : '$waiting payments to check';

  /// What to do about it.
  String get words => switch ((waiting, refundsOwed)) {
    (0, 0) => 'Say whether money customers sent you came',
    (0, 1) => 'One customer is owed money back',
    (0, final owed) => '$owed customers are owed money back',
    (_, 0) => 'Say whether the money came',
    (_, 1) => 'One more is owed money back',
    (_, final owed) => '$owed more are owed money back',
  };
}
