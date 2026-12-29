// =============================================================================
// PHONE STORAGE — what the app keeps on this phone, measured from the files.
// =============================================================================

import 'dart:io';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/chat_picture_index.dart';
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
  });

  final int chat;
  final int stories;
  final int pictures;
  final int total;
  final List<ChatPictureUsage> chats;

  int get other => total - chat - stories;
}

/// Splits the saved pictures by where they came from. [sizeOf] is the size of
/// the saved file, by its name.
({int chat, int stories}) splitPictures(
  Iterable<({String url, String file})> saved,
  int Function(String file) sizeOf,
) {
  var chat = 0;
  var stories = 0;
  final files = <String>{};
  for (final one in saved) {
    if (!files.add(one.file)) continue;
    if (one.url.contains('/stories/')) {
      stories += sizeOf(one.file);
    } else if (one.url.contains('/chat/')) {
      chat += sizeOf(one.file);
    }
  }
  return (chat: chat, stories: stories);
}

Future<PhoneStorage> measurePhoneStorage({String owner = ''}) async {
  final temp = await getTemporaryDirectory();
  final documents = await getApplicationDocumentsDirectory();
  final support = await getApplicationSupportDirectory();
  final folder = Directory('${temp.path}/${DefaultCacheManager.key}');

  final sizes = <String, int>{};
  if (await folder.exists()) {
    await for (final entry in folder.list(recursive: true)) {
      if (entry is! File) continue;
      try {
        sizes[entry.uri.pathSegments.last] = await entry.length();
      } on FileSystemException {
        // Removed while we were counting.
      }
    }
  }
  final pictures = sizes.values.fold(0, (a, b) => a + b);

  // The list of what was saved from where. Without it the pictures are still
  // counted, only not told apart.
  var split = (chat: 0, stories: 0);
  List<ChatPictureUsage> chats = const [];
  try {
    final list = Config(DefaultCacheManager.key).repo;
    await list.open();
    final saved = await list.getAllObjects();
    final files = [for (final o in saved) (url: o.url, file: o.relativePath)];
    int sizeOf(String file) => sizes[file] ?? 0;
    split = splitPictures(files, sizeOf);
    chats = await ChatPictureIndex.rank(owner, files, sizeOf);
  } catch (_) {}

  var total = 0;
  for (final place in [temp, documents, support]) {
    // One can sit inside another; count each file once.
    final inside = [
      temp,
      documents,
      support,
    ].any((o) => o.path != place.path && place.path.startsWith('${o.path}/'));
    if (!inside) total += await folderBytes(place);
  }
  return PhoneStorage(
    chat: split.chat,
    chats: chats,
    stories: split.stories,
    pictures: pictures,
    total: total < pictures ? pictures : total,
  );
}

final phoneStorageProvider = FutureProvider.autoDispose<PhoneStorage>(
  (ref) => measurePhoneStorage(
    owner: ref.watch(authProvider.select((a) => a.user?.id)) ?? '',
  ),
);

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
