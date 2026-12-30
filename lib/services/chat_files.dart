/// The photos, videos, voice notes and documents of chat messages this phone
/// wrote and the server has not confirmed.
///
/// The picker and the recorder hand over a file in a temporary place that the
/// phone may empty at any time. A copy is kept in the app's own private folder
/// until the message is confirmed or deleted, so a bad connection or a closed
/// app never loses it. The folder belongs to the open account: signing out
/// empties it.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/services/chat_media_service.dart';

/// Puts one file on the server. [onProgress] hears how much of it has left,
/// from 0 to 1. It gives up when [stop] completes.
typedef ChatFileSender =
    Future<ChatMediaUploadResult> Function(
      ChatMessage message,
      File file, {
      required void Function(double) onProgress,
      required Future<void> stop,
    });

/// A file the member chose or recorded, as the composer hands it over.
class ChatFileToSend {
  const ChatFileToSend({
    required this.path,
    required this.kind,
    this.mimeType,
    this.size,
    this.duration,
    this.waveformPeaks,
    this.caption,
    this.width,
    this.height,
  });

  final String path;

  /// Photo, video, voice note or document.
  final MessageKind kind;
  final String? mimeType;
  final int? size;

  /// Seconds.
  final int? duration;
  final List<int>? waveformPeaks;

  /// A document's name travels here (see documentName).
  final String? caption;
  final int? width;
  final int? height;
}

/// The file is not on the phone any more, so it can never be sent.
class ChatFileGone implements Exception {
  const ChatFileGone();
}

class ChatFiles {
  static const _phone = MethodChannel('azaman/phone');

  ChatFiles({Future<Directory?> Function()? folder, ChatFileSender? send})
    : _folder = folder ?? _privateFolder,
      _send = send ?? ChatMediaService.instance.uploadMessageFile;

  final Future<Directory?> Function() _folder;
  final ChatFileSender _send;

  /// Kept since the app was opened: the tidying at the start leaves these.
  final Map<String, int> _fresh = {};

  /// Voice recordings do not arrive with a declared length. Remember the
  /// original size before the first upload so a restart can check it too.
  int? keptSize(String path) => _fresh[nameOf(path)];

  final Map<String, ValueNotifier<double?>> _progress = {};
  final Map<String, Completer<void>> _stops = {};

  // A clear must finish after every earlier copy and before any new copy.
  // The picker can hand back a file just as the member signs out.
  Future<void> _changes = Future.value();
  int _generation = 0;

  Future<T> _ordered<T>(Future<T> Function() work) async {
    final before = _changes;
    final done = Completer<void>();
    _changes = done.future;
    await before;
    try {
      return await work();
    } finally {
      done.complete();
    }
  }

