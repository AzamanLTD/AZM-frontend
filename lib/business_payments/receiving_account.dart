// =============================================================================
// THE ACCOUNT CUSTOMERS PAY A SHOP INTO
//
//   GET    /external-payments/shop/business/:id               what is saved
//   GET    /external-payments/shop/banks                      banks to choose
//   POST   /external-payments/shop/business/:id/method/check  whose number it is
//   PUT    /external-payments/shop/business/:id/method        use it
//   DELETE /external-payments/shop/business/:id/method        stop using it
//
// The name on the account comes from its network, never from this phone: a
// check answers with the name and a sealed token, and only that token is sent
// back to save it (AZM-backend services/receivingAccount.js).
// =============================================================================

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/config.dart';
import 'package:azaman/pay_outside/outside_payment.dart' show printedAccount;
import 'package:azaman/pay_outside/payment_message.dart' show MomoNetwork;
import 'package:azaman/services/api_client.dart';

typedef _Json = Map<String, dynamic>;

/// How the name on the account compares with the shop.
enum NameMatch {
  business('BUSINESS'),
  owner('OWNER'),
  different('DIFFERENT'),
  unchecked('UNCHECKED');

  const NameMatch(this.wire);
  final String wire;

  static NameMatch? of(Object? wire) {
    for (final match in values) {
      if (match.wire == wire) return match;
    }
    return null;
  }
}

extension MomoNetworkWire on MomoNetwork {
  String get wire => switch (this) {
    MomoNetwork.mtn => 'MTN',
    MomoNetwork.telecel => 'TELECEL',
    MomoNetwork.at => 'AT',
  };
}

/// A Ghana mobile number as ten digits, or null while it is not one.
String? momoNumber(String typed) {
  var digits = typed.replaceAll(RegExp(r'\D'), '');
  if (digits.length == 12 && digits.startsWith('233')) {
    digits = '0${digits.substring(3)}';
  }
  return RegExp(r'^0[235]\d{8}$').hasMatch(digits) ? digits : null;
}

/// The network a number was first given out on. A guess to start from: people
/// keep their number when they change network.
MomoNetwork? likelyNetwork(String number) =>
    switch (number.length < 3 ? '' : number.substring(0, 3)) {
      '024' || '025' || '053' || '054' || '055' || '059' => MomoNetwork.mtn,
      '020' || '050' => MomoNetwork.telecel,
      '026' || '027' || '056' || '057' => MomoNetwork.at,
      _ => null,
    };

@immutable
class ReceivingAccount {
  const ReceivingAccount({
    required this.isBank,
    required this.provider,
    required this.number,
    this.name,
    this.match,
  });

  static ReceivingAccount? from(Object? json) {
    if (json is! Map || json['accountNumber'] is! String) return null;
    final match = NameMatch.of(json['match']);
    final name = json['accountName'];
    return ReceivingAccount(
      isBank: json['channel'] == 'BANK',
      provider: '${json['provider'] ?? ''}',
      number: json['accountNumber'] as String,
      // Nobody could say whose it is: the server keeps a remark there instead.
      name: match == NameMatch.unchecked || name is! String ? null : name,
      match: match,
    );
  }

  final bool isBank;
  final String provider;
  final String number;
  final String? name;
  final NameMatch? match;

  String get printed => printedAccount(number, isBank: isBank);
}

/// What is saved for one shop.
@immutable
class ReceivingState {
  const ReceivingState({this.inUse, this.waiting});

  factory ReceivingState.fromJson(_Json json) {
    final saved = json['account'];
    if (saved is! Map) return const ReceivingState();
    final now = ReceivingAccount.from(saved['details']);
    final next = saved['waiting'];
    return saved['approved'] == true
        ? ReceivingState(
            inUse: now,
            waiting: next is Map
                ? ReceivingAccount.from(next['details'])
                : null,
          )
        : ReceivingState(waiting: now);
  }

  /// The account customers see.
  final ReceivingAccount? inUse;

  /// One Azaman is still looking at. Customers do not see it.
  final ReceivingAccount? waiting;

