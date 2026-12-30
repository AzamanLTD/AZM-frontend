/// Chat messages that this phone wrote and the server has not confirmed.
///
/// They are private text, so they are kept only in the encrypted
/// [FlutterSecureStorage] the app already uses for drafts and tokens. One
/// record holds the messages of one account: signing out deletes it, and
/// another account that opens it finds nothing and deletes it too.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/services/chat_device_storage.dart';
import 'package:azaman/services/chat_files.dart';

/// One unconfirmed message and what is known about its attempts.
class UnsentMessage {
  UnsentMessage({
    required this.chat,
    required this.message,
    required this.since,
    this.tried = false,
    this.viaHttp = false,
    this.failed = false,
    this.reason,
  });

  /// The conversation, as `<context>:<id>`.
  final String chat;

  /// As it was written. Its localId is the message's one identity: every
  /// attempt carries it.
  ChatMessage message;

  /// The newest thing the server had when the message was written. A stored
  /// copy of it can only be newer.
  final DateTime since;

  /// An attempt was made, so the server may have it. Look before sending.
  bool tried;

  /// An attempt went over HTTP, where the server may not keep the localId.
  bool viaHttp;

  /// It needs the member's "Try again". Otherwise it is sent by itself.
  bool failed;

  /// Why the server refused it, in words for the member.
  String? reason;

  String get localId => message.localId;

  Map<String, dynamic> toJson() {
    final m = message;
    return {
      'chat': chat,
      'since': since.toUtc().toIso8601String(),
      'tried': tried,
      'viaHttp': viaHttp,
      'failed': failed,
      'reason': reason,
      // The shape of a server row, so it is read back by the same parser.
      'message': {
        'localId': m.localId,
        'senderId': m.senderId,
        'senderUsername': m.senderUsername,
        'messageType': m.kind.name.toUpperCase(),
        'content': m.text,
        'createdAt': m.timestamp.toUtc().toIso8601String(),
        'mediaUrl': m.mediaUrl,
        'file': switch (m.localFile) {
          final String path => ChatFiles.nameOf(path),
          _ => null,
        },
        'mediaType': m.mediaType,
        'mediaMimeType': m.mediaMimeType,
        'mediaSize': m.mediaSize,
        'mediaDuration': m.mediaDuration,
        'mediaWaveformPeaks': m.waveformPeaks,
        'linkPreview': m.linkPreview,
        'metadata': m.metadata,
        'replyToId': m.replyToId,
        'replyToText': m.replyToText,
        'replyToSenderName': m.replyToSenderName,
        'stickerAssetPath': m.stickerAssetPath,
        'stickerIsAnimated': m.isAnimatedSticker,
        'disappearAfterSeconds': m.disappearAfterSeconds,
      },
    };
  }

  /// Null when the record cannot be read.
  static UnsentMessage? fromJson(Object? json) {
    try {
      return _decode(json);
    } catch (_) {
      // One damaged row must not prevent the other pending sends recovering.
      return null;
    }
  }

  static UnsentMessage? _decode(Object? json) {
    if (json is! Map) return null;
    final row = json['message'];
    final chat = json['chat'];
    final since = DateTime.tryParse('${json['since']}');
    if (row is! Map || chat is! String || since == null) return null;
    // Only restore the explicit client identity and destination we saved.
    // The network parser also accepts server ids and missing timestamps,
    // which would give a damaged pending send a new identity or ordering.
    final localId = row['localId'];
    if (!RegExp(
          r'^(friend|group|trade|ticket):[a-zA-Z0-9_-]+$',
        ).hasMatch(chat) ||
        localId is! String ||
        !RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(localId) ||
        row['id'] != null ||
        DateTime.tryParse('${row['createdAt']}') == null) {
      return null;
    }
    final failed = json['failed'] == true;
    final message = ChatMessage.fromJson(
      Map<String, dynamic>.from(row),
      myUserId: '${row['senderId']}',
      initialStatus: failed ? MessageStatus.failed : MessageStatus.waiting,
    );
    if (message.localId.isEmpty || message.senderId.isEmpty) return null;
    return UnsentMessage(
      chat: chat,
      message: message,
      since: since.toLocal(),
      tried: json['tried'] != false,
      viaHttp: json['viaHttp'] != false,
      failed: failed,
      reason: json['reason'] as String?,
    );
  }
}

