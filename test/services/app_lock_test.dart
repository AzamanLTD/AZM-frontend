// The whole-app lock: when it comes down, and when it must not.

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/services/app_lock.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  var now = DateTime.utc(2026, 12, 24, 9);
  late AppLock lock;

  AppLock make({bool on = true, Duration? wait}) {
    SharedPreferences.setMockInitialValues({
      appLockKey('7'): on,
      if (wait != null) appLockWaitKey('7'): wait.inSeconds,
    });
    now = DateTime.utc(2026, 12, 24, 9);
    return lock = AppLock(now: () => now);
  }

  test('the app opens locked when the person asked for it', () async {
    make();
    final reading = lock.identity('7', signedOut: false);
    expect(lock.covers, isTrue, reason: 'covered while the choice is read');
    expect(lock.asks, isFalse);
    await reading;
    expect(lock.locked, isTrue);
    lock.unlock();
    expect(lock.covers, isFalse);
  });

  test('without the choice the app opens as before', () async {
    make(on: false);
    await lock.identity('7', signedOut: false);
    expect(lock.covers, isFalse);
  });

  test('someone who has just signed in is not asked again', () async {
    make();
    await lock.identity(null, signedOut: true);
    await lock.identity('7', signedOut: false);
    expect(lock.on, isTrue);
    expect(lock.locked, isFalse);
  });

  test('a session that is only being checked is not a sign-out', () async {
    make();
    await lock.identity('7', signedOut: false);
    await lock.identity(null, signedOut: false);
    expect(lock.locked, isTrue);
  });

  test('signing out ends the lock and the next account has its own', () async {
    make();
    await lock.identity('7', signedOut: false);
    await lock.identity(null, signedOut: true);
    expect(lock.covers, isFalse);
    expect(lock.on, isFalse);
    await lock.identity('8', signedOut: false);
    expect(lock.on, isFalse);
  });

  group('leaving the app', () {
    Future<void> open({Duration? wait}) async {
      make(wait: wait);
      await lock.identity('7', signedOut: false);
      lock.unlock();
    }

    test('a short absence does not lock, a longer one does', () async {
      await open();
      lock.left();
      now = now.add(const Duration(seconds: 59));
      lock.returned();
      expect(lock.locked, isFalse);
      lock.left();
      now = now.add(const Duration(seconds: 60));
      lock.returned();
      expect(lock.locked, isTrue);
    });

    test('"at once" locks before the app is out of sight', () async {
      await open(wait: Duration.zero);
      lock.left();
      expect(lock.locked, isTrue);
    });

    test('the chosen wait is kept and used', () async {
      await open();
      expect(await lock.setWait(const Duration(minutes: 15)), isTrue);
      lock.left();
      now = now.add(const Duration(minutes: 14));
      lock.returned();
      expect(lock.locked, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt(appLockWaitKey('7')), 900);
    });

    test('several background steps count from the first', () async {
      await open();
      lock.left();
      now = now.add(const Duration(seconds: 50));
      lock.left();
      now = now.add(const Duration(seconds: 20));
      lock.returned();
      expect(lock.locked, isTrue);
    });

    test('a clock set back locks', () async {
      await open();
      lock.left();
      now = now.subtract(const Duration(hours: 3));
      lock.returned();
      expect(lock.locked, isTrue);
    });

    test('the phone’s own sheet is not leaving', () async {
      await open(wait: Duration.zero);
      lock.proving = true;
      lock.left();
      lock.returned();
      lock.proving = false;
      expect(lock.locked, isFalse);
    });
  });

  test('a call is never covered, and the lock is back after it', () async {
    make();
    lock.onCall = true;
    await lock.identity('7', signedOut: false);
    expect(lock.locked, isTrue);
    expect(lock.covers, isFalse);
    lock.onCall = false;
    expect(lock.covers, isTrue);
  });

  test('turning it on and off is kept on the phone', () async {
    make(on: false);
    await lock.identity('7', signedOut: false);
    expect(await lock.setOn(true), isTrue);
    expect(lock.locked, isFalse, reason: 'the person is here');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(appLockKey('7')), isTrue);
    expect(await lock.setOn(false), isTrue);
    expect(prefs.getBool(appLockKey('7')), isFalse);
  });
}
