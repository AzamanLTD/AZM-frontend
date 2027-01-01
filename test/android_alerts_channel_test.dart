// Background pushes request the current channel. The original manifest
// channel stays available for people who customized their notifications.
import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/services/push_notification_service.dart';

void main() {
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
    expect(native, isNot(contains('deleteNotificationChannel(')));
  });

  test(
    'the original fallback channel and status bar mark remain available',
    () {
      const channel = PushNotificationService.alertsChannel;
      expect(channel.id, 'azaman_alerts');
      expect(channel.importance, Importance.high);
      final manifest = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync();
      expect(manifest, contains('android:value="${channel.id}"'));
      expect(manifest, contains('@drawable/ic_notification'));
      // The three tiers of the real mark, the same paths as the brand file.
      final icon = File(
        'android/app/src/main/res/drawable/ic_notification.xml',
      ).readAsStringSync();
      final mark = File('assets/brand/azaman_mark.svg').readAsStringSync();
      final tiers = RegExp(' d="([^"]+)"').allMatches(mark).toList();
      expect(tiers, hasLength(3));
      for (final tier in tiers) {
        expect(icon, contains(tier.group(1)));
      }
    },
  );
}
