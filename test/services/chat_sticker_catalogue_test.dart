import 'dart:async';
import 'dart:convert';

import 'package:azaman/services/chat_sticker_catalogue.dart';
import 'package:azaman/services/api_client.dart';
import 'package:http/http.dart' as http;
import 'package:azaman/widgets/sticker_sheet.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _CatalogueApi extends ApiClient {
  final requests = <Completer<http.Response>>[];
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) {
    expect(endpoint, '/chat/stickers');
    expect(requireAuth, isTrue);
    final request = Completer<http.Response>();
    requests.add(request);
    return request.future;
  }
}

class _DamagedBundle extends CachingAssetBundle {
  _DamagedBundle(this.truncate);
  final bool truncate;

  @override
  Future<ByteData> load(String key) async {
    final data = await rootBundle.load(key);
    final bytes = Uint8List.fromList(Uint8List.sublistView(data));
    bytes[0] ^= 1;
    return ByteData.sublistView(bytes, 0, bytes.length - (truncate ? 1 : 0));
  }
}

// Rebuild the publisher's metadata from the real picker and packaged files.
// The test has no dependency on a second repository or a running service.
Future<String> _fixture() async {
  final packs = <Map<String, dynamic>>[];
  for (final tab in stickerTabs.entries) {
    final id = tab.key.toLowerCase().replaceAll(' ', '-');
    final files = <Map<String, dynamic>>[];
    var total = 0;
    for (final item in tab.value.entries) {
      final data = await rootBundle.load(item.key);
      final suffix = item.key.split('-').last.split('.').first;
      total += data.lengthInBytes;
      files.add({
        'id': '$id-$suffix',
        'name': item.value,
        'legacyPath': item.key,
        'bytes': data.lengthInBytes,
        'sha256': sha256.convert(Uint8List.sublistView(data)).toString(),
      });
    }
    final pack = <String, dynamic>{
      'id': id,
      'version': 1,
      'name': tab.key,
      'source': 'bundled',
      'bytes': total,
      'stickers': files,
    };
    pack['manifestSha256'] = _digest(pack);
    packs.add(pack);
  }
  return jsonEncode({'schemaVersion': 1, 'packs': packs});
}

