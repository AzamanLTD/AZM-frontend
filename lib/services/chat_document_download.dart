import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'package:azaman/config.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/chat_picture_index.dart';

part 'chat_document_preview.dart';

enum ChatDownloadPhase { idle, downloading, ready, failed }

/// Picker copies and cached downloads can disappear or be truncated while the
/// phone reclaims space. A stale local copy must not override a server copy.
Future<bool> usableChatDocument(
  String path, {
  required int? expectedBytes,
  int maxBytes = 25 * 1024 * 1024,
}) async {
  if (path.isEmpty) return false;
  try {
    if (await FileSystemEntity.type(path, followLinks: false) !=
        FileSystemEntityType.file) {
      return false;
    }
    final size = await File(path).length();
    return size > 0 &&
        size <= maxBytes &&
        (expectedBytes == null || expectedBytes <= 0 || expectedBytes == size);
  } on FileSystemException {
    return false;
  }
}

@immutable
class ChatDownloadState {
  const ChatDownloadState(
    this.phase, {
    this.received = 0,
    this.total,
    this.path,
    this.error,
  });

  final ChatDownloadPhase phase;
  final int received;
  final int? total;
  final String? path;
  final String? error;

  double? get progress {
    if (phase == ChatDownloadPhase.ready) return 1;
    final bytes = total;
    return bytes == null || bytes <= 0 ? null : received / bytes;
  }
}

final chatDocumentDownloadsProvider = Provider<ChatDocumentDownloads>((ref) {
  final session = authProvider.select(
    (auth) =>
        auth.isAuthenticated && !auth.sessionUnconfirmed ? auth.user?.id : null,
  );
  final downloads = ChatDocumentDownloads(userId: ref.watch(session));
  // Revoke pending opens immediately, even if the same member signs back in
  // before the next frame and the previous bubble is still mounted.
  ref.listen(session, (_, __) => unawaited(downloads.close()));
  ref.onDispose(() => unawaited(downloads.close()));
  return downloads;
});

/// One cache per signed-in session. The URL and original filename never become
/// filesystem paths. A new session cannot reuse this session's partial files.
class ChatDocumentDownloads {
  ChatDocumentDownloads({
    required String? userId,
    Future<Directory> Function()? temporaryDirectory,
    http.Client Function()? client,
    this.maxBytes = 25 * 1024 * 1024,
  }) : _userId = userId,
       _signedIn = userId != null && userId.trim().isNotEmpty,
       _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory,
       _client = client ?? http.Client.new;

  final String? _userId;
  final bool _signedIn;
  final Future<Directory> Function() _temporaryDirectory;
  final http.Client Function() _client;
  final int maxBytes;
  final _items = <(String?, String, String?, int?), ChatDocumentTransfer>{};
  Future<Directory>? _folder;
  bool _closed = false;

  bool get active => _signedIn && !_closed;

  ChatDocumentTransfer forDocument({
    required String url,
    required String filename,
    String? messageId,
    int? expectedBytes,
  }) {
    final extension = ChatDocumentTransfer._ending
        .firstMatch(filename)
        ?.group(0)
        ?.toLowerCase();
    final size = expectedBytes != null && expectedBytes > 0
        ? expectedBytes
        : null;
    return _items.putIfAbsent((
      messageId,
      url,
      extension,
      size,
    ), () => ChatDocumentTransfer._(this, url, extension, size));
  }

