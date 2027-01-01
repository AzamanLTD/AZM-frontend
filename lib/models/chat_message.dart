// lib/models/chat_message.dart
// AZAMAN PREMIUM — Unified Chat Message Model
// Used by: FriendChatScreen, TransactionChatScreen, GroupChatScreen, TicketWorkspaceScreen

import 'package:azaman/utils/person_name.dart';
import 'package:azaman/widgets/team_badge.dart';

double? chatAmount(Object? raw) {
  if (raw is! num && raw is! String) return null;
  final amount = double.tryParse(raw.toString());
  return amount != null && amount.isFinite && amount > 0 ? amount : null;
}

/// `waiting` and `failed` are messages the server has not confirmed: the first
/// is sent by itself when the connection returns, the second needs the member.
enum MessageStatus { waiting, sending, sent, delivered, read, failed }

enum MessageKind {
  text,
  image,
  video,
  audio,
  document,
  link,
  sticker,
  system,
  transaction,
  timeRequest,
  timeApproved,
  timeRejected,
  ticketLink,
  susuEvent,
  adminIntervention,
  // Peer-to-peer money transfers (friend-to-friend chat) — rendered as an
  // animated money card instead of a plain text bubble (2026-07-06).
  peerTransfer,
  transferRequest,
  // "Pay for me": a friend's restaurant bill (or their part of it) sent to
  // be paid from your wallet in their name (BILL_PAY_REQUEST).
  billPayRequest,
  // A payment request, a split bill or a receipt shown as one card in the
  // thread (metadata.financeMoment says which). A summary, never a way to
  // move money.
  financeMoment,
}

class ChatReaction {
  final String emoji;
  final List<int> userIds;
  const ChatReaction({required this.emoji, required this.userIds});
  int get count => userIds.length;
}

class ChatMessage {
  // ── Identity ─────────────────────────────────────────────────────────
  final String id; // server UUID (empty until ACK'd)
  final String localId; // client UUID — generated at send time
  final String senderId;
  final String? senderUsername;
  final String? senderAvatar;

  /// The sender's Azaman team badge, as the server sent it.
  final TeamBadge? senderBadge;
  final bool isMe;

  // ── Content ──────────────────────────────────────────────────────────
  /// Network content, quotes and caches never contain decrypted text. The
  /// presence of a marker is authoritative even for a malformed envelope.
  static const encryptedLabel = 'Encrypted message';
  final String text;
  final MessageKind kind;
  final bool isEncrypted;
  final String? _decryptedText;

  /// For plain Text inside a direct conversation only. Never linkify, quote,
  /// forward, serialize, or make a notification out of this value.
  String? get decryptedText =>
      isEncrypted && !isDeleted && !isExpired ? _decryptedText : null;

  bool get isTransactionRecord => _recordKind(kind);

  static bool _recordKind(MessageKind kind) => switch (kind) {
    MessageKind.transaction ||
    MessageKind.peerTransfer ||
    MessageKind.transferRequest ||
    MessageKind.billPayRequest ||
    MessageKind.financeMoment ||
    MessageKind.ticketLink ||
    MessageKind.susuEvent => true,
    _ => false,
  };
  final DateTime timestamp;
  MessageStatus status; // mutable — updated by socket events

  // ── Media ─────────────────────────────────────────────────────────────
  /// A photo's or video's pixel size, when the sender's app or the upload
  /// measured it (kept under metadata.media). Null for older messages.
  ({int width, int height})? get mediaDimensions {
    final media = metadata?['media'];
    if (media is! Map) return null;
    final w = _positiveInt(media['width']);
    final h = _positiveInt(media['height']);
    return w != null && h != null ? (width: w, height: h) : null;
  }

  final String? mediaUrl;

  /// Where this phone holds the photo, video, voice note or document it is
  /// sending. The bubble shows this copy, before and just after the upload.
  final String? localFile;

  bool get hasMedia => (mediaUrl ?? '').isNotEmpty || localFile != null;

  /// Missing local copies still need the upload path to report ChatFileGone.
  /// Never send an empty attachment as if the file had already arrived.
  bool get needsUpload =>
      (mediaUrl ?? '').isEmpty &&
      (localFile != null ||
          (id.isEmpty &&
              const {
                MessageKind.image,
                MessageKind.video,
                MessageKind.audio,
                MessageKind.document,
              }.contains(kind)));

