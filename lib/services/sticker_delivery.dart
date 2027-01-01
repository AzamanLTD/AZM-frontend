import 'dart:async';
import 'package:azaman/config.dart';
import 'package:azaman/services/chat_sticker_catalogue.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'sticker_disk_stub.dart'
    if (dart.library.io) 'sticker_disk_io.dart'
    as disk;

// Each object contains complete gzip members in the pinned manifest order.
// Only public artwork goes to this host. Never send the app's API headers.
const _objects = {
  ('boys-club', 1):
      'v1798473592/azaman/stickers/v1/boys-club-429b968cb37646e9.tgs',
  ('resistance-dog', 1):
      'v1798473581/azaman/stickers/v1/resistance-dog-d19f230d0b58df79.tgs',
};

typedef StickerStorageInfo = ({bool? enabled, int? bytes});
typedef StickerPackStorage = Map<String, StickerStorageInfo>;

StickerStorageInfo _total(StickerPackStorage packs) {
  final rows = packs.values;
  return (
    enabled: rows.any((row) => row.enabled == null)
        ? null
        : rows.any((row) => row.enabled == true),
    bytes: rows.any((row) => row.bytes == null)
        ? null
        : rows.fold<int>(0, (sum, row) => sum + row.bytes!),
  );
}

final stickerDownloadsProvider = Provider((ref) {
  var disposed = false;
  ref.onDispose(() => disposed = true);
  return StickerDownloads(() {
    // Replacing the session cancels staging and releases in-memory artwork.
    // StickerHistory is independent and never cleared with these downloads.
    if (!disposed) ref.invalidate(chatStickerCatalogueProvider);
  });
});

/// Downloaded artwork is public and shared by every account on this device.
/// A removal must outlive restart and beat an older transfer finishing late.
class StickerDownloads {
  StickerDownloads(this._reset);

  static const _legacyPreference = 'chat.stickers.downloads.enabled';
  static const _preference = 'chat.stickers.downloads.packs';
  static final _ids = _objects.keys.map((key) => key.$1).toSet();
  final void Function() _reset;
  Iterable<String> _keys(String? id) => _objects.entries
      .where((entry) => id == null || entry.key.$1 == id)
      .map((entry) => entry.value.split('/').last);
  int _version = 0;
  Future<void> _tail = Future.value();

  Future<T> _serial<T>(Future<T> Function() operation) {
    final next = _tail.then((_) => operation());
    _tail = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  // A single persisted choice keeps "remove all" atomic and honours devices
  // that paused downloads before individual pack controls were introduced.
  Set<String>? _selected(SharedPreferences prefs) {
    final saved = prefs.get(_preference);
    if (saved == null) {
      final legacy = prefs.get(_legacyPreference);
      if (legacy != null && legacy is! bool) return null;
      return legacy == false ? <String>{} : {..._ids};
    }
    if (saved is! List || saved.any((item) => item is! String)) return null;
    return _ids.where(saved.contains).toSet();
  }

  Future<Set<String>?> _selection() async {
    try {
      return _selected(await SharedPreferences.getInstance());
    } on Exception {
      return null;
    }
  }

  Future<bool?> enabled() async => (await _selection())?.isNotEmpty;

  Future<StickerPackStorage> inspectPacks() => _serial(() async {
    final selected = await _selection();
    return {
      for (final id in _ids)
        id: (
          enabled: selected?.contains(id),
          bytes: await disk.storedBytes(_keys(id)),
        ),
    };
  });

  Future<StickerStorageInfo> inspect() async => _total(await inspectPacks());

  void checkForUpdates() {
    _version++;
    _reset();
  }

  Future<bool> configure(bool allow, {String? packId}) => _serial(() async {
    if (packId != null && !_ids.contains(packId)) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final selected = packId == null ? <String>{} : _selected(prefs);
      if (selected == null) return false;
      if (allow) {
        selected.addAll(packId == null ? _ids : [packId]);
      } else if (packId != null) {
        selected.remove(packId);
      }
      if (!await prefs.setStringList(_preference, selected.toList())) {
        await prefs.reload();
        return false;
      }
      checkForUpdates();
      return allow || await disk.remove(_keys(packId));
    } on Exception {
      return false;
    }
  });

