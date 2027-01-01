import 'dart:io';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import 'package:azaman/services/chat_picture_index.dart';

/// Apply a confirmed selection to the current cache index. Never accept a
/// path from a message, remove by URL alone, or download a missing copy.
Future<int> removeChatPictures(
  String owner,
  ChatPictureUsage selection,
  bool Function() current, {
  Set<String>? selected,
  Future<List<CacheObject>> Function()? readCache,
  Future<bool> Function(CacheObject row, int bytes, bool Function() current)?
  evict,
}) async {
  if (!current() || owner.isEmpty || selection.copies.isEmpty) return 0;
  final rows = await (readCache ?? _rows)();
  if (!current()) return 0;
  final names = <String, CacheObject?>{};
  for (final row in rows) {
    final name = row.relativePath;
    names[name] = names.containsKey(name) ? null : row;
  }
  // New forwards, deleted messages and expired membership can change
  // attribution while the confirmation sheet is open.
  final ranked = await ChatPictureIndex.rank(owner, [
    for (final row in names.values)
      if (row != null) (url: row.url, file: row.relativePath),
  ], (_) => 1);
  final live = ranked.where((item) => item.chat == selection.chat).firstOrNull;
  if (live == null) return 0;
  var removed = 0;
  for (final item in selection.copies.entries) {
    if (selected != null && !selected.contains(item.key)) continue;
    for (final copy in item.value.entries) {
      if (!current()) return removed;
      final row = names[copy.key];
      if (row == null ||
          row.id == null ||
          copy.value <= 0 ||
          live.copies[item.key]?.containsKey(copy.key) != true) {
        continue;
      }
      try {
        if (await (evict ?? _evict)(row, copy.value, current)) {
          removed += copy.value;
        }
      } on FileSystemException {
        // A concurrent eviction or unavailable volume frees no proven bytes.
      }
    }
  }
  return removed;
}

Future<List<CacheObject>> _rows() async {
  final cache = DefaultCacheManager();
  await cache.config.repo.open();
  try {
    return await cache.config.repo.getAllObjects();
  } finally {
    await cache.config.repo.close();
  }
}

Future<bool> _evict(CacheObject row, int bytes, bool Function() current) async {
  final cache = DefaultCacheManager();
  final root = path.join(
    (await getTemporaryDirectory()).path,
    DefaultCacheManager.key,
  );
  final file = File(path.join(root, row.relativePath));
  if (await FileSystemEntity.type(root, followLinks: false) !=
          FileSystemEntityType.directory ||
      await FileSystemEntity.type(file.path, followLinks: false) !=
          FileSystemEntityType.file ||
      await file.length() != bytes) {
    return false;
  }
  final latest = await cache.config.repo.get(row.key);
  if (!current() ||
      latest == null ||
      latest.id != row.id ||
      latest.relativePath != row.relativePath ||
      latest.url != row.url) {
    return false;
  }
  await cache.store.removeCachedFile(latest);
  return !await file.exists();
}
