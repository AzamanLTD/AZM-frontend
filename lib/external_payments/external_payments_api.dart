import 'dart:convert';
import 'dart:typed_data';

import 'package:azaman/config.dart';
import 'package:azaman/marketplace/store_price.dart' show cediPesewas;
import 'package:azaman/services/account_deletion_service.dart';
import 'package:azaman/services/owner_proof_data.dart';
import 'package:azaman/providers/transaction_history_provider.dart'
    show TransactionRecord;
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/recipient_discovery_service.dart';
import 'package:http/http.dart' as http;
import 'package:azaman/services/receipt_request.dart';
export 'package:azaman/services/receipt_request.dart'
    show receiptSubtype, receiptByteLimit;

typedef PaymentJson = Map<String, dynamic>;

class ReceivingMethod {
  const ReceivingMethod({
    required this.channel,
    required this.provider,
    required this.accountName,
    required this.accountNumber,
  });

  factory ReceivingMethod.fromJson(PaymentJson json) => ReceivingMethod(
    channel: json['channel'] as String,
    provider: json['provider'] as String,
    accountName: json['accountName'] as String,
    accountNumber: json['accountNumber'] as String,
  );

  final String channel;
  final String provider;
  final String accountName;
  final String accountNumber;

  PaymentJson toJson() => {
    'channel': channel,
    'provider': provider,
    'accountName': accountName,
    'accountNumber': accountNumber,
  };
}

class ExternalPayment {
  ExternalPayment.fromJson(PaymentJson json)
    : archived = json['archived'] == true,
      id = json['id'] as String,
      friendshipId = json['friendshipId'] as String? ?? '',
      revision = json['revision'] as String?,
      kind = json['kind'] as String,
      amount = json['amount'] as String,
      description = json['description'] as String,
      role = json['role'] as String,
      otherName = json['otherName'] as String?,
      status = json['status'] as String,
      version = json['version'] as int,
      createdAt = DateTime.parse(json['createdAt'] as String),
      updatedAt = DateTime.parse(json['updatedAt'] as String),
      destination = _receivingMethod(json['destination']),
      proof = json['proof'] as PaymentJson?,
      dispute = json['dispute'] as PaymentJson?,
      received = json['received'] as String?;

  final bool archived;
  final String id;
  final String? revision;
  final String friendshipId;
  final String kind;
  final String amount;
  final String description;
  final String role;
  final String? otherName;
  final String status;
  final int version;
  final DateTime createdAt;
  final DateTime updatedAt;
  final ReceivingMethod? destination;
  final PaymentJson? proof;
  final PaymentJson? dispute;
  final String? received;

  bool get isPayer => role == 'PAYER';
  bool get canUpload => isPayer && status == 'AWAITING_PROOF';
  bool get canReview => role == 'RECIPIENT' && status == 'AWAITING_RECIPIENT';

  /// The server refuses to confirm a receipt that reports a different amount.
  bool get canConfirm => canReview && proof?['amount'] == amount;
}

ReceivingMethod? _receivingMethod(Object? value) =>
    value == null ? null : ReceivingMethod.fromJson(value as PaymentJson);

class ExternalPaymentsApi {
  final bool shop;
  ExternalPaymentsApi({ApiClient? client, this.shop = false})
    : _client = client ?? apiClient;

  final ApiClient _client;
  static const _root = '/external-payments';

  String _recordPath(String id) => shop
      ? '$_root/shop/orders/${Uri.encodeComponent(id)}'
      : '$_root/${Uri.encodeComponent(id)}';

  Future<String> registeredName(String network, String number) async {
    final body = await _envelope(
      () => _client.post('/saved-momo/lookup', {
        'provider': network,
        'phoneNumber': number,
      }),
    );
    final name = (body['name'] as String?)?.trim();
    if (body['msisdn'] != number ||
        body['provider'] != network ||
        name == null ||
        name.isEmpty ||
        name == 'MOCK ACCOUNT HOLDER') {
      throw const FormatException('Unconfirmed mobile money account');
    }
    return name;
  }

  Future<PaymentJson> _envelope(Future<http.Response> Function() send) async {
    _requireLiveSession();
    final response = await send();
    final body = jsonDecode(utf8.decode(response.bodyBytes)) as PaymentJson;
    if (body['success'] != true) {
      throw ApiException(
        message: body['message'] as String? ?? 'The request failed.',
        code: body['code'] as String?,
        statusCode: response.statusCode,
      );
    }
    return body;
  }

