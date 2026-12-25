// =============================================================================
// SUPPORT — writing to Azaman and reading the answers.
//
//   GET  /support                 my conversations, and whether someone is on
//   POST /support                 open one
//   GET  /support/:id             one conversation; reading it marks it read
//   POST /support/:id/messages    write in it
//
// Every send carries a send-once id that stays the same while the words do, so
// sending again after a lost answer is never kept twice. A server from before
// the support desk has no such address; [SupportService.list] then says null
// and the app keeps to the email address.
// =============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/chat_media_service.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/utils/friendly_date_time.dart';

/// The longest message the server keeps.
const kSupportMessageMax = 4000;

enum SupportKind {
  problem('PROBLEM', 'A problem'),
  feedback('FEEDBACK', 'Feedback');

  const SupportKind(this.wire, this.label);
  final String wire;
  final String label;
}

enum SupportTopic {
  payments('PAYMENTS', 'Money and payments'),
  order('ORDER', 'An order'),
  tripOrStay('TRIP_OR_STAY', 'A trip or a stay'),
  account('ACCOUNT', 'My account'),
  business('BUSINESS', 'My business'),
  other('OTHER', 'Something else');

  const SupportTopic(this.wire, this.label);
  final String wire;
  final String label;

  /// A topic this app does not know yet reads as a plain message.
  static String labelOf(Object? wire) =>
      values.where((t) => t.wire == wire).firstOrNull?.label ?? 'Your message';
}

DateTime? _time(Object? json) =>
    json is String ? DateTime.tryParse(json)?.toLocal() : null;

/// Whether someone is answering now, and when the next shift starts.
@immutable
class SupportHours {
  const SupportHours({required this.someoneOn, this.nextOnAt});

  factory SupportHours.fromJson(Object? json) => json is Map
      ? SupportHours(
          someoneOn: json['someoneOn'] == true,
          nextOnAt: _time(json['nextOnAt']),
        )
      : const SupportHours(someoneOn: false);

  final bool someoneOn;
  final DateTime? nextOnAt;

  /// What is known, and nothing about how long an answer takes.
  String get line {
    if (someoneOn) return 'Someone from Azaman is on now.';
    final next = nextOnAt;
    return next == null
        ? 'Nobody is on right now. Your message waits here for the next person.'
        : 'Nobody is on right now. Next on ${friendlyDateTime(next)}.';
  }
}

@immutable
class SupportConversation {
  const SupportConversation({
    required this.id,
    required this.reference,
    required this.topic,
    required this.status,
    required this.lastMessageAt,
    required this.unread,
    required this.lastText,
    required this.lastFromSupport,
  });

  factory SupportConversation.fromJson(Map json) {
    final last = json['lastMessage'];
    return SupportConversation(
      id: json['id'] as String,
      reference: json['reference'] as String,
      topic: SupportTopic.labelOf(json['topic']),
      status: '${json['status']}',
      lastMessageAt: _time(json['lastMessageAt']),
      unread: json['unread'] == true,
      lastText: last is Map ? '${last['text'] ?? ''}' : '',
      lastFromSupport: last is Map && last['fromSupport'] == true,
    );
  }

  final String id;

  /// What people quote, such as "S-1042".
  final String reference;
  final String topic;
  final String status;
  final DateTime? lastMessageAt;

  /// Azaman wrote something this person has not opened.
  final bool unread;
  final String lastText;
  final bool lastFromSupport;

  bool get solved => status == 'SOLVED';

  String get statusLabel => switch (status) {
    'NEW' => 'Sent',
    'WAITING' => 'Answered',
    'SOLVED' => 'Solved',
    _ => 'Open',
  };
}

@immutable
class SupportMessage {
  const SupportMessage({
    required this.id,
    required this.fromSupport,
    required this.text,
    required this.at,
    this.imageUrl,
    this.seenBySupport = false,
  });

  factory SupportMessage.fromJson(Map json) => SupportMessage(
    id: json['id'] as String,
    fromSupport: json['fromSupport'] as bool,
    text: json['text'] as String,
    at: _time(json['createdAt']),
    imageUrl: json['imageUrl'] as String?,
    seenBySupport: json['seenBySupport'] == true,
  );

  final String id;
  final bool fromSupport;
  final String text;
  final DateTime? at;
  final String? imageUrl;
  final bool seenBySupport;
}

@immutable
class SupportList {
  const SupportList({
    required this.hours,
    required this.conversations,
    this.nextCursor,
  });

  final SupportHours hours;
  final List<SupportConversation> conversations;
  final String? nextCursor;

  /// This list with the [next] page behind it. A conversation that moved up
  /// between the two reads is shown once.
  SupportList followedBy(SupportList next) {
    final known = {for (final c in conversations) c.id};
    return SupportList(
      hours: next.hours,
      conversations: [
        ...conversations,
        for (final c in next.conversations)
          if (!known.contains(c.id)) c,
      ],
      nextCursor: next.nextCursor,
    );
  }
}

/// A conversation and its messages, oldest first.
@immutable
class SupportThread {
  const SupportThread({
    required this.conversation,
    required this.messages,
    required this.hours,
    this.olderCursor,
  });

  factory SupportThread.fromJson(Map<String, dynamic> json) => SupportThread(
    conversation: SupportConversation.fromJson(json['conversation'] as Map),
    messages: [
      for (final m in json['messages'] as List)
        SupportMessage.fromJson(m as Map),
    ],
    hours: SupportHours.fromJson(json['desk']),
    olderCursor: json['olderCursor'] as String?,
  );

