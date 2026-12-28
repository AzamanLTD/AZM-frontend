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

Future<void> save(String key, Uint8List bytes) async {
  try {
    final file = await _file(key);
    await file.writeAsBytes(bytes, flush: true);
  } on Exception {
    // The verified in-memory copy remains usable.
  }
}