  // The OS can kill a phone app without disposing the signed-in session.
  // Start once before runApp. New downloads wait for this sweep, not first paint.
  static Future<void>? _startup;
  static Future<void> prepareMobileCache() {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) {
      return Future<void>.value();
    }
    return _startup ??= removeAbandoned(getTemporaryDirectory);
  }

  @visibleForTesting
  static Future<void> removeAbandoned(
    Future<Directory> Function() directory,
  ) async {
    // Only remove files with the exact layout produced by this downloader.
    // Never descend into links or recursively delete an unknown directory.
    final folderName = RegExp(r'^azaman-documents-[a-zA-Z0-9_-]+$');
    final fileName = RegExp(r'^file-[a-zA-Z0-9_-]+$');
    String name(FileSystemEntity entry) =>
        entry.path.split(Platform.pathSeparator).last;
    try {
      final root = await directory();
      await for (final session in root.list(followLinks: false)) {
        if (session is! Directory || !folderName.hasMatch(name(session))) {
          continue;
        }
        try {
          await for (final item in session.list(followLinks: false)) {
            if (item is! Directory || !fileName.hasMatch(name(item))) {
              continue;
            }
            try {
              await for (final file in item.list(followLinks: false)) {
                if (file is! File) continue;
                final leaf = name(file);
                final ext = ChatDocumentTransfer._ending
                    .firstMatch(leaf)
                    ?.group(0);
                if (leaf == 'document.part' ||
                    (ext != null && leaf == 'document$ext')) {
                  await file.delete();
                }
              }
              await item.delete();
            } on FileSystemException {
              // Another file may remain or the system already removed it.
            }
          }
          await session.delete();
        } on FileSystemException {
          // Continue with the other sessions.
        }
      }
    } catch (_) {
      // Unavailable platform storage must not prevent startup or future retries.
    }
  }

  Future<Directory> _createFolder() async {
    await _startup;
    final root = await _temporaryDirectory();
    return root.createTemp('azaman-documents-');
  }

  Future<Directory> _directory() async {
    final folder = _folder ??= _createFolder();
    try {
      final dir = await folder;
      // The OS can purge temporary storage while the app is backgrounded.
      return await dir.create(recursive: true);
    } catch (_) {
      if (identical(_folder, folder)) _folder = null;
      rethrow;
    }
  }

  /// Snapshot only the current session's complete downloads. Never enumerate
  /// other sessions, start a download or return any path to the caller.
  Future<Map<String, int>> measuredBytes(String owner) async {
    if (_closed || !_signedIn || owner != _userId || _folder == null) {
      return const {};
    }
    final result = <String, int>{};
    final seen = <String>{};
    try {
      final root = await _folder;
      if (root == null ||
          _closed ||
          await FileSystemEntity.type(root.path, followLinks: false) !=
              FileSystemEntityType.directory) {
        return const {};
      }
      for (final entry in _items.entries.toList()) {
        if (_closed) return const {};
        final message = entry.key.$1;
        final ready = entry.value.value;
        final path = ready.path;
        if (message == null ||
            message.isEmpty ||
            path == null ||
            ready.phase != ChatDownloadPhase.ready ||
            !seen.add(path)) {
          continue;
        }
        final file = File(path);
        if (file.parent.parent.path != root.path ||
            await FileSystemEntity.type(file.parent.path, followLinks: false) !=
                FileSystemEntityType.directory ||
            !await usableChatDocument(
              path,
              expectedBytes: ready.received,
              maxBytes: maxBytes,
            )) {
          continue;
        }
        // The physical length was checked against the completed writer above.
        if (!identical(entry.value.value, ready)) continue;
        final key = ChatPictureIndex.documentKey(owner, message, entry.key.$2);
        result[key] = (result[key] ?? 0) + ready.received;
      }
      return _closed ? const {} : result;
    } catch (_) {
      // Session ended, or the OS removed its temporary folder mid-scan.
      return const {};
    }
  }

  /// Capture only copies that were complete before the confirmation opened.
  /// A later retry, replacement or new session cannot inherit that consent.
  Future<int> Function() prepareRemoval(String owner, Set<String> keys) {
    final targets = <ChatDocumentTransfer, ChatDownloadState>{};
    if (active && owner == _userId) {
      for (final entry in _items.entries) {
        final id = entry.key.$1;
        final transfer = entry.value;
        if (id == null ||
            id.isEmpty ||
            transfer._task != null ||
            transfer.value.phase != ChatDownloadPhase.ready) {
          continue;
        }
        if (keys.contains(
          ChatPictureIndex.documentKey(owner, id, entry.key.$2),
        )) {
          targets[transfer] = transfer.value;
        }
      }
    }
    return () async {
      if (!active || targets.isEmpty) return 0;
      final root = await _folder;
      if (root == null || !active) return 0;
      var removed = 0;
      for (final entry in targets.entries) {
        final transfer = entry.key;
        final ready = entry.value;
        final path = ready.path;
        if (path == null || !active) continue;
        final file = File(path);
        const clearing = ChatDownloadState(ChatDownloadPhase.idle);
        final preview = transfer._publishedPdf;
        try {
          if (file.parent.parent.path != root.path ||
              await FileSystemEntity.type(root.path, followLinks: false) !=
                  FileSystemEntityType.directory ||
              await FileSystemEntity.type(
                    file.parent.path,
                    followLinks: false,
                  ) !=
                  FileSystemEntityType.directory ||
              !await usableChatDocument(
                path,
                expectedBytes: ready.received,
                maxBytes: maxBytes,
              ) ||
              !active ||
              transfer._task != null ||
              !identical(transfer.value, ready)) {
            continue;
          }
          transfer._publishedPdf = null;
          transfer.value = clearing;
          await file.delete();
          removed += ready.received;
        } on FileSystemException {
          if (await usableChatDocument(
                path,
                expectedBytes: ready.received,
                maxBytes: maxBytes,
              ) &&
              active &&
              transfer._task == null &&
              identical(transfer.value, clearing)) {
            transfer._publishedPdf = preview;
            transfer.value = ready;
          }
        }
      }
      return removed;
    };
  }

  Future<void>? _closing;
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _closed = true;
    final tasks = <Future<String?>>[];
    final items = _items.values.toList();
    _items.clear();
    for (final item in items) {
      final task = item._task;
      if (task != null) tasks.add(task);
      item.cancel();
    }
    // A progress listener can end the session while it is being notified.
    // Let those callbacks and all file writes finish before disposal.
    await Future.wait(tasks);
    for (final item in items) {
      item._forgetPreview();
      item.dispose();
    }
    try {
      final dir = await _folder;
      if (dir != null) await dir.delete(recursive: true);
    } catch (_) {
      // Storage may have been purged already. No other session uses this path.
    }
  }
}

