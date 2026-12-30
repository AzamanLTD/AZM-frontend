// =============================================================================
// CHAT PROFILE SERVICE — Phase UI-5 (2026-05-26)
//
// REST client for the Chat Profile + Vault aggregator endpoints. Wraps:
//   • GET   /api/friends/:friendshipId/profile           — identity tier
//   • PATCH /api/friends/:friendshipId/nickname          — set/clear nickname
//   • GET   /api/friends/:friendshipId/media             — vault tab 1
//   • GET   /api/friends/:friendshipId/docs-links        — vault tab 2
//   • GET   /api/friends/:friendshipId/receipts          — vault tab 4
//   (Tickets — vault tab 3 — already served by `/api/tickets`.)
//
// All requests authenticated via the shared `apiClient` (JWT bearer).
// =============================================================================

import 'dart:convert';

import 'package:azaman/utils/person_name.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/team_badge.dart';

class ChatProfileFriend {
  final int id;
  final String username;
  final String? profilePictureUrl;
  final String kycStatus;
  final String? role;

  /// Null when the server did not say: unknown is shown as "—", never as 0.
  final int? tradesCompleted;

  /// 0..1, or null when the server did not say (shown as "—", never 0%).
  final double? completionRate;

  /// Someone from the Azaman team.
  final TeamBadge? badge;
  final int positiveReviews;
  final int negativeReviews;
  final String? loyaltyTier;
  final DateTime createdAt;
  // Phase UI-6 + UI-7: pre-computed trust signals from the BE.
  // `completedTransactions` is the global count surfaced in the chat
  // AppBar; the `breakdown` powers the tap-popup and the vault identity
  // tier without any FE re-aggregation.
  final int completedTransactions;

  /// The name they chose.
  final String? displayName;

  /// What to call them: the chosen name, else the handle, else ''.
  String get name =>
      PersonName.of({'displayName': displayName, 'username': username}) ?? '';
  final TrustBreakdown? completedTransactionsBreakdown;
  final double? rating;
  final bool isVerifiedVendor;

  const ChatProfileFriend({
    required this.id,
    required this.username,
    this.displayName,
    required this.kycStatus,
    required this.positiveReviews,
    required this.negativeReviews,
    required this.createdAt,
    required this.completedTransactions,
    required this.isVerifiedVendor,
    this.profilePictureUrl,
    this.role,
    this.loyaltyTier,
    this.completedTransactionsBreakdown,
    this.rating,
    this.tradesCompleted,
    this.completionRate,
    this.badge,
  });

  factory ChatProfileFriend.fromJson(Map<String, dynamic> json) {
    final ratingRaw = json['rating'];
    return ChatProfileFriend(
      id: json['id'] is int
          ? json['id']
          : int.tryParse(json['id'].toString()) ?? 0,
      username: (json['username'] ?? '').toString(),
      displayName: json['displayName']?.toString(),
      profilePictureUrl: json['profilePictureUrl']?.toString(),
      kycStatus: (json['kycStatus'] ?? 'UNVERIFIED').toString(),
      role: json['role']?.toString(),
      badge: TeamBadge.parse(json['teamBadge']),
      // A missing or unreadable figure is unknown (null), not zero.
      tradesCompleted: json['tradesCompleted'] is num
          ? (json['tradesCompleted'] as num).toInt()
          : int.tryParse('${json['tradesCompleted'] ?? ''}'),
      completionRate: json['completionRate'] is num
          ? (json['completionRate'] as num).toDouble()
          : double.tryParse('${json['completionRate'] ?? ''}'),
      positiveReviews: json['positiveReviews'] is int
          ? json['positiveReviews']
          : int.tryParse('${json['positiveReviews'] ?? 0}') ?? 0,
      negativeReviews: json['negativeReviews'] is int
          ? json['negativeReviews']
          : int.tryParse('${json['negativeReviews'] ?? 0}') ?? 0,
      loyaltyTier: json['loyaltyTier']?.toString(),
      createdAt: DateTime.parse(json['createdAt'].toString()),
      // Defensive int parse — older BE deploys may not yet return these.
      completedTransactions: json['completedTransactions'] is int
          ? json['completedTransactions']
          : int.tryParse('${json['completedTransactions'] ?? 0}') ?? 0,
      completedTransactionsBreakdown:
          json['completedTransactionsBreakdown'] is Map<String, dynamic>
          ? TrustBreakdown.fromJson(
              json['completedTransactionsBreakdown'] as Map<String, dynamic>,
            )
          : null,
      rating: ratingRaw == null
          ? null
          : (ratingRaw is num
                ? ratingRaw.toDouble()
                : double.tryParse(ratingRaw.toString())),
      isVerifiedVendor: json['isVerifiedVendor'] == true,
    );
  }
}

