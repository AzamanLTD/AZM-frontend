// =============================================================================
// PHONE STORAGE — what the app keeps on this phone, measured from the files.
// =============================================================================

import 'dart:io';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/chat_picture_index.dart';
import 'package:azaman/services/chat_document_download.dart';
import 'package:azaman/services/picture_cache.dart';

/// Sizes in bytes. [pictures] is everything "Clear saved pictures" removes;
/// [chat] and [stories] are the parts of it that are known to be those.
class PhoneStorage {
  const PhoneStorage({
    required this.chat,
    required this.stories,
    required this.pictures,
    required this.total,
    this.chats = const [],
    this.chatDocuments = 0,
  });

  final int chat;
  final int stories;
  final int pictures;
  final int total;
  final int chatDocuments;
  final List<ChatPictureUsage> chats;

  int get other => total - chat - stories - chatDocuments;
}

/// Splits the saved pictures by where they came from. [sizeOf] is the size of
/// the saved file, by its name.
({int chat, int stories}) splitPictures(
  Iterable<({String url, String file})> saved,
  int Function(String file) sizeOf,
) {
  var chat = 0;
  var stories = 0;
  // Conflicting cache metadata stays in the overall total. Counting the
  // first row would make the category depend on database iteration order.
  final categories = <String, String>{};
  for (final one in saved) {
    final path = Uri.tryParse(one.url)?.path ?? '';
    final category = path.contains('/stories/')
        ? 'stories'
        : path.contains('/chat/')
        ? 'chat'
        : 'other';
    final previous = categories[one.file];
    categories[one.file] = previous == null || previous == category
        ? category
        : 'other';
  }
  for (final row in categories.entries) {
    if (row.value == 'stories') stories += sizeOf(row.key);
    if (row.value == 'chat') chat += sizeOf(row.key);
  }
  return (chat: chat, stories: stories);
}

Future<PhoneStorage> measurePhoneStorage({
  String owner = '',
  ChatDocumentDownloads? downloads,
}) async {
  final temp = await getTemporaryDirectory();
  final documents = await getApplicationDocumentsDirectory();
  final support = await getApplicationSupportDirectory();
  final folder = Directory('${temp.path}/${DefaultCacheManager.key}');

  final sizes = <String, int>{};
  if (await folder.exists()) {
    await for (final entry in folder.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entry is! File) continue;
      try {
        sizes[path.relative(entry.path, from: folder.path)] = await entry
            .length();
      } on FileSystemException {
        // Removed while we were counting.
      }
    }
  }
  final pictures = sizes.values.fold(0, (a, b) => a + b);

  // The list of what was saved from where. Without it the pictures are still
  // counted, only not told apart.
  var split = (chat: 0, stories: 0);
  List<({String url, String file})> files = const [];
  int sizeOf(String file) => sizes[file] ?? 0;
  try {
    final list = Config(DefaultCacheManager.key).repo;
    await list.open();
    final saved = await list.getAllObjects();
    files = [for (final o in saved) (url: o.url, file: o.relativePath)];
    split = splitPictures(files, sizeOf);
  } catch (_) {}

  // A completed document belongs to the temporary session folder, not the
  // picture cache. A missing picture database must not hide these files.
  final savedDocuments =
      await downloads?.measuredBytes(owner) ?? const <String, int>{};
  final chats = await ChatPictureIndex.rank(
    owner,
    files,
    sizeOf,
    documents: savedDocuments,
  );
  final chatDocuments = savedDocuments.values.fold<int>(
    0,
    (sum, bytes) => sum + bytes,
  );

  var total = 0;
  final roots = {
    for (final dir in [temp, documents, support]) path.normalize(dir.path),
  };
  for (final root in roots) {
    if (!roots.any((other) => path.isWithin(other, root))) {
      total += await folderBytes(Directory(root));
    }
  }
  return PhoneStorage(
    chat: split.chat,
    chats: chats,
    chatDocuments: chatDocuments,
    stories: split.stories,
    pictures: pictures,
    total: total < pictures + chatDocuments ? pictures + chatDocuments : total,
  );
}

/// Device-wide totals can be measured without an account. Personal references
/// and the session's document folder require a confirmed account.
final phoneStorageOwnerProvider = Provider<String?>((ref) {
  return ref.watch(
    authProvider.select((auth) {
      final id = auth.user?.id;
      if (!auth.isAuthenticated ||
          auth.sessionUnconfirmed ||
          id == null ||
          id.trim().isEmpty) {
        return null;
      }
      return id;
    }),
  );
});

final phoneStorageProvider = FutureProvider.autoDispose<PhoneStorage>((ref) {
  final owner = ref.watch(phoneStorageOwnerProvider);
  return measurePhoneStorage(
    owner: owner ?? '',
    downloads: owner == null ? null : ref.watch(chatDocumentDownloadsProvider),
  );
});

/// "312 MB", "640 KB", "0 KB".
String sizeWords(int bytes) {
  const mb = 1024 * 1024;
  if (bytes >= 1024 * mb) {
    return '${(bytes / (1024 * mb)).toStringAsFixed(1)} GB';
  }
  if (bytes >= 10 * mb) return '${(bytes / mb).round()} MB';
  if (bytes >= mb) return '${(bytes / mb).toStringAsFixed(1)} MB';
  return '${(bytes / 1024).ceil()} KB';
}
