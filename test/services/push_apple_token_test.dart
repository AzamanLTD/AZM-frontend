import 'package:azaman/services/push_notification_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('waits until Apple has answered', () async {
    var reads = 0;
    final ready = await PushNotificationService.waitForAppleToken(
      () async => ++reads < 3 ? null : 'token',
      pause: Duration.zero,
    );
    expect(ready, isTrue);
    expect(reads, 3);
  });

  test('gives up quietly when Apple does not answer', () async {
    var reads = 0;
    final ready = await PushNotificationService.waitForAppleToken(
      () async {
        reads++;
        return null;
      },
      attempts: 4,
      pause: Duration.zero,
    );
    expect(ready, isFalse);
    expect(reads, 4);
  });
}
