import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/painting.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'package:azaman/utils/picture_size.dart';

/// Deletes the pictures the app saved on the phone and returns how many bytes
/// that freed, measured before and after. They load again when they are seen.
Future<int> clearSavedPictures() async {
  final temp = await getTemporaryDirectory();
  final folder = Directory('${temp.path}/${DefaultCacheManager.key}');
  final before = await folderBytes(folder);
  await DefaultCacheManager().emptyCache();
  PaintingBinding.instance.imageCache.clear();
  final freed = before - await folderBytes(folder);
  return freed > 0 ? freed : 0;
}

/// The size of every file in [folder]; nothing when it does not exist.
Future<int> folderBytes(Directory folder) async {
  if (!await folder.exists()) return 0;
  var total = 0;
  await for (final entry in folder.list(recursive: true, followLinks: false)) {
    if (entry is File) {
      try {
        total += await entry.length();
      } on FileSystemException {
        // Removed while we were counting.
      }
    }
  }
  return total;
}

/// What a clear did, in words.
String clearedWords(int bytes) {
  if (bytes <= 0) return 'Cache is already empty.';
  if (bytes < 1024 * 1024) {
    return 'Freed ${(bytes / 1024).ceil()} KB of storage.';
  }
  return 'Freed ${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB of storage.';
}

final clearSavedPicturesProvider = Provider<Future<int> Function()>(
  (ref) => clearSavedPictures,
);

/// A cache hit grants access only to the local copy. A network provider for
/// the original URL could otherwise fetch a different size or revalidate it.
final cachedChatPictureProvider = FutureProvider.autoDispose
    .family<ImageProvider?, String>((ref, url) async {
      if (kIsWeb || url.isEmpty) return null;
      try {
        final cache = DefaultCacheManager();
        final copies = {
          url,
          for (final step in kPictureSteps.reversed) ...[
            sizedPictureUrl(url, step),
            sizedPictureUrl(url, step * 2, less: true),
          ],
        };
        for (final copy in copies) {
          final saved = await cache.getFileFromCache(copy);
          if (saved != null && await saved.file.exists()) {
            return FileImage(saved.file);
          }
        }
      } catch (_) {
        // Cache eviction or an unavailable local store never grants a fetch.
      }
      return null;
    });