  Future<bool> install(
    ChatStickerCatalogue session,
    BundledChatStickerPack pack,
    http.Client client,
  ) async {
    final version = _version;
    final selected = await _selection();
    if (selected?.contains(pack.id) != true || version != _version) {
      return false;
    }
    return installStickerObject(
      session,
      pack,
      client,
      persist: (key, bytes) => _serial(() async {
        if (version != _version || !session.packs.contains(pack)) return false;
        return disk.save(key, bytes);
      }),
    );
  }
}

final stickerFilesProvider = Provider((ref) => StickerFiles());

class StickerFiles extends CachingAssetBundle {
  ChatStickerCatalogue? session;
  @override
  Future<ByteData> load(String key) async {
    final current = session;
    if (current != null) {
      for (final pack in current.packs) {
        for (final file in pack.stickers) {
          if (file.legacyPath != key) continue;
          final data = current.read(pack.id, file.id);
          if (data != null) return ByteData.sublistView(data);
        }
      }
    }
    return rootBundle.load(key);
  }
}

final installChatStickersProvider = FutureProvider<bool>((ref) async {
  if (AppConfig.demoMode) return false;
  final downloads = ref.watch(stickerDownloadsProvider);
  final session = ref.watch(chatStickerCatalogueProvider);
  final files = ref.watch(stickerFilesProvider);
  final client = http.Client();
  var stopped = false;
  ref.onDispose(() {
    stopped = true;
    client.close();
    if (identical(files.session, session)) files.session = null;
  });
  final selected = await downloads._selection();
  if (selected == null || selected.isEmpty || stopped) return false;
  if (!await session.refresh() || stopped) return false;
  var complete = true;
  files.session = session;
  for (final pack in session.packs) {
    if (stopped) return false;
    if (!selected.contains(pack.id)) continue;
    if (!await downloads.install(session, pack, client)) complete = false;
  }
  return complete && !stopped;
});

final stickerPackStorageProvider =
    FutureProvider.autoDispose<StickerPackStorage>((ref) {
      ref.watch(installChatStickersProvider);
      return ref.watch(stickerDownloadsProvider).inspectPacks();
    });

final stickerStorageInfoProvider =
    FutureProvider.autoDispose<StickerStorageInfo>((ref) async {
      return _total(await ref.watch(stickerPackStorageProvider.future));
    });

Future<bool> installStickerObject(
  ChatStickerCatalogue session,
  BundledChatStickerPack pack,
  http.Client client, {
  bool useDisk = true,
  Future<bool> Function(String key, Uint8List bytes)? persist,
}) async {
  final object = _objects[(pack.id, pack.version)];
  if (object == null || !session.packs.contains(pack)) return false;
  final key = object.split('/').last;
  Future<bool> verify(Uint8List data) async {
    if (data.length != pack.bytes || !session.packs.contains(pack)) {
      return false;
    }
    var offset = 0;
    final staged = await session.stage(pack.id, (s) {
      final start = offset;
      offset += s.bytes;
      return Stream.value(Uint8List.sublistView(data, start, offset));
    });
    if (!staged || !session.packs.contains(pack)) return false;
    if (offset == data.length) return true;
    // A simultaneous install may have verified its own buffer for both
    // callers. Only persist ours if every byte matches the verified copy.
    var index = 0;
    for (final sticker in pack.stickers) {
      final verified = session.read(pack.id, sticker.id);
      if (verified == null || verified.length != sticker.bytes) return false;
      for (final byte in verified) {
        if (data[index++] != byte) return false;
      }
    }
    return index == data.length;
  }

  try {
    if (useDisk) {
      final cached = await disk.read(key, pack.bytes);
      if (cached != null && await verify(cached)) return true;
    }
    if (!session.packs.contains(pack)) return false;
    final request = http.Request(
      'GET',
      Uri.https('res.cloudinary.com', '/dxlobviro/raw/upload/$object'),
    )..followRedirects = false;
    final response = await client
        .send(request)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200 ||
        (response.contentLength != null &&
            response.contentLength != pack.bytes)) {
      await response.stream.listen(null, onError: (Object _) {}).cancel();
      return false;
    }
    final data = Uint8List(pack.bytes);
    var offset = 0;
    await for (final chunk in response.stream.timeout(
      const Duration(seconds: 15),
    )) {
      if (chunk.length > data.length - offset ||
          !session.packs.contains(pack)) {
        return false;
      }
      data.setRange(offset, offset + chunk.length, chunk);
      offset += chunk.length;
    }
    if (offset != data.length || !await verify(data)) return false;
    if (!useDisk) return true;
    return await (persist ?? disk.save)(key, data);
  } on Exception {
    return false;
  }
}