  static Future<Directory?> _privateFolder() async {
    if (kIsWeb) return null;
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}/chat_outbox');
  }

  static String nameOf(String path) => path.split(RegExp(r'[/\\]')).last;

  // A regular-looking child can be outside the app's outbox when the
  // directory itself has been replaced by a link.
  static Future<bool> _realDirectory(Directory folder) async =>
      await FileSystemEntity.type(folder.path, followLinks: false) ==
      FileSystemEntityType.directory;

  static Future<bool> _regularFile(String path) async =>
      await FileSystemEntity.type(path, followLinks: false) ==
      FileSystemEntityType.file;

  /// Copies [from] for the message [localId]. Null when it could not be kept.
  Future<String?> keep(String localId, String from) {
    final generation = _generation;
    return _ordered(() async {
      if (generation != _generation) return null;
      final copy = await _copy(localId, from);
      return generation == _generation ? copy : null;
    });
  }

  Future<String?> _copy(String localId, String from) async {
    File? partial;
    try {
      final folder = await _folder();
      if (folder == null ||
          localId.isEmpty ||
          localId == '.' ||
          localId == '..' ||
          nameOf(localId) != localId) {
        return null;
      }
      final name = nameOf(from);
      final dot = name.lastIndexOf('.');
      final ending = dot < 0 ? '' : name.substring(dot).toLowerCase();
      final kept =
          '$localId${RegExp(r'^\.[a-z0-9]{1,8}$').hasMatch(ending) ? ending : ''}';
      final source = File(from);
      final bytes = await source.length();
      if (bytes <= 0) return null;
      // Signing out removes the directory, so an earlier success cannot
      // authorize a later copy. On iOS only the native method creates it
      // and verifies backup exclusion before even a partial file is stored.
      // Existing uploads remain discoverable if protection is unavailable.
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
        if (await _phone.invokeMethod<bool>('protectChatOutbox') != true) {
          return null;
        }
      } else {
        await folder.create(recursive: true);
      }
      if (!await _realDirectory(folder)) return null;
      final target = '${folder.path}/$kept';
      // Do not expose an interrupted copy under the durable outbox name.
      // A staging suffix cannot be mistaken for a saved extension, even
      // when the source is an extensionless recording.
      final staging = '$target.incomplete';
      if (await FileSystemEntity.isLink(staging) ||
          await FileSystemEntity.isLink(target)) {
        return null;
      }
      partial = File(staging);
      await source.copy(partial.path);
      if (await partial.length() != bytes) return null;
      await partial.rename(target);
      partial = null;
      _fresh[kept] = bytes;
      return target;
    } catch (e) {
      debugPrint('[ChatFiles] could not be kept: ${e.runtimeType}');
      return null;
    } finally {
      if (partial != null) {
        try {
          await partial.delete();
        } on FileSystemException {
          // Startup cleanup also removes abandoned partial copies.
        }
      }
    }
  }

  /// Where the kept file [name] is now. The folder can move with an update of
  /// the app, so only the name is written down.
  Future<String?> find(String name) async {
    try {
      final folder = await _folder();
      if (folder == null ||
          name != nameOf(name) ||
          !await _realDirectory(folder)) {
        return null;
      }
      final path = '${folder.path}/$name';
      return await _regularFile(path) ? path : null;
    } catch (_) {
      return null;
    }
  }

  /// Deletes the copy at [path]. A file outside the folder is not ours.
  Future<void> drop(String path) => _ordered(() async {
    try {
      final folder = await _folder();
      if (folder == null ||
          path != '${folder.path}/${nameOf(path)}' ||
          !await _realDirectory(folder)) {
        return;
      }
      if (await _regularFile(path)) await File(path).delete();
      _fresh.remove(nameOf(path));
    } catch (e) {
      debugPrint('[ChatFiles] could not be deleted: ${e.runtimeType}');
    }
  });

  /// Deletes what an earlier run left behind, except [names].
  Future<void> keepOnly(Set<String> names) => _ordered(() async {
    try {
      final folder = await _folder();
      if (folder == null || !await _realDirectory(folder)) return;
      await for (final entry in folder.list(followLinks: false)) {
        if (entry is! File) continue;
        final name = nameOf(entry.path);
        if (names.contains(name) || _fresh.containsKey(name)) continue;
        await entry.delete();
      }
    } catch (e) {
      debugPrint('[ChatFiles] could not be tidied: ${e.runtimeType}');
    }
  });

  /// Sign-out: no file of this account stays, and none goes on being sent.
  Future<void> clear() {
    _generation++;
    for (final localId in _stops.keys.toList()) {
      stop(localId);
    }
    _progress.clear();
    return _ordered(() async {
      _fresh.clear();
      try {
        final folder = await _folder();
        if (folder != null && await _realDirectory(folder)) {
          await folder.delete(recursive: true);
        }
      } catch (e) {
        debugPrint('[ChatFiles] could not be cleared: ${e.runtimeType}');
      }
    });
  }

  /// How much of the message's file has left the phone. Null while it is not
  /// known.
  ValueListenable<double?> progressOf(String localId) =>
      _progress.putIfAbsent(localId, () => ValueNotifier(null));

  Future<ChatMediaUploadResult> send(ChatMessage message) async {
    final localId = message.localId;
    final path = message.localFile;
    if (path == null) throw const ChatFileGone();
    final progress = _progress.putIfAbsent(localId, () => ValueNotifier(null));
    final stop = _stops[localId] = Completer<void>();
    try {
      // After an interrupted write, a matching filename alone is not enough.
      // Never send a partial recording, an empty document or a linked file.
      final file = File(path);
      if (!await _realDirectory(file.parent) || !await _regularFile(path)) {
        throw const ChatFileGone();
      }
      final expected = message.mediaSize ?? keptSize(path);
      final size = await file.length();
      if (stop.isCompleted ||
          size <= 0 ||
          (expected != null && expected != size)) {
        throw const ChatFileGone();
      }
      return await _send(
        message,
        file,
        onProgress: (part) {
          if (identical(_stops[localId], stop)) {
            progress.value = part.clamp(0.0, 1.0);
          }
        },
        stop: stop.future,
      );
    } finally {
      if (identical(_stops[localId], stop)) {
        _stops.remove(localId);
        progress.value = null;
      }
    }
  }

  /// The member deleted the message while its file was on its way.
  void stop(String localId) {
    final stop = _stops.remove(localId);
    if (stop != null && !stop.isCompleted) stop.complete();
    _progress[localId]?.value = null;
  }
}

final chatFilesProvider = Provider<ChatFiles>((ref) => ChatFiles());
