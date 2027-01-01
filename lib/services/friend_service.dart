// =============================================================================
// AZAMAN V3 — FRIEND SERVICE
//
// Wraps all /api/friends endpoints using centralized ApiClient.
// Phase: Batch ApiClient sweep — migrated from raw http package.
// =============================================================================

import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:azaman/utils/people_query.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/durable_operation_registry.dart';

class FriendService {
  static final FriendService _instance = FriendService._internal();
  factory FriendService() => _instance;

  /// Test-only injection point: the singleton keeps the global ApiClient;
  /// tests construct instances pinned to a MockClient so wire assertions
  /// can inspect exact requests. No behavior change for the app.
  @visibleForTesting
  FriendService.forTesting(ApiClient api) : _api = api;

  final ApiClient _api;
  FriendService._internal() : _api = apiClient;

  // r42 key lifecycle: per-friend transfer keys, held on this singleton so
  // a re-tap after a lost response reuses the SAME key (the server may
  // already have committed the debit). Retired on any answered non-409
  // outcome; a genuinely new transfer then mints a fresh key.
  // r42 durable identities: one per (action, friendship), drawn from the
  // durable registry — the SAME key survives service/app recreation, so a
  // retry of an unfinished transfer converges on the server-side operation
  // instead of executing twice. postFinancial owns the sendFunds lifecycle.
  // r42 OPERATION-INSTANCE MODEL: the action ids name the operation TYPES
  // (per-friendship recovery namespaces). Each genuinely new transfer gets
  // a fresh durable INSTANCE; the per-flow refs are the retry handles — a
  // re-call after a lost response RETRIES THE SAME INSTANCE (same key),
  // and transfers to different friends stay independent.
  String _sendAction(String friendshipId) =>
      'friend.transfer.send.$friendshipId';
  String _requestAction(String friendshipId) =>
      'friend.transfer.request.$friendshipId';
  final Map<String, FinancialOperationRef> _flowRefs = {};

  // ===========================================================================
  // USER DISCOVERY
  // ===========================================================================

