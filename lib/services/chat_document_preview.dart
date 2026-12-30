part of 'chat_document_download.dart';

/// Only a completed, named download in the current session can be rendered.
/// The channel receives the two generated cache directory names, never a
/// message URL, a caller-provided path or a request to open a picker copy.
class ChatDocumentPreview {
  ChatDocumentPreview._();

  static const width = 126;
  static const height = 162;
  static const maxBytes = 1024 * 1024;
  static const _phone = MethodChannel('azaman/phone');
  static Future<void>? _tail;
  static int _pending = 0;

  /// A short queue bounds both work and retained rows during a fast scroll.
  /// A native operation owns the slot until it really finishes.
  static Future<Uint8List?> firstPage({
    required ChatDocumentDownloads session,
    required ChatDocumentTransfer transfer,
    required ChatDownloadState state,
    required String messageId,
    required bool Function() allowed,
  }) async {
    final path = state.path;
    if (kIsWeb ||
        _pending >= 6 ||
        messageId.trim().isEmpty ||
        path == null ||
        state.phase != ChatDownloadPhase.ready ||
        state.received < 8 ||
        state.received > maxBytes ||
        state.total != state.received) {
      return null;
    }

    bool current() =>
        session.active &&
        identical(transfer.value, state) &&
        identical(transfer._publishedPdf, state) &&
        identical(
          session._items[(
            messageId,
            transfer._url,
            '.pdf',
            transfer._expectedBytes,
          )],
          transfer,
        ) &&
        allowed();

    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    _pending++;
    try {
      if (previous != null) await previous;
      if (!current()) return null;
      final root = await session._folder;
      final file = File(path);
      final folder = file.parent;
      if (root == null ||
          folder.parent.path != root.path ||
          file.uri.pathSegments.last != 'document.pdf' ||
          await FileSystemEntity.type(root.path, followLinks: false) !=
              FileSystemEntityType.directory ||
          await FileSystemEntity.type(folder.path, followLinks: false) !=
              FileSystemEntityType.directory ||
          !await usableChatDocument(
            path,
            expectedBytes: state.received,
            maxBytes: maxBytes,
          )) {
        return null;
      }
      final handle = await file.open();
      try {
        if (!listEquals(await handle.read(5), const [37, 80, 68, 70, 45])) {
          return null;
        }
      } finally {
        await handle.close();
      }
      if (!current()) return null;
      final pixels = await _phone.invokeMethod<Uint8List>('chatPdfPreview', {
        'session': root.path.split(Platform.pathSeparator).last,
        'folder': folder.path.split(Platform.pathSeparator).last,
        'length': state.received,
      });
      if (!current() || pixels == null || pixels.length != width * height * 4) {
        return null;
      }
      return pixels;
    } catch (_) {
      // A locked, malformed, reclaimed or unsupported file keeps its badge.
      return null;
    } finally {
      _pending--;
      if (_pending == 0) _tail = null;
      done.complete();
    }
  }
}
