// lib/business_payments/shop_payments_api.dart
// =============================================================================
// The shop's side of payments made outside Azaman (AZM-backend
// routes/outsidePaymentRoutes.js). Every answer carries the payment as it now
// stands, and the pages show that and nothing of their own.
// =============================================================================

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_payments/shop_payment.dart';
import 'package:azaman/config.dart';
import 'package:azaman/pay_outside/outside_payment_api.dart'
    show BillJson, BillKind;
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';

/// The three lists.
enum ShopPaymentList {
  /// The longest waiting first.
  toCheck('To check', 'WAITING', 'waiting'),
  moneyBack('Money back', 'REFUND', 'newest'),
  answered('Answered', 'ANSWERED', 'newest');

  const ShopPaymentList(this.label, this.status, this.sort);
  final String label;
  final String status;
  final String sort;
}

typedef ShopPaymentPage = ({
  List<ShopPayment> payments,
  bool more,
  ShopPaymentCounts counts,
});

class ShopPaymentsApi {
  ShopPaymentsApi({ApiClient? client}) : _client = client ?? apiClient;

  static const _root = '/external-payments/bills';

  final ApiClient _client;

  static String _one(BillKind kind, String id) =>
      '$_root/${kind.wire}/${Uri.encodeComponent(id)}';

  static void _needsAccount() {
    if (AppConfig.demoMode) {
      throw ApiException(
        message: 'Sign in with an Azaman account to see payments.',
        statusCode: 401,
      );
    }
  }

  Future<BillJson> _read(String path) async {
    _needsAccount();
    final response = await _client.get(path);
    return jsonDecode(utf8.decode(response.bodyBytes)) as BillJson;
  }

  Future<ShopPayment> _say(String path, BillJson body) async {
    _needsAccount();
    final response = await _client.post(path, body);
    final answer = jsonDecode(utf8.decode(response.bodyBytes)) as BillJson;
    return ShopPayment.fromJson(answer['payment'] as BillJson);
  }

  Future<ShopPaymentPage> list(
    String shop,
    ShopPaymentList list, {
    int page = 0,
  }) async {
    final json = await _read(
      '$_root/business/${Uri.encodeComponent(shop)}'
      '?status=${list.status}&sort=${list.sort}&page=$page',
    );
    return (
      payments: [
        for (final one in json['payments'] as List)
          ShopPayment.fromJson(one as BillJson),
      ],
      more: json['more'] == true,
      counts: ShopPaymentCounts.fromJson(json['counts'] as BillJson),
    );
  }

  Future<ShopPaymentCounts> counts(String shop) async {
    final json = await _read(
      '$_root/business/${Uri.encodeComponent(shop)}/counts',
    );
    return ShopPaymentCounts.fromJson(json['counts'] as BillJson);
  }

  /// Throws [OwnPayment] when this person is the one who pays the bill.
  Future<ShopPayment> one(BillKind kind, String id) async {
    final json = (await _read(_one(kind, id)))['payment'] as BillJson;
    if (json['role'] == 'PAYER') throw const OwnPayment();
    return ShopPayment.fromJson(json);
  }

  Future<ShopPayment> answer(ShopPayment payment, BillJson said) => _say(
    '${_one(payment.kind, payment.id)}/review',
    {'version': payment.version, ...said},
  );

  Future<ShopPayment> gaveBack(ShopPayment payment, BillJson said) => _say(
    '${_one(payment.kind, payment.id)}/refund/sent',
    {'version': payment.version, ...said},
  );

  Future<Uint8List> picture(ShopPayment payment, int proof, int picture) async {
    final response = await _client.get(
      '${_one(payment.kind, payment.id)}/proof/$proof/pictures/$picture',
      headers: const {'Accept': 'image/*'},
    );
    return response.bodyBytes;
  }
}

/// Nobody answers for the shop about a payment of their own.
class OwnPayment implements Exception {
  const OwnPayment();
}

/// What is on the page is not how it stands any more.
bool isOutOfDate(Object error) =>
    error is ApiException &&
    error.statusCode == 409 &&
    const {
      'STALE_RECORD',
      'ALREADY_PAID',
      'REFUND_OPEN',
      'BILL_CHANGED',
      'BILL_CLOSED',
    }.contains(error.code);

final shopPaymentsApiProvider = Provider<ShopPaymentsApi>(
  (ref) => ShopPaymentsApi(),
);

/// How many payments wait for this person at this shop, or null when the
/// server shows them none (it alone knows who may) or could not say. Read again
/// whenever a payment of the shop changes.
final shopPaymentCountsProvider = FutureProvider.autoDispose
    .family<ShopPaymentCounts?, String>((ref, shop) async {
      final socket = ref.watch(socketServiceProvider);
      void live(Map<String, dynamic> event) {
        if (event['businessId'] == shop) ref.invalidateSelf();
      }

      socket.onOutsidePayment(live);
      ref.onDispose(() => socket.removeOutsidePaymentListener(live));
      try {
        return await ref.watch(shopPaymentsApiProvider).counts(shop);
      } catch (error) {
        debugPrint('[payments to check] no count: $error');
        return null;
      }
    });
