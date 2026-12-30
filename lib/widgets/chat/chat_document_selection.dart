import 'package:azaman/models/chat_message.dart';
import 'package:azaman/services/chat_files.dart';
import 'package:azaman/services/chat_media_service.dart' show chatDocumentTypes;
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Keep the native picker's order, without loading the contents into memory.
final chatDocumentPicker = Provider<Future<List<PlatformFile>?> Function()>(
  (ref) => () async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: chatDocumentTypes.keys.toList(growable: false),
      allowMultiple: true,
      withData: false,
    );
    return result?.files;
  },
);

/// Check the entire selection before any file reaches the chat outbox.
/// The displayed name also becomes the document caption, so refuse hidden
/// line breaks, path separators and controls that could disguise an extension.
List<ChatFileToSend> reviewChatDocuments(List<PlatformFile> picked) {
  const mb = 1024 * 1024;
  if (picked.length > 5) {
    throw const FormatException('Choose up to 5 documents at a time.');
  }
  var total = 0;
  final paths = <String>{};
  final files = <ChatFileToSend>[];
  for (final file in picked) {
    final path = file.path;
    if (path == null || path.trim().isEmpty) {
      throw const FormatException(
        'A document could not be opened. Choose it again.',
      );
    }
    if (!paths.add(path)) {
      throw const FormatException('Choose each document only once.');
    }
    final name = file.name.trim();
    final ext = name.lastIndexOf('.');
    final mime = chatDocumentTypes[name.substring(ext + 1).toLowerCase()];
    if (ext < 1 || mime == null) {
      throw const FormatException(
        'Choose a PDF, Word, Excel, PowerPoint, text or CSV document.',
      );
    }
    if (ext > 200 ||
        RegExp(
          r'[:/\\\x00-\x1f\x7f\u2028-\u202e\u2066-\u2069]',
        ).hasMatch(name)) {
      throw const FormatException('Rename the document and choose it again.');
    }
    if (file.size <= 0) {
      throw const FormatException('This document is empty.');
    }
    if (file.size > 25 * mb) {
      throw const FormatException('Choose documents up to 25 MB each.');
    }
    total += file.size;
    if (total > 50 * mb) {
      throw const FormatException('Choose up to 50 MB of documents at a time.');
    }
    files.add(
      ChatFileToSend(
        path: path,
        kind: MessageKind.document,
        size: file.size,
        caption: name,
        mimeType: mime,
      ),
    );
  }
  return files;
}
