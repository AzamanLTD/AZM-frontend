import 'dart:convert';
import 'dart:typed_data';

import 'package:azaman/config.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/recipient_discovery_service.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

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
    : id = json['id'] as String,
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
}

ReceivingMethod? _receivingMethod(Object? value) =>
    value == null ? null : ReceivingMethod.fromJson(value as PaymentJson);

const receiptByteLimit = 3 * 1024 * 1024;

String? receiptSubtype(Uint8List bytes) {
  if (bytes.length > receiptByteLimit) return null;
  if (bytes.length >= 3 &&
      bytes[0] == 0xff &&
      bytes[1] == 0xd8 &&
      bytes[2] == 0xff) {
    return 'jpeg';
  }
  const png = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
  if (bytes.length >= png.length &&
      List.generate(png.length, (i) => i).every((i) => bytes[i] == png[i])) {
    return 'png';
  }
  return null;
}

class ExternalPaymentsApi {
  final bool shop;
  ExternalPaymentsApi({ApiClient? client, this.shop = false})
    : _client = client ?? apiClient;

  final ApiClient _client;
  static const _root = '/external-payments';

  String _recordPath(String id) => shop
      ? '$_root/shop/orders/${Uri.encodeComponent(id)}'
      : '$_root/${Uri.encodeComponent(id)}';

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
    _requireLiveSession();
    final response = await _client.get('/friends');
    final body = jsonDecode(utf8.decode(response.bodyBytes)) as PaymentJson;
    return RecipientDiscoveryService.fromFriendRows(
      (body['friends'] as List<dynamic>).cast<PaymentJson>(),
    );
  }

  Future<ReceivingMethod?> method() async => _receivingMethod(
    (await _envelope(() => _client.get('$_root/method')))['method'],
  );

  Future<void> removeMethod() async {
    await _envelope(() => _client.delete('$_root/method'));
  }

  Future<ReceivingMethod> saveMethod(ReceivingMethod method) async =>
      ReceivingMethod.fromJson(
        (await _envelope(
              () => _client.put('$_root/method', method.toJson()),
            ))['method']
            as PaymentJson,
      );

  Future<({List<ExternalPayment> records, String? nextCursor})> list({
    String? friendshipId,
    String? cursor,
  }) async {
    final query = {
      if (friendshipId != null) 'friendshipId': friendshipId,
      if (cursor != null) 'cursor': cursor,
    };
    final path = Uri(
      path: _root,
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
        quote == null ? null : ShopQuote.fromResponse(data),
      );
    }
    return ExternalPayment.fromJson(data['record'] as PaymentJson);
  }

  Future<void> decideQuote(
    String id,
    ShopQuote quote, {
    required bool accept,
  }) async {
    if (!shop || quote.status != 'SENT') {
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
        _ReceiptRequest(
            Uri.parse('${ApiClient.baseUrl}$path'),
            receipt,
            subtype,
          )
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

  Future<ExternalPayment> confirm(ExternalPayment record, String received) =>
      _review(record, {'type': 'CONFIRM', 'received': received});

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

/// ApiClient retries the same request after refreshing an expired session.
/// Multipart bodies are single-use, so each attempt builds its own file stream.
class _ReceiptRequest extends http.MultipartRequest {
  _ReceiptRequest(Uri url, this.bytes, this.subtype) : super('POST', url);

  final Uint8List bytes;
  final String subtype;

  @override
  Future<http.StreamedResponse> send() {
    final request = http.MultipartRequest(method, url)
      ..followRedirects = false
      ..headers.addAll(headers)
      ..fields.addAll(fields)
      ..files.add(
        http.MultipartFile.fromBytes(
          'receipt',
          bytes,
          filename: 'receipt.$subtype',
          contentType: MediaType('image', subtype),
        ),
      );
    return request.send();
  }
}

class ShopPaymentPending implements Exception {
  const ShopPaymentPending([this.quote]);
  final ShopQuote? quote;
}

class ShopQuote {
  ShopQuote.fromResponse(PaymentJson data)
    : reference = data['orderRef'] as String,
      title = data['title'] as String,
      version = data['quote']['version'] as int,
      status = data['quote']['status'] as String,
      original = data['quote']['original'] as String,
      total = data['quote']['total'] as String,
      discount = data['quote']['discount'] as String,
      expiresAt = DateTime.parse(
        data['quote']['expiresAt'] as String,
      ).toLocal();
  final int version;
  final String reference, title, status, original, total, discount;
  final DateTime expiresAt;
}
