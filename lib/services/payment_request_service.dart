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

  /// A shareable link request (no recipient): the server issues the link in
  /// this response only. Returns the request map; use [shareUrlOf] for the
  /// link. Throws [StateError] when the server created the request but did
  /// not return a link, so the caller never shows a link it does not have.
  Future<Map<String, dynamic>> createLink({
    required double amountGhs,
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
        'requestMode': 'LINK',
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
    final request = data['request'] is Map<String, dynamic>
        ? Map<String, dynamic>.from(data['request'] as Map<String, dynamic>)
        : Map<String, dynamic>.from(data);
    if (shareUrlOf(request) == null) {
      throw StateError(
        'The server created the request but did not return its share link.',
      );
    }
    return request;
  }

  static String? shareUrlOf(Map<String, dynamic> request) {
    final url = (request['shareUrl'] ?? request['requestUrl'] ?? '')
        .toString()
        .trim();
    return url.isEmpty ? null : url;
  }

  /// Per-person shares of a bill. People with an entry in [overrides] ask
  /// that exact amount; the rest of the bill is split equally between the
  /// remaining people and the member (rounded down to the pesewa, so the
  /// total asked never exceeds the bill). Returns null when the overrides
  /// are not usable (non-positive, or more than the bill) or any share
  /// would be zero. Keys are the people's identifiers.
  static Map<String, double>? splitShares({
    required double total,
    required List<String> keys,
    Map<String, double> overrides = const {},
  }) {
    if (keys.isEmpty || !total.isFinite || total <= 0) return null;
    var fixedCents = 0;
    final free = <String>[];
    final out = <String, double>{};
    for (final k in keys) {
      final o = overrides[k];
      if (o != null) {
        final cents = (o * 100).round();
        if (cents <= 0) return null;
        fixedCents += cents;
        out[k] = cents / 100;
      } else {
        free.add(k);
      }
    }
    final remaining = (total * 100).floor() - fixedCents;
    if (remaining < 0) return null;
    if (free.isNotEmpty) {
      final each = remaining ~/ (free.length + 1);
      if (each <= 0) return null;
      for (final k in free) {
        out[k] = each / 100;
      }
    }
    return out;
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
