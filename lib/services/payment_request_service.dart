// =============================================================================
// AZAMAN — PAYMENT REQUEST SERVICE (Pay screen: Request, Split, Pay for me)
//
// One wrapper over POST /api/payment-requests (AZM-backend PR #332) for the
// DIRECT mode: a cedi amount asked of one Azaman member. The amount is an
// exact two-decimal GHS string and the recipient is the numeric Azaman
// account id (never a friendship row id). Creating a request moves no money
// and the caller must show it only as "requested", never as paid.
// =============================================================================

import 'dart:convert';

import 'package:azaman/services/api_client.dart';

class PaymentRequestService {
  PaymentRequestService(this._api);

  final ApiClient _api;

  /// Asks [recipientUserId] for [amountGhs]. [ref] is the durable operation
  /// handle: reuse the same instance for a retry of the same request so a
  /// network failure can never create it twice.
  Future<Map<String, dynamic>> createDirect({
    required double amountGhs,
    required int recipientUserId,
    required FinancialOperationRef ref,
  }) async {
    if (!amountGhs.isFinite || amountGhs <= 0) {
      throw StateError('Enter an amount greater than zero.');
    }
    final response = await _api.postFinancial(
      '/payment-requests',
      {
        'amount': amountGhs.toStringAsFixed(2),
        'currency': 'GHS',
        'requestMode': 'DIRECT',
        'recipientUserId': recipientUserId.toString(),
      },
      operationType: 'payment.request.create',
      ref: ref,
    );
    final decoded = jsonDecode(response.body);
    final root = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        message: (root['message'] ?? 'Could not create the payment request.')
            .toString(),
        statusCode: response.statusCode,
        code: root['code']?.toString(),
      );
    }
    final data = root['data'] is Map<String, dynamic>
        ? root['data'] as Map<String, dynamic>
        : root;
    return data['request'] is Map<String, dynamic>
        ? Map<String, dynamic>.from(data['request'] as Map<String, dynamic>)
        : Map<String, dynamic>.from(data);
  }

  /// Equal shares of a bill split between [people] others and the member.
  /// Rounded DOWN to the pesewa for the others so the asked total never
  /// exceeds the bill; the member absorbs the odd pesewas.
  static double shareOf(double total, int people) {
    if (people <= 0) return total;
    final cents = (total * 100).floor();
    return (cents ~/ (people + 1)) / 100;
  }
}
