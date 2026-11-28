// lib/photo_studio/studio_backdrops.dart
// =============================================================================
// Product Photo Studio: the business's own backgrounds, kept on this phone.
//
// A shop that shoots every product against the same counter, shelf or cloth
// gets a catalogue that looks like one shop. So a background photo is added
// once and offered again for every product after it.
// =============================================================================

import 'dart:io';

import 'package:path_provider/path_provider.dart';

class StudioBackdrop {
  const StudioBackdrop(this.path);

  /// The picture on this phone. Also its id inside an edit.
  final String path;

  String get id => path;
  File get file => File(path);
}

class StudioBackdropStore {
  StudioBackdropStore({Future<Directory> Function()? root, this.limit = 16})
    : _root = root ?? _defaultRoot;

  final Future<Directory> Function() _root;

  /// The oldest backgrounds past this many are removed when one is added.
  final int limit;

  static Future<Directory> _defaultRoot() async {
    final docs = await getApplicationDocumentsDirectory();
    return Directory('${docs.path}${Platform.pathSeparator}photo_studio${Platform.pathSeparator}backdrops');
  }

  static bool _isPicture(String path) {
    final p = path.toLowerCase();
    return p.endsWith('.jpg') || p.endsWith('.jpeg') || p.endsWith('.png') || p.endsWith('.webp');
  }

  /// Newest first.
  Future<List<StudioBackdrop>> list() async {
    try {
      final dir = await _root();
      if (!await dir.exists()) return const [];
      final files = <(File, DateTime)>[];
      await for (final entry in dir.list()) {
        if (entry is File && _isPicture(entry.path)) {
          files.add((entry, (await entry.stat()).modified));
        }
      }
      files.sort((a, b) {
        final byTime = b.$2.compareTo(a.$2);
        return byTime != 0 ? byTime : b.$1.path.compareTo(a.$1.path);
      });
      return [for (final f in files) StudioBackdrop(f.$1.path)];
    } catch (_) {
      return const [];
    }
  }

  /// Copies the picture at [sourcePath] into the store.
  Future<StudioBackdrop> add(String sourcePath) async {
    final dir = await _root();
    await dir.create(recursive: true);
    final dot = sourcePath.lastIndexOf('.');
    final ext = dot > 0 && _isPicture(sourcePath) ? sourcePath.substring(dot).toLowerCase() : '.jpg';
    final target = File(
      '${dir.path}${Platform.pathSeparator}backdrop-${DateTime.now().microsecondsSinceEpoch}$ext',
    );
    await File(sourcePath).copy(target.path);
    final all = await list();
    for (final extra in all.skip(limit)) {
      if (extra.path != target.path) await remove(extra);
    }
    return StudioBackdrop(target.path);
  }

  Future<void> remove(StudioBackdrop backdrop) async {
    try {
      await backdrop.file.delete();
    } catch (_) {
      // Already gone.
    }
  }
}
