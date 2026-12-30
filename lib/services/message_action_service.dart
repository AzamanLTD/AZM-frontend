// =============================================================================
// AZAMAN — Message Action Service (Phase 3.3.4)
//
// API client for: message search, pin/unpin, star/unstar, forward, get starred
// Uses ApiClient (http-based) instead of dio.
// =============================================================================

import 'dart:convert';
import 'package:flutter/foundation.dart';

import 'package:azaman/services/api_client.dart';

class MessageActionService {
  /// Test seam: when set, tests record the exact request paths through this
  /// client instead of the real one (URL construction contracts).
  @visibleForTesting
  static ApiClient? testClientOverride;

  static ApiClient? _clientInstance;
  static ApiClient get _client =>
      testClientOverride ?? (_clientInstance ??= ApiClient());

  /// Search messages across conversations
  static Future<List<Map<String, dynamic>>> searchMessages({
    required String query,
    String context = 'all',
    String? conversationId,
    bool Function()? stillWanted,
  }) async {
    if (context == 'direct' &&
        (conversationId == null ||
            conversationId.trim().isEmpty ||
            stillWanted == null ||
            !stillWanted())) {
      throw StateError('This chat cannot be searched remotely.');
    }
    final payload = {
      'query': query,
      'context': context,
      if (conversationId != null) 'conversationId': conversationId,
    };
    const path = '/messages/search';
    final response = stillWanted == null
        ? await _client.post(path, payload)
        : await _client.postWhileCurrent(
            path,
            payload,
            stillWanted: stillWanted,
          );
    if (stillWanted != null && !stillWanted()) {
      throw StateError('This search is no longer current.');
    }
    final body = jsonDecode(response.body);
    return List<Map<String, dynamic>>.from(body['data'] as List);
  }

  /// Toggle pin status on a message
  static Future<Map<String, dynamic>> togglePin({
    required String context,
    required String messageId,
  }) async {
    final response = await _client.patch('/messages/$context/$messageId/pin');
    final body = jsonDecode(response.body);
    return body['data'] as Map<String, dynamic>;
  }

  /// Toggle star status on a message
  static Future<Map<String, dynamic>> toggleStar({
    required String context,
    required String messageId,
  }) async {
    final response = await _client.patch('/messages/$context/$messageId/star');
    final body = jsonDecode(response.body);
    return body['data'] as Map<String, dynamic>;
  }

  /// Get all starred messages
  static Future<List<Map<String, dynamic>>> getStarredMessages() async {
    final response = await _client.get('/messages/starred');
    final body = jsonDecode(response.body);
    return List<Map<String, dynamic>>.from(body['data'] as List);
  }

  /// Forward a message to another conversation.
  ///
  /// Call only from an explicit confirmation: the server cannot recognise a
  /// repeat, so this never retries by itself. Returns the stored copy; throws
  /// when the answer does not name one, so a caller never reports an
  /// unconfirmed forward as done.
  static Future<Map<String, dynamic>> forwardMessage({
    required String messageId,
    required String fromContext,
    required String toContext,
    required String toConversationId,
  }) async {
    final response = await _client.post('/messages/forward', {
      'messageId': messageId,
      'fromContext': fromContext,
      'toContext': toContext,
      'toConversationId': toConversationId,
    });
    final body = jsonDecode(response.body);
    final copy = body is Map ? body['data'] : null;
    if (copy is! Map<String, dynamic> || '${copy['id'] ?? ''}'.isEmpty) {
      throw const FormatException('The forwarded message was not confirmed');
    }
    return copy;
  }
}
