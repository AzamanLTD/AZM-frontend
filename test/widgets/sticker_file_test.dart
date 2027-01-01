// A sheet of stickers must not freeze the page that opens it: the files are
// read off the page's thread, a few at a time, in the order asked.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/widgets/sticker_sheet.dart';

class _SlowFiles extends CachingAssetBundle {
  final asked = <String>[];
  final _doors = <String, Completer<void>>{};
  int open = 0, most = 0;

  void letIn(String key) => _doors[key]!.complete();

  @override
  Future<ByteData> load(String key) async {
    asked.add(key);
    open++;
    if (open > most) most = open;
    await (_doors[key] = Completer<void>()).future;
    open--;
    if (key.contains('missing')) throw FlutterError('no such sticker');
    // Any real sticker will do: only the order is looked at here.
    final bytes = await File(
      'assets/stickers/packs/BoysClub-01.tgs',
    ).readAsBytes();
    return ByteData.sublistView(bytes);
  }
}

void main() {
  test('a sticker is unpacked away from the page', () {
    expect(StickerFile('a.tgs').backgroundLoading, isTrue);
    expect(StickerFile('a.tgs').decoder, isNotNull);
    expect(StickerFile('a.json').decoder, isNull);
  });

  test(
    'repeat requests share a queue slot and a fresh bundle stays bounded',
    () async {
      final first = _SlowFiles();
      const path = 'shared.tgs';
      final original = StickerFile(path, bundle: first).load();
      final duplicate = StickerFile(path, bundle: first).load();
      expect(duplicate, same(original));
      await pumpEventQueue();
      expect(first.asked, [path]);
      first.letIn(path);
      await Future.wait([original, duplicate]);

      final second = _SlowFiles();
      final names = ['cold1.tgs', 'cold2.tgs', 'cold3.tgs', path];
      final reads = [
        for (final name in names) StickerFile(name, bundle: second).load(),
      ];
      await pumpEventQueue();
      expect(second.asked, names.take(3));
      second.letIn(names.first);
      await reads.first;
      await pumpEventQueue();
      expect(second.asked, names);
      for (final name in names.skip(1)) {
        second.letIn(name);
      }
      await Future.wait(reads);
      expect(second.most, 3);
    },
  );

  test('three are read at a time, in order; a broken one gives its place up; '
      'one read before is not read again', () async {
    final files = _SlowFiles();
    final names = ['s1.tgs', 'missing.tgs', 's3.tgs', 's4.tgs', 's5.tgs'];
    final reads = [for (final n in names) StickerFile(n, bundle: files).load()];
    final broken = expectLater(reads[1], throwsA(isA<FlutterError>()));
    await pumpEventQueue();
    expect(files.asked, names.take(3));

    files.letIn('missing.tgs');
    await broken;
    await pumpEventQueue();
    expect(files.asked, names.take(4));

    files.letIn('s1.tgs');
    await reads[0];
    await pumpEventQueue();
    expect(files.asked, names);

    for (final n in ['s3.tgs', 's4.tgs', 's5.tgs']) {
      files.letIn(n);
    }
    await Future.wait([reads[2], reads[3], reads[4]]);
    expect(files.most, 3);

    await StickerFile('s1.tgs', bundle: files).load();
    expect(files.asked, names);
  });
}