class ChatDocumentTransfer extends ValueNotifier<ChatDownloadState> {
  ChatDocumentTransfer._(
    this._owner,
    this._url,
    this._extension,
    this._expectedBytes,
  ) : super(const ChatDownloadState(ChatDownloadPhase.idle));

  final ChatDocumentDownloads _owner;
  final String _url;
  final String? _extension;
  final int? _expectedBytes;
  Future<String?>? _task;
  ChatDownloadState? _publishedPdf;
  void _forgetPreview() {
    if (_publishedPdf == null) return;
    _publishedPdf = null;
    if (value.phase == ChatDownloadPhase.ready) {
      value = const ChatDownloadState(ChatDownloadPhase.idle);
    }
  }

  Completer<void>? _stop;
  static const _timeout = Duration(seconds: 30);
  static const _restartLimit = 1024 * 1024;
  // Require a single strong, quoted validator. Neither weak tags nor a
  // Last-Modified date can establish byte-for-byte identity across requests.
  static final _strongTag = RegExp(r'^"[!#-~]+"$');
  static final _ending = RegExp(
    r'\.(pdf|docx?|xlsx?|pptx?|txt|csv)$',
    caseSensitive: false,
  );

  Future<String?> download() {
    if (_owner._closed) return Future.value(null);
    if (_task != null) return _task!;
    final stop = _stop = Completer<void>();
    return _task = Future<String?>.microtask(() => _download(stop))
        .whenComplete(() {
          _stop = null;
          _task = null;
        });
  }

  void cancel() {
    final stop = _stop;
    if (stop != null && !stop.isCompleted) stop.complete();
  }

