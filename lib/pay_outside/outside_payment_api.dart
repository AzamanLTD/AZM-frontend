// lib/pay_outside/outside_payment_api.dart
// =============================================================================
// Paying a shop outside Azaman: the server's side of one bill.
//
// Every answer carries the whole payment as it stands now, and the pages show
// that and nothing of their own. `version` and `revision` go back with a proof,
// so a proof never lands on a bill or an account that changed meanwhile.
// =============================================================================

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/config.dart';
import 'package:azaman/pay_outside/money_back.dart';
import 'package:azaman/pay_outside/outside_payment.dart';
import 'package:azaman/pay_outside/payment_message.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/receipt_request.dart';
import 'package:azaman/utils/az_money.dart';

typedef BillJson = Map<String, dynamic>;

/// The bills that can be paid to the shop directly.
enum BillKind {
  invoice('INVOICE'),
  table('TABLE'),
  tableShare('TABLE_SHARE'),
  order('ORDER'),
  stay('STAY'),
  seat('SEAT');

  const BillKind(this.wire);
  final String wire;

  static BillKind? of(String? wire) {
    for (final kind in values) {
      if (kind.wire == wire?.toUpperCase()) return kind;
    }
    return null;
  }
}

enum BillState {
  toPay('TO_PAY'),
  waiting('WAITING'),
  problem('PROBLEM'),
  paid('PAID'),

  /// All of it goes back, or went back.
  refund('REFUND'),
  refunded('REFUNDED'),
  closed('CLOSED');

  const BillState(this.wire);
  final String wire;
}

/// One bill and where its payment stands.
@immutable
class OutsidePayment {
  const OutsidePayment({
    required this.kind,
    required this.id,
    required this.state,
    required this.bill,
    required this.version,
    required this.shopId,
    this.revision,
    this.payAtShop = false,
    this.refusal,
    this.instead,
    this.newPrice = false,
    this.next = const {},
    this.sentAt,
    this.problem,
    this.rest,
    this.changesAt,
    this.back,
  });

  factory OutsidePayment.fromJson(BillJson json) {
    final shop = json['business'] as BillJson;
    final account = json['details'] as BillJson?;
    final blocked = json['blocked'] as BillJson?;
    final instead = blocked?['instead'] as BillJson?;
    final insteadKind = BillKind.of(instead?['kind'] as String?);
    final attempts = (json['attempts'] as List? ?? const []).cast<BillJson>();
    final last = attempts.lastOrNull;
    final problem = last?['problem'] as BillJson?;
    final state = BillState.values.firstWhere((s) => s.wire == json['state']);
    final due = json['due'] as String?, amount = json['amount'] as String?;
    final kind = BillKind.of(json['kind'] as String?);
    if (kind == null) throw const FormatException('Unknown bill');
    return OutsidePayment(
      kind: kind,
      id: json['id'] as String,
      state: state,
      version: json['version'] as int,
      shopId: shop['id'] as String,
      revision: account?['revision'] as String?,
      payAtShop: json['payAtBusiness'] == true,
      refusal: blocked?['message'] as String?,
      newPrice: blocked?['code'] == 'PRICE_OFFERED',
      instead: insteadKind == null
          ? null
          : (insteadKind, instead!['id'] as String),
      next: {...(json['next'] as List? ?? const []).cast<String>()},
      sentAt: DateTime.tryParse(last?['sentAt'] as String? ?? ''),
      problem: problem == null ? null : _problem(problem, due),
      rest: problem?['reason'] == 'LESS' ? due : null,
      changesAt: _soonest([
        (json['nudge'] as BillJson?)?['from'],
        (json['askAzaman'] as BillJson?)?['from'],
      ]),
      back: MoneyBack.of(json['refund'] as BillJson?),
      bill: OutsideBill(
        shopName: shop['name'] as String,
        shopLogoUrl: shop['logoUrl'] as String?,
        shopAccent: shop['accentColor'] as String?,
        // What is still owed, which after a payment that was too small is
        // only the rest. A paid bill shows what it was.
        amount: switch (state) {
          BillState.paid || BillState.refund || BillState.refunded => amount,
          _ => due ?? amount,
        },
        reference: json['reference'] as String,
        isTest: json['test'] == true,
        accounts: [
          if (account != null)
            ShopAccount(
              isBank: account['channel'] == 'BANK',
              provider: account['provider'] as String,
              name: account['accountName'] as String,
              number: account['accountNumber'] as String,
              checked: json['test'] != true,
            ),
        ],
      ),
    );
  }

  final BillKind kind;
  final String id;
  final BillState state;
  final OutsideBill bill;
  final int version;
  final String shopId;

  /// Which of the shop's accounts was shown.
  final String? revision;

  /// The shop has no account here, so it is paid at the counter.
  final bool payAtShop;

  /// Why it cannot be paid here now, in the server's words.
  final String? refusal;

  /// The shop offered another price, which the customer answers first.
  final bool newPrice;

  /// The bill to pay in its place, such as the whole table's.
  final (BillKind, String)? instead;

  /// What the server lets this customer do now.
  final Set<String> next;

  final DateTime? sentAt;
  final String? problem;

  /// What is left after the shop received less, else null.
  final String? rest;

  /// When a reminder or help from Azaman opens up, if that is still to come.
  final DateTime? changesAt;

  /// What the shop gives back of it, all or a part.
  final MoneyBack? back;

  bool get canSend => next.contains('SEND_PROOF');