  final String? mediaType;
  final String? mediaMimeType;
  final int? mediaSize;
  final int? mediaDuration;
  final List<int>? waveformPeaks;
  final Map<String, dynamic>? linkPreview;

  // ── Reply / Forward ───────────────────────────────────────────────────
  final String? replyToId;
  final String? replyToText;
  final String? replyToSenderName;
  final String? forwardedFromUser;

  // ── Edit / Delete ─────────────────────────────────────────────────────
  bool isDeleted;
  bool isEdited;
  String? editedContent; // original content before edit (for history)

  // ── Reactions ─────────────────────────────────────────────────────────
  // Map<emoji, List<userId>>  — server sends {"❤️": [1, 2], "👍": [3]}
  Map<String, List<int>> reactions;
  bool? isStarred;
  bool? isPinned;

  // ── Context-specific ──────────────────────────────────────────────────
  // For transaction messages (money transfer cards)
  final double? amount;
  final String? currency;
  // For stickers
  final String? stickerAssetPath;
  final bool isAnimatedSticker;
  // For SUSU_EVENT cards
  final Map<String, dynamic>? metadata;

  /// Set when this message answers a story. The server alone writes it.
  /// `picture` is there while that story is up; the words outlive it.
  ({bool reaction, String? picture, bool video})? get storyReply {
    final reply = metadata?['storyReply'];
    if (reply is! Map || reply['storyId'] == null) return null;
    final shown = reply['picture'];
    final until = shown is Map
        ? DateTime.tryParse('${shown['expiresAt']}')
        : null;
    final live = until != null && until.isAfter(DateTime.now());
    final address = live ? (shown as Map)['mediaUrl']?.toString() : null;
    return (
      reaction: reply['reaction'] == true,
      picture: address == null || address.isEmpty ? null : address,
      video: live && (shown as Map)['mediaType'] == 'VIDEO',
    );
  }

  // ── Disappearing messages (Phase 2) ──────────────────────────────────
  /// If non-null, the message auto-disappears after this many seconds.
  final int? disappearAfterSeconds;

  /// Server-computed expiry timestamp. When this passes, the bubble is
  /// visually removed and the backend hard-deletes the row.
  final DateTime? expiresAt;

  /// True when [expiresAt] has passed — used to hide the bubble locally
  /// before the server sweep catches up.
  bool get isExpired =>
      status != MessageStatus.waiting &&
      status != MessageStatus.sending &&
      status != MessageStatus.failed &&
      expiresAt != null &&
      DateTime.now().isAfter(expiresAt!);

  /// A reply may outlive its source, even after the room timer is turned off.
  /// Keep the target ID for navigation without saving an extra copy of its words.
  bool get hasQuoteDeadline =>
      expiresAt != null || (disappearAfterSeconds ?? 0) > 0;
  String? get replySnippet => hasQuoteDeadline ? null : quoteText;

  /// What a reply quotes of this message. A picture or a voice note without
  /// words is named instead of quoted as an empty line.
  String get quoteText => hasQuoteDeadline
      ? 'Disappearing message'
      : text.trim().isNotEmpty
      ? text
      : switch (kind) {
          MessageKind.sticker => 'Sticker',
          MessageKind.image => 'Photo',
          MessageKind.video => 'Video',
          MessageKind.audio => 'Voice note',
          MessageKind.document => 'Document',
          _ => text,
        };

  /// Remaining seconds until expiry (0 if already expired or no timer).
  int get remainingSeconds {
    if (expiresAt == null) return 0;
    final diff = expiresAt!.difference(DateTime.now()).inSeconds;
    return diff > 0 ? diff : 0;
  }