  Future<String?> _download(Completer<void> stop) async {
    try {
      return await _attempt(stop, canRetry: true);
    } on _Interrupted {
      // Start from an empty file after the failed stream has closed. Never
      // join bytes from separate responses without a trusted content validator.
      if (_owner._closed || stop.isCompleted) return null;
      return _attempt(stop, canRetry: false);
    }
  }

  static bool _interrupted(Object error) =>
      error is _Incomplete ||
      error is TimeoutException ||
      error is SocketException ||
      error is http.ClientException;

  static bool _identity(http.StreamedResponse response) =>
      (response.headers['content-encoding'] ?? 'identity').toLowerCase() ==
      'identity';

  Future<http.StreamedResponse> _fetch(
    http.Client client,
    Uri uri,
    Completer<void> stop, {
    String? tag,
    int? offset,
  }) async {
    final request = http.AbortableRequest('GET', uri, abortTrigger: stop.future)
      ..followRedirects = false
      ..headers['Accept-Encoding'] = 'identity';
    if (tag != null && offset != null) {
      request.headers['Range'] = 'bytes=$offset-';
      request.headers['If-Range'] = tag;
      request.headers['If-Match'] = tag;
    }
    final response = await Future.any<http.StreamedResponse>([
      client.send(request),
      stop.future.then<http.StreamedResponse>((_) => throw const _Cancelled()),
    ]).timeout(_timeout);
    // Some hosts serve an error page with a successful status. Reject it
    // before copying either a full document or a resumed range. Raw storage
    // may omit the type or use a generic binary type for a valid document.
    final type = response.headers['content-type']
        ?.split(';')
        .first
        .trim()
        .toLowerCase();
    if (type == 'text/html' || type == 'application/xhtml+xml') {
      throw const _Problem('Download failed. Try again.');
    }
    return response;
  }

