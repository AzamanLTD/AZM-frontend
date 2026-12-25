// Money locks when the person leaves the app, at once unless they chose a
// little longer. The phone's own sheet is not leaving, and coming back never
// asks. What two retired features left on the phone is taken away.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/services/money_open_time.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:azaman/services/retired_locks.dart';
import 'package:azaman/widgets/home/money_lock_lifecycle_guard.dart';

import '../support/unlock_test_support.dart';

class _Auth extends AuthProvider {
  _Auth(this._id);
  String? _id;

  @override
  User? get user => _id == null
      ? null
      : User(
          id: _id!,
          username: _id!,
          email: '$_id@example.com',
          token: 't',
          role: 'USER',
        );
  @override
  bool get isAuthenticated => _id != null;

  void become(String? id) {
    _id = id;
    notifyListeners();
  }
}

class _World {
  _World(this.tester);
  final WidgetTester tester;
  final phone = FakePhone();
  final auth = _Auth('ama');
  final access = MoneyAccessController();
  DateTime now = DateTime(2026, 12, 25, 12);
  bool sheetUp = false;

  Future<void> open() async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          moneyAccessProvider.overrideWith((ref) => access),
          authProvider.overrideWith((ref) => auth),
          phoneLockProvider.overrideWithValue(phone),
          appUnlockGatewayProvider.overrideWithValue(FakeUnlockServer()),
        ],
        child: MaterialApp(
          home: MoneyLockLifecycleGuard(
            now: () => now,
            phoneSheetUp: () => sheetUp,
            child: const SizedBox(),
          ),
        ),
      ),
    );
    await tester.pump();
    unlock();
  }

  void unlock() => access.finishUnlock(access.beginUnlock());

  void leave() {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  void back() {
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('leaving locks at once, and coming back asks nothing', (
    tester,
  ) async {
    final world = _World(tester);
    await world.open();
    // The notification shade is not leaving.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(world.access.canViewMoney, isTrue);

    world.leave();
    expect(world.access.canViewMoney, isFalse);
    world.back();
    await tester.pumpAndSettle();
    expect(world.access.canViewMoney, isFalse);
    expect(world.phone.asked, 0);
    expect(unlockPage(), findsNothing);
  });

  testWidgets('a chosen time is kept to, also when the phone slept', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({moneyOpenTimeKey('ama'): 300});
    final world = _World(tester);
    await world.open();
    await tester.pump();

    world.leave();
    world.now = world.now.add(const Duration(minutes: 4));
    world.back();
    expect(world.access.canViewMoney, isTrue);

    // No timer ran while the phone slept: the clock says how long it was.
    world.leave();
    world.now = world.now.add(const Duration(minutes: 5));
    world.back();
    expect(world.access.canViewMoney, isFalse);

    // Still in memory: the timer locks it while it is away.
    world.unlock();
    world.leave();
    await tester.pump(const Duration(minutes: 5, seconds: 1));
    expect(world.access.canViewMoney, isFalse);
    world.back();
  });

  testWidgets('a clock turned back locks', (tester) async {
    SharedPreferences.setMockInitialValues({moneyOpenTimeKey('ama'): 300});
    final world = _World(tester);
    await world.open();
    await tester.pump();
    world.leave();
    world.now = world.now.subtract(const Duration(hours: 1));
    world.back();
    expect(world.access.canViewMoney, isFalse);
  });

  testWidgets('another person’s chosen time is never used', (tester) async {
    SharedPreferences.setMockInitialValues({moneyOpenTimeKey('kofi'): 900});
    final world = _World(tester);
    await world.open();
    await tester.pump();
    world.leave();
    expect(world.access.canViewMoney, isFalse);
    world.back();
  });

  testWidgets('the phone’s own sheet is not leaving, for a while', (
    tester,
  ) async {
    final world = _World(tester)..sheetUp = true;
    await world.open();
    world.leave();
    world.now = world.now.add(const Duration(seconds: 20));
    world.back();
    expect(world.access.canViewMoney, isTrue);

    world.leave();
    world.now = world.now.add(const Duration(minutes: 3));
    world.back();
    expect(world.access.canViewMoney, isFalse);
  });

  testWidgets('signing out and another person lock at once', (tester) async {
    final world = _World(tester);
    await world.open();
    world.auth.become('kofi');
    await tester.pump();
    expect(world.access.canViewMoney, isFalse);

    world.unlock();
    world.auth.become(null);
    await tester.pump();
    expect(world.access.canViewMoney, isFalse);
  });

  testWidgets('what the retired locks left is taken away, and only that', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'az_app_lock.ama': true,
      'az_app_lock_after.ama': 60,
      'azm.money_unlock.preferred.ama': 'pin',
      'az_money_biometrics': false,
      'biometric_lock_enabled': true,
      moneyOpenTimeKey('ama'): 60,
    });
    FlutterSecureStorage.setMockInitialValues({
      'known_phone': 'secret',
      'new_phone_request': 'secret',
      'auth_token': 'mine',
    });
    // The app cleans them by itself when it starts.
    await _World(tester).open();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {
      'az_money_biometrics',
      'biometric_lock_enabled',
      moneyOpenTimeKey('ama'),
    });
    const secrets = FlutterSecureStorage();
    expect(await secrets.readAll(), {'auth_token': 'mine'});
    // Every one of them has a name that is cleaned.
    expect(retiredChoices, hasLength(3));
    expect(retiredSecrets, hasLength(2));
  });
}
