import 'dart:io';

import 'package:azaman/services/foreground_alert.dart';
import 'package:azaman/services/push_notification_service.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the same incoming WAV ships in both native apps and Flutter', () {
    const channel = PushNotificationService.incomingChannel;
    expect(channel.id, 'azaman_alerts_v2');
    expect(channel.importance, Importance.high);
    expect(channel.sound, isA<RawResourceAndroidNotificationSound>());
    expect(channel.sound!.sound, 'azaman_incoming');
    final name = '${channel.sound!.sound}.wav';
    final bytes = File('assets/audio/incoming.wav').readAsBytesSync();
    expect(String.fromCharCodes(bytes.take(4)), 'RIFF');
    expect(String.fromCharCodes(bytes.skip(8).take(4)), 'WAVE');
    for (final folder in ['ios/Runner', 'android/app/src/main/res/raw']) {
      expect(File('$folder/$name').readAsBytesSync(), orderedEquals(bytes));
    }
    final project = File(
      'ios/Runner.xcodeproj/project.pbxproj',
    ).readAsStringSync();
    expect(project, contains('path = $name;'));
    expect(project, contains('/* $name in Resources */,'));
    final native = File(
      'android/app/src/main/kotlin/com/azaman/app/IncomingAlert.kt',
    ).readAsStringSync();
    expect(native, contains('"${channel.id}"'));
    expect(native, contains('"${PushNotificationService.alertsChannel.id}"'));
  });

  test('only full Apple sound permission allows an in-app cue', () {
    for (final status in AuthorizationStatus.values) {
      for (final sound in AppleNotificationSetting.values) {
        expect(
          ForegroundAlert.appleMayPlay(status, sound),
          status == AuthorizationStatus.authorized &&
              sound == AppleNotificationSetting.enabled,
        );
      }
    }
  });

  group('Android owns foreground alerts, even when silent', () {
    const phone = MethodChannel('azaman/phone');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(phone, null);
    });

    test(
      'a native refusal never falls back to media or a new channel',
      () async {
        messenger.setMockMethodCallHandler(phone, (call) async {
          throw PlatformException(code: 'silent');
        });
        expect(await ForegroundAlert.useNewChannel(), isFalse);
        expect(await ForegroundAlert.handledByPhone(), isTrue);
      },
    );

    test(
      'preserves the device channel decision and calls native only once',
      () async {
        var plays = 0;
        var allowed = false;
        messenger.setMockMethodCallHandler(phone, (call) async {
          if (call.method == 'useNewAlertsChannel') return allowed;
          expect(call.method, 'playIncoming');
          plays++;
          return null;
        });
        expect(await ForegroundAlert.useNewChannel(), isFalse);
        allowed = true;
        expect(await ForegroundAlert.useNewChannel(), isTrue);
        expect(await ForegroundAlert.handledByPhone(), isTrue);
        expect(plays, 1);
      },
    );
  });

  test('socket and visible push share message and conversation keys', () {
    const cue = PushNotificationService.foregroundCue;
    expect(cue(const RemoteMessage()), isNull);
    const alert = RemoteNotification(title: 'New message');
    for (final (type, field, prefix) in [
      ('FRIEND_CHAT', 'friendshipId', 'friend'),
      ('GROUP_CHAT', 'groupId', 'group'),
      ('STORE_MESSAGE', 'businessId', 'business'),
      ('BUSINESS_UPDATE', 'businessId', 'business'),
    ]) {
      final push = RemoteMessage(
        notification: alert,
        messageId: 'unrelated-firebase-id',
        data: {
          'type': type,
          field: 34,
          'messageId': 'chat-message',
          if (type == 'BUSINESS_UPDATE') 'opens': 'CUSTOMER_CHAT',
        },
      );
      expect(cue(push), (threadKey: '$prefix:34', messageId: 'chat-message'));
    }
    expect(
      cue(
        const RemoteMessage(
          notification: alert,
          messageId: 'firebase-only',
          data: {'type': 'FRIEND_CHAT', 'friendshipId': 'null'},
        ),
      ),
      (threadKey: null, messageId: null),
    );
  });
}
