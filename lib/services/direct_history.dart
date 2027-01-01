import 'dart:convert';
import 'dart:io' show Platform;
import 'package:cryptography/cryptography.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/services.dart';
import 'package:path/path.dart' as paths;
import 'package:sqflite/sqflite.dart'
    show Batch, Database, ConflictAlgorithm, openDatabase;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/services/chat_device_storage.dart';

part 'device_text_history.dart';
part 'group_history.dart';
part 'customer_history.dart';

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

/// Native encrypted history, with a bounded legacy fallback. No attachments,
/// reply previews, payment metadata or pending sends enter this record.
class DirectHistory {
  final _customerReads = <_PendingCustomerRead>{};
  final _groupReads = <_PendingGroupRead>{};
  static const pageSize = 50;
  DirectHistory({Database? database}) : _disk = _DeviceTextHistory(database);
  final _DeviceTextHistory _disk;
  bool _migrated = false;

  Future<Database?> _open(String user) async {
    final db = await _disk.forUser(user);
    if (db == null || _migrated) return db;
    final old = await _read(user);
    for (final thread in old.keys) {
      final chat = old[thread];
      final peer = chat['peer'] as String;
      if ((await _disk.read(db, user, thread, peer, null)).isNotEmpty) continue;
      await _disk.save(
        db,
        thread,
        peer,
        [for (final row in chat['rows']) Map<String, Object>.from(row)],
        prepend: true,
        existingOnly: false,
        older: false,
        hasMore: false,
        page: const [],
      );
    }
    if (old.isNotEmpty) await _storage.delete(key: key);
    _migrated = true;
    return db;
  }

  Future<({int chats, int messages, int bytes})?> deviceUsage(
    String user,
  ) async {
    final generation = _generation;
    ({int chats, int messages, int bytes})? result;
    await _run(() async {
      final db = await _open(user);
      if (db == null) return;
      final totals = await db.rawQuery(
        'SELECT COUNT(DISTINCT thread) AS chats, COUNT(*) AS messages, COALESCE(SUM(length(payload)),0) AS bytes FROM texts '
        'UNION ALL SELECT COUNT(DISTINCT thread), COUNT(*), COALESCE(SUM(length(payload)),0) FROM customer_texts '
        'UNION ALL SELECT COUNT(DISTINCT thread), COUNT(*), COALESCE(SUM(length(payload)),0) FROM group_texts',
      );
      int total(String key) =>
          totals.fold<int>(0, (n, row) => n + (row[key] as int));
      result = (
        chats: total('chats'),
        messages: total('messages'),
        bytes: total('bytes'),
      );
    });
    return generation == _generation ? result : null;
  }

  Future<List<Map<String, dynamic>>> savedConversations(String user) async {
    final generation = _generation;
    var result = <Map<String, dynamic>>[];
    await _run(() async {
      final db = await _open(user);
      if (db != null) result = await _disk.directory(db);
    });
    return generation == _generation ? result : const [];
  }

  Future<void> refreshLabels(String user, List<Map<String, dynamic>> friends) {
    final generation = _generation;
    return _run(() async {
      if (generation != _generation) return;
      final db = await _open(user);
      if (db != null) await _disk.updateLabels(db, friends);
    });
  }

  /// Only a complete, validated friendship snapshot may retire absent pairs.
  /// A single label change or a paginated read must never call this method.
  Future<void> reconcileFriends(String user, Map<String, String> members) {
    final generation = _generation;
    final allowed = Map<String, String>.unmodifiable(members);
    bool removed(String thread, dynamic entry) =>
        allowed[thread] != entry['peer'];
    for (final page in _pending) {
      if (page.user == user) page.evictions.add(removed);
    }
    return _run(() async {
      if (generation != _generation) return;
      final db = await _open(user);
      if (db != null) {
        await _disk.reconcileFriends(db, allowed);
        return;
      }
      final chats = await _read(user);
      final before = chats.length;
      chats.removeWhere(removed);
      if (before != chats.length) await _write(user, chats);
    });
  }

