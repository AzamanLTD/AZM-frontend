// Background pushes request the current channel. The original manifest
// channel stays available for people who customized their notifications.
import 'dart:io';

import 'package:azaman/services/phone_notices.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/services/push_notification_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'the Android test uses the actual FCM channel, never a media player',
    () {
      final native = File(
        'android/app/src/main/kotlin/com/azaman/app/IncomingAlert.kt',
      ).readAsStringSync();
      final check = native
          .split('fun testAlert()')
          .last
          .split('private fun allowedSound')
          .first;
      expect(check, contains('manager.getNotificationChannel(CURRENT)'));
      expect(check, contains('manager.getNotificationChannel(LEGACY)'));
      expect(check, contains('Notification.Builder(activity, channel.id)'));
      expect(check, contains('manager.notify('));
      expect(check, isNot(contains('MediaPlayer')));
      expect(check, isNot(contains('createNotificationChannel(')));
    },
  );
  test('permission alone does not mean a sound is enabled', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    const channel = MethodChannel('azaman/phone');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final container = ProviderContainer();
    addTearDown(() {
      container.dispose();
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(channel, null);
    });
    var status = 'quiet';
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'backgroundAlertHint') return status;
      if (call.method == 'testBackgroundAlert') return false;
      if (call.method == 'openAlertSettings') return true;
      throw MissingPluginException();
    });
    expect(
      await container.read(backgroundToneProvider.future),
      contains('silent'),
    );
    expect(await tryBackgroundAlert(), isFalse);
    expect(await openAlertChannel(), isTrue);
    status = 'incoming';
    container.invalidate(backgroundToneProvider);
    expect(
      await container.read(backgroundToneProvider.future),
      contains('Azaman incoming'),
    );
    expect(calls, [
      'backgroundAlertHint',
      'testBackgroundAlert',
      'openAlertSettings',
      'backgroundAlertHint',
    ]);
    expect(backgroundToneLabel('unknown'), isNull);
    messenger.setMockMethodCallHandler(channel, null);
    expect(await tryBackgroundAlert(), isFalse);
  });
  test('Android prepares the same cue before any Flutter activity opens', () {
    const main = 'android/app/src/main';
    const source = '$main/kotlin/com/azaman/app';
    final manifest = File('$main/AndroidManifest.xml').readAsStringSync();
    final startup = File('$source/AzamanApplication.kt').readAsStringSync();
    final native = File('$source/IncomingAlert.kt').readAsStringSync();
    const channel = PushNotificationService.incomingChannel;
    expect(manifest, contains('android:name=".AzamanApplication"'));
    expect(startup, contains('IncomingAlert.prepareBackgroundChannel(this)'));
    expect(native, contains('"${channel.id}"'));
    expect(native, contains('/raw/${channel.sound!.sound}"'));
    expect(native, contains('if (!mayCreate(manager)) return'));
    expect(native, contains('!old.hasUserSetSound()'));
    expect(native, contains('prepareBackgroundChannel(activity)'));
    final service = File('lib/services/push_notification_service.dart')
        .readAsStringSync();
    final permission = service.indexOf('await _messaging.requestPermission(');
    expect(permission, greaterThanOrEqualTo(0));
    expect(
      service.indexOf('await _makeAlertsChannel();'),
      greaterThan(permission),
    );
    expect(native, isNot(contains('deleteNotificationChannel(')));
  });

  test(
    'the original fallback channel and status bar mark remain available',
    () {
      const channel = PushNotificationService.alertsChannel;
      expect(channel.id, 'azaman_alerts');
      expect(channel.importance, Importance.high);
      final manifest = File('android/app/src/main/AndroidManifest.xml')
          .readAsStringSync();
      expect(manifest, contains('android:value="${channel.id}"'));
      expect(manifest, contains('@drawable/ic_notification'));
      // The three tiers of the real mark, the same paths as the brand file.
      final icon = File('android/app/src/main/res/drawable/ic_notification.xml')
          .readAsStringSync();
      final mark = File('assets/brand/azaman_mark.svg').readAsStringSync();
      final tiers = RegExp(' d="([^"]+)"').allMatches(mark).toList();
      expect(tiers, hasLength(3));
      for (final tier in tiers) {
        expect(icon, contains(tier.group(1)));
      }
    },
  );
}