  void _requireLiveSession() {
    if (AppConfig.demoMode) {
      throw ApiException(
        message: 'Payment records require a signed-in Azaman account.',
        statusCode: 401,
      );
    }
  }

  Future<List<SendRecipient>> friends() async {
    // The ordinary contacts endpoint already serves the local preview.
    // Payment records and receiving accounts still require a live session.
    final response = await _client.get('/friends');
    final body = jsonDecode(utf8.decode(response.bodyBytes)) as PaymentJson;
    return RecipientDiscoveryService.fromFriendRows(
      (body['friends'] as List<dynamic>).cast<PaymentJson>(),
    );
  }

  Future<void> askForReceivingDetails(String friendshipId) async {
    await _envelope(
      () => _client.post(
        '/friends/${Uri.encodeComponent(friendshipId)}/phone-reminder',
        {},
      ),
    );
  }

  Future<ReceivingMethod?> method() async => _receivingMethod(
    (await _envelope(() => _client.get('$_root/method')))['method'],
  );

  Future<SignInMethods> signInMethods() {
    _requireLiveSession();
    return AccountDeletionService(_client).signInMethods();
  }

  Future<void> removeMethod(OwnerProof proof) async {
    await _envelope(() => _client.deleteWith('$_root/method', proof.toWire()));
  }

  Future<ReceivingMethod> saveMethod(
    ReceivingMethod method,
    OwnerProof proof,
  ) async => ReceivingMethod.fromJson(
    (await _envelope(
          () => _client.put('$_root/method', {
            ...method.toJson(),
            ...proof.toWire(),
          }),
        ))['method']
        as PaymentJson,
  );

  ExternalPaymentsApi get shopPayments =>
      ExternalPaymentsApi(client: _client, shop: true);

  Future<({List<ExternalPayment> records, String? nextCursor})> list({
    String? friendshipId,
    String? cursor,
  }) async {
    final query = {
      if (friendshipId != null) 'friendshipId': friendshipId,
      if (cursor != null) 'cursor': cursor,
    };
    final path = Uri(
      path: shop ? '$_root/shop/records' : _root,
      queryParameters: query.isEmpty ? null : query,
    );
    final body = await _envelope(() => _client.get(path.toString()));
    return (
      records: (body['records'] as List<dynamic>)
          .cast<PaymentJson>()
          .map(ExternalPayment.fromJson)
          .toList(),
      nextCursor: body['nextCursor'] as String?,
    );
  }

  /// The member's own transactions held by Azaman, newest first. They sit in a
  /// separate ledger from the external records above.
  Future<({List<TransactionRecord> records, String? nextCursor})> transactions({
    String? cursor,
  }) async {
    final path = Uri(
      path: '/finance/transactions',
      queryParameters: cursor == null ? null : {'cursor': cursor},
    );
    final body = await _envelope(() => _client.get(path.toString()));
    return (
      records: (body['transactions'] as List<dynamic>)
          .cast<PaymentJson>()
          .map(TransactionRecord.fromJson)
          .toList(),
      nextCursor: body['nextCursor'] as String?,
    );
  }

  Future<ExternalPayment> _record(
    Future<http.Response> Function() send,
  ) async => ExternalPayment.fromJson(
    (await _envelope(send))['record'] as PaymentJson,
  );

  Future<ExternalPayment> create({
    required String friendshipId,
    required String kind,
    required String amount,
    required String description,
    required String clientRequestId,
  }) => _record(
    () => _client.post(_root, {
      'friendshipId': friendshipId,
      'kind': kind,
      'amount': amount,
      'description': description,
      'clientRequestId': clientRequestId,
    }),
  );

  Future<ExternalPayment> detail(String id) async {
    final data = await _envelope(() => _client.get(_recordPath(id)));
    if (shop && data['waiting'] == true) {
      final quote = data['quote'];
      throw ShopPaymentPending(
        quote == null ? null : ShopQuote.fromResponse(data, orderId: id),
      );
    }
    final record = ExternalPayment.fromJson(data['record'] as PaymentJson);
    if (shop && (record.id != id || record.kind != 'SHOP')) {
      throw const FormatException('Wrong Shop order');
    }
    return record;
  }

  Future<void> decideQuote(
    String id,
    ShopQuote quote, {
    required bool accept,
  }) async {
    if (!shop || quote.orderId != id || !quote.isOpen) {
      throw StateError('No active Shop quote');
    }
    final decision = accept ? 'ACCEPTED' : 'DECLINED';
    final data = await _envelope(
      () => _client.post('${_recordPath(id)}/quote/decision', {
        'version': quote.version,
        'decision': decision,
      }),
    );
    if (data['decision'] != decision || data['version'] != quote.version) {
      throw const FormatException('Missing quote confirmation');
    }
  }

