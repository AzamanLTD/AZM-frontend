import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/models/chat_message.dart';

/// A picture can have several physical copies at different display sizes.
class ChatPictureUsage {
  const ChatPictureUsage(
    this.chat,
    this.sizes,
    this.bytes, {
    this.previewFiles = const {},
  });

  /// Only populated in memory while storage settings are open. Cache filenames
  /// never go into preferences. The preview uses the smallest available copy.
  final Map<String, String> previewFiles;

  /// Opaque account-scoped hashes, never a name, URL, message or local path.
  final String chat;
  final Map<String, int> sizes;
  final int bytes;
}

/// A bounded index of confirmed references, not a second message store.
/// The cache manager alone decides which files still exist on the phone.
abstract final class ChatPictureIndex {
  static const _limit = 2048;
  static Future<void> _tail = Future.value();

  static String _digest(String text) =>
      sha256.convert(utf8.encode(text)).toString();
  static String _key(String owner) => 'chat.hasPictures.v1.${_digest(owner)}';
  static String chatKey(String owner, String kind, String id) =>
      _digest('chat:$owner:$kind:$id');

  // Match only the exact transformation inserted by sizedPictureUrl.
  static final _sized = RegExp(
    r'^(https?://res\.cloudinary\.com/[^/]+/image/upload/)c_limit,f_auto,q_auto(?::eco)?,w_\d+/',
  );

  static String? pictureKey(String owner, String? url) {
    if (owner.isEmpty || url == null || url.isEmpty) return null;
    if (url.startsWith('/uploads/chat/')) {
      final api = AppConfig.apiUrl;
      url =
          (api.endsWith('/api') ? api.substring(0, api.length - 4) : api) + url;
    }
    final source = Uri.tryParse(url);
    if (source == null ||
        !{'http', 'https'}.contains(source.scheme) ||
        !source.hasAuthority ||
        !source.path.contains('/chat/')) {
      return null;
    }
    final original = url.replaceFirstMapped(_sized, (match) => match.group(1)!);
    return _digest('image:$owner:$original');
  }

  static bool eligible(ChatMessage m) =>
      m.id.isNotEmpty &&
      !m.isDeleted &&
      m.expiresAt == null &&
      (m.disappearAfterSeconds ?? 0) <= 0 &&
      m.kind == MessageKind.image &&
      (m.status == MessageStatus.sent ||
          m.status == MessageStatus.delivered ||
          m.status == MessageStatus.read);

  static Future<Map<String, String>> _read(String owner) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final value = prefs.getString(_key(owner));
      if (value == null) return {};
      final stored = jsonDecode(value) as Map;
      return {
        for (final entry in stored.entries)
          if (entry.key is String &&
              entry.key.length == 64 &&
              entry.value is String &&
              entry.value.length == 128)
            entry.key as String: entry.value as String,
      };
    } catch (_) {
      return {};
    }
  }

  static Future<void> _update(
    String owner,
    bool Function(Map<String, String>) edit,
  ) {
    // Serialize concurrent socket arrivals, page loads and permission changes.
    return _tail = _tail.then((_) async {
      try {
        final refs = await _read(owner);
        if (!edit(refs)) return;
        while (refs.length > _limit) {
          refs.remove(refs.keys.first);
        }
        final prefs = await SharedPreferences.getInstance();
        if (refs.isEmpty) {
          await prefs.remove(_key(owner));
        } else {
          await prefs.setString(_key(owner), jsonEncode(refs));
        }
      } catch (_) {
        // Optional storage statistics must never interrupt message delivery.
      }
    });
  }

  static Future<void> record(
    String owner,
    String kind,
    String id,
    Iterable<ChatMessage> messages,
  ) async {
    if (owner.isEmpty || id.isEmpty || (kind != 'friend' && kind != 'group')) {
      return;
    }
    final chat = chatKey(owner, kind, id);
    final changes = <String, String?>{};
    for (final message in messages) {
      if (message.id.isEmpty) continue;
      if (message.isDeleted ||
          message.expiresAt != null ||
          (message.disappearAfterSeconds ?? 0) > 0) {
        changes[_digest('$chat:${message.id}')] = null;
      } else if (eligible(message)) {
        final picture = pictureKey(owner, message.mediaUrl);
        if (picture != null) {
          changes[_digest('$chat:${message.id}')] = '$chat$picture';
        }
      }
    }
    if (changes.isEmpty) return;
    await _update(owner, (refs) {
      var changed = false;
      for (final entry in changes.entries.toList().reversed) {
        if (refs[entry.key] == entry.value) continue;
        changed = true;
        if (entry.value == null) {
          refs.remove(entry.key);
        } else {
          refs[entry.key] = entry.value!;
        }
      }
      return changed;
    });
  }

  static Future<void> forget(String owner, String kind, String id) async {
    if (owner.isEmpty || id.isEmpty) return;
    final chat = chatKey(owner, kind, id);
    await _update(owner, (refs) {
      final before = refs.length;
      refs.removeWhere((_, value) => value.startsWith(chat));
      return before != refs.length;
    });
  }

  static Future<List<ChatPictureUsage>> rank(
    String owner,
    Iterable<({String url, String file})> saved,
    int Function(String file) sizeOf,
  ) async {
    if (owner.isEmpty) return const [];
    await _tail;
    final index = await _read(owner);
    if (index.isEmpty) return const [];
    final byPicture = <String, String?>{};
    for (final ref in index.values) {
      final chat = ref.substring(0, 64);
      final picture = ref.substring(64);
      // A forwarded picture can belong to two chats but occupy space once.
      // Keep it in the device total only, without attributing it arbitrarily.
      if (byPicture.containsKey(picture) && byPicture[picture] != chat) {
        byPicture[picture] = null;
      } else {
        byPicture[picture] = chat;
      }
    }
    final sizes = <String, Map<String, int>>{};
    final previews = <String, String>{};
    final files = <String>{};
    for (final item in saved) {
      final picture = pictureKey(owner, item.url);
      final chat = byPicture[picture];
      if (picture == null || chat == null || !files.add(item.file)) continue;
      final bytes = sizeOf(item.file);
      if (bytes <= 0) continue;
      if (RegExp(
        r'^[a-zA-Z0-9_-]+(?:\.[a-zA-Z0-9_-]+)?$',
      ).hasMatch(item.file)) {
        final existing = previews[picture];
        if (existing == null || bytes < sizeOf(existing)) {
          previews[picture] = item.file;
        }
      }
      final entry = sizes.putIfAbsent(chat, () => {});
      entry[picture] = (entry[picture] ?? 0) + bytes;
    }
    return [
      for (final chat in sizes.entries)
        ChatPictureUsage(
          chat.key,
          Map.unmodifiable(chat.value),
          chat.value.values.fold<int>(0, (sum, n) => sum + n),
          previewFiles: Map.unmodifiable({
            for (final key in chat.value.keys)
              if (previews[key] != null) key: previews[key]!,
          }),
        ),
    ]..sort((a, b) => b.bytes.compareTo(a.bytes));
  }
}