class ChatProfileResponse {
  final String friendshipId;
  final DateTime friendSince;
  final String friendshipStatus;
  final ChatProfileFriend friend;
  final String? myNicknameForFriend;
  final int mutualTradesCompleted;

  const ChatProfileResponse({
    required this.friendshipId,
    required this.friendSince,
    required this.friendshipStatus,
    required this.friend,
    required this.mutualTradesCompleted,
    this.myNicknameForFriend,
  });

  factory ChatProfileResponse.fromJson(Map<String, dynamic> json) {
    return ChatProfileResponse(
      friendshipId: (json['friendshipId'] ?? '').toString(),
      friendSince: DateTime.parse(json['friendSince'].toString()),
      friendshipStatus: (json['friendshipStatus'] ?? 'ACCEPTED').toString(),
      friend: ChatProfileFriend.fromJson(
        json['friend'] as Map<String, dynamic>,
      ),
      myNicknameForFriend: json['myNicknameForFriend']?.toString(),
      mutualTradesCompleted: json['mutualTradesCompleted'] is int
          ? json['mutualTradesCompleted']
          : int.tryParse(json['mutualTradesCompleted'].toString()) ?? 0,
    );
  }
}

/// The media and docs tabs share a row shape. A group row belongs to a
/// group only. Direct and ticket rows belong to a friendship.
class VaultItem {
  final String source; // DIRECT | TICKET | GROUP
  final String id;
  final String? friendshipId;
  final String? groupId;
  final String? ticketId;
  final int senderId;
  final String type; // IMAGE | VIDEO | DOCUMENT | LINK
  final String? content; // for LINK type, this is the URL
  final String? mediaUrl;
  final String? mediaMimeType;
  final int? mediaSize;
  final int? mediaDuration;
  final Map<String, dynamic>? linkPreview;
  final DateTime createdAt;
  final DateTime? expiresAt;

  /// An older server may omit expiry altogether. Its rows are readable, but
  /// must not create durable references in the phone's storage report.
  final bool expiryKnown;

  bool get isExpired => expiresAt?.isAfter(DateTime.now()) == false;

  const VaultItem({
    required this.source,
    required this.id,
    required this.senderId,
    required this.type,
    required this.createdAt,
    this.friendshipId,
    this.groupId,
    this.expiresAt,
    this.expiryKnown = true,
    this.ticketId,
    this.content,
    this.mediaUrl,
    this.mediaMimeType,
    this.mediaSize,
    this.mediaDuration,
    this.linkPreview,
  });

  factory VaultItem.fromJson(Map<String, dynamic> json) {
    final expiry = json['expiresAt'];
    final type = (json['type'] ?? 'TEXT').toString().toUpperCase();
    final link = type == 'LINK';
    final preview = json['linkPreview'];
    final samePage =
        link &&
        json['editedAt'] == null &&
        preview is Map<String, dynamic> &&
        preview['url'] == json['content'];
    return VaultItem(
      source: (json['source'] ?? 'DIRECT').toString(),
      id: (json['id'] ?? '').toString(),
      friendshipId: json['friendshipId'] as String?,
      groupId: json['groupId'] as String?,
      ticketId: json['ticketId']?.toString(),
      senderId: json['senderId'] is int
          ? json['senderId']
          : int.tryParse(json['senderId'].toString()) ?? 0,
      type: type,
      content: json['content']?.toString(),
      mediaUrl: link ? null : json['mediaUrl']?.toString(),
      mediaMimeType: link ? null : json['mediaMimeType']?.toString(),
      mediaSize: !link && json['mediaSize'] is int
          ? json['mediaSize'] as int
          : null,
      mediaDuration: json['mediaDuration'] is int
          ? json['mediaDuration'] as int
          : null,
      linkPreview: samePage
          ? {
              for (final key in const ['url', 'title', 'siteName'])
                if (preview[key] is String) key: preview[key],
            }
          : null,
      createdAt: DateTime.parse(json['createdAt'].toString()),
      expiresAt: expiry == null ? null : _expiry(expiry),
      expiryKnown: json.containsKey('expiresAt'),
    );
  }

