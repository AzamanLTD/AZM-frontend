import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/services/chat_device_storage.dart';

final directHistoryProvider = Provider<DirectHistory>((ref) => DirectHistory());

typedef _Eviction = bool Function(String, dynamic);

/// While a storage read is pending, the message IDs in the page may not yet
/// be known. Apply intervening edits to the actual rows before releasing them.
class _PendingPage {
  _PendingPage(this.user);
  final String user;
  final List<_Eviction> evictions = [];
  bool removed(String thread, dynamic entry) =>
      evictions.any((matches) => matches(thread, entry));
}

/// Small native-only page for first paint and offline access. No attachments,
/// reply previews, payment metadata or pending sends enter this record.
class DirectHistory {
  static const key = 'azm.chat.direct.v1';
  static const limit = 6;
  static const lifetime = Duration(hours: 12);
  // Retain the key so an existing iOS history is upgraded in place before
  // it can be read. The cached words must stay on the original device.
  static const _storage = ChatDeviceStorage();
  Future<void> _tail = Future.value();
  int _generation = 0;
  final _pending = <_PendingPage>{};
  static const _statuses = {
    'sent': MessageStatus.sent,
    'delivered': MessageStatus.delivered,
    'read': MessageStatus.read,
  };

  Future<void> _run(Future<void> Function() operation) {
    if (kIsWeb) return Future.value();
    return _tail = _tail.then((_) async {
      try {
        await operation();
      } catch (_) {
        // If device storage is unavailable, only server history is used.
      }
    });
  }

  Future<Map<String, dynamic>> _read(String user) async {
    final raw = await _storage.read(key: key);
    if (raw == null) return {};
    final Object? data;
    try {
      data = jsonDecode(raw);
    } on FormatException {
      // Only discard this cache after a successful read of malformed JSON.
      // A temporary keychain failure must never be mistaken for corruption.
      await _storage.delete(key: key);
      return {};
    }
    if (data is! Map ||
        data['user'] != user ||
        data['chats'] is! Map<String, dynamic>) {
      await _storage.delete(key: key);
      return {};
    }
    final chats = data['chats'] as Map<String, dynamic>;
    final now = DateTime.now().millisecondsSinceEpoch;
    final original = chats.length;
    var changed = false;
    chats.removeWhere((thread, chat) {
      if (chat is! Map ||
          chat['at'] is! int ||
          chat['at'] > now ||
          now - chat['at'] > lifetime.inMilliseconds ||
          chat['peer'] is! String ||
          chat['rows'] is! List) {
        return true;
      }
      // Validate before a live message can copy old rows back into storage.
      final rows = chat['rows'] as List;
      final before = rows.length;
      final ids = <String>{};
      var budget = 8192;
      rows.removeWhere((row) {
        if (row is! Map ||
            row.length != 6 ||
            row['id'] is! String ||
            row['id'].isEmpty ||
            row['content'] is! String ||
            row['content'].isEmpty ||
            row['content'].length > 1024 ||
            row['edited'] is! bool ||
            !_statuses.containsKey(row['status']) ||
            (row['senderId'] != user && row['senderId'] != chat['peer']) ||
            row['createdAt'] is! String ||
            DateTime.tryParse(row['createdAt']) == null ||
            ids.length >= 20 ||
            ids.contains(row['id'])) {
          return true;
        }
        final bytes = utf8.encode(jsonEncode(row)).length;
        if (bytes > budget) return true;
        ids.add(row['id'] as String);
        budget -= bytes;
        return false;
      });
      if (rows.length != before) changed = true;
      return rows.isEmpty;
    });
    while (chats.length > limit) {
      chats.remove(chats.keys.first);
    }
    if (changed || original != chats.length) await _write(user, chats);
    return chats;
  }

  Future<void> _write(String user, Map<String, dynamic> chats) => chats.isEmpty
      ? _storage.delete(key: key)
      : _storage.write(
          key: key,
          value: jsonEncode({'user': user, 'chats': chats}),
        );

  Future<void> clear() {
    _generation++;
    return _run(() => _storage.delete(key: key));
  }

  Future<void> _evict(String user, _Eviction matches, {String? messageId}) {
    for (final page in _pending) {
      if (page.user == user) page.evictions.add(matches);
    }
    return _run(() async {
      final chats = await _read(user);
      var changed = false;
      chats.removeWhere((thread, chat) {
        if (!matches(thread, chat)) return false;
        changed = true;
        if (messageId == null) return true;
        // Pending readers still drop the stale snapshot. On disk the rows
        // contain no reply previews, so unrelated messages can safely stay
        // available offline with their original expiry and order.
        final rows = chat['rows'] as List;
        rows.removeWhere((row) => row['id'] == messageId);
        return rows.isEmpty;
      });
      if (changed) await _write(user, chats);
    });
  }

