// lib/services/shared_bill_service.dart
// =============================================================================
// Shared bills and "pay for me" — /api/shared-bills.
//
// Nobody has to split a bill: each person's part is what they ordered, so
// everyone can pay as soon as the restaurant brings it. Anyone at the table
// can say who had a line ([setLine]); the host alone changes the whole split
// ([setSplit]).
//
// The three calls that move money (paying my part, paying the rest, paying a
// part a friend sent) go through postFinancial: one Idempotency-Key per logical payment, kept
// across retries and app restarts, so a lost answer never charges twice. The
// second factor rides in the body and is scrubbed from the stored snapshot.
//
// While the feature switch is off every route answers 403
// SHARED_BILLS_DISABLED; [tableBill] turns that into null so screens keep
// their old behaviour.
// =============================================================================

import 'dart:convert';

import 'package:azaman/utils/person_name.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/shared_bill_models.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/security/second_factor.dart';

class SharedBillsDisabled implements Exception {
  const SharedBillsDisabled();
}

/// A friend the user can send a bill to.
class BillFriend {
  final String userId;
  final String friendshipId;
  final String name;
  final String? avatarUrl;
  const BillFriend({
    required this.userId,
    required this.friendshipId,
    required this.name,
    this.avatarUrl,
  });
}

class SharedBillService {
  SharedBillService(this._api);
  final ApiClient _api;

  // One durable payment identity per share (and per card), reused across
  // retries of that payment.
  final Map<String, FinancialOperationRef> _refs = {};

  static Map<String, dynamic> _body(String raw) {
    final decoded = raw.isEmpty ? null : jsonDecode(raw);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : const {};
  }

  static bool isDisabled(Object error) =>
      error is SharedBillsDisabled ||
      (error is ApiException && error.code == 'SHARED_BILLS_DISABLED');

  /// The table's bill, or null when shared bills are switched off.
  Future<TableBill?> tableBill(String tabId) async {
    try {
      final res = await _api.get('/shared-bills/dine-in/$tabId');
      if (res.statusCode == 403 &&
          _body(res.body)['code'] == 'SHARED_BILLS_DISABLED') {
        return null;
      }
      if (res.statusCode != 200) {
        final b = _body(res.body);
        throw ApiException(
          message: b['message']?.toString() ?? 'Could not load the bill.',
          statusCode: res.statusCode,
          code: b['code']?.toString(),
          body: b,
        );
      }
      return TableBill.fromJson(_body(res.body));
    } on ApiException catch (e) {
      if (e.code == 'SHARED_BILLS_DISABLED') return null;
      rethrow;
    }
  }

  /// The host changes how the whole bill is split: BY_ITEM (the default),
  /// EVEN, or CUSTOM [amounts] (userId → "12.35"). Everyone is told.
  Future<TableBill> setSplit(
    String tabId, {
    required String mode,
    Map<String, String>? amounts,
  }) async {
    final res = await _api.put('/shared-bills/dine-in/$tabId/split', {
      'mode': mode,
      if (amounts != null)
        'amounts': [
          for (final e in amounts.entries)
            {'userId': int.tryParse(e.key) ?? e.key, 'amountGhs': e.value},
        ],
    });
    return TableBill.fromJson(_body(res.body));
  }

  /// Anyone at the table says who had a line: CLAIM ("I had this"),
  /// UNCLAIM ("I didn't") or SHARE (the whole table had it).
  Future<TableBill> setLine(
    String tabId, {
    required String itemId,
    required String action,
  }) async {
    final res = await _api.put('/shared-bills/dine-in/$tabId/lines/$itemId', {
      'action': action,
    });
    return TableBill.fromJson(_body(res.body));
  }

  /// Pay my part of the table's bill. [expectedAmountGhs] is what the screen
  /// showed: if the part changed meanwhile (someone said who had a line) the
  /// server refuses with SHARE_CHANGED and nothing is charged.
  Future<BillReceipt> payMyShare(
    String tabId, {
    String? shareId,
    String? expectedAmountGhs,
    SecondFactor? secondFactor,
  }) async {
    final key = 'tab.$tabId.${shareId ?? 'mine'}.${expectedAmountGhs ?? ''}';
    final res = await _api.postFinancial(
      '/shared-bills/dine-in/$tabId/pay',
      {
        if (shareId != null) 'shareId': shareId,
        if (expectedAmountGhs != null) 'expectedAmountGhs': expectedAmountGhs,
        ...?secondFactor?.toWire(),
      },
      operationType: 'shared_bill.pay.$tabId',
      ref: _refs.putIfAbsent(key, FinancialOperationRef.new),
      failClosedOnPendingFingerprintChange: false,
    );
    return BillReceipt.fromJson(
      Map<String, dynamic>.from(_body(res.body)['receipt'] as Map),
    );
  }

