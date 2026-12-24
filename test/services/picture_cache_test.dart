import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/screens/security_settings.dart' show dataCopyCounts;
import 'package:azaman/services/picture_cache.dart';

void main() {
  test(
    'counts the bytes in a folder, and none in one that is missing',
    () async {
      final root = await Directory.systemTemp.createTemp('picture_cache_test');
      addTearDown(() => root.delete(recursive: true));
      expect(await folderBytes(Directory('${root.path}/missing')), 0);
      await File('${root.path}/a').writeAsBytes(List.filled(1000, 1));
      await Directory('${root.path}/in').create();
      await File('${root.path}/in/b').writeAsBytes(List.filled(24, 1));
      expect(await folderBytes(root), 1024);
    },
  );

  test('says what was freed, never a made-up number', () {
    expect(clearedWords(0), 'Cache is already empty.');
    expect(clearedWords(1), 'Freed 1 KB of storage.');
    expect(clearedWords(1536 * 1024), 'Freed 1.5 MB of storage.');
  });

  test('a data copy counts the lists the server sent and only those', () {
    expect(
      dataCopyCounts({
        'transactions': [1, 2],
        'contacts': <Object>[],
        'summary': {'totalTrades': 4},
      }),
      [('Payments', 2), ('Contacts', 0)],
    );
    expect(dataCopyCounts({'status': 'NONE'}), isEmpty);
    expect(dataCopyCounts(null), isEmpty);
  });
}