  ChatMessage({
    required this.id,
    required this.localId,
    required this.senderId,
    this.senderUsername,
    this.senderAvatar,
    this.senderBadge,
    required this.isMe,
    required String text,
    required MessageKind kind,
    required this.timestamp,
    this.status = MessageStatus.sending,
    String? mediaUrl,
    String? localFile,
    String? mediaType,
    String? mediaMimeType,
    int? mediaSize,
    int? mediaDuration,
    List<int>? waveformPeaks,
    Map<String, dynamic>? linkPreview,
    String? replyToId,
    String? replyToText,
    String? replyToSenderName,
    String? forwardedFromUser,
    this.isDeleted = false,
    bool isEdited = false,
    String? editedContent,
    this.reactions = const {},
    this.isStarred,
    this.isPinned,
    double? amount,
    String? currency,
    String? stickerAssetPath,
    bool isAnimatedSticker = false,
    Map<String, dynamic>? metadata,
    String? decryptedText,
    this.disappearAfterSeconds,
    this.expiresAt,
  }) : isEncrypted = _sealed(metadata),
       metadata = _sealed(metadata)
           ? Map<String, dynamic>.unmodifiable(_envelope(metadata!))
           : metadata,
       _decryptedText =
           _sealed(metadata) &&
               !isDeleted &&
               decryptedText?.trim().isNotEmpty == true
           ? decryptedText
           : null,
       text = _sealed(metadata) ? encryptedLabel : text,
       kind = _sealed(metadata) ? MessageKind.text : kind,
       mediaUrl = _sealed(metadata) ? null : mediaUrl,
       localFile = _sealed(metadata) ? null : localFile,
       mediaType = _sealed(metadata) ? null : mediaType,
       mediaMimeType = _sealed(metadata) ? null : mediaMimeType,
       mediaSize = _sealed(metadata) ? null : mediaSize,
       mediaDuration = _sealed(metadata) ? null : mediaDuration,
       waveformPeaks = _sealed(metadata) ? null : waveformPeaks,
       linkPreview = _sealed(metadata) ? null : linkPreview,
       replyToId = _sealed(metadata) ? null : replyToId,
       replyToText = _sealed(metadata) ? null : replyToText,
       replyToSenderName = _sealed(metadata) ? null : replyToSenderName,
       forwardedFromUser = _sealed(metadata) ? null : forwardedFromUser,
       isEdited = _sealed(metadata) ? false : isEdited,
       editedContent = _sealed(metadata) ? null : editedContent,
       amount = _sealed(metadata) ? null : amount,
       currency = _sealed(metadata) ? null : currency,
       stickerAssetPath = _sealed(metadata) ? null : stickerAssetPath,
       isAnimatedSticker = _sealed(metadata) ? false : isAnimatedSticker;

  static Map<String, dynamic> _envelope(Map<dynamic, dynamic> metadata) => {
    'e2ee': metadata['e2ee'],
    for (final key in const ['signingPublicKey', 'bindingSignature'])
      if (metadata[key] is String) key: metadata[key],
  };

  static bool _sealed(Map<String, dynamic>? metadata) =>
      metadata?.containsKey('e2ee') == true;

  /// One entry per member per emoji, for both history and live events.
  static Map<String, List<int>>? parseReactions(Object? raw) {
    if (raw is! Map) return null;
    final result = <String, List<int>>{};
    for (final entry in raw.entries) {
      final emoji = entry.key;
      final members = entry.value;
      if (emoji is! String || emoji.trim().isEmpty || members is! List) {
        continue;
      }
      final ids = members.whereType<int>().where((id) => id > 0).toSet();
      if (ids.isNotEmpty) result[emoji] = ids.toList();
    }
    // Only a genuine clear may erase all existing reactions.
    if (result.isEmpty &&
        raw.isNotEmpty &&
        !raw.values.every((v) => v is List && v.isEmpty)) {
      return null;
    }
    return result;
  }