  Future<bool> clearDeviceHistory(String user) async {
    _generation++;
    var done = false;
    await _run(() async {
      if (await _open(user) == null) return;
      await _storage.delete(key: key);
      await _disk.destroy();
      done = true;
    });
    return done;
  }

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
    return _run(() async {
      _migrated = false;
      try {
        await _storage.delete(key: key);
      } finally {
        await _disk.destroy();
      }
    });
  }

  Future<void> _evict(
    String user,
    _Eviction matches, {
    String? messageId,
    String? threadId,
    String? peerId,
  }) {
    for (final page in _pending) {
      if (page.user == user) page.evictions.add(matches);
    }
    return _run(() async {
      final db = await _open(user);
      if (db != null) {
        await _disk.remove(db, thread: threadId, peer: peerId, id: messageId);
        return;
      }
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
      _evict(user, (id, _) => id == thread, threadId: thread);

  Future<void> forgetPeer(String user, String peer) =>
      _evict(user, (_, chat) => chat['peer'] == peer, peerId: peer);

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
    bool older = false,
    bool hasMore = false,
    void Function(List<String>)? onStored,
  }) {
    final generation = _generation;
    final rows = <Map<String, Object>>[];
    final durable = <Map<String, Object>>[];
    var budget = 8192;
    for (final m in page) {
      if (m.isEncrypted ||
          m.kind != MessageKind.text ||
          m.id.isEmpty ||
          m.isDeleted ||
          m.expiresAt != null ||
          m.disappearAfterSeconds != null ||
          (m.replyToId != null && m.replyToId!.trim().isEmpty) ||
          m.forwardedFromUser != null ||
          m.mediaUrl != null ||
          m.metadata?.isNotEmpty == true ||
          m.linkPreview != null ||
          m.text.isEmpty ||
          m.text.length > 65536 ||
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
        // Never duplicate the original body or display name into a reply.
        // That message can disappear or be deleted independently.
        if (m.replyToId != null) 'replyToId': m.replyToId!,
      };
      durable.add(row);
      // The legacy cache has no reply representation.
      if (m.replyToId != null) continue;
      if (rows.length >= 20 || m.text.length > 1024) continue;
      budget -= utf8.encode(jsonEncode(row)).length;
      if (budget >= 0) rows.add(row);
    }
    if (prepend && durable.isEmpty) return Future.value();
    final incoming = [
      for (final row in rows)
        if (row['senderId'] == peer) row['id'] as String,
    ];
    final pending = _PendingPage(user);
    _pending.add(pending);
    return _run(() async {
      if (generation != _generation) return;
      final db = await _open(user);
      if (db != null) {
        final ids = await _disk.save(
          db,
          thread,
          peer,
          durable,
          prepend: prepend,
          existingOnly: existingOnly,
          older: older,
          hasMore: hasMore,
          page: page,
        );
        if (generation == _generation &&
            ids.isNotEmpty &&
            !pending.removed(thread, {'peer': peer, 'rows': durable})) {
          // The delivery endpoint accepts at most twenty IDs per receipt.
          for (var start = 0; start < ids.length; start += 20) {
            onStored?.call(ids.skip(start).take(20).toList());
          }
        }
        return;
      }
      if (older) return;
      final chats = await _read(user);
      if (rows.isEmpty) {
        if (!prepend && chats.remove(thread) != null) await _write(user, chats);
        return;
      }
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

  Future<List<ChatMessage>> restore(String user, String thread, String peer) =>
      _page(user, thread, peer, null);

  Future<List<ChatMessage>> older(
    String user,
    String thread,
    String peer,
    String beforeId,
  ) => _page(user, thread, peer, beforeId);

  Future<List<ChatMessage>> _page(
    String user,
    String thread,
    String peer,
    String? before,
  ) async {
    final generation = _generation;
    final result = <ChatMessage>[];
    final pending = _PendingPage(user);
    _pending.add(pending);
    dynamic entry;
    await _run(() async {
      final db = await _open(user);
      if (db != null) {
        result.addAll(await _disk.read(db, user, thread, peer, before));
        entry = {
          'peer': peer,
          'rows': [
            for (final m in result) {'id': m.id},
          ],
        };
        return;
      }
      if (before != null) return;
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