  Future<void> forget(String user, String thread) =>
      _evict(user, (id, _) => id == thread);

  Future<void> forgetPeer(String user, String peer) =>
      _evict(user, (_, chat) => chat['peer'] == peer);

  Future<void> forgetMessage(String user, String id) => _evict(
    user,
    (_, chat) => (chat['rows'] as List).any((row) => row['id'] == id),
    messageId: id,
  );

  Future<void> save(
    String user,
    String thread,
    String peer,
    List<ChatMessage> page, {
    bool prepend = false,
    bool existingOnly = false,
    void Function(List<String>)? onStored,
  }) {
    final generation = _generation;
    final rows = <Map<String, Object>>[];
    var budget = 8192;
    for (final m in page) {
      if (m.isEncrypted ||
          m.kind != MessageKind.text ||
          m.id.isEmpty ||
          m.isDeleted ||
          m.expiresAt != null ||
          m.disappearAfterSeconds != null ||
          m.replyToId != null ||
          m.forwardedFromUser != null ||
          m.mediaUrl != null ||
          m.metadata?.isNotEmpty == true ||
          m.linkPreview != null ||
          m.text.isEmpty ||
          m.text.length > 1024 ||
          (m.senderId != user && m.senderId != peer) ||
          !const {
            MessageStatus.sent,
            MessageStatus.delivered,
            MessageStatus.read,
          }.contains(m.status)) {
        continue;
      }
      final row = {
        'id': m.id,
        'senderId': m.senderId,
        'content': m.text,
        'createdAt': m.timestamp.toUtc().toIso8601String(),
        'status': m.status.name,
        'edited': m.isEdited,
      };
      budget -= utf8.encode(jsonEncode(row)).length;
      if (budget < 0) break;
      rows.add(row);
      if (rows.length >= 20) break;
    }
    if (rows.isEmpty) {
      return prepend ? Future.value() : forget(user, thread);
    }
    final incoming = [
      for (final row in rows)
        if (row['senderId'] == peer) row['id'] as String,
    ];
    final pending = _PendingPage(user);
    _pending.add(pending);
    return _run(() async {
      final chats = await _read(user);
      final previous = chats.remove(thread);
      if (existingOnly) {
        if (previous is! Map ||
            previous['peer'] != peer ||
            previous['rows'] is! List) {
          return;
        }
        final prior = previous['rows'] as List;
        if (prior.any((row) => row['id'] == rows.first['id'])) return;
        if (prior.isNotEmpty &&
            DateTime.parse(
              rows.first['createdAt'] as String,
            ).isBefore(DateTime.parse(prior.first['createdAt'] as String))) {
          return;
        }
      }
      var savedAt = DateTime.now().millisecondsSinceEpoch;
      // A live message may extend the latest confirmed page. Never pull
      // older rows from screen state after a deletion or a cache eviction.
      if (prepend &&
          previous is Map &&
          previous['peer'] == peer &&
          previous['rows'] is List) {
        // Receiving new text cannot extend the life of a cached page.
        savedAt = previous['at'] as int;
        for (final row in previous['rows'] as List) {
          if (rows.length >= 20) break;
          if (row is! Map || rows.any((m) => m['id'] == row['id'])) continue;
          budget -= utf8.encode(jsonEncode(row)).length;
          if (budget < 0) break;
          rows.add(Map<String, Object>.from(row));
        }
      }
      chats[thread] = {'at': savedAt, 'peer': peer, 'rows': rows};
      while (chats.length > limit) {
        chats.remove(chats.keys.first);
      }
      await _write(user, chats);
      if (generation == _generation &&
          incoming.isNotEmpty &&
          !pending.removed(thread, chats[thread])) {
        onStored?.call(incoming);
      }
    }).whenComplete(() {
      _pending.remove(pending);
    });
  }

  Future<List<ChatMessage>> restore(
    String user,
    String thread,
    String peer,
  ) async {
    final generation = _generation;
    final result = <ChatMessage>[];
    final pending = _PendingPage(user);
    _pending.add(pending);
    dynamic entry;
    await _run(() async {
      final chats = await _read(user);
      entry = chats[thread];
      if (entry is! Map || entry['peer'] != peer || entry['rows'] is! List) {
        return;
      }
      for (final row in (entry['rows'] as List).take(20)) {
        final time = DateTime.parse(row['createdAt'] as String);
        result.add(
          ChatMessage(
            id: row['id'],
            localId: row['id'],
            senderId: row['senderId'],
            isMe: row['senderId'] == user,
            text: row['content'],
            kind: MessageKind.text,
            timestamp: time.toLocal(),
            isEdited: row['edited'] == true,
            status: _statuses[row['status']]!,
          ),
        );
      }
    });
    _pending.remove(pending);
    if (generation != _generation ||
        result.isEmpty ||
        pending.removed(thread, entry)) {
      return const [];
    }
    return result;
  }
}