  bool get isEmpty => inUse == null && waiting == null;
}

/// The answer to "whose number is this?".
@immutable
class CheckedAccount {
  const CheckedAccount({
    required this.account,
    required this.token,
    required this.liveAtOnce,
    this.message,
    this.mayAskAgain = false,
  });

  factory CheckedAccount.fromJson(_Json json, {required bool isBank}) =>
      CheckedAccount(
        account: ReceivingAccount(
          isBank: isBank,
          provider: '${json['provider'] ?? ''}',
          number: '${json['accountNumber'] ?? ''}',
          name: json['name'] as String?,
          match: NameMatch.of(json['match']) ?? NameMatch.unchecked,
        ),
        token: json['checkToken'] as String,
        liveAtOnce: json['liveAtOnce'] == true,
        message: json['message'] as String?,
        mayAskAgain: json['reason'] == 'UNAVAILABLE',
      );

  final ReceivingAccount account;
  final String token;

  /// Customers see it as soon as it is saved. Otherwise Azaman looks first.
  final bool liveAtOnce;

  /// Why the name could not be looked up, in the server's words.
  final String? message;
  final bool mayAskAgain;
}

typedef Bank = ({String code, String name});

class ReceivingAccountApi {
  ReceivingAccountApi({ApiClient? client}) : _client = client ?? apiClient;

  final ApiClient _client;

  static const _root = '/external-payments/shop';
  static String _business(String id) =>
      '$_root/business/${Uri.encodeComponent(id)}';

  Future<_Json> _read(Future<http.Response> Function() send) async {
    if (AppConfig.demoMode) {
      throw ApiException(
        message: 'Sign in with an Azaman account to set this up.',
        statusCode: 401,
      );
    }
    final response = await send();
    return jsonDecode(utf8.decode(response.bodyBytes)) as _Json;
  }

  Future<ReceivingState> saved(String business) async =>
      ReceivingState.fromJson(
        await _read(() => _client.get('${_business(business)}?page=0')),
      );

  /// Null when names of bank accounts cannot be looked up at all.
  Future<List<Bank>?> banks() async {
    final json = await _read(() => _client.get('$_root/banks'));
    if (json['on'] != true) return null;
    return [
      for (final bank in json['banks'] as List)
        (code: '${bank['code']}', name: '${bank['name']}'),
    ];
  }

  Future<CheckedAccount> checkMomo(
    String business,
    MomoNetwork network,
    String number,
  ) => _check(business, isBank: false, {
    'channel': 'MOMO',
    'network': network.wire,
    'accountNumber': number,
  });

  Future<CheckedAccount> checkBank(String business, Bank bank, String number) =>
      _check(business, isBank: true, {
        'channel': 'BANK',
        'bankCode': bank.code,
        'accountNumber': number,
      });

  Future<CheckedAccount> _check(
    String business,
    _Json body, {
    required bool isBank,
  }) async => CheckedAccount.fromJson(
    await _read(
      () => _client.post('${_business(business)}/method/check', body),
    ),
    isBank: isBank,
  );

  /// [proof] is a PIN, or an OwnerProof on the wire. True when customers see
  /// the account from now on, false when Azaman looks at it first.
  Future<bool> save(
    String business,
    CheckedAccount checked,
    Map<String, String> proof,
  ) async {
    final json = await _read(
      () => _client.put('${_business(business)}/method', {
        'checkToken': checked.token,
        if (checked.account.match == NameMatch.different)
          'acceptDifferentName': true,
        ...proof,
      }),
    );
    return json['approved'] == true;
  }

  Future<void> remove(String business, Map<String, String> proof) =>
      _read(() => _client.deleteWith('${_business(business)}/method', proof));
}

final receivingAccountApiProvider = Provider<ReceivingAccountApi>(
  (ref) => ReceivingAccountApi(),
);

/// What is saved, for the shop's own pages.
final receivingStateProvider = FutureProvider.autoDispose
    .family<ReceivingState, String>(
      (ref, business) => ref.watch(receivingAccountApiProvider).saved(business),
    );