  Future<String?> _attempt(
    Completer<void> stop, {
    required bool canRetry,
  }) async {
    if (_owner._closed || stop.isCompleted) return null;
    bool cancelled() => _owner._closed || stop.isCompleted;
    File? partial;
    var received = 0;
    http.Client? client;
    try {
      final cached = value.path;
      if (cached != null) {
        if (await usableChatDocument(
          cached,
          expectedBytes: value.received,
          maxBytes: _owner.maxBytes,
        )) {
          return cancelled() ? null : cached;
        }
      }
      if (cancelled()) return null;
      if (!_owner._signedIn) throw const _Problem('Sign in to download.');
      final uri = Uri.parse(_url);
      final api = Uri.parse(AppConfig.apiUrl);
      final sameApi =
          uri.scheme == api.scheme &&
          uri.host == api.host &&
          uri.port == api.port &&
          uri.path.startsWith('/uploads/chat/');
      final cloud =
          uri.scheme == 'https' &&
          uri.host == 'res.cloudinary.com' &&
          uri.port == 443;
      if (uri.userInfo.isNotEmpty || (!sameApi && !cloud)) {
        throw const _Problem('This document link is unavailable.');
      }
      final extension = _extension;
      if (extension == null) {
        throw const _Problem('Unsupported document type.');
      }
      if ((_expectedBytes ?? 0) > _owner.maxBytes) throw const _TooLarge();
      value = ChatDownloadState(
        ChatDownloadPhase.downloading,
        total: _expectedBytes,
      );
      if (cancelled()) return null;
      client = _owner._client();
      final response = await _fetch(client, uri, stop);
      if (cancelled()) return null;
      if (response.statusCode != 200 ||
          response.headers.containsKey('content-range')) {
        throw const _Problem('Download failed. Try again.');
      }
      // A chunked response may end cleanly before the declared message size.
      // Never publish a partial file, even when the server omits its length.
      final total = response.contentLength ?? _expectedBytes;
      if (_expectedBytes != null && total != _expectedBytes) {
        throw const _Problem('Invalid document size.');
      }
      if (total != null && total > _owner.maxBytes) throw const _TooLarge();
      final folder = await _owner._directory();
      if (cancelled()) return null;
      final unique = await folder.createTemp('file-');
      partial = File('${unique.path}/document.part');
      final writer = await partial.open(mode: FileMode.write);

      Future<void> copy(http.StreamedResponse body) async {
        final chunks = StreamIterator(body.stream.timeout(_timeout));
        unawaited(
          stop.future.then((_) async {
            try {
              await chunks.cancel();
            } catch (_) {
              // An aborted transport can also report an error while closing.
            }
          }),
        );
        try {
          while (!cancelled() && await chunks.moveNext()) {
            if (cancelled()) return;
            final bytes = chunks.current;
            final next = received + bytes.length;
            if (next > _owner.maxBytes) throw const _TooLarge();
            if (total != null && next > total) {
              throw const _Problem('Invalid document size.');
            }
            await writer.writeFrom(bytes);
            if (cancelled()) return;
            received = next;
            value = ChatDownloadState(
              ChatDownloadPhase.downloading,
              received: received,
              total: total,
            );
          }
        } finally {
          await chunks.cancel();
        }
        if (received == 0 || (total != null && received != total)) {
          throw const _Incomplete();
        }
      }

      try {
        if (cancelled()) return null;
        value = ChatDownloadState(ChatDownloadPhase.downloading, total: total);
        try {
          await copy(response);
        } catch (error) {
          // Keep the original private file handle. Resume at most once,
          // only within this transfer, never after cancellation or a restart.
          final tag = response.headers['etag'];
          if (!canRetry ||
              cancelled() ||
              !_interrupted(error) ||
              received <= _restartLimit ||
              total == null ||
              received >= total ||
              !_identity(response) ||
              response.headers['accept-ranges']?.toLowerCase() != 'bytes' ||
              tag == null ||
              !_strongTag.hasMatch(tag)) {
            rethrow;
          }
          client.close();
          if (cancelled()) return null;
          client = _owner._client();
          final rest = await _fetch(
            client,
            uri,
            stop,
            tag: tag,
            offset: received,
          );
          if (cancelled()) return null;
          if (rest.statusCode != 206 ||
              !_identity(rest) ||
              rest.headers['etag'] != tag ||
              rest.contentLength != total - received ||
              rest.headers['content-range'] !=
                  'bytes $received-${total - 1}/$total') {
            throw const _Incomplete();
          }
          await copy(rest);
        }
        if (await writer.length() != received) throw const _Incomplete();
      } finally {
        await writer.close();
      }
      if (cancelled()) return null;
      final ready = await partial.rename('${unique.path}/document$extension');
      if (cancelled()) return null;
      final complete = ChatDownloadState(
        ChatDownloadPhase.ready,
        received: received,
        total: received,
        path: ready.path,
      );
      _publishedPdf = extension == '.pdf' ? complete : null;
      value = complete;
      if (cancelled()) return null;
      partial = null;
      return ready.path;
    } catch (e) {
      // Recover a short interrupted body once. Do not spend another large
      // download, retry a refusal or touch the network again after sign-out.
      if (!cancelled() &&
          canRetry &&
          received > 0 &&
          received <= _restartLimit &&
          _interrupted(e)) {
        throw const _Interrupted();
      }
      if (!cancelled()) {
        value = ChatDownloadState(
          ChatDownloadPhase.failed,
          error: e is _Problem ? e.message : 'Download failed. Try again.',
        );
      }
      return null;
    } finally {
      client?.close();
      if (partial != null) {
        try {
          await partial.parent.delete(recursive: true);
        } on FileSystemException {
          // The session folder will be removed on sign-out.
        }
      }
      if (!_owner._closed && stop.isCompleted) {
        value = const ChatDownloadState(ChatDownloadPhase.idle);
      }
    }
  }
}

class _Cancelled implements Exception {
  const _Cancelled();
}

class _Problem implements Exception {
  const _Problem(this.message);
  final String message;
}

class _Interrupted implements Exception {
  const _Interrupted();
}

class _Incomplete extends _Problem {
  const _Incomplete() : super('Incomplete download. Try again.');
}

class _TooLarge extends _Problem {
  const _TooLarge() : super('The document exceeds the download limit.');
}
