import 'dart:io';
import 'package:azaman/services/sticker_disk_io.dart' as disk;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  const key = 'pack-v1.tgs';
  late Directory folder;
  File file(String name) => File('${folder.path}/$name');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('sticker-cache-');
    messenger.setMockMethodCallHandler(channel, (_) async => folder.path);
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    await folder.delete(recursive: true);
  });

  test('a failed stage cannot truncate the last usable release', () async {
    await file(key).writeAsBytes([1, 2, 3]);
    await Directory(file('$key.part').path).create();
    expect(await disk.save(key, Uint8List.fromList([4, 5])), isFalse);
    expect(await disk.read(key, 3), [1, 2, 3]);
  });

  test(
    'an interrupted stage is never read and can be replaced on retry',
    () async {
      await file(key).writeAsBytes([1, 2, 3]);
      await file('$key.part').writeAsBytes([9, 9, 9]);
      expect(await disk.read(key, 3), [1, 2, 3]);
      expect(await disk.save(key, Uint8List.fromList([4, 5])), isTrue);
      expect(await disk.read(key, 2), [4, 5]);
      expect(await file('$key.part').exists(), isFalse);
    },
  );

  test(
    'removing the cache includes interrupted bytes but leaves neighbours alone',
    () async {
      await file('$key.part').writeAsBytes([8, 9]);
      await file('other.part').writeAsBytes([7]);
      expect(await disk.storedBytes([key]), 2);
      expect(await disk.remove([key]), isTrue);
      expect(await disk.storedBytes([key]), 0);
      expect(await file('other.part').readAsBytes(), [7]);
    },
  );
}