  Future<ExternalPayment> uploadProof(
    ExternalPayment record, {
    required Uint8List receipt,
    required String amount,
    required String sender,
    required String reference,
    required DateTime paidAt,
  }) async {
    final subtype = receiptSubtype(receipt);
    if (subtype == null) {
      throw const FormatException('Choose a JPEG or PNG up to 3 MiB.');
    }
    final path = '${_recordPath(record.id)}/proof';
    return _record(
      () => _client.multipart(
        path,
        ReceiptRequest(Uri.parse('${ApiClient.baseUrl}$path'), receipt, subtype)
          ..headers['ngrok-skip-browser-warning'] = 'true'
          ..fields.addAll({
            if (shop && record.revision != null) 'revision': record.revision!,
            'version': record.version.toString(),
            'amount': amount,
            'sender': sender,
            'reference': reference,
            'paidAt': paidAt.toUtc().toIso8601String(),
          }),
      ),
    );
  }

  Future<Uint8List> receipt(String id) async {
    _requireLiveSession();
    final response = await _client.get(
      '${_recordPath(id)}/proof',
      headers: {'Accept': 'image/jpeg, image/png', 'Cache-Control': 'no-store'},
    );
    if (receiptSubtype(response.bodyBytes) == null) {
      throw const FormatException('Invalid receipt image.');
    }
    return response.bodyBytes;
  }

  /// [checkedExternally] is the reviewer's own statement that they saw the
  /// money in the receiving account. A Shop order cannot be confirmed without it.
  Future<ExternalPayment> confirm(
    ExternalPayment record,
    String received, {
    bool checkedExternally = false,
  }) async {
    if (shop && !checkedExternally) {
      throw StateError('The receiving account must be checked first');
    }
    return _review(record, {
      'type': 'CONFIRM',
      'received': received,
      if (shop) 'checkedExternally': true,
    });
  }

  Future<ExternalPayment> dispute(
    ExternalPayment record, {
    required String reason,
    String? received,
    String? note,
  }) => _review(record, {
    'type': 'DISPUTE',
    'reason': reason,
    if (reason == 'LESS' || reason == 'MORE') 'received': received,
    if (reason == 'OTHER') 'note': note,
  });

  Future<ExternalPayment> _review(ExternalPayment record, PaymentJson body) =>
      _record(
        () => _client.post('${_recordPath(record.id)}/review', {
          'version': record.version,
          ...body,
        }),
      );
}

class ShopPaymentPending implements Exception {
  const ShopPaymentPending([this.quote]);
  final ShopQuote? quote;
}

class ShopQuote {
  ShopQuote.fromResponse(PaymentJson data, {required this.orderId})
    : reference = data['orderRef'] as String,
      title = data['title'] as String,
      version = data['quote']['version'] as int,
      outlet = data['quote']['outlet'] as String?,
      status = data['quote']['status'] as String,
      original = data['quote']['original'] as String,
      total = data['quote']['total'] as String,
      discount = data['quote']['discount'] as String,
      expiresAt = DateTime.parse(
        data['quote']['expiresAt'] as String,
      ).toLocal() {
    final before = cediPesewas(original);
    final after = cediPesewas(total);
    final saving = cediPesewas(discount);
    if (orderId.trim().isEmpty ||
        reference.trim().isEmpty ||
        version < 1 ||
        before == null ||
        after == null ||
        after <= 0 ||
        after >= before ||
        saving != before - after) {
      throw const FormatException('Inconsistent Shop quote');
    }
  }

  bool get isOpen => status == 'SENT' && expiresAt.isAfter(DateTime.now());

  // A quote version is immutable. Its server status can change independently.
  bool sameTerms(ShopQuote other) =>
      orderId == other.orderId &&
      version == other.version &&
      reference == other.reference &&
      title == other.title &&
      outlet == other.outlet &&
      expiresAt.isAtSameMomentAs(other.expiresAt) &&
      cediPesewas(original) == cediPesewas(other.original) &&
      cediPesewas(total) == cediPesewas(other.total) &&
      cediPesewas(discount) == cediPesewas(other.discount);

  bool matchesPayment(ExternalPayment record) =>
      record.id == orderId &&
      record.kind == 'SHOP' &&
      record.isPayer &&
      record.description == reference &&
      cediPesewas(record.amount) == cediPesewas(total);

  final int version;
  final String? outlet;
  final String orderId, reference, title, status, original, total, discount;
  final DateTime expiresAt;
}
