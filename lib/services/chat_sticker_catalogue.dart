import 'dart:async';
import 'dart:convert';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';

/// Only releases reviewed alongside the bundled artwork can be loaded.
/// A digest supplied by the catalogue alone cannot authorise a new release.
const _releases = {
  ('boys-club', 1): (
    prefix: 'BoysClub',
    digest: 'bffaf3dca62cf8bbaa5fa2729056dff90f1e2cd16421aaac7f002d9da94c95e3',
  ),
  ('resistance-dog', 1): (
    prefix: 'ResistanceDog',
    digest: '00a3d8b1d2529aa896a7f30e2f75c478f34d2f62386ff322b5f64e2ee1473836',
  ),
};

Never _invalid() => throw const FormatException('Invalid sticker catalogue.');

String _label(Object? value) {
  if (value is! String || value.length > 100 || value.trim().isEmpty) {
    _invalid();
  }
  return value;
}

typedef BundledChatSticker = ({
  String id,
  String name,
  String legacyPath,
  String sha256,
  int bytes,
});

final class BundledChatStickerPack {
  BundledChatStickerPack._(
    this.id,
    this.version,
    this.name,
    this.bytes,
    this.stickers,
  );

  final String id;
  final int version;
  final String name;
  final int bytes;
  final List<BundledChatSticker> stickers;

  static BundledChatStickerPack _read(Object? pack) {
    if (pack is! Map<String, dynamic> || pack['source'] != 'bundled') {
      _invalid();
    }
    final id = _label(pack['id']);
    final name = _label(pack['name']);
    final version = pack['version'];
    if (version is! int) _invalid();
    final release = _releases[(id, version)];
    if (release == null || pack['manifestSha256'] != release.digest) {
      _invalid();
    }
    final list = pack['stickers'];
    if (list is! List || list.isEmpty || list.length > 100) _invalid();
    final stickers = <BundledChatSticker>[];
    final ids = <String>{};
    var total = 0;
    for (final entry in list) {
      if (entry is! Map<String, dynamic>) _invalid();
      final key = _label(entry['id']);
      if (!ids.add(key) || !key.startsWith('$id-')) _invalid();
      final suffix = key.substring(id.length + 1);
      if (!RegExp(r'^[0-9]{2}$').hasMatch(suffix)) _invalid();
      final path = 'assets/stickers/packs/${release.prefix}-$suffix.tgs';
      final hash = entry['sha256'];
      final size = entry['bytes'];
      if (entry['legacyPath'] != path ||
          hash is! String ||
          !RegExp(r'^[0-9a-f]{64}$').hasMatch(hash) ||
          size is! int ||
          size <= 0 ||
          size > 64 * 1024) {
        _invalid();
      }
      total += size;
      stickers.add((
        id: key,
        name: _label(entry['name']),
        legacyPath: path,
        sha256: hash,
        bytes: size,
      ));
    }
    if (pack['bytes'] is! int ||
        total != pack['bytes'] ||
        total > 4 * 1024 * 1024) {
      _invalid();
    }
    // Keep this tuple order identical to the catalogue publisher's format.
    final canonical = jsonEncode([
      id,
      version,
      name,
      'bundled',
      [
        for (final s in stickers)
          [s.id, s.name, s.legacyPath, s.sha256, s.bytes],
      ],
    ]);
    if (sha256.convert(utf8.encode(canonical)).toString() != release.digest) {
      _invalid();
    }
    return BundledChatStickerPack._(
      id,
      version,
      name,
      total,
      List.unmodifiable(stickers),
    );
  }

  /// Verify one file at a time without decoding animations or caching bytes.
  Future<void> verifyAssets({AssetBundle? bundle}) async {
    for (final sticker in stickers) {
      final data = await (bundle ?? rootBundle).load(sticker.legacyPath);
      if (data.lengthInBytes != sticker.bytes ||
          sha256.convert(Uint8List.sublistView(data)).toString() !=
              sticker.sha256) {
        throw const FormatException(
          'Sticker artwork does not match this release.',
        );
      }
    }
  }
}

/// A rejected catalogue must leave the existing offline picker untouched.
List<BundledChatStickerPack> readBundledStickerCatalogue(String source) {
  if (source.length > 128 * 1024) _invalid();
  final data = jsonDecode(source);
  if (data is! Map<String, dynamic> ||
      data['schemaVersion'] is! int ||
      data['schemaVersion'] != 1) {
    _invalid();
  }
  final packs = data['packs'];
  if (packs is! List || packs.isEmpty || packs.length > _releases.length) {
    _invalid();
  }
  final ids = <String>{};
  final result = <BundledChatStickerPack>[];
  for (final candidate in packs) {
    final pack = BundledChatStickerPack._read(candidate);
    if (!ids.add(pack.id)) _invalid();
    result.add(pack);
  }
  return List.unmodifiable(result);
}

