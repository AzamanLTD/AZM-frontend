import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';

Future<File> _file(String key) async =>
    File('${(await getApplicationCacheDirectory()).path}/$key');

Future<Uint8List?> read(String key, int length) async {
  try {
    final file = await _file(key);
    if (await file.length() == length) return await file.readAsBytes();
  } on Exception {
    // A cold or unavailable cache should still allow an online install.
  }
  return null;
}

Future<bool> save(String key, Uint8List bytes) async {
  try {
    final file = await _file(key);
    // StickerDownloads serializes saves and removal. A process eviction
    // must leave the previous verified release intact until the rename.
    final staging = File('${file.path}.part');
    try {
      await staging.writeAsBytes(bytes, flush: true);
      await staging.rename(file.path);
    } on Exception {
      if (await staging.exists()) await staging.delete();
      rethrow;
    }
    return true;
  } on Exception {
    // The verified in-memory copy remains usable.
    return false;
  }
}

/// Only inspect exact, release-pinned filenames. Neighbouring files may be
/// unrelated app data, so never walk or empty the cache directory.
Future<int?> storedBytes(Iterable<String> keys) async {
  try {
    var bytes = 0;
    for (final key in _ownedFiles(keys)) {
      final file = await _file(key);
      if (await file.exists()) bytes += await file.length();
    }
    return bytes;
  } on Exception {
    return null;
  }
}

Iterable<String> _ownedFiles(Iterable<String> keys) sync* {
  for (final key in keys) {
    yield key;
    yield '$key.part';
  }
}

Future<bool> remove(Iterable<String> keys) async {
  var removed = true;
  for (final key in _ownedFiles(keys)) {
    try {
      final file = await _file(key);
      if (await file.exists()) await file.delete();
    } on Exception {
      removed = false;
    }
  }
  return removed;
}
