import 'dart:async';
import 'package:azaman/config.dart';
import 'package:azaman/services/chat_sticker_catalogue.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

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

final installChatStickersProvider = FutureProvider<void>((ref) async {
  if (AppConfig.demoMode) return;
  final session = ref.watch(chatStickerCatalogueProvider);
  final files = ref.watch(stickerFilesProvider);
  final client = http.Client();
  var stopped = false;
  ref.onDispose(() {
    stopped = true;
    client.close();
    if (identical(files.session, session)) files.session = null;
  });
  if (!await session.refresh() || stopped) return;
  files.session = session;
  for (final pack in session.packs) {
    if (stopped) return;
    await installStickerObject(session, pack, client);
  }
});

Future<bool> installStickerObject(
  ChatStickerCatalogue session,
  BundledChatStickerPack pack,
  http.Client client, {
  bool useDisk = true,
}) async {
  final object = _objects[(pack.id, pack.version)];
  if (object == null || !session.packs.contains(pack)) return false;
  final key = object.split('/').last;
  Future<bool> verify(Uint8List data) async {
    if (data.length != pack.bytes || !session.packs.contains(pack)) {
      return false;
    }
    var offset = 0;
    return session.stage(pack.id, (s) {
      final start = offset;
      offset += s.bytes;
      return Stream.value(Uint8List.sublistView(data, start, offset));
    });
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
    if (useDisk) await disk.save(key, data);
    return true;
  } on Exception {
    return false;
  }
}