  // DateTime.parse normalises impossible dates, which could extend a
  // disappearing message into the next month. Require an absolute instant.
  static DateTime _expiry(Object raw) {
    if (raw is String &&
        RegExp(
          r'^\d{4}-\d\d-\d\dT(?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d(?:\.\d{1,6})?(?:Z|[+-](?:[01]\d|2[0-3]):[0-5]\d)$',
        ).hasMatch(raw)) {
      final day = raw.substring(0, 10);
      final date = DateTime.tryParse('${day}T00:00:00Z');
      final instant = DateTime.tryParse(raw);
      if (instant != null && date?.toIso8601String().startsWith(day) == true) {
        return instant;
      }
    }
    throw const FormatException('Invalid shared item expiry.');
  }
}

/// Receipt row for the Receipts vault tab. One PeerTransfer per row,
/// with direction flipped relative to the observer.
class ReceiptItem {
  final String id;
  final String friendshipId;
  final double amount;
  final String currency;
  final String? reference;
  final String type; // SEND | REQUEST
  final String
  status; // PENDING | COMPLETED | DECLINED | FAILED | INSUFFICIENT_FUNDS
  final String direction; // SENT | RECEIVED
  final Map<String, dynamic>? counterparty;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? downloadUrl;

  const ReceiptItem({
    required this.id,
    required this.friendshipId,
    required this.amount,
    required this.currency,
    required this.type,
    required this.status,
    required this.direction,
    required this.createdAt,
    required this.updatedAt,
    this.reference,
    this.counterparty,
    this.downloadUrl,
  });

  factory ReceiptItem.fromJson(Map<String, dynamic> json) {
    final amountRaw = json['amount'];
    return ReceiptItem(
      id: (json['id'] ?? '').toString(),
      friendshipId: (json['friendshipId'] ?? '').toString(),
      amount: amountRaw is num
          ? amountRaw.toDouble()
          : double.tryParse(amountRaw.toString()) ?? 0.0,
      currency: (json['currency'] ?? 'GHS').toString(),
      reference: json['reference']?.toString(),
      type: (json['type'] ?? 'SEND').toString(),
      status: (json['status'] ?? 'COMPLETED').toString(),
      direction: (json['direction'] ?? 'SENT').toString(),
      counterparty: json['counterparty'] is Map<String, dynamic>
          ? json['counterparty'] as Map<String, dynamic>
          : null,
      createdAt: DateTime.parse(json['createdAt'].toString()),
      updatedAt: DateTime.parse(json['updatedAt'].toString()),
      downloadUrl: json['downloadUrl']?.toString(),
    );
  }

  bool get isCompleted => status == 'COMPLETED';
}

// ─────────────────────────────────────────────────────────────────────────────
// Phase UI-7 (2026-05-27): per-category trust breakdown. Always returned
// alongside `completedTransactions` so the AppBar tap-popup and the vault
// identity tier card share one source of truth and never re-aggregate.
//
//   tradesCompleted    — formal P2P escrow trades (User.tradesCompleted)
//   completedTransfers — fulfilled PeerTransfer rows (off-ticket money)
//   closedTickets      — Ticket workspaces with status=CLOSED
//
// `total` is the sum, returned for convenience so callers don't have to
// add the three columns themselves.
// ─────────────────────────────────────────────────────────────────────────────
class TrustBreakdown {
  /// Each count is null when it is not known, and shown as "\u2014".
  final int? tradesCompleted;
  final int? completedTransfers;
  final int? closedTickets;