  /// Parse a server JSON payload into a ChatMessage.
  /// Works for DirectMessage, Message (trade), GroupMessage, TicketMessage.
  factory ChatMessage.fromJson(
    Map<String, dynamic> json, {
    required String myUserId,
    MessageStatus initialStatus = MessageStatus.sent,
  }) {
    final metadata = json['metadata'];
    if (metadata is Map && metadata.containsKey('e2ee')) {
      // Do not even parse mixed attachment data, URLs or payment fields.
      // Only trusted local decryption may supply the display-only value.
      json = {
        for (final key in const [
          'id',
          'localId',
          'tempId',
          'senderId',
          'sender',
          'senderDisplayName',
          'senderUsername',
          'senderAvatar',
          'senderTeamBadge',
          'createdAt',
          'isRead',
          'status',
          'deletedAt',
          'reactions',
          'disappearAfterSeconds',
          'expiresAt',
        ])
          key: json[key],
        'metadata': _envelope(metadata),
      };
    }
    final rawSenderId =
        json['senderId']?.toString() ?? json['sender']?['id']?.toString() ?? '';
    final rawType = (json['messageType'] ?? json['type'] ?? 'TEXT')
        .toString()
        .toUpperCase();
    final parsedReactions =
        parseReactions(json['reactions']) ?? <String, List<int>>{};
    List<int>? waveform;
    final rawWave = json['mediaWaveformPeaks'];
    if (rawWave is List) waveform = rawWave.whereType<int>().toList();
    Map<String, dynamic>? lp;
    final rawLp = json['linkPreview'];
    if (rawLp is Map) lp = Map<String, dynamic>.from(rawLp);
    Map<String, dynamic>? meta;
    final rawMeta = json['metadata'];
    if (rawMeta is Map) meta = Map<String, dynamic>.from(rawMeta);
    // A live socket echo names a photo's pixel size at the top level; a
    // stored message keeps it under metadata.media. Both read the same way.
    final liveW = _positiveInt(json['mediaWidth']);
    final liveH = _positiveInt(json['mediaHeight']);
    if (liveW != null && liveH != null) {
      final media = meta?['media'];
      meta = {
        ...?meta,
        'media': {
          if (media is Map) ...Map<String, dynamic>.from(media),
          'width': liveW,
          'height': liveH,
        },
      };
    }

    final serverId = json['id']?.toString() ?? '';
    // Older records can still carry the conversation timer. It cannot
    // remove an official receipt or change a ticket's own business deadline.
    // Never use the body, metadata or sender name to classify a record.
    final kind = _parseKind(rawType);
    final retained = serverId.trim().isNotEmpty && _recordKind(kind);
    // Client keys are scoped to a sender. Only our own echo can reconcile
    // a pending send. A peer's persisted message uses its server identity
    // both on the socket and after history is reloaded.
    final clientId = json['localId']?.toString() ?? json['tempId']?.toString();
    return ChatMessage(
      id: serverId,
      localId:
          (rawSenderId != myUserId && serverId.isNotEmpty) ||
              clientId == null ||
              clientId.isEmpty
          ? serverId
          : clientId,
      senderId: rawSenderId,
      senderUsername:
          PersonName.of({
            'displayName': json['senderDisplayName'],
            'username': json['senderUsername'],
          }) ??
          PersonName.of(json['sender']),
      senderAvatar:
          json['senderAvatar']?.toString() ??
          json['sender']?['profilePictureUrl']?.toString(),
      senderBadge: TeamBadge.parse(
        json['senderTeamBadge'] ?? json['sender']?['teamBadge'],
      ),
      isMe: rawSenderId == myUserId,
      text: json['content']?.toString() ?? json['text']?.toString() ?? '',
      kind: kind,
      timestamp: _parseDate(json['createdAt']),
      // A direct message keeps its read mark in `isRead`; its `status` often
      // stays "sent" after the friend has read it, so `isRead` wins.
      status: json['isRead'] == true
          ? MessageStatus.read
          : _parseStatus(json['status'], initialStatus),
      mediaUrl: json['mediaUrl']?.toString().trim().isEmpty == true
          ? null
          : json['mediaUrl']?.toString(),
      forwardedFromUser:
          (json['forwardedFromUser'] ?? meta?['forwardedFromUser'])?.toString(),
      stickerAssetPath: json['stickerAssetPath']?.toString(),
      isAnimatedSticker: json['stickerIsAnimated'] == true,
      mediaType: json['mediaType']?.toString(),
      mediaMimeType: json['mediaMimeType']?.toString(),
      mediaSize: json['mediaSize'] is int ? json['mediaSize'] as int : null,
      mediaDuration: json['mediaDuration'] is int
          ? json['mediaDuration'] as int
          : null,
      waveformPeaks: waveform,
      linkPreview: lp,
      replyToId: json['replyToId']?.toString(),
      replyToText: json['replyToText']?.toString(),
      replyToSenderName: json['replyToSenderName']?.toString(),
      isDeleted: json['deletedAt'] != null,
      isEdited: json['editedAt'] != null,
      reactions: parsedReactions,
      isStarred: json['isStarred'] as bool?,
      isPinned: json['isPinned'] as bool?,
      // Peer-transfer amount/currency live under metadata, not top-level —
      // fall back there so the transfer card always has a number to show.
      amount: chatAmount(json['amount'] ?? meta?['amount']),
      currency: json['currency']?.toString() ?? meta?['currency']?.toString(),
      metadata: meta,
      disappearAfterSeconds: !retained && json['disappearAfterSeconds'] is int
          ? json['disappearAfterSeconds'] as int
          : null,
      expiresAt: !retained && json['expiresAt'] != null
          ? DateTime.tryParse(json['expiresAt'].toString())?.toLocal()
          : null,
    );
  }