class ChatOutbox extends ChangeNotifier {
  ChatOutbox({FlutterSecureStorage? storage, ChatFiles? files})
    : _storage = ChatDeviceStorage(storage ?? const FlutterSecureStorage()),
      _files = files ?? ChatFiles();

  /// The files of the messages here.
  final ChatFiles _files;

  static const storageKey = 'azm.chat.outbox';

  final ChatDeviceStorage _storage;
  final Map<String, UnsentMessage> _items = {};
  String? _userId;

  /// Moves on when the account changes, so an older write or read is dropped.
  int _generation = 0;
  // A fresh login to the same account is still a different sending session.
  int get generation => _generation;
  bool _readFailed = false;
  bool _writeFailed = false;
  bool get waitingForStorage => _readFailed;

  /// A phone can unlock after chat has already opened. Retry only unfinished
  /// storage work for this account, in the same queue as normal saves.
  Future<void> recoverStorage(String userId) {
    if (userId != _userId || userId.isEmpty) return Future.value();
    return _write(recoverOnly: true);
  }

  Future<void> _loading = Future.value();
  Future<void> _writes = Future.value();

  /// The open account's unsent messages, oldest first.
  List<UnsentMessage> get items =>
      _items.values.toList()
        ..sort((a, b) => a.message.timestamp.compareTo(b.message.timestamp));

  /// Makes [userId] the open account and reads what was kept for it.
  Future<void> open(String userId) {
    if (userId.isEmpty || userId == _userId) return _loading;
    final switching = _userId != null;
    _userId = userId;
    _readFailed = false;
    _writeFailed = false;
    _items.clear();
    // An earlier read can delete a foreign record. Do not let it race a
    // write belonging to this account, even on a direct account switch.
    final before = Future.wait<void>([
      _loading,
      _writes,
      if (switching) _files.clear(),
    ]);
    return _loading = _load(userId, ++_generation, before);
  }

  Future<void> _load(String userId, int generation, Future<void> after) async {
    await after;
    if (generation != _generation) return;
    try {
      final recovering = _readFailed;
      final raw = await _storage.read(key: storageKey);
      if (generation != _generation) return;
      final record = raw == null || raw.isEmpty ? null : jsonDecode(raw);
      if (record is! Map || record['user'] != userId) {
        if (record != null) await _storage.delete(key: storageKey);
        if (generation != _generation) return;
        _readFailed = false;
        unawaited(_files.keepOnly(const {}));
        if (recovering) notifyListeners();
        return;
      }
      final files = <String>{};
      final read = <UnsentMessage>[];
      for (final json in record['messages'] as List) {
        final unsent = UnsentMessage.fromJson(json);
        if (unsent == null || unsent.message.senderId != userId) continue;
        final file = (json as Map)['message']['file'];
        // A damaged row must never pick up a different message's attachment.
        if (file is String &&
            file == ChatFiles.nameOf(file) &&
            (file == unsent.localId ||
                (file.startsWith('${unsent.localId}.') &&
                    RegExp(
                      r'^\.[a-z0-9]{1,8}$',
                    ).hasMatch(file.substring(unsent.localId.length))))) {
          files.add(file);
          unsent.message = unsent.message.copyWith(
            localFile: await _files.find(file),
          );
          if (generation != _generation) return;
        }
        read.add(unsent);
      }
      if (generation != _generation) return;
      unawaited(_files.keepOnly(files));
      for (final unsent in read) {
        _items.putIfAbsent(unsent.localId, () => unsent);
      }
      _readFailed = false;
      if (recovering || _items.isNotEmpty) notifyListeners();
    } catch (e) {
      if (generation == _generation) _readFailed = true;
      debugPrint('[ChatOutbox] could not be read: ${e.runtimeType}');
    }
  }