  /// Search users by username or user ID
  Future<List<Map<String, dynamic>>> searchUsers(
    String query,
    String token,
  ) async {
    final path = peopleQuery(query);
    if (path == null) return const [];
    final response = await _api.get(path);

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return List<Map<String, dynamic>>.from(data['users'] ?? []);
    }
    throw Exception('Failed to search users: ${response.body}');
  }

  // ===========================================================================
  // FRIEND REQUESTS
  // ===========================================================================

  /// Send a friend request to another user
  Future<Map<String, dynamic>> sendFriendRequest(
    int addresseeId,
    String message,
    String token,
  ) async {
    final response = await _api.post('/friends/request', {
      'addresseeId': addresseeId,
      'message': message,
    });

    if (response.statusCode == 200 || response.statusCode == 201) {
      return jsonDecode(response.body);
    }
    throw Exception('Failed to send friend request: ${response.body}');
  }

  /// Get pending incoming friend requests
  Future<List<Map<String, dynamic>>> getPendingRequests(String token) async {
    final response = await _api.get('/friends/requests');

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return List<Map<String, dynamic>>.from(data['requests'] ?? []);
    }
    throw Exception('Failed to get pending requests: ${response.body}');
  }

  /// Accept a friend request
  Future<Map<String, dynamic>> acceptFriendRequest(
    String id,
    String token,
  ) async {
    final response = await _api.put('/friends/request/$id/accept', {});

    if (response.statusCode == 200) {
      return jsonDecode(response.body);
    }
    throw Exception('Failed to accept friend request: ${response.body}');
  }

  /// Reject a friend request
  Future<Map<String, dynamic>> rejectFriendRequest(
    String id,
    String token,
  ) async {
    final response = await _api.put('/friends/request/$id/reject', {});

    if (response.statusCode == 200) {
      return jsonDecode(response.body);
    }
    throw Exception('Failed to reject friend request: ${response.body}');
  }

  // ===========================================================================
  // FRIENDS LIST
  // ===========================================================================

  /// Get all friends with chat preview info. The server answers in pages, so
  /// every page is read: a friend on the second page is still a friend.
  Future<List<Map<String, dynamic>>> getFriends(String token) async =>
      (await getFriendSnapshot(token)).rows;

  /// A message can move a friendship between pages. Even a fully traversed
  /// cursor chain cannot prove that a missing conversation was removed.
  Future<({List<Map<String, dynamic>> rows, bool complete})> getFriendSnapshot(
    String token,
  ) async {
    final byChat = <String, Map<String, dynamic>>{};
    String? cursor;
    var complete = false;
    for (var page = 0; page < 50; page++) {
      final response = await _api.get(
        '/friends?limit=100'
        '${cursor == null ? '' : '&cursor=${Uri.encodeQueryComponent(cursor)}'}',
      );
      if (response.statusCode != 200) {
        throw Exception('Failed to get friends: ${response.body}');
      }
      final data = jsonDecode(response.body);
      if (data is! Map ||
          data['success'] == false ||
          data['friends'] is! List) {
        throw const FormatException('Invalid friend list');
      }
      final rows = List<Map<String, dynamic>>.from(data['friends']);
      for (final f in rows) {
        // A message that lands between two pages can move a chat into both.
        byChat.putIfAbsent('${f['friendshipId'] ?? f['id']}', () => f);
      }
      final next = data['nextCursor']?.toString();
      complete =
          page == 0 &&
          data['success'] == true &&
          data['hasMore'] == false &&
          next == null &&
          data['count'] == rows.length &&
          byChat.length == rows.length &&
          rows.every((row) {
            final id = row['friendshipId'];
            final friend = row['friend'];
            return id is String &&
                id.trim().isNotEmpty &&
                (row['id'] == null || row['id'] == id) &&
                row['blockedByMe'] is bool &&
                friend is Map &&
                friend['id'] is int &&
                (friend['id'] as int) > 0;
          });
      if (data['hasMore'] != true || next == null || next == cursor) break;
      cursor = next;
    }
    return (rows: byChat.values.toList(), complete: complete);
  }

  /// Remove a friend
  Future<bool> removeFriend(String id, String token) async {
    final response = await _api.delete('/friends/$id');
    if (response.statusCode != 200) return false;
    final body = jsonDecode(response.body);
    return body is Map && body['success'] == true;
  }

  // ===========================================================================
  // DIRECT MESSAGING
  // ===========================================================================

  /// Get messages for a friendship conversation
  Future<Map<String, dynamic>> getMessages(
    String friendshipId,
    String token, {
    int page = 1,
  }) async {
    final response = await _api.get(
      '/friends/chat/$friendshipId/messages?page=$page',
    );

    if (response.statusCode == 200) {
      return jsonDecode(response.body);
    }
    throw Exception('Failed to get messages: ${response.body}');
  }

  /// Send a message in a friendship conversation. Phase UI-3 added the
  /// optional media kwargs (`messageType`, `mediaUrl`, etc.) so callers
  /// can post IMAGE / VIDEO / AUDIO / DOCUMENT / LINK rows; the BE
  /// validates them in `directMessageController.sendMessage`.
  Future<Map<String, dynamic>> sendMessage(
    String friendshipId,
    String content,
    String token, {
    String? messageType,
    Map<String, dynamic>? metadata,
    String? mediaUrl,
    String? mediaType,
    String? mediaMimeType,
    int? mediaSize,
    int? mediaDuration,
    List<int>? mediaWaveformPeaks,
    Map<String, dynamic>? linkPreview,
  }) async {
    final body = <String, dynamic>{
      'content': content,
      if (messageType != null) 'messageType': messageType,
      if (metadata != null) 'metadata': metadata,
      if (mediaUrl != null) 'mediaUrl': mediaUrl,
      if (mediaType != null) 'mediaType': mediaType,
      if (mediaMimeType != null) 'mediaMimeType': mediaMimeType,
      if (mediaSize != null) 'mediaSize': mediaSize,
      if (mediaDuration != null) 'mediaDuration': mediaDuration,
      if (mediaWaveformPeaks != null) 'mediaWaveformPeaks': mediaWaveformPeaks,
      if (linkPreview != null) 'linkPreview': linkPreview,
    };
    final response = await _api.post(
      '/friends/chat/$friendshipId/messages',
      body,
    );

    if (response.statusCode == 200 || response.statusCode == 201) {
      return jsonDecode(response.body);
    }
    throw Exception('Failed to send message: ${response.body}');
  }

  /// Mark all messages as read in a conversation
  Future<void> markAsRead(String friendshipId, String token) async {
    await _api.put('/friends/chat/$friendshipId/read', {});
  }

  /// Get total unread message count across all conversations
  Future<int> getUnreadCount(String token) async {
    final response = await _api.get('/friends/chat/unread-count');

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return data['unreadCount'] ?? 0;
    }
    return 0;
  }

  // ===========================================================================
  // PEER TRANSFERS
  // ===========================================================================

  /// Send funds to a friend.
  ///
  /// Phase H6 BUGFIX (2026-05-27): the BE `peerTransferController.sendFunds`
  /// supports an optional `clientRequestId` (or `X-Idempotency-Key`
  /// header) for retry safety — it's used to derive the unique
  /// `TransactionHistory.txHash` so a flaky-network retry hits the BE's
  /// `@unique` constraint and returns the original outcome instead of
  /// double-charging the sender. The FE was never sending one, so any
  /// retry on a transient error WAS a fresh debit. We now generate a
  /// random v4-style id per call and ship it in the body.
  ///
  /// Phase H12: helper extracted into `lib/utils/idempotency_key.dart`
  /// so other money-moving endpoints (savings deposit, etc.) can share
  /// the same generator.
  Future<Map<String, dynamic>> sendFunds(
    String friendshipId,
    double amount,
    String? reference,
    String token,
  ) async {
    // r42: one logical transfer, one DURABLE identity — postFinancial arms
    // the registry key (surviving app restart) and overwrites the legacy
    // Phase H12 clientRequestId with it, so the header and the body carry
    // the same identity and the backend's legacy txHash derivation stays
    // consistent. Lifecycle (retire on answered outcomes, retain on 409 /
    // network loss) is owned by the helper.
    final response = await _api.postFinancial(
      '/friends/transfer/send',
      {
        'friendshipId': friendshipId,
        'amount': amount,
        if (reference != null && reference.isNotEmpty) 'reference': reference,
        'clientRequestId': '', // auto-filled from the durable registry
      },
      operationType: _sendAction(friendshipId),
      ref: _flowRefs.putIfAbsent(
        'send.$friendshipId',
        () => FinancialOperationRef(),
      ),
      // PR #165 review finding 2: an unresolved send of THIS friendship
      // must never be silently replaced by a materially different send
      // while the prior outcome is unknown. A changed request while the
      // flow ref holds a pending instance fails CLOSED here (zero wire);
      // the caller shows the honest resolution path. Other operation
      // types keep the legacy begin-a-new-instance semantics.
      failClosedOnPendingFingerprintChange: true,
    );

    if (response.statusCode == 200 || response.statusCode == 201) {
      return jsonDecode(response.body);
    }
    throw Exception('Failed to send funds: ${response.body}');
  }

  /// Request funds from a friend. Same idempotency rationale as
  /// [sendFunds] — a request retry should be a no-op rather than a
  /// duplicate ask.
  Future<Map<String, dynamic>> requestFunds(
    String friendshipId,
    double amount,
    String? reference,
    String token,
  ) async {
    // Not an r42-mounted route (plain POST), but the same duplicate-protection
    // rationale: one durable identity per logical ask, so a retry of an
    // unfinished ask is the same ask. Retired on any ANSWERED outcome.
    // Same instance-resolution policy as postFinancial (the flow ref's
    // unfinished instance is retried with the SAME key when the ask is
    // unchanged; a materially different ask begins a genuinely new
    // instance and the old record stays recoverable).
    final requestRef = _flowRefs.putIfAbsent(
      'request.$friendshipId',
      () => FinancialOperationRef(),
    );
    final account = await _api.operationAccount(failClosed: true);
    DurableOperation op;
    final retryId = requestRef.operationId;
    if (retryId != null) {
      try {
        op = await DurableOperationRegistry.retry(
          retryId,
          account: account,
          request: {
            'friendshipId': friendshipId,
            'amount': amount,
            if (reference != null && reference.isNotEmpty)
              'reference': reference,
            // close-out review 2, finding 3: the wire request carries
            // clientRequestId (= the durable key). The stored snapshot
            // carries the SAME FIELD as a placeholder so a recovered
            // replay is byte-identical to the original wire request;
            // the exact-only path rewrites it to the instance's key.
            'clientRequestId': '',
          },
        );
      } on DurableOperationException {
        op = await DurableOperationRegistry.begin(
          account: account,
          type: _requestAction(friendshipId),
          endpoint: '/friends/transfer/request',
          request: {
            'friendshipId': friendshipId,
            'amount': amount,
            if (reference != null && reference.isNotEmpty)
              'reference': reference,
            // close-out review 2, finding 3: the wire request carries
            // clientRequestId (= the durable key). The stored snapshot
            // carries the SAME FIELD as a placeholder so a recovered
            // replay is byte-identical to the original wire request;
            // the exact-only path rewrites it to the instance's key.
            'clientRequestId': '',
          },
        );
      }
    } else {
      // The snapshot must be byte-identical to the wire request the way the
      // retry branch stores it: the wire body carries clientRequestId (= the
      // durable key), so the snapshot carries the SAME FIELD as a
      // placeholder. The exact-only recovery path rewrites it to the
      // instance's key — a recovered replay without the field would be a
      // materially different request.
      op = await DurableOperationRegistry.begin(
        account: account,
        type: _requestAction(friendshipId),
        endpoint: '/friends/transfer/request',
        request: {
          'friendshipId': friendshipId,
          'amount': amount,
          if (reference != null && reference.isNotEmpty) 'reference': reference,
          'clientRequestId': '',
        },
      );
    }
    requestRef.operationId = op.operationId;
    final requestId = op.key;
    final response = await _api.post('/friends/transfer/request', {
      'friendshipId': friendshipId,
      'amount': amount,
      if (reference != null && reference.isNotEmpty) 'reference': reference,
      'clientRequestId': requestId,
    });
    // Answered — committed or definitively failed: this instance is
    // terminal. Retire THAT instance only and clear the flow ref.
    await DurableOperationRegistry.retire(op.operationId, account: account);
    requestRef.operationId = null;
    if (response.statusCode == 200 || response.statusCode == 201) {
      return jsonDecode(response.body);
    }

    throw Exception('Failed to request funds: ${response.body}');
  }

  /// Fulfill a pending transfer request (pay it)
  Future<Map<String, dynamic>> fulfillTransfer(
    String transferId,
    String token,
  ) async {
    final response = await _api.put(
      '/friends/transfer/$transferId/fulfill',
      {},
    );

    if (response.statusCode == 200) {
      return jsonDecode(response.body);
    }
    throw Exception('Failed to fulfill transfer: ${response.body}');
  }

  /// Decline a pending transfer request
  Future<Map<String, dynamic>> declineTransfer(
    String transferId,
    String token,
  ) async {
    final response = await _api.put(
      '/friends/transfer/$transferId/decline',
      {},
    );

    if (response.statusCode == 200) {
      return jsonDecode(response.body);
    }
    throw Exception('Failed to decline transfer: ${response.body}');
  }

  /// Get details of a specific transfer
  Future<Map<String, dynamic>> getTransferDetails(
    String transferId,
    String token,
  ) async {
    final response = await _api.get('/friends/transfer/$transferId');

    if (response.statusCode == 200) {
      return jsonDecode(response.body);
    }
    throw Exception('Failed to get transfer details: ${response.body}');
  }

  /// Get all pending transfer requests (incoming)
  Future<Map<String, dynamic>> getPendingTransferRequests(String token) async {
    final response = await _api.get('/friends/transfer/pending');

    if (response.statusCode == 200) {
      return jsonDecode(response.body);
    }
    throw Exception('Failed to get pending transfers: ${response.body}');
  }
}
