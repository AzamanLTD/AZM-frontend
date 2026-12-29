import 'package:azaman/services/delivered_chat_alerts.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('azaman/phone');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  Future<void> clear({
    String owner = '71',
    String thread = 'friend:f-8',
    String message = 's9',
  }) => DeliveredChatAlerts.clear(
    ownerId: owner,
    threadKey: thread,
    messageId: message,
  );

  test('Android sends the matching FCM tags in a single tray scan', () async {
    await Future.wait([
      clear(),
      clear(),
      clear(thread: 'group:g-1', message: 'm1'),
    ]);
    expect(calls.single.method, 'clearDeliveredChatAlerts');
    expect(calls.single.arguments, [
      {
        'tag':
            'azm-chat-v1-a7b21b9786d26faeab29ac85838f795bee9a1aa2b77892d124031ddf77ad107b',
      },
      {
        'tag':
            'azm-chat-v1-cae83b46f277efe5320b65f2b47f214f5d71e99416416a1c874c82864dfb2a48',
      },
    ]);
  });

  test('another account, chat or message always has its own tag', () async {
    await Future.wait([
      clear(),
      clear(owner: '72'),
      clear(thread: 'friend:f-9'),
      clear(thread: 'group:f-8'),
      clear(message: 's10'),
    ]);
    final rows = calls.single.arguments as List;
    expect(rows.map((row) => row['tag']).toSet(), hasLength(5));
  });

  test('iOS receives only the exact identities already seen', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await Future.wait([clear(), clear(thread: 'group:g-1', message: 'm1')]);
    expect(calls.single.method, 'clearDeliveredChatAlerts');
    expect(calls.single.arguments, [
      {'ownerId': '71', 'threadKey': 'friend:f-8', 'messageId': 's9'},
      {'ownerId': '71', 'threadKey': 'group:g-1', 'messageId': 'm1'},
    ]);
  });

  test(
    'incomplete identities and unrelated chats cannot clear alerts',
    () async {
      for (final account in ['', '0', '-1', 'null', ' 71']) {
        await clear(owner: account);
      }
      for (final thread in ['friend:', 'group:null', 'ticket:x', 'group:a:b']) {
        await clear(thread: thread);
      }
      for (final id in ['', 'null', 'undefined', 'message|other', ' x ']) {
        await clear(message: id);
      }
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await clear();
      expect(calls, isEmpty);
    },
  );

  test(
    'a missing or unavailable tray never triggers a broad fallback',
    () async {
      messenger.setMockMethodCallHandler(channel, null);
      await clear();
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        throw PlatformException(code: 'notification_tray');
      });
      await clear();
      expect(calls.single.method, 'clearDeliveredChatAlerts');
    },
  );
}
