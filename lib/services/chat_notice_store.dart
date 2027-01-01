import 'dart:convert';

import 'package:azaman/models/notification_model.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Only routing metadata survives process death. A private or disappearing
/// message must never be reconstructed from a cache of notification text.
abstract final class ChatNoticeStore {
  static const _storage = FlutterSecureStorage();
  static const _prefix = 'device-chat:';
  static const limit = 50;
  static final _thread = RegExp(r'^(friend|group):[a-zA-Z0-9_-]{1,128}$');
  static final _message = RegExp(r'^[a-zA-Z0-9_-]{1,128}$');

  static String _key(String owner) =>
      'chat.notices.v1.${base64Url.encode(utf8.encode(owner))}';

  static bool local(String id) => id.startsWith(_prefix);

  static String? threadOf(AppNotification row) {
    if (!local(row.id)) return null;
    final payload = row.actionPayload!;
    return payload['type'] == 'FRIEND_CHAT'
        ? 'friend:${payload['friendshipId']}'
        : 'group:${payload['groupId']}';
  }

  static AppNotification? entry({
    required String owner,
    required String thread,
    required String message,
    required DateTime created,
    String? title,
    String? body,
    bool read = false,
  }) {
    if (!_thread.hasMatch(thread) ||
        !_message.hasMatch(message) ||
        message == 'null' ||
        message == 'undefined') {
      return null;
    }
    final group = thread.startsWith('group:');
    final id = thread.substring(thread.indexOf(':') + 1);
    if (id == 'null' || id == 'undefined') return null;
    return AppNotification(
      // A stale swipe must not dismiss a newer arrival in the same thread.
      id: _prefix + jsonEncode([owner, thread, message]),
      title: title ?? (group ? 'Group message' : 'New message'),
      body: body ?? 'Open the chat to read it.',
      createdAt: created,
      category: NotificationCategory.chat,
      isRead: read,
      actionPayload: {
        'type': group ? 'GROUP_CHAT' : 'FRIEND_CHAT',
        if (group) 'groupId': id else 'friendshipId': id,
        'messageId': message,
      },
    );
  }

  // A cold-start chat can open before the bell ever builds. Serialize its
  // removal with pending writes and the next notifier's first read.
  static Future<void>? _tail;
  static Future<T> _serial<T>(Future<T> Function() run) {
    final next = (_tail ?? Future<void>.value()).then<T>((_) => run());
    // Release the completed chain and its async context after a burst. A
    // previous operation must never clear the tail of a newer one.
    late final Future<void> tail;
    void release() {
      if (identical(_tail, tail)) _tail = null;
    }

    tail = next.then<void>((_) => release(), onError: (Object _) => release());
    _tail = tail;
    return next;
  }

  static Future<List<AppNotification>> load(String owner) =>
      _serial(() => _read(owner));

  static Future<List<AppNotification>> _read(String owner) async {
    final rows = <AppNotification>[];
    final seen = <String>{};
    try {
      final raw = await _storage.read(key: _key(owner));
      if (raw == null || raw.length > 256 * 1024) return rows;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return rows;
      for (final row in decoded.take(limit)) {
        if (row case {
          'thread': String thread,
          'message': String message,
          'at': String at,
          'read': bool read,
        }) {
          final date = DateTime.tryParse(at);
          if (date == null) continue;
          final item = entry(
            owner: owner,
            thread: thread,
            message: message,
            created: date.toLocal(),
            read: read,
          );
          if (item != null && seen.add(thread)) rows.add(item);
        }
      }
    } catch (_) {
      // A locked keychain cannot prevent the server inbox from loading.
    }
    return rows;
  }

  static Future<bool> save(String owner, List<AppNotification> rows) =>
      _serial(() => _write(owner, rows));

  static Future<bool> _write(String owner, List<AppNotification> rows) async {
    try {
      if (rows.isEmpty) {
        await _storage.delete(key: _key(owner));
      } else {
        await _storage.write(
          key: _key(owner),
          value: jsonEncode([
            for (final row in rows)
              {
                'thread': threadOf(row),
                'message': row.actionPayload?['messageId'],
                'at': row.createdAt.toUtc().toIso8601String(),
                'read': row.isRead,
              },
          ]),
        );
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> clearStored(
    String owner,
    String thread,
    Set<String> messages,
  ) => _serial(() async {
    final rows = await _read(owner);
    final count = rows.length;
    rows.removeWhere(
      (n) =>
          threadOf(n) == thread &&
          messages.contains(n.actionPayload?['messageId']),
    );
    if (rows.length != count) await _write(owner, rows);
  });
}
