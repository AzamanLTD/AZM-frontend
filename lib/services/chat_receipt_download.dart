import 'dart:async';
import 'dart:io';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/chat_document_download.dart';
import 'package:azaman/services/chat_profile_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

final chatReceiptDownloadsProvider = Provider<ChatReceiptDownloads>((ref) {
  final session = authProvider.select(
    (a) => a.isAuthenticated ? a.user?.id : null,
  );
  final downloads = ChatReceiptDownloads(
    userId: ref.watch(session),
    api: ref.watch(apiClientProvider),
  );
  // Invalidate in-flight opens even if a user signs back in before the
  // next widget rebuild. A stopped session cannot be reactivated.
  ref.listen(session, (_, __) => unawaited(downloads.close()));
  ref.onDispose(() => unawaited(downloads.close()));
  return downloads;
});

/// Transfer receipts arrive from the authenticated API. Never follow a
/// general download link or derive a local filename from a transfer ID.
class ChatReceiptDownloads {
  ChatReceiptDownloads({
    required String? userId,
    required ApiClient api,
    Future<Directory> Function()? temporaryDirectory,
    Future<bool> Function(String)? viewer,
  }) : _active = userId != null && userId.trim().isNotEmpty,
       _api = api,
       _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory,
       _viewer = viewer ?? _openPdf;

  final ApiClient _api;
  final Future<Directory> Function() _temporaryDirectory;
  final Future<bool> Function(String) _viewer;
  bool _active;
  bool get active => _active;
  final _retained = <File, Timer>{};
  static final _id = RegExp(r'^[A-Za-z0-9_-]{1,128}$');

  static Future<bool> _openPdf(String path) async =>
      (await OpenFilex.open(path, type: 'application/pdf')).type ==
      ResultType.done;

  static bool _validPdf(http.Response response) {
    final bytes = response.bodyBytes;
    if (response.statusCode != 200 ||
        response.headers['content-type']
                ?.split(';')
                .first
                .trim()
                .toLowerCase() !=
            'application/pdf' ||
        bytes.length < 13 ||
        bytes.length > 10 * 1024 * 1024) {
      return false;
    }
    return String.fromCharCodes(bytes, 0, 5) == '%PDF-' &&
        String.fromCharCodes(
          bytes,
          bytes.length > 32 ? bytes.length - 32 : 0,
        ).trimRight().endsWith('%%EOF');
  }

  Future<void> open(
    ReceiptItem receipt, {
    required bool Function() visible,
  }) async {
    bool current() => _active && visible();
    if (!current()) return;
    final id = receipt.id;
    final endpoint = '/receipts/transfer/$id';
    // The controller returns /api/receipts/... and ApiClient already adds
    // /api. Accept only this transfer's canonical relative endpoint.
    if (!receipt.isCompleted ||
        !_id.hasMatch(id) ||
        (receipt.downloadUrl != '/api$endpoint' &&
            receipt.downloadUrl != endpoint)) {
      throw const FormatException('Invalid transfer receipt.');
    }
    final response = await _api.get(
      endpoint,
      headers: {'Accept': 'application/pdf'},
    );
    if (!current()) return;
    if (!_validPdf(response)) {
      throw const FormatException('Invalid PDF receipt.');
    }
    // Use the existing mobile startup sweep's exact directory layout.
    await ChatDocumentDownloads.prepareMobileCache();
    if (!current()) return;
    final root = await _temporaryDirectory();
    if (!current()) return;
    final session = await root.createTemp('azaman-documents-');
    Directory? folder;
    File? file;
    var retained = false;
    try {
      if (!current()) return;
      folder = await session.createTemp('file-');
      if (!current()) return;
      file = File.fromUri(folder.uri.resolve('document.pdf'));
      await file.writeAsBytes(response.bodyBytes, flush: true);
      if (!current()) return;
      final target = file;
      // OpenFilex returns when the external viewer launches. Give it time
      // to read the file, but purge it earlier if the account changes.
      _retained[target] = Timer(const Duration(minutes: 5), () {
        _retained.remove(target);
        unawaited(_discard(target.parent.parent, target.parent, target));
      });
      if (!await _viewer(target.path)) {
        throw StateError('No PDF viewer available.');
      }
      retained = current();
    } finally {
      if (!retained) {
        _retained.remove(file)?.cancel();
        await _discard(session, folder, file);
      }
    }
  }

  static Future<void> _discard(
    Directory session,
    Directory? folder,
    File? file,
  ) async {
    for (final entry in <FileSystemEntity?>[file, folder, session]) {
      try {
        await entry?.delete();
      } on FileSystemException {
        // The OS may already have purged it, or the viewer still holds
        // the file. The next startup sweep handles any abandoned file.
      }
    }
  }

  Future<void> close() async {
    _active = false;
    final entries = _retained.entries.toList();
    _retained.clear();
    for (final entry in entries) {
      entry.value.cancel();
      final file = entry.key;
      await _discard(file.parent.parent, file.parent, file);
    }
  }
}