  final SupportConversation conversation;
  final List<SupportMessage> messages;
  final SupportHours hours;
  final String? olderCursor;

  /// This newest page, keeping the earlier messages [before] already read. If
  /// the two do not meet, the gap stays reachable through the older pages.
  SupportThread after(SupportThread? before) {
    if (before == null || messages.isEmpty) return this;
    final joins = before.messages.indexWhere((m) => m.id == messages.first.id);
    if (joins <= 0) return this;
    return SupportThread(
      conversation: conversation,
      messages: [...before.messages.take(joins), ...messages],
      hours: hours,
      olderCursor: before.olderCursor,
    );
  }

  SupportThread withEarlier(SupportThread page) => SupportThread(
    conversation: conversation,
    messages: [...page.messages, ...messages],
    hours: hours,
    olderCursor: page.olderCursor,
  );
}

class SupportService {
  SupportService(this._api, {Future<String> Function(File picture)? upload})
    : _upload = upload ?? _uploadPicture;

  final ApiClient _api;
  final Future<String> Function(File picture) _upload;

  static Future<String> _uploadPicture(File picture) async =>
      (await ChatMediaService.instance.uploadImage(picture)).url;

  static Map<String, dynamic> _read(http.Response res) =>
      jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;

  static String _page(String? cursor) =>
      cursor == null ? '' : '?cursor=${Uri.encodeQueryComponent(cursor)}';

  /// Null on a server without the support desk.
  Future<SupportList?> list({String? cursor}) async {
    final Map<String, dynamic> json;
    try {
      json = _read(await _api.get('/support${_page(cursor)}'));
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
    final rows = json['conversations'];
    if (rows is! List) return null;
    return SupportList(
      hours: SupportHours.fromJson(json['desk']),
      conversations: [
        for (final row in rows) SupportConversation.fromJson(row as Map),
      ],
      nextCursor: json['nextCursor'] as String?,
    );
  }

  Future<SupportThread> thread(String id, {String? cursor}) async =>
      SupportThread.fromJson(
        _read(await _api.get('/support/$id${_page(cursor)}')),
      );

  /// Opens a conversation with what [draft] holds.
  Future<SupportThread> open(SupportDraft draft) => _send('/support', draft, {
    'kind': draft.kind.wire,
    'topic': draft.topic!.wire,
  });

  Future<SupportThread> write(String id, SupportDraft draft) =>
      _send('/support/$id/messages', draft, const {});

  Future<SupportThread> _send(
    String path,
    SupportDraft draft,
    Map<String, dynamic> about,
  ) async {
    final picture = draft.picture;
    if (picture != null && draft._uploaded == null) {
      // Kept on the draft, so trying again does not upload it again.
      draft._uploaded = await _upload(picture);
    }
    final body = {
      ...about,
      'text': draft.text.trim(),
      if (draft._uploaded != null) 'imageUrl': draft._uploaded,
    };
    return SupportThread.fromJson(
      _read(await _api.post(path, {...body, 'sendOnceId': draft._idFor(body)})),
    );
  }
}

/// What someone has typed and not yet sent.
class SupportDraft {
  String text = '';
  SupportKind kind = SupportKind.problem;
  SupportTopic? topic;

  File? _picture;
  String? _uploaded;
  ({String body, String id})? _attempt;

  File? get picture => _picture;
  set picture(File? value) {
    _picture = value;
    _uploaded = null;
  }

  /// The same id for the same words, a new one once they change.
  String _idFor(Map<String, dynamic> body) {
    final words = jsonEncode(body);
    if (_attempt?.body != words) {
      _attempt = (body: words, id: const Uuid().v4());
    }
    return _attempt!.id;
  }
}

/// Unsent messages, kept while the app runs so that leaving a page or a failed
/// send loses nothing. Signing out clears them.
class SupportDrafts {
  /// The draft of a conversation that is not open yet.
  static const form = 'new';

  final _drafts = <String, SupportDraft>{};

  SupportDraft of(String key) => _drafts.putIfAbsent(key, SupportDraft.new);

  /// [draft] was kept by the server. One started since then stays.
  void sent(String key, SupportDraft draft) {
    if (identical(_drafts[key], draft)) _drafts.remove(key);
  }

  void clear() => _drafts.clear();
}

final supportServiceProvider = Provider<SupportService>(
  (ref) => SupportService(ref.watch(apiClientProvider)),
);

final supportDraftsProvider = Provider<SupportDrafts>((ref) => SupportDrafts());

/// Chooses one picture from the phone; null when the person changed their mind.
final supportPictureProvider = Provider<Future<File?> Function()>(
  (ref) => () async {
    final chosen = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 2000,
      imageQuality: 88,
    );
    return chosen == null ? null : File(chosen.path);
  },
);

/// The id of each conversation Azaman answers while the app is open.
final supportNewsProvider = Provider<Stream<String>>((ref) {
  final news = StreamController<String>.broadcast();
  final socket = ref.watch(socketServiceProvider);
  void onNotice(Map<String, dynamic> notice) {
    final payload = notice['actionPayload'];
    if (payload is Map && payload['action'] == 'OPEN_SUPPORT') {
      news.add('${payload['conversationId']}');
    }
  }

  socket.onNewNotification(onNotice);
  ref.onDispose(() {
    socket.removeNewNotificationListener(onNotice);
    news.close();
  });
  return news.stream;
});