  const TrustBreakdown({
    required this.tradesCompleted,
    required this.completedTransfers,
    required this.closedTickets,
  });

  /// The sum, or null while any part is unknown: a partial sum would pass for
  /// the whole.
  int? get total {
    final t = tradesCompleted;
    final c = completedTransfers;
    final k = closedTickets;
    if (t == null || c == null || k == null) return null;
    return t + c + k;
  }

  factory TrustBreakdown.fromJson(Map<String, dynamic> json) {
    int? parse(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    return TrustBreakdown(
      tradesCompleted: parse(json['tradesCompleted']),
      completedTransfers: parse(json['completedTransfers']),
      closedTickets: parse(json['closedTickets']),
    );
  }

  static const empty = TrustBreakdown(
    tradesCompleted: 0,
    completedTransfers: 0,
    closedTickets: 0,
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Phase UI-6 (2026-05-27): Chat-header trust metrics. Lightweight payload
// fetched by the chat AppBar to render the persistent subtitle line:
//
//   ⭐ {rating} · {completedTransactions} Completed Transactions   (+ ✓ for verified vendors)
//
// `rating` is null when the friend has no reviews yet — UI suppresses the
// star icon entirely in that case.
// ─────────────────────────────────────────────────────────────────────────────
class ChatTrustMetrics {
  final int completedTransactions;
  // Phase UI-7: breakdown — always returned by current BE; defaults to
  // an empty breakdown when an older BE deploy is in front of a new FE.
  final TrustBreakdown breakdown;
  final double? rating; // 5-star scale, null when no reviews
  final int positiveReviews;
  final int negativeReviews;
  final bool isVerifiedVendor;
  final String kycStatus;

  const ChatTrustMetrics({
    required this.completedTransactions,
    required this.breakdown,
    required this.positiveReviews,
    required this.negativeReviews,
    required this.isVerifiedVendor,
    required this.kycStatus,
    this.rating,
  });

  factory ChatTrustMetrics.fromJson(Map<String, dynamic> json) {
    final ratingRaw = json['rating'];
    final breakdownRaw = json['breakdown'];
    return ChatTrustMetrics(
      completedTransactions: json['completedTransactions'] is int
          ? json['completedTransactions']
          : int.tryParse(json['completedTransactions'].toString()) ?? 0,
      breakdown: breakdownRaw is Map<String, dynamic>
          ? TrustBreakdown.fromJson(breakdownRaw)
          : TrustBreakdown.empty,
      rating: ratingRaw == null
          ? null
          : (ratingRaw is num
                ? ratingRaw.toDouble()
                : double.tryParse(ratingRaw.toString())),
      positiveReviews: json['positiveReviews'] is int
          ? json['positiveReviews']
          : int.tryParse('${json['positiveReviews'] ?? 0}') ?? 0,
      negativeReviews: json['negativeReviews'] is int
          ? json['negativeReviews']
          : int.tryParse('${json['negativeReviews'] ?? 0}') ?? 0,
      isVerifiedVendor: json['isVerifiedVendor'] == true,
      kycStatus: (json['kycStatus'] ?? 'UNVERIFIED').toString(),
    );
  }
}

class VaultListResponse<T> {
  final List<T> items;
  final int count;
  final bool hasMore;
  final String? nextCursor;
  const VaultListResponse({
    required this.items,
    required this.count,
    this.hasMore = false,
    this.nextCursor,
  });
}

class ChatProfileService {
  ChatProfileService._();
  static final ChatProfileService instance = ChatProfileService._();

  Future<ChatProfileResponse> getProfile(String friendshipId) async {
    final res = await apiClient.get('/friends/$friendshipId/profile');
    final body = jsonDecode(res.body);
    if (res.statusCode != 200 || body['profile'] == null) {
      throw _exception(res.statusCode, body, 'Profile fetch failed');
    }
    return ChatProfileResponse.fromJson(
      body['profile'] as Map<String, dynamic>,
    );
  }

  /// Set the caller's local nickname for this friend. Pass null or an empty
  /// string to clear it.
  Future<String?> setNickname(String friendshipId, String? nickname) async {
    final res = await apiClient.patch(
      '/friends/$friendshipId/nickname',
      body: {'nickname': nickname},
    );
    final body = jsonDecode(res.body);
    if (res.statusCode != 200) {
      throw _exception(res.statusCode, body, 'Nickname update failed');
    }
    return body['nickname']?.toString();
  }

  Future<VaultListResponse<VaultItem>> getMedia(
    String friendshipId, {
    String? type,
    String? cursor,
    int limit = 50,
  }) => _vaultPage(
    friendshipId,
    media: true,
    type: type?.toUpperCase(),
    cursor: cursor,
    limit: limit,
  );

  Future<VaultListResponse<VaultItem>> getDocsAndLinks(
    String friendshipId, {
    String? cursor,
    int limit = 50,
  }) => _vaultPage(friendshipId, media: false, cursor: cursor, limit: limit);

  Future<VaultListResponse<VaultItem>> getGroupMedia(
    String groupId, {
    String? type,
    String? cursor,
    int limit = 50,
  }) => _vaultPage(
    groupId,
    group: true,
    media: true,
    type: type?.toUpperCase(),
    cursor: cursor,
    limit: limit,
  );

  Future<VaultListResponse<VaultItem>> getGroupDocsAndLinks(
    String groupId, {
    String? cursor,
    int limit = 50,
  }) => _vaultPage(
    groupId,
    group: true,
    media: false,
    cursor: cursor,
    limit: limit,
  );

  static bool _validCursor(Object? cursor) =>
      cursor is String &&
      cursor.length <= 1024 &&
      RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(cursor);

  static bool _webLink(Object? value) {
    if (value is! String ||
        value.length > 2048 ||
        RegExp(r'[\s\\\x00-\x1f]').hasMatch(value)) {
      return false;
    }
    final uri = Uri.tryParse(value);
    return uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty;
  }

  Future<VaultListResponse<VaultItem>> _vaultPage(
    String chatId, {
    bool group = false,
    required bool media,
    required int limit,
    String? type,
    String? cursor,
  }) async {
    if (chatId.trim().isEmpty || chatId == '.' || chatId == '..') {
      throw ArgumentError('Choose a conversation.');
    }
    RangeError.checkValueInInterval(limit, 1, 100, 'limit');
    if (type != null && type != 'IMAGE' && type != 'VIDEO') {
      throw ArgumentError('Choose photos or videos.');
    }
    if (cursor != null && !_validCursor(cursor)) {
      throw const ChatProfileServiceException(
        statusCode: 400,
        code: 'INVALID_CURSOR',
        message: 'Refresh these shared items.',
      );
    }
    final query = Uri(
      queryParameters: {
        'limit': '$limit',
        if (type != null) 'type': type,
        if (cursor != null) 'cursor': cursor,
      },
    ).query;
    final section = media ? 'media' : 'docs-links';
    final route = group ? 'group-chats' : 'friends';
    final res = await apiClient.get(
      '/$route/${Uri.encodeComponent(chatId)}/$section?$query',
    );
    final body = jsonDecode(res.body);
    const invalid = FormatException('Could not verify the shared items.');
    if (body is! Map<String, dynamic>) throw invalid;
    if (res.statusCode != 200 || body['success'] != true) {
      throw _exception(res.statusCode, body, 'Shared items fetch failed');
    }

    // Legacy servers returned a single page. Never append that first page
    // as a continuation after a server rollback.
    final paged = body.containsKey('hasMore') || body.containsKey('nextCursor');
    final rows = body['items'];
    final more = body['hasMore'];
    final next = body['nextCursor'];
    if (rows is! List ||
        rows.length > limit ||
        body['count'] != rows.length ||
        (!paged && (group || cursor != null)) ||
        (paged && (more is! bool || !body.containsKey('nextCursor'))) ||
        (more == true ? !_validCursor(next) || next == cursor : next != null)) {
      throw invalid;
    }
    final types = media ? const {'IMAGE', 'VIDEO'} : const {'DOCUMENT', 'LINK'};
    final items = <VaultItem>[];
    bool validId(Object? id) => id is String && id.trim().isNotEmpty;
    bool belongs(Map<String, dynamic> row) {
      if (group) {
        return row['source'] == 'GROUP' &&
            row['groupId'] == chatId &&
            row['friendshipId'] == null &&
            row['ticketId'] == null &&
            row['senderId'] is int;
      }
      return row['friendshipId'] == chatId &&
          row['groupId'] == null &&
          (row['source'] == 'DIRECT'
              ? row['ticketId'] == null
              : row['source'] == 'TICKET' && validId(row['ticketId']));
    }

    for (final row in rows) {
      if (row is! Map<String, dynamic> ||
          !belongs(row) ||
          !validId(row['id']) ||
          (int.tryParse('${row['senderId']}') ?? 0) <= 0 ||
          !types.contains(row['type']) ||
          (type != null && row['type'] != type) ||
          (paged && !row.containsKey('expiresAt'))) {
        throw invalid;
      }
      final metadata = row['metadata'];
      if (row['deletedAt'] != null ||
          row['isDeleted'] == true ||
          (metadata is Map && metadata.containsKey('e2ee')) ||
          (row['type'] == 'LINK' && !_webLink(row['content']))) {
        continue;
      }
      final item = VaultItem.fromJson(row);
      if (!item.isExpired) items.add(item);
    }
    return VaultListResponse<VaultItem>(
      items: items,
      count: items.length,
      hasMore: more == true,
      nextCursor: next as String?,
    );
  }

  Future<VaultListResponse<ReceiptItem>> getReceipts(
    String friendshipId, {
    String? status,
    String? cursor,
    int limit = 50,
  }) async {
    final params = <String, String>{
      'limit': '$limit',
      if (status != null) 'status': status.toUpperCase(),
      if (cursor != null) 'cursor': cursor,
    };
    final query = params.entries
        .map(
          (e) =>
              '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
        )
        .join('&');
    final res = await apiClient.get('/friends/$friendshipId/receipts?$query');
    final body = jsonDecode(res.body);
    if (res.statusCode != 200) {
      throw _exception(res.statusCode, body, 'Receipts fetch failed');
    }
    final items = (body['items'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ReceiptItem.fromJson)
        .toList();
    return VaultListResponse<ReceiptItem>(
      items: items,
      count: body['count'] is int ? body['count'] : items.length,
      hasMore: body['hasMore'] == true,
      nextCursor: body['nextCursor']?.toString(),
    );
  }

  ChatProfileServiceException _exception(
    int code,
    Map<String, dynamic> body,
    String fallback,
  ) {
    return ChatProfileServiceException(
      statusCode: code,
      message: body['message']?.toString() ?? fallback,
      code: body['code'] is String ? body['code'] as String : null,
    );
  }

  /// Phase UI-6: lightweight trust-metrics fetch for the chat AppBar.
  /// Cheaper than [getProfile] — skips mutual-trade aggregation and
  /// nickname resolution. Used by the persistent header subtitle.
  Future<ChatTrustMetrics> getTrustMetrics(String friendshipId) async {
    final res = await apiClient.get('/friends/$friendshipId/trust-metrics');
    final body = jsonDecode(res.body);
    if (res.statusCode != 200 || body['metrics'] == null) {
      throw _exception(res.statusCode, body, 'Trust metrics fetch failed');
    }
    return ChatTrustMetrics.fromJson(body['metrics'] as Map<String, dynamic>);
  }
}

class ChatProfileServiceException implements Exception {
  final int statusCode;
  final String? code;
  final String message;
  const ChatProfileServiceException({
    required this.statusCode,
    required this.message,
    this.code,
  });

  @override
  String toString() => 'ChatProfileServiceException($statusCode): $message';
}