  static MessageKind _parseKind(String t) {
    switch (t) {
      case 'IMAGE':
      case 'IMAGE_PROOF':
        return MessageKind.image;
      case 'VIDEO':
        return MessageKind.video;
      case 'AUDIO':
        return MessageKind.audio;
      case 'DOCUMENT':
        return MessageKind.document;
      case 'LINK':
        return MessageKind.link;
      case 'STICKER':
        return MessageKind.sticker;
      case 'SYSTEM':
      case 'SYSTEM_URGENCY':
        return MessageKind.system;
      case 'MONEY_REQUEST':
      case 'ESCROW_TICKET':
      case 'PAYMENT_TRANSFER':
        return MessageKind.transaction;
      case 'TRANSFER_SENT':
      case 'TRANSFER_COMPLETED':
      case 'TRANSFER_DECLINED':
        return MessageKind.peerTransfer;
      case 'TRANSFER_REQUEST':
        return MessageKind.transferRequest;
      case 'BILL_PAY_REQUEST':
        return MessageKind.billPayRequest;
      case 'FINANCE_MOMENT':
        return MessageKind.financeMoment;
      case 'TICKET_LINK':
        return MessageKind.ticketLink;
      case 'SUSU_EVENT':
        return MessageKind.susuEvent;
      case 'ADMIN_INTERVENTION':
        return MessageKind.adminIntervention;
      default:
        return MessageKind.text;
    }
  }

  static MessageStatus _parseStatus(dynamic s, MessageStatus fallback) {
    switch (s?.toString()) {
      case 'sending':
        return MessageStatus.sending;
      case 'sent':
        return MessageStatus.sent;
      case 'delivered':
        return MessageStatus.delivered;
      case 'read':
        return MessageStatus.read;
      case 'failed':
        return MessageStatus.failed;
      default:
        return fallback;
    }
  }

  /// Serialize to JSON for Socket.IO emission.
  Map<String, dynamic> toJson() {
    final m = <String, dynamic>{
      'id': id,
      'localId': localId,
      'senderId': senderId,
      'content': text,
      'createdAt': timestamp.toUtc().toIso8601String(),
      'status': status.name,
    };
    if (mediaUrl != null) m['mediaUrl'] = mediaUrl;
    if (mediaType != null) m['mediaType'] = mediaType;
    if (replyToId != null) m['replyToId'] = replyToId;
    if (replyToText != null) m['replyToText'] = replyToText;
    if (replyToSenderName != null) m['replyToSenderName'] = replyToSenderName;
    if (disappearAfterSeconds != null) {
      m['disappearAfterSeconds'] = disappearAfterSeconds;
    }
    return m;
  }

  static DateTime _parseDate(dynamic raw) {
    if (raw == null) return DateTime.now();
    if (raw is String) {
      return DateTime.tryParse(raw)?.toLocal() ?? DateTime.now();
    }
    return DateTime.now();
  }

  /// Create an optimistic placeholder before the server ACK arrives.
  factory ChatMessage.optimistic({
    required String localId,
    required String senderId,
    String? senderUsername,
    required String text,
    String? decryptedText,
    MessageKind kind = MessageKind.text,
    String? mediaUrl,
    String? localFile,
    String? mediaType,
    String? mediaMimeType,
    int? mediaSize,
    int? mediaDuration,
    List<int>? waveformPeaks,
    Map<String, dynamic>? linkPreview,
    String? replyToId,
    String? replyToText,
    String? replyToSenderName,
    int? disappearAfterSeconds,
    String? stickerAssetPath,
    bool isAnimatedSticker = false,
    Map<String, dynamic>? metadata,
  }) {
    return ChatMessage(
      id: '',
      localId: localId,
      metadata: metadata,
      senderId: senderId,
      senderUsername: senderUsername,
      isMe: true,
      text: text,
      decryptedText: decryptedText,
      kind: kind,
      timestamp: DateTime.now(),
      status: MessageStatus.sending,
      mediaUrl: mediaUrl,
      localFile: localFile,
      mediaType: mediaType,
      mediaMimeType: mediaMimeType,
      mediaSize: mediaSize,
      linkPreview: linkPreview,
      disappearAfterSeconds: disappearAfterSeconds,
      expiresAt: disappearAfterSeconds != null
          ? DateTime.now().add(Duration(seconds: disappearAfterSeconds))
          : null,
      mediaDuration: mediaDuration,
      waveformPeaks: waveformPeaks,
      replyToId: replyToId,
      replyToText: replyToText,
      replyToSenderName: replyToSenderName,
      stickerAssetPath: stickerAssetPath,
      isAnimatedSticker: isAnimatedSticker,
    );
  }

