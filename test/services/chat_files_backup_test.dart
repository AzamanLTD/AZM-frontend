import 'dart:async';
import 'dart:io';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/services/chat_files.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const phone = MethodChannel('azaman/phone');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory sandbox;
  late Directory outbox;
  late File source;
  late ChatFiles files;
  late List<MethodCall> calls;
  late Future<Object?> Function() protect;

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    sandbox = await Directory.systemTemp.createTemp('chat-backup-');
    outbox = Directory('${sandbox.path}/chat_outbox');
    source = await File('${sandbox.path}/original.JPG').writeAsBytes([1, 2, 3]);
    files = ChatFiles(folder: () async => outbox);
    calls = [];
    protect = () async {
      await outbox.create();
      return true;
    };
    messenger.setMockMethodCallHandler(phone, (call) async {
      calls.add(call);
      return protect();
    });
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(phone, null);
    debugDefaultTargetPlatformOverride = null;
    await sandbox.delete(recursive: true);
  });

  test('an iPhone must protect the folder before staging any bytes', () async {
    final started = Completer<void>();
    final permission = Completer<bool>();
    protect = () async {
      await outbox.create();
      started.complete();
      return permission.future;
    };
    final copy = files.keep('first', source.path);
    await started.future;
    expect(calls.single.method, 'protectChatOutbox');
    expect(calls.single.arguments, isNull);
    expect(outbox.listSync(), isEmpty);
    permission.complete(true);
    final kept = await copy;
    expect(kept, '${outbox.path}/first.jpg');
    expect(await File(kept!).readAsBytes(), [1, 2, 3]);
  });

  test(
    'a locked device after upgrade keeps pending uploads and blocks new copies',
    () async {
      await outbox.create();
      final old = await File('${outbox.path}/old.m4a').writeAsBytes([4, 5]);
      protect = () async => throw PlatformException(code: 'LOCKED');
      expect(await files.keep('new', source.path), isNull);
      expect(calls, hasLength(1));
      expect(files.keptSize('new.jpg'), isNull);
      expect(await files.find('old.m4a'), old.path);
      await files.keepOnly({'old.m4a'});
      expect(outbox.listSync(), hasLength(1));
      expect(await old.readAsBytes(), [4, 5]);
      expect(await source.readAsBytes(), [1, 2, 3]);
      protect = () async => true;
      expect(await files.keep('new', source.path), '${outbox.path}/new.jpg');
      expect(calls, hasLength(2));
      expect(await old.readAsBytes(), [4, 5]);
    },
  );

  test('an unconfirmed or absent folder cannot receive a copy', () async {
    protect = () async => true;
    expect(await files.keep('missing', source.path), isNull);
    expect(await outbox.exists(), isFalse);
    await outbox.create();
    for (final reply in [false, null, 'true']) {
      protect = () async => reply;
      expect(await files.keep('unconfirmed', source.path), isNull);
    }
    messenger.setMockMethodCallHandler(phone, null);
    expect(await files.keep('missing-bridge', source.path), isNull);
    expect(outbox.listSync(), isEmpty);
    expect(await source.readAsBytes(), [1, 2, 3]);
  });

  test(
    'protection is checked again after sign-out and on subsequent copies',
    () async {
      expect(await files.keep('first', source.path), isNotNull);
      await files.clear();
      expect(await outbox.exists(), isFalse);
      expect(await files.keep('second', source.path), isNotNull);
      expect(calls, hasLength(2));
      protect = () async => false;
      expect(await files.keep('third', source.path), isNull);
      expect(calls, hasLength(3));
      expect(ChatFiles.nameOf(outbox.listSync().single.path), 'second.jpg');
      expect(await source.exists(), isTrue);
    },
  );

  test('a linked outbox cannot expose or remove another directory', () async {
    final other = await Directory('${sandbox.path}/other').create();
    final original = await File('${other.path}/first.jpg').writeAsBytes([4, 5]);
    final link = await Link(outbox.path).create(other.path);
    final path = '${outbox.path}/first.jpg';
    protect = () async => true;
    expect(await files.keep('new', source.path), isNull);
    expect(await files.find('first.jpg'), isNull);
    final retry = ChatMessage(
      id: '',
      localId: 'first',
      senderId: 'sender',
      isMe: true,
      text: '',
      kind: MessageKind.image,
      timestamp: DateTime.utc(2026),
      localFile: path,
    );
    final guarded = ChatFiles(
      folder: () async => outbox,
      send: (_, _, {required onProgress, required stop}) async {
        fail('A retry should never upload a file in a linked outbox.');
      },
    );
    await expectLater(guarded.send(retry), throwsA(isA<ChatFileGone>()));
    await files.drop(path);
    await files.keepOnly({});
    await files.clear();
    expect(await link.exists(), isTrue);
    expect(other.listSync(), hasLength(1));
    expect(await original.readAsBytes(), [4, 5]);
    await link.delete();
  });

  test(
    'a directory link inside the outbox never reaches its contents',
    () async {
      await outbox.create();
      final other = await Directory('${sandbox.path}/personal').create();
      final original = await File(
        '${other.path}/private.jpg',
      ).writeAsBytes([4, 5]);
      final link = await Link('${outbox.path}/nested').create(other.path);
      expect(await files.find('nested/private.jpg'), isNull);
      expect(await files.keep('nested/third', source.path), isNull);
      await files.drop('${link.path}/private.jpg');
      await files.keepOnly({});
      expect(await link.exists(), isTrue);
      await files.clear();
      expect(await outbox.exists(), isFalse);
      expect(other.listSync(), hasLength(1));
      expect(await original.readAsBytes(), [4, 5]);
    },
  );

  if (!Platform.isWindows) {
    // Dart on Windows supports directory junctions only.
    test('a linked attachment or staging path is never used', () async {
      await outbox.create();
      final attachment = await Link(
        '${outbox.path}/old.jpg',
      ).create(source.path);
      final staging = await Link(
        '${outbox.path}/next.jpg.incomplete',
      ).create(source.path);
      expect(await files.find('old.jpg'), isNull);
      expect(await files.keep('old', source.path), isNull);
      expect(await files.keep('next', source.path), isNull);
      await files.drop(attachment.path);
      await files.keepOnly({});
      expect(await attachment.exists(), isTrue);
      expect(await staging.exists(), isTrue);
      await files.clear();
      expect(await source.readAsBytes(), [1, 2, 3]);
    });
  }

  test(
    'Android retains its app-private directory without the iOS channel',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(
        await files.keep('first', source.path),
        '${outbox.path}/first.jpg',
      );
      expect(calls, isEmpty);
    },
  );
}
