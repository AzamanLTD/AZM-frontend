import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:azaman/services/sticker_history.dart';
import 'package:http/testing.dart';
import 'package:azaman/services/sticker_delivery.dart';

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

  test(
    'both cloud packs install intact and damaged replacements never show',
    () async {
      final api = _CatalogueApi();
      final session = ChatStickerCatalogue(api, userId: 'one');
      final ready = session.refresh();
      api.requests.single.complete(
        http.Response.bytes(utf8.encode(fixture), 200),
      );
      expect(await ready, isTrue);
      final files = StickerFiles()..session = session;
      for (final pack in session.packs) {
        final bytes = <int>[];
        for (final file in pack.stickers) {
          bytes.addAll(
            Uint8List.sublistView(await rootBundle.load(file.legacyPath)),
          );
        }
        final digest = sha256.convert(bytes).toString().substring(0, 16);
        Future<bool> install(List<int> data, [int status = 200]) =>
            installStickerObject(
              session,
              pack,
              MockClient((request) async {
                expect(request.url.host, 'res.cloudinary.com');
                expect(request.url.path, endsWith('/${pack.id}-$digest.tgs'));
                expect(request.headers.containsKey('Authorization'), isFalse);
                expect(request.followRedirects, isFalse);
                return http.Response.bytes(data, status);
              }),
              useDisk: false,
            );
        expect(await install(bytes, 503), isFalse);
        expect(await install(bytes.sublist(1)), isFalse);
        expect(await install([...bytes, 0]), isFalse);
        expect(session.read(pack.id, pack.stickers.first.id), isNull);
        expect(await install(bytes), isTrue);
        final corrupt = [...bytes];
        corrupt[corrupt.length - 1] ^= 1;
        expect(await install(corrupt), isFalse);
        // Two callers can download the same pack concurrently. The second
        // buffer must not inherit the first buffer's verification result.
        expect(await Future.wait([install(bytes), install(corrupt)]), [
          true,
          false,
        ]);
        expect(await Future.wait([install(bytes), install(bytes)]), [
          true,
          true,
        ]);
        for (final file in pack.stickers) {
          final loaded = await files.load(file.legacyPath);
          expect(session.read(pack.id, file.id), isNotNull);
          expect(
            sha256.convert(Uint8List.sublistView(loaded)).toString(),
            file.sha256,
          );
        }
      }
      session.close();
      expect(
        (await files.load(stickerTabs.values.first.keys.first)).lengthInBytes,
        greaterThan(0),
      );
    },
  );

  test(
    'a second install reuses verified disk data and repairs corruption',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'azaman-sticker-test-',
      );
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'getApplicationCacheDirectory');
        return folder.path;
      });
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await folder.delete(recursive: true);
      });
      final api = _CatalogueApi();
      var requests = 0;
      Future<void> launch() async {
        final session = ChatStickerCatalogue(api, userId: 'two');
        final loading = session.refresh();
        api.requests.last.complete(
          http.Response.bytes(utf8.encode(fixture), 200),
        );
        expect(await loading, isTrue);
        final pack = session.packs.last;
        final client = MockClient((_) async {
          requests++;
          final data = <int>[];
          for (final f in pack.stickers) {
            data.addAll(
              Uint8List.sublistView(await rootBundle.load(f.legacyPath)),
            );
          }
          return http.Response.bytes(data, 200);
        });
        expect(await installStickerObject(session, pack, client), isTrue);
        expect(session.read(pack.id, pack.stickers.last.id), isNotNull);
        session.close();
        client.close();
      }

      await launch();
      await launch();
      expect(requests, 1);
      final file = folder.listSync().single as File;
      final damaged = await file.readAsBytes();
      damaged[0] ^= 1;
      await file.writeAsBytes(damaged);
      await launch();
      expect(requests, 2);
    },
  );

  test(
    'per-pack removal leaves its neighbour intact and rejects late downloads',
    () async {
      SharedPreferences.setMockInitialValues({});
      final folder = await Directory.systemTemp.createTemp('azaman-packs-');
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var storageUnavailable = false;
      messenger.setMockMethodCallHandler(channel, (_) async {
        if (storageUnavailable) throw PlatformException(code: 'unavailable');
        return folder.path;
      });
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await folder.delete(recursive: true);
      });
      final api = _CatalogueApi();
      final session = ChatStickerCatalogue(api, userId: 'one');
      addTearDown(session.close);
      final ready = session.refresh();
      api.requests.single.complete(
        http.Response.bytes(utf8.encode(fixture), 200),
      );
      expect(await ready, isTrue);
      final first = session.packs.first;
      final last = session.packs.last;
      final downloads = StickerDownloads(() {});
      final started = Completer<void>();
      final release = Completer<void>();
      final requests = <String>[];
      final client = MockClient((request) async {
        final pack = request.url.path.contains(first.id) ? first : last;
        requests.add(pack.id);
        if (requests.length == 3) {
          started.complete();
          await release.future;
        }
        final bytes = <int>[];
        for (final file in pack.stickers) {
          bytes.addAll(
            Uint8List.sublistView(await rootBundle.load(file.legacyPath)),
          );
        }
        return http.Response.bytes(bytes, 200);
      });
      addTearDown(client.close);
      expect(await downloads.install(session, first, client), isTrue);
      expect(await downloads.install(session, last, client), isTrue);
      expect(await downloads.configure(false, packId: '../unknown'), isFalse);
      expect(await downloads.inspectPacks(), {
        first.id: (enabled: true, bytes: first.bytes),
        last.id: (enabled: true, bytes: last.bytes),
      });
      storageUnavailable = true;
      expect(await downloads.configure(false, packId: first.id), isFalse);
      expect((await downloads.inspectPacks())[first.id], (
        enabled: false,
        bytes: null,
      ));
      storageUnavailable = false;
      expect((await downloads.inspectPacks())[first.id], (
        enabled: false,
        bytes: first.bytes,
      ));
      expect(await downloads.configure(false, packId: first.id), isTrue);
      final restarted = StickerDownloads(() {});
      restarted.checkForUpdates();
      expect(await restarted.inspectPacks(), {
        first.id: (enabled: false, bytes: 0),
        last.id: (enabled: true, bytes: last.bytes),
      });
      expect(await restarted.inspect(), (enabled: true, bytes: last.bytes));
      expect(await restarted.install(session, first, client), isFalse);
      expect(await restarted.install(session, last, client), isTrue);
      expect(requests, [first.id, last.id]);
      expect(await restarted.configure(true, packId: first.id), isTrue);
      final late = restarted.install(session, first, client);
      await started.future;
      expect(await restarted.configure(false, packId: first.id), isTrue);
      release.complete();
      expect(await late, isFalse);
      expect(await restarted.inspect(), (enabled: true, bytes: last.bytes));
      for (final pack in [first, last]) {
        final file = pack.stickers.first;
        expect(
          (await StickerFiles().load(file.legacyPath)).lengthInBytes,
          file.bytes,
        );
      }
      expect(await restarted.configure(false), isTrue);
      expect(await restarted.inspect(), (enabled: false, bytes: 0));
      expect(await restarted.configure(true, packId: last.id), isTrue);
      expect(await restarted.install(session, first, client), isFalse);
      expect(await restarted.install(session, last, client), isTrue);
      expect(requests, [first.id, last.id, first.id, last.id]);
    },
  );

  test('an older pause survives upgrade until a pack is resumed', () async {
    SharedPreferences.setMockInitialValues({
      'chat.stickers.downloads.enabled': false,
    });
    final downloads = StickerDownloads(() {});
    expect(await downloads.enabled(), isFalse);
    expect(await downloads.configure(true, packId: 'boys-club'), isTrue);
    final restarted = StickerDownloads(() {});
    expect(await restarted.enabled(), isTrue);
    final choices = await restarted.inspectPacks();
    expect(choices['boys-club']?.enabled, isTrue);
    expect(choices['resistance-dog']?.enabled, isFalse);
    expect(await restarted.configure(true), isTrue);
    expect(
      (await restarted.inspectPacks()).values.every(
        (entry) => entry.enabled == true,
      ),
      isTrue,
    );
  });

  test(
    'removing downloads survives restart and a late transfer without touching history',
    () async {
      SharedPreferences.setMockInitialValues({});
      final folder = await Directory.systemTemp.createTemp('azaman-downloads-');
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => folder.path);
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await folder.delete(recursive: true);
      });
      final unrelated = File('${folder.path}/unrelated.tgs');
      await unrelated.writeAsString('keep');
      final api = _CatalogueApi();
      final session = ChatStickerCatalogue(api, userId: 'one');
      addTearDown(session.close);
      final ready = session.refresh();
      api.requests.single.complete(
        http.Response.bytes(utf8.encode(fixture), 200),
      );
      expect(await ready, isTrue);
      final first = session.packs.first;
      final last = session.packs.last;
      final path = first.stickers.first.legacyPath;
      final history = StickerHistory('one', chatStickers.keys.toSet());
      await history.remember(path);
      await history.toggle(path);
      var resets = 0;
      final downloads = StickerDownloads(() => resets++);
      final started = Completer<void>();
      final release = Completer<void>();
      var requests = 0;
      final client = MockClient((request) async {
        requests++;
        final pack = request.url.path.contains(first.id) ? first : last;
        if (requests == 2) {
          started.complete();
          await release.future;
        }
        final bytes = <int>[];
        for (final file in pack.stickers) {
          bytes.addAll(
            Uint8List.sublistView(await rootBundle.load(file.legacyPath)),
          );
        }
        return http.Response.bytes(bytes, 200);
      });
      addTearDown(client.close);
      expect(await downloads.install(session, first, client), isTrue);
      expect((await downloads.inspect()).bytes, first.bytes);
      final late = downloads.install(session, last, client);
      await started.future;
      expect(await downloads.configure(false), isTrue);
      expect(resets, 1);
      final restarted = StickerDownloads(() {});
      expect(await restarted.inspect(), (enabled: false, bytes: 0));
      expect(await restarted.install(session, first, client), isFalse);
      expect(requests, 2);
      release.complete();
      expect(await late, isFalse);
      expect((await restarted.inspect()).bytes, 0);
      expect(await unrelated.readAsString(), 'keep');
      final after = StickerHistory('one', chatStickers.keys.toSet());
      await after.load();
      expect(after.favourites, [path]);
      expect(after.recent, [path]);
      expect(
        (await StickerFiles().load(path)).lengthInBytes,
        first.stickers.first.bytes,
      );
      expect(await restarted.configure(true), isTrue);
      expect(await restarted.install(session, first, client), isTrue);
      expect(requests, 3);
      expect(await restarted.inspect(), (enabled: true, bytes: first.bytes));
    },
  );
}
