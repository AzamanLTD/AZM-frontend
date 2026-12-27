// The server names the channel of a phone alert, the app makes it, and Android
// falls back to the manifest's. All three must be the same, or an alert comes
// without a sound and never on top of the screen.
import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/services/push_notification_service.dart';

void main() {
  test('one loud channel, and the mark for the status bar', () {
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
  });
}
