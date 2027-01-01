import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/services/chat_profile_service.dart' show VaultItem;
import 'package:azaman/utils/picture_size.dart' show videoStillUrl;

/// Measured cache entries. A photo or video preview can have several physical
/// copies at different sizes. Streamed originals never contribute a byte.
class ChatPictureUsage {
  const ChatPictureUsage(
    this.chat,
    this.sizes,
    this.bytes, {
    this.previewFiles = const {},
    this.copies = const {},
    this.videoPreviews = const {},
    this.documents = const {},
  });

  /// Only populated in memory while storage settings are open. Cache filenames
  /// never go into preferences. The preview uses the smallest available copy.
  final Map<String, String> previewFiles;

  /// The exact measured files covered by a local removal confirmation.
  /// Only safe cache basenames are retained, never paths or source URLs.
  final Map<String, Map<String, int>> copies;
  int get pictureBytes => copies.values.fold(
    0,
    (sum, group) => sum + group.values.fold<int>(0, (n, bytes) => n + bytes),
  );

  /// Opaque account-scoped hashes, never a name, URL, message or local path.
  final String chat;
  final Map<String, int> sizes;
  final int bytes;
  final Set<String> videoPreviews;
  final Set<String> documents;
  int get documentBytes =>
      documents.fold(0, (sum, key) => sum + (sizes[key] ?? 0));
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

  // Both videoStillUrl variants describe the same frame. Do not map an
  // original .mp4 or a stream URL to the physical bytes of that frame.
  static final _videoPreview = RegExp(
    r'^(https?://res\.cloudinary\.com/[^/]+/video/upload/)so_0,c_limit,(?:q_auto,w_800|q_auto:eco,w_320)/(.+\.jpg)$',
  );

  static String _resolve(String url) {
    if (!url.startsWith('/uploads/chat/')) return url;
    final api = AppConfig.apiUrl;
    return (api.endsWith('/api') ? api.substring(0, api.length - 4) : api) +
        url;
  }

  /// Only the completed signed-in transfer with the same message and source
  /// may contribute bytes. No path or original filename is part of the key.
  static String documentKey(String owner, String message, String url) =>
      _digest('document:$owner:$message:${_resolve(url.trim())}');

  static String? mediaKey(String owner, ChatMessage message) {
    final url = message.mediaUrl;
    if (!eligible(message) || url == null || url.trim().isEmpty) return null;
    return switch (message.kind) {
      MessageKind.document => documentKey(owner, message.id, url),
      MessageKind.video => pictureKey(owner, videoStillUrl(url)),
      MessageKind.image => pictureKey(owner, url),
      _ => null,
    };
  }

  static String? pictureKey(String owner, String? url) {
    if (owner.isEmpty || url == null || url.isEmpty) return null;
    url = _resolve(url);
    final source = Uri.tryParse(url);
    if (source == null ||
        !{'http', 'https'}.contains(source.scheme) ||
        !source.hasAuthority ||
        !source.path.contains('/chat/')) {
      return null;
    }
    final still = _videoPreview.firstMatch(url);
    if (still != null) return _digest('frame:$owner:${still[1]}${still[2]}');
    final original = url.replaceFirstMapped(_sized, (match) => match.group(1)!);
    return _digest('image:$owner:$original');
  }

