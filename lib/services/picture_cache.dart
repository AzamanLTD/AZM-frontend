import 'dart:io';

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
  await for (final entry in folder.list(recursive: true)) {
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

/// Whether the picture at this address is on the phone already, in any of the
/// sizes it may have been asked for.
final pictureSavedProvider = FutureProvider.autoDispose.family<bool, String>((
  ref,
  url,
) async {
  try {
    final copies = {
      url,
      for (final step in kPictureSteps) ...[
        sizedPictureUrl(url, step),
        sizedPictureUrl(url, step, less: true),
      ],
    };
    for (final copy in copies) {
      if (await DefaultCacheManager().getFileFromCache(copy) != null) {
        return true;
      }
    }
    return false;
  } catch (_) {
    return false;
  }
});