  /// Swap in server data when message_ack arrives.
  ChatMessage upgradeWithAck(String serverId, DateTime serverTs) {
    return copyWith(
      id: serverId,
      timestamp: serverTs,
      expiresAt: disappearAfterSeconds == null
          ? expiresAt
          : serverTs.add(Duration(seconds: disappearAfterSeconds!)),
      status: status == MessageStatus.read || status == MessageStatus.delivered
          ? status
          : MessageStatus.sent,
    );
  }

  ChatMessage copyWith({
    String? id,
    String? localId,
    String? senderId,
    String? senderUsername,
    bool? isMe,
    String? text,
    String? decryptedText,
    bool clearDecryptedText = false,
    MessageKind? kind,
    DateTime? timestamp,
    MessageStatus? status,
    String? mediaUrl,
    String? localFile,
    bool dropLocalFile = false,
    String? mediaMimeType,
    int? mediaSize,
    String? mediaType,
    int? mediaDuration,
    List<int>? waveformPeaks,
    Map<String, dynamic>? linkPreview,
    String? replyToId,
    String? replyToText,
    String? replyToSenderName,
    bool? isDeleted,
    bool? isEdited,
    Map<String, List<int>>? reactions,
    bool? isStarred,
    bool? isPinned,
    Map<String, dynamic>? metadata,
    int? disappearAfterSeconds,
    DateTime? expiresAt,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      localId: localId ?? this.localId,
      senderId: senderId ?? this.senderId,
      senderUsername: senderUsername ?? this.senderUsername,
      isMe: isMe ?? this.isMe,
      text: text ?? this.text,
      decryptedText: clearDecryptedText
          ? null
          : decryptedText ??
                ((metadata == null || identical(metadata, this.metadata)) &&
                        (id == null || this.id.isEmpty || id == this.id) &&
                        (senderId == null || senderId == this.senderId) &&
                        (localId == null || localId == this.localId)
                    ? this.decryptedText
                    : null),
      kind: kind ?? this.kind,
      timestamp: timestamp ?? this.timestamp,
      status: status ?? this.status,
      mediaUrl: mediaUrl ?? this.mediaUrl,
      localFile: dropLocalFile ? null : (localFile ?? this.localFile),
      mediaType: mediaType ?? this.mediaType,
      mediaDuration: mediaDuration ?? this.mediaDuration,
      waveformPeaks: waveformPeaks ?? this.waveformPeaks,
      linkPreview: linkPreview ?? this.linkPreview,
      replyToId: replyToId ?? this.replyToId,
      replyToText: replyToText ?? this.replyToText,
      replyToSenderName: replyToSenderName ?? this.replyToSenderName,
      isDeleted: isDeleted ?? this.isDeleted,
      isEdited: isEdited ?? this.isEdited,
      reactions: reactions ?? this.reactions,
      isStarred: isStarred ?? this.isStarred,
      isPinned: isPinned ?? this.isPinned,
      // A stale edit or partial socket update cannot downgrade a sealed row.
      metadata: isEncrypted && !_sealed(metadata)
          ? this.metadata
          : metadata ?? this.metadata,
      mediaSize: mediaSize ?? this.mediaSize,
      mediaMimeType: mediaMimeType ?? this.mediaMimeType,
      senderAvatar: senderAvatar,
      senderBadge: senderBadge,
      forwardedFromUser: forwardedFromUser,
      stickerAssetPath: stickerAssetPath,
      isAnimatedSticker: isAnimatedSticker,
      amount: amount,
      currency: currency,
      disappearAfterSeconds:
          disappearAfterSeconds ?? this.disappearAfterSeconds,
      expiresAt: expiresAt ?? this.expiresAt,
    );
  }
}

int? _positiveInt(Object? v) {
  final n = v is int ? v : (v is num ? v.toInt() : int.tryParse('${v ?? ''}'));
  return n != null && n > 0 && n <= 20000 ? n : null;
}