  /// A shop that answered, or is about to.
  OutsideAnswer? get answer {
    final state = switch (this.state) {
      BillState.waiting => OutsideState.waiting,
      BillState.problem => OutsideState.problem,
      BillState.paid => OutsideState.confirmed,
      BillState.toPay ||
      BillState.closed ||
      BillState.refund ||
      BillState.refunded => null,
    };
    return state == null
        ? null
        : OutsideAnswer(
            state: state,
            sentAt: sentAt,
            problem: problem,
            rest: rest,
            canRemind: next.contains('NUDGE'),
            canAskAzaman: next.contains('ASK_AZAMAN'),
          );
  }

  static DateTime? _soonest(List<Object?> times) {
    final now = DateTime.now();
    DateTime? soonest;
    for (final time in times) {
      final at = DateTime.tryParse(time as String? ?? '');
      if (at == null || !at.isAfter(now)) continue;
      if (soonest == null || at.isBefore(soonest)) soonest = at;
    }
    return soonest;
  }

  static String _problem(BillJson problem, String? due) {
    final got = AzMoney.ghsExact(problem['received'] as String?) ?? '—';
    final left = AzMoney.ghsExact(due) ?? '—';
    final note = (problem['note'] as String?)?.trim();
    final said = switch (problem['reason']) {
      'NOT_RECEIVED' => 'The money is not in our account.',
      'LESS' => 'We received $got. $left is left.',
      'MORE' => 'We received $got, which is more than the bill.',
      _ => null,
    };
    return [?said, if (note != null && note.isNotEmpty) note].join('\n');
  }
}

/// The body of a proof without a picture. Unknown names are refused by the
/// server, so there is no way to send a balance along by accident.
@visibleForTesting
Map<String, dynamic> detailsBody(DetailsProof proof) {
  final missing = proof.missing;
  return {
    'amount': proof.amount,
    'transactionId': ?proof.transactionId,
    'reference': ?proof.reference,
    'senderName': ?proof.senderName,
    'senderNumber': ?proof.senderNumber,
    'senderId': ?proof.senderId,
    'receiverName': ?proof.receiverName,
    'receiverNumber': ?proof.receiverNumber,
    'network': ?switch (proof.network) {
      MomoNetwork.mtn => 'MTN',
      MomoNetwork.telecel => 'TELECEL',
      MomoNetwork.at => 'AT',
      null => null,
    },
    'paidAt': ?proof.paidAt?.toUtc().toIso8601String(),
    'readBy': proof.readFrom.wire,
    if (proof.typed.isNotEmpty) 'typed': [...proof.typed],
    if (missing.isNotEmpty) ...{
      'incomplete': true,
      'missing': [for (final part in missing) part.wire],
    },
  };
}

class OutsidePaymentApi {
  OutsidePaymentApi({ApiClient? client}) : _client = client ?? apiClient;

  final ApiClient _client;

  static String _path(BillKind kind, String id) =>
      '/external-payments/bills/${kind.wire}/${Uri.encodeComponent(id)}';

  Future<OutsidePayment> _payment(Future<http.Response> Function() send) async {
    if (AppConfig.demoMode) {
      throw ApiException(
        message: 'Sign in with an Azaman account to pay this.',
        statusCode: 401,
      );
    }
    final response = await send();
    final body = jsonDecode(utf8.decode(response.bodyBytes)) as BillJson;
    return OutsidePayment.fromJson(body['payment'] as BillJson);
  }

  Future<OutsidePayment> read(BillKind kind, String id) =>
      _payment(() => _client.get(_path(kind, id)));

  Future<OutsidePayment> remind(OutsidePayment payment) => _payment(
    () => _client.post('${_path(payment.kind, payment.id)}/nudge', const {}),
  );

  /// The customer has the money the shop sent back.
  Future<OutsidePayment> gotBack(OutsidePayment payment) =>
      _aboutBack(payment, 'received');

  /// The shop says it sent it, and it did not arrive.
  Future<OutsidePayment> notBack(OutsidePayment payment) =>
      _aboutBack(payment, 'missing');

  Future<OutsidePayment> _aboutBack(OutsidePayment payment, String what) =>
      _payment(
        () => _client.post('${_path(payment.kind, payment.id)}/refund/$what', {
          'version': payment.version,
        }),
      );

  /// [revision] is the account the customer was shown when they paid. With
  /// [oldAccount] the shop has changed it since, and is told so.
  Future<OutsidePayment> send(
    OutsidePayment payment,
    OutsideProof proof, {
    required String revision,
    bool oldAccount = false,
  }) {
    final path = '${_path(payment.kind, payment.id)}/proof';
    switch (proof) {
      case DetailsProof():
        return _payment(
          () => _client.post('$path/details', {
            'version': payment.version,
            'revision': revision,
            if (oldAccount) 'paidToOldDetails': true,
            ...detailsBody(proof),
          }),
        );
      case PictureProof():
        return _payment(
          () => _client.multipart(
            '$path/picture',
            ReceiptRequest.several(
                Uri.parse('${ApiClient.baseUrl}$path/picture'),
                proof.pictures,
              )
              ..headers['ngrok-skip-browser-warning'] = 'true'
              ..fields.addAll({
                'version': '${payment.version}',
                'revision': revision,
                if (oldAccount) 'paidToOldDetails': 'true',
              }),
          ),
        );
    }
  }
}

final outsidePaymentApiProvider = Provider<OutsidePaymentApi>(
  (ref) => OutsidePaymentApi(),
);