  static bool eligible(ChatMessage m) =>
      m.id.isNotEmpty &&
      !m.isDeleted &&
      m.expiresAt == null &&
      (m.disappearAfterSeconds ?? 0) <= 0 &&
      (m.kind == MessageKind.image ||
          m.kind == MessageKind.video ||
          m.kind == MessageKind.document) &&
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
        final picture = mediaKey(owner, message);
        if (picture != null) {
          changes[_digest('$chat:${message.id}')] = '$chat$picture';
        }
      }
    }
    await _merge(owner, changes);
  }

  /// Profile pages can reach older files without ever loading their message
  /// in the conversation. Register the same references as history, never the
  /// declared file size. A reference alone contributes no bytes.
  static Future<void> recordShared(
    String owner,
    String kind,
    String id,
    Iterable<VaultItem> items, {
    required bool Function() stillCurrent,
  }) async {
    if (owner.trim().isEmpty ||
        id.trim().isEmpty ||
        (kind != 'friend' && kind != 'group') ||
        !stillCurrent()) {
      return;
    }
    final chat = chatKey(owner, kind, id);
    final changes = <String, String?>{};
    for (final item in items) {
      final belongs = kind == 'group'
          ? item.source == 'GROUP' &&
                item.groupId == id &&
                item.friendshipId == null
          : item.source == 'DIRECT' &&
                item.friendshipId == id &&
                item.groupId == null;
      if (!belongs ||
          item.ticketId != null ||
          item.id.trim().isEmpty ||
          item.senderId <= 0 ||
          !item.expiryKnown) {
        continue;
      }
      final message = _digest('$chat:${item.id}');
      if (item.expiresAt != null) {
        changes[message] = null;
        continue;
      }
      final url = item.mediaUrl?.trim();
      if (url == null || !_chatFile(url)) continue;
      final media = switch (item.type) {
        'DOCUMENT' => documentKey(owner, item.id, url),
        'IMAGE' => pictureKey(owner, url),
        'VIDEO' => pictureKey(owner, videoStillUrl(url)),
        _ => null,
      };
      if (media != null) changes.putIfAbsent(message, () => '$chat$media');
    }
    await _merge(owner, changes, stillCurrent: stillCurrent);
  }

  // Do not associate credentials, signed URLs or external files with a chat.
  static bool _chatFile(String url) {
    if (url.length > 2048 || url.contains('\\') || url.contains('..')) {
      return false;
    }
    final uri = Uri.tryParse(_resolve(url));
    if (uri == null ||
        !uri.hasAuthority ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !uri.path.contains('/chat/')) {
      return false;
    }
    if (uri.host == 'res.cloudinary.com') {
      return uri.scheme == 'https' &&
          uri.port == 443 &&
          RegExp(r'^/[^/]+/(image|video|raw)/upload/').hasMatch(uri.path);
    }
    final api = Uri.parse(AppConfig.apiUrl);
    return uri.scheme == api.scheme &&
        uri.host == api.host &&
        uri.port == api.port &&
        uri.path.startsWith('/uploads/chat/');
  }

  static Future<void> forgetMessage(
    String owner,
    String kind,
    String id,
    String messageId,
  ) async {
    final chat = chatKey(owner, kind, id);
    final key = _digest('$chat:$messageId');
    await _update(owner, (refs) => refs.remove(key) != null);
  }

  static Future<void> _merge(
    String owner,
    Map<String, String?> changes, {
    bool Function()? stillCurrent,
  }) async {
    if (changes.isEmpty) return;
    await _update(owner, (refs) {
      if (stillCurrent?.call() == false) return false;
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
    int Function(String file) sizeOf, {
    Map<String, int> documents = const {},
  }) async {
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
    final measured = <String, Map<String, int>>{};
    final frames = <String>{};
    // An interrupted cache replacement can leave multiple URLs pointing
    // at a single file. Never guess which conversation owns its pixels.
    final copies = <String, ({String url, String? key})?>{};
    for (final item in saved) {
      final key = pictureKey(owner, item.url);
      if (!copies.containsKey(item.file)) {
        copies[item.file] = (url: item.url, key: key);
      } else if (copies[item.file]?.key != key) {
        copies[item.file] = null;
      }
    }
    for (final copy in copies.entries) {
      final picture = copy.value?.key;
      final chat = byPicture[picture];
      if (picture == null || chat == null) continue;
      final item = (url: copy.value!.url, file: copy.key);
      final bytes = sizeOf(item.file);
      if (bytes <= 0) continue;
      if (_videoPreview.hasMatch(item.url)) frames.add(picture);
      if (RegExp(
        r'^[a-zA-Z0-9_-]+(?:\.[a-zA-Z0-9_-]+)?$',
      ).hasMatch(item.file)) {
        measured.putIfAbsent(picture, () => {})[item.file] = bytes;
        final existing = previews[picture];
        if (existing == null || bytes < sizeOf(existing)) {
          previews[picture] = item.file;
        }
      }
      final entry = sizes.putIfAbsent(chat, () => {});
      entry[picture] = (entry[picture] ?? 0) + bytes;
    }
    for (final file in documents.entries) {
      final chat = byPicture[file.key];
      if (chat == null || file.value <= 0) continue;
      sizes.putIfAbsent(chat, () => {})[file.key] = file.value;
    }
    return [
      for (final chat in sizes.entries)
        ChatPictureUsage(
          chat.key,
          Map.unmodifiable(chat.value),
          chat.value.values.fold<int>(0, (sum, n) => sum + n),
          documents: Set.unmodifiable(
            chat.value.keys.where(documents.containsKey),
          ),
          videoPreviews: Set.unmodifiable(
            chat.value.keys.where(frames.contains),
          ),
          copies: Map.unmodifiable({
            for (final key in chat.value.keys)
              if (measured[key] != null)
                key: Map<String, int>.unmodifiable(measured[key]!),
          }),
          previewFiles: Map.unmodifiable({
            for (final key in chat.value.keys)
              if (previews[key] != null) key: previews[key]!,
          }),
        ),
    ]..sort((a, b) => b.bytes.compareTo(a.bytes));
  }
}