/// Session-local staging. The picker can continue to use the bundled artwork
/// until every byte of a replacement has passed verification. Only the pinned
/// catalogue can provide a pack. The transport cannot supply filenames.
class ChatStickerPackCache {
  final _ready = <String, Map<String, Uint8List>>{};
  final _pending = <String, _PackRead>{};
  bool _closed = false;

  Uint8List? read(String packId, String stickerId) =>
      _ready[packId]?[stickerId]?.asUnmodifiableView();

  Future<bool> install(
    BundledChatStickerPack pack,
    Stream<List<int>> Function(BundledChatSticker) fetch,
  ) {
    if (_closed) return Future.value(false);
    final current = _pending[pack.id];
    if (current != null) return current.result;
    final operation = _PackRead();
    _pending[pack.id] = operation;
    return operation.result = Future.microtask(() async {
      final files = <String, Uint8List>{};
      try {
        for (final sticker in pack.stickers) {
          if (operation.cancelled) return false;
          final bytes = Uint8List(sticker.bytes);
          var offset = 0;
          final stream = fetch(sticker).timeout(const Duration(seconds: 20));
          final chunks = operation.chunks = StreamIterator(stream);
          try {
            while (!operation.cancelled && await chunks.moveNext()) {
              final chunk = chunks.current;
              if (chunk.isEmpty || chunk.length > bytes.length - offset) {
                _invalid();
              }
              bytes.setRange(offset, offset + chunk.length, chunk);
              offset += chunk.length;
            }
          } finally {
            await chunks.cancel();
            operation.chunks = null;
          }
          if (operation.cancelled) return false;
          if (offset != sticker.bytes ||
              sha256.convert(bytes).toString() != sticker.sha256) {
            _invalid();
          }
          files[sticker.id] = bytes;
        }
        if (operation.cancelled) return false;
        _ready[pack.id] = files;
        return true;
      } on Exception {
        // Interrupted or invalid replacements leave the previous pack intact.
        return false;
      } finally {
        if (identical(_pending[pack.id], operation)) _pending.remove(pack.id);
      }
    });
  }

  void remove(String packId) {
    _ready.remove(packId);
    _pending.remove(packId)?.cancel();
  }

  void clear() {
    _ready.clear();
    for (final id in _pending.keys.toList()) {
      remove(id);
    }
  }

  void close() {
    _closed = true;
    clear();
  }
}

class _PackRead {
  late final Future<bool> result;
  StreamIterator<List<int>>? chunks;
  bool cancelled = false;

  void cancel() {
    cancelled = true;
    unawaited(chunks?.cancel().catchError((Object _) {}));
  }
}

/// Reads are explicit. Opening the offline picker never waits for a server.
final chatStickerCatalogueProvider = Provider<ChatStickerCatalogue>((ref) {
  final id = ref.watch(authProvider.select((state) => state.user?.id));
  final session = ChatStickerCatalogue(
    ref.watch(apiClientProvider),
    userId: id,
  );
  ref.onDispose(session.close);
  return session;
});

class ChatStickerCatalogue {
  ChatStickerCatalogue(this._client, {required String? userId})
    : _closed = userId == null || userId.isEmpty;

  final ApiClient _client;
  final _cache = ChatStickerPackCache();
  bool _closed;
  int _revision = 0;
  List<BundledChatStickerPack> _packs = const [];
  List<BundledChatStickerPack> get packs => _packs;

  Future<bool> refresh() async {
    if (_closed) return false;
    final revision = ++_revision;
    try {
      final response = await _client.get('/chat/stickers');
      if (revision != _revision) return false;
      if (response.statusCode != 200) {
        _refused(response.statusCode);
        return false;
      }
      if (response.bodyBytes.length > 128 * 1024) return false;
      final next = readBundledStickerCatalogue(utf8.decode(response.bodyBytes));
      for (final old in _packs) {
        if (!next.any((p) => p.id == old.id && p.version == old.version)) {
          _cache.remove(old.id);
        }
      }
      _packs = next;
      return true;
    } on ApiException catch (error) {
      if (revision == _revision && error is! SessionUnconfirmedException) {
        _refused(error.statusCode);
      }
      return false;
    } on Exception {
      return false;
    }
  }

  void _refused(int status) {
    if (const {401, 403, 404, 410}.contains(status)) {
      _packs = const [];
      _cache.clear();
    }
  }

  Future<bool> stage(
    String id,
    Stream<List<int>> Function(BundledChatSticker) fetch,
  ) {
    final pack = _packs.where((p) => p.id == id).firstOrNull;
    if (_closed || pack == null) return Future.value(false);
    return _cache.install(pack, fetch);
  }

  Uint8List? read(String pack, String sticker) => _cache.read(pack, sticker);

  void close() {
    _closed = true;
    _revision++;
    _packs = const [];
    _cache.close();
  }
}