  /// Keeps [unsent] as it is now. Completes once it is on the phone.
  Future<void> save(String userId, UnsentMessage unsent) {
    if (userId != _userId || unsent.message.senderId != userId) {
      return Future.value();
    }
    final message = unsent.message;
    final path = message.localFile;
    if (path != null && message.needsUpload && message.mediaSize == null) {
      final bytes = _files.keptSize(path);
      if (bytes != null) unsent.message = message.copyWith(mediaSize: bytes);
    }
    _items[unsent.localId] = unsent;
    notifyListeners();
    return _write();
  }

  /// A reply from a notification has no visible chat where the member can
  /// watch or retry a memory-only send. Publish it to the sender only after
  /// storage accepts it, so retrying a rejected reply cannot send it twice.
  Future<bool> enqueueDurably(
    String userId,
    UnsentMessage pending, {
    required bool Function() stillValid,
  }) async {
    if (userId != _userId ||
        pending.message.senderId != userId ||
        pending.localId.isEmpty ||
        pending.tried ||
        pending.failed) {
      return false;
    }
    final generation = _generation;
    await _write(pending: pending, stillValid: stillValid);
    return generation == _generation &&
        identical(_items[pending.localId], pending);
  }

  /// The message was confirmed, or the member deleted it.
  Future<void> remove(String userId, String localId) {
    if (userId != _userId || _items.remove(localId) == null) {
      return Future.value();
    }
    notifyListeners();
    return _write();
  }

  /// Sign-out: nothing of this account's messages stays on the phone.
  Future<void> clear() {
    _generation++;
    _userId = null;
    _items.clear();
    final clearingFiles = _files.clear();
    final loading = _loading;
    notifyListeners();
    return _writes = _writes.then((_) async {
      await loading;
      try {
        await _storage.delete(key: storageKey);
      } catch (e) {
        debugPrint('[ChatOutbox] could not be cleared: ${e.runtimeType}');
      }
      await clearingFiles;
    });
  }

  Future<void> _write({
    bool recoverOnly = false,
    UnsentMessage? pending,
    bool Function()? stillValid,
  }) {
    final generation = _generation;
    final loaded = _loading;
    return _writes = _writes.then((_) async {
      await loaded;
      if (generation != _generation) return;
      if (recoverOnly && !_readFailed && !_writeFailed) return;
      // A locked key store is not an empty queue. Merge recovered rows
      // before replacing the record, preserving newer in-memory edits.
      if (_readFailed) {
        await _load(_userId!, generation, Future<void>.value());
        if (_readFailed || generation != _generation) return;
      }
      Future<void> persist(UnsentMessage? extra) async {
        if (_items.isEmpty && extra == null) {
          await _storage.delete(key: storageKey);
        } else {
          await _storage.write(
            key: storageKey,
            value: jsonEncode({
              'user': _userId,
              'messages': [
                for (final unsent in items) unsent.toJson(),
                if (extra != null) extra.toJson(),
              ],
            }),
          );
        }
      }

      try {
        if (pending != null &&
            (_items.containsKey(pending.localId) || !stillValid!())) {
          return;
        }
        await persist(pending);
        if (generation != _generation) return;
        if (pending != null) {
          if (!stillValid!()) {
            // The chat closed to this account or its timer changed mid-write.
            await persist(null);
            return;
          }
          _items[pending.localId] = pending;
          notifyListeners();
        }
        if (generation == _generation) _writeFailed = false;
      } catch (e) {
        if (generation == _generation) _writeFailed = true;
        // Still held in memory and shown; it only would not survive a restart.
        debugPrint('[ChatOutbox] could not be written: ${e.runtimeType}');
      }
    });
  }
}

final chatOutboxProvider = Provider<ChatOutbox>((ref) {
  final outbox = ChatOutbox(files: ref.read(chatFilesProvider));
  ref.onDispose(outbox.dispose);
  return outbox;
});