String _digest(Map<String, dynamic> pack) {
  final canonical = jsonEncode([
    pack['id'],
    pack['version'],
    pack['name'],
    pack['source'],
    [
      for (final s in pack['stickers'])
        [s['id'], s['name'], s['legacyPath'], s['sha256'], s['bytes']],
    ],
  ]);
  return sha256.convert(utf8.encode(canonical)).toString();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late String fixture;
  setUpAll(() async {
    fixture = await _fixture();
  });

  test('both reviewed releases verify against their bundled files', () async {
    final packs = readBundledStickerCatalogue(fixture);
    expect(packs.map((p) => p.id), ['boys-club', 'resistance-dog']);
    expect(packs.map((p) => p.bytes), [635118, 342104]);
    expect(packs.expand((p) => p.stickers), hasLength(47));
    for (final pack in packs) {
      await pack.verifyAssets();
      expect(pack.stickers.clear, throwsUnsupportedError);
    }
    expect(packs.clear, throwsUnsupportedError);
  });

  test(
    'version, paths, sizes, order and identities are bound to each pack',
    () {
      for (final edit in <void Function(dynamic, dynamic, dynamic)>[
        (c, p, s) => c['schemaVersion'] = 2,
        (c, p, s) => c['packs'][1] = p,
        (c, p, s) => p['version'] = 1.0,
        (c, p, s) => p['version'] = 2,
        (c, p, s) => p['bytes']++,
        (c, p, s) => p['source'] = 'remote',
        (c, p, s) => p['stickers'][1] = s,
        (c, p, s) => p['stickers'] = p['stickers'].reversed.toList(),
        (c, p, s) => s['bytes'] = 65537,
        (c, p, s) => s['sha256'] = '0' * 64,
        (c, p, s) => s['legacyPath'] = 'assets/stickers/packs/../other.tgs',
        (c, p, s) => s['id'] = 'resistance-dog-01',
        (c, p, s) => s['name'] = 'unexpected',
        (c, p, s) {
          s['name'] = 'rehashed';
          p['manifestSha256'] = _digest(p);
        },
      ]) {
        final data = jsonDecode(fixture);
        final pack = data['packs'][0];
        edit(data, pack, pack['stickers'][0]);
        expect(
          () => readBundledStickerCatalogue(jsonEncode(data)),
          throwsFormatException,
        );
      }
      for (final source in ['null', '{}', '[', ' ' * 131073]) {
        expect(
          () => readBundledStickerCatalogue(source),
          throwsFormatException,
        );
      }
    },
  );

  test('truncation and same-size damage both fail before decoding', () async {
    final pack = readBundledStickerCatalogue(fixture).first;
    for (final truncate in [true, false]) {
      await expectLater(
        pack.verifyAssets(bundle: _DamagedBundle(truncate)),
        throwsFormatException,
      );
    }
  });

  Stream<List<int>> artwork(BundledChatSticker sticker) async* {
    final data = await rootBundle.load(sticker.legacyPath);
    final bytes = Uint8List.sublistView(data);
    yield bytes.sublist(0, 32);
    yield bytes.sublist(32);
  }

  test(
    'only a complete pack becomes readable and an interrupted update keeps it intact',
    () async {
      final cache = ChatStickerPackCache();
      final pack = readBundledStickerCatalogue(fixture).first;
      final first = pack.stickers.first;
      final task = cache.install(pack, artwork);
      expect(cache.install(pack, artwork), same(task));
      expect(cache.read(pack.id, first.id), isNull);
      expect(await task, isTrue);
      final bytes = cache.read(pack.id, first.id)!;
      expect(bytes.length, first.bytes);
      expect(() => bytes[0] = 1, throwsUnsupportedError);
      for (final failure in <Stream<List<int>> Function()>[
        () => Stream.value([1]),
        () => Stream.value(Uint8List(pack.stickers.last.bytes + 1)),
        () => Stream.value(Uint8List(pack.stickers.last.bytes)),
        () => Stream.error(TimeoutException('interrupted')),
      ]) {
        expect(
          await cache.install(
            pack,
            (s) => s.id == pack.stickers.last.id ? failure() : artwork(s),
          ),
          isFalse,
        );
        expect(cache.read(pack.id, first.id), orderedEquals(bytes));
      }
      cache.clear();
      expect(cache.read(pack.id, first.id), isNull);
    },
  );

  test(
    'revocation interrupts a blocked stream and sign-out prevents reinstallation',
    () async {
      final cache = ChatStickerPackCache();
      final pack = readBundledStickerCatalogue(fixture).last;
      final started = Completer<void>();
      final stream = StreamController<List<int>>(onListen: started.complete);
      final pending = cache.install(pack, (_) => stream.stream);
      await started.future;
      cache.remove(pack.id);
      expect(await pending, isFalse);
      expect(stream.hasListener, isFalse);
      await stream.close();
      expect(await cache.install(pack, artwork), isTrue);
      cache.close();
      expect(cache.read(pack.id, pack.stickers.last.id), isNull);
      expect(await cache.install(pack, artwork), isFalse);
    },
  );

  test('only a current authorised catalogue can stage files', () async {
    final api = _CatalogueApi();
    expect(await ChatStickerCatalogue(api, userId: null).refresh(), isFalse);
    expect(api.requests, isEmpty);
    final session = ChatStickerCatalogue(api, userId: 'one');
    final first = session.refresh();
    api.requests.last.complete(http.Response.bytes(utf8.encode(fixture), 200));
    expect(await first, isTrue);
    final pack = session.packs.first;
    expect(await session.stage(pack.id, artwork), isTrue);
    final late = session.refresh();
    final offline = session.refresh();
    api.requests.last.complete(http.Response('', 503));
    expect(await offline, isFalse);
    expect(session.read(pack.id, pack.stickers.first.id), isNotNull);
    final denied = session.refresh();
    api.requests.last.completeError(
      ApiException(message: 'Denied', statusCode: 403),
    );
    expect(await denied, isFalse);
    api.requests[1].complete(http.Response.bytes(utf8.encode(fixture), 200));
    expect(await late, isFalse);
    expect(session.packs, isEmpty);
    expect(session.read(pack.id, pack.stickers.first.id), isNull);
    expect(await session.stage(pack.id, artwork), isFalse);
    final old = session.refresh();
    session.close();
    api.requests.last.complete(http.Response.bytes(utf8.encode(fixture), 200));
    expect(await old, isFalse);
    expect(session.packs, isEmpty);
  });
}