  /// "I'll get this": pay everything still owed on the table's bill, each
  /// part in its person's name. Returns one receipt per part, the last one
  /// showing the bill settled.
  Future<List<BillReceipt>> payRest(
    String tabId, {
    String? expectedAmountGhs,
    SecondFactor? secondFactor,
  }) async {
    final res = await _api.postFinancial(
      '/shared-bills/dine-in/$tabId/pay-rest',
      {
        if (expectedAmountGhs != null) 'expectedAmountGhs': expectedAmountGhs,
        ...?secondFactor?.toWire(),
      },
      operationType: 'shared_bill.pay_rest.$tabId',
      ref: _refs.putIfAbsent(
        'rest.$tabId.${expectedAmountGhs ?? ''}',
        FinancialOperationRef.new,
      ),
      failClosedOnPendingFingerprintChange: false,
    );
    final body = _body(res.body);
    final list = body['receipts'];
    final receipts = list is List
        ? [
            for (final r in list.whereType<Map>())
              BillReceipt.fromJson(Map<String, dynamic>.from(r)),
          ]
        : <BillReceipt>[];
    if (receipts.isEmpty && body['receipt'] is Map) {
      receipts.add(
        BillReceipt.fromJson(Map<String, dynamic>.from(body['receipt'] as Map)),
      );
    }
    return receipts;
  }

  /// Pay the part a friend sent me in chat. The bill stays in their name.
  Future<BillReceipt> payRequest(
    String requestId, {
    SecondFactor? secondFactor,
  }) async {
    final res = await _api.postFinancial(
      '/shared-bills/requests/$requestId/pay',
      {...?secondFactor?.toWire()},
      operationType: 'shared_bill.pay_request.$requestId',
      ref: _refs.putIfAbsent('req.$requestId', FinancialOperationRef.new),
    );
    return BillReceipt.fromJson(
      Map<String, dynamic>.from(_body(res.body)['receipt'] as Map),
    );
  }

  /// Send my part to a friend in chat. Returns the new card's request id.
  Future<String> askFriend(
    String tabId, {
    required String friendUserId,
    String? shareId,
  }) async {
    final res = await _api.post('/shared-bills/dine-in/$tabId/ask-friend', {
      'friendUserId': int.tryParse(friendUserId) ?? friendUserId,
      if (shareId != null) 'shareId': shareId,
    });
    final request = _body(res.body)['request'];
    return request is Map ? request['id']?.toString() ?? '' : '';
  }

  Future<BillPayRequest> request(String requestId) async {
    final res = await _api.get('/shared-bills/requests/$requestId');
    if (res.statusCode != 200) {
      final b = _body(res.body);
      throw ApiException(
        message: b['message']?.toString() ?? 'Could not load this request.',
        statusCode: res.statusCode,
        code: b['code']?.toString(),
        body: b,
      );
    }
    return BillPayRequest.fromJson(
      Map<String, dynamic>.from(_body(res.body)['request'] as Map),
    );
  }

  Future<void> decline(String requestId) =>
      _api.post('/shared-bills/requests/$requestId/decline', const {});

  Future<void> cancel(String requestId) =>
      _api.post('/shared-bills/requests/$requestId/cancel', const {});

  Future<BillReceipt> receipt(String paymentId) async {
    final res = await _api.get('/shared-bills/payments/$paymentId/receipt');
    if (res.statusCode != 200) {
      final b = _body(res.body);
      throw ApiException(
        message: b['message']?.toString() ?? 'Receipt not found.',
        statusCode: res.statusCode,
        code: b['code']?.toString(),
        body: b,
      );
    }
    return BillReceipt.fromJson(
      Map<String, dynamic>.from(_body(res.body)['receipt'] as Map),
    );
  }

  /// The host removes a guest, or a guest leaves (their own id).
  Future<void> removeGuest(String tabId, String userId) =>
      _api.delete('/shared-bills/dine-in/$tabId/guests/$userId');

  /// Friends on Azaman, for "Ask a friend to pay".
  Future<List<BillFriend>> friends() async {
    final res = await _api.get('/friends');
    final list = _body(res.body)['friends'];
    if (list is! List) return const [];
    return [
      for (final f in list.whereType<Map>())
        if (f['friend'] is Map)
          BillFriend(
            userId: (f['friend'] as Map)['id'].toString(),
            friendshipId: f['friendshipId']?.toString() ?? '',
            name:
                PersonName.of(f['friend'], nickname: f['nickname']) ?? 'Friend',
            avatarUrl: (f['friend'] as Map)['profilePictureUrl']?.toString(),
          ),
    ];
  }
}

final sharedBillServiceProvider = Provider<SharedBillService>(
  (ref) => SharedBillService(ref.watch(apiClientProvider)),
);

/// The table's shared bill; null while the feature is switched off.
final tableBillProvider = FutureProvider.autoDispose.family<TableBill?, String>(
  (ref, tabId) => ref.watch(sharedBillServiceProvider).tableBill(tabId),
);

/// A chat card's live state.
final billPayRequestProvider = FutureProvider.autoDispose
    .family<BillPayRequest, String>(
      (ref, requestId) =>
          ref.watch(sharedBillServiceProvider).request(requestId),
    );
