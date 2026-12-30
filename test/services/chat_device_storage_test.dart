import 'package:azaman/services/chat_device_storage.dart';
import 'package:azaman/services/chat_files.dart';
import 'package:azaman/services/chat_outbox.dart';
import 'package:azaman/services/direct_history.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class _Storage implements FlutterSecureStorage {
  String? value;
  final operations = <Invocation>[];
  @override
  dynamic noSuchMethod(Invocation call) {
    operations.add(call);
    if (call.memberName == #read) return Future<String?>.value(value);
    if (call.memberName == #write || call.memberName == #delete) {
      value = call.namedArguments[#value] as String?;
      return Future<void>.value();
    }
    return super.noSuchMethod(call);
  }
}

class _Files extends ChatFiles {
  int cleanups = 0;
  @override
  Future<void> keepOnly(Set<String> names) async {
    cleanups++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const phone = MethodChannel('azaman/phone');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late _Storage plugin;
  late ChatDeviceStorage storage;
  late List<String> keys;
  String? state;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    plugin = _Storage();
    storage = ChatDeviceStorage(plugin);
    keys = [];
    state = 'present';
    messenger.setMockMethodCallHandler(phone, (request) async {
      if (request.method == 'saveChatKey') {
        final body = request.arguments as Map;
        keys.add(body['key'] as String);
        if (state == null || state == 'locked') return false;
        plugin.value = body['value'] as String;
        return true;
      }
      expect(request.method, 'prepareChatKey');
      keys.add(request.arguments as String);
      if (state == 'locked') throw PlatformException(code: 'CHAT_LOCKED');
      return state;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(phone, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test(
    'a legacy identity is read before any new write, using device-only storage',
    () async {
      const key = 'az.friend.device.1.17';
      plugin.value = 'existing';
      expect(await storage.read(key: key), 'existing');
      expect(plugin.operations.single.memberName, #read);
      await storage.write(key: key, value: 'updated');
      await storage.delete(key: key);
      expect(keys, [key, key, key]);
      for (final call in plugin.operations) {
        final options = call.namedArguments[#iOptions] as IOSOptions;
        expect(
          options.accessibility,
          KeychainAccessibility.unlocked_this_device,
        );
        expect(options.accountName, 'flutter_secure_storage_service');
        expect(options.synchronizable, isFalse);
      }
    },
  );

  test(
    'offline history reads and deletes use the same device-only key',
    () async {
      expect(DirectHistory.key, 'azm.chat.direct.v1');
      plugin.value = 'existing history';
      expect(await storage.read(key: DirectHistory.key), 'existing history');
      await storage.write(key: DirectHistory.key, value: 'more history');
      await storage.delete(key: DirectHistory.key);
      expect(keys, List.filled(3, DirectHistory.key));
      expect(plugin.operations.map((call) => call.memberName), [
        #read,
        #delete,
      ]);
      for (final call in plugin.operations) {
        final options = call.namedArguments[#iOptions] as IOSOptions;
        expect(
          options.accessibility,
          KeychainAccessibility.unlocked_this_device,
        );
        expect(options.synchronizable, isFalse);
      }
    },
  );

  test('a refused iOS update keeps the existing record intact', () async {
    const key = ChatOutbox.storageKey;
    plugin.value = 'old queue';
    state = 'locked';
    await expectLater(
      storage.write(key: key, value: 'new queue'),
      throwsStateError,
    );
    expect(plugin.operations, isEmpty);
    state = 'present';
    expect(await storage.read(key: key), 'old queue');
    await storage.write(key: key, value: 'new queue');
    expect(await storage.read(key: key), 'new queue');
  });

  test('only a confirmed absence permits a missing device record', () async {
    const key = 'az.friend.device.1.17.inbox';
    await expectLater(storage.read(key: key), throwsStateError);
    state = 'absent';
    expect(await storage.read(key: key), isNull);
    state = null;
    await expectLater(storage.write(key: key, value: 'new'), throwsStateError);
    expect(plugin.operations.every((call) => call.memberName == #read), isTrue);
  });

  test(
    'a locked or missing upgraded queue never starts orphan cleanup',
    () async {
      final files = _Files();
      final box = ChatOutbox(storage: plugin, files: files);
      state = 'locked';
      await box.open('17');
      expect(plugin.operations, isEmpty);
      expect(files.cleanups, 0);
      state = 'present';
      await box.recoverStorage('17');
      expect(files.cleanups, 0);
      plugin.value = '{"user":"17","messages":[]}';
      await box.recoverStorage('17');
      expect(files.cleanups, 1);
      expect(keys.toSet(), {ChatOutbox.storageKey});
      box.dispose();
    },
  );

  test('other platforms never call the iOS migration bridge', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await storage.write(key: 'other', value: 'same');
    expect(await storage.read(key: 'other'), 'same');
    expect(keys, isEmpty);
  });
}
