import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/services/app_unlock_gateway.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:azaman/services/pin_reset.dart';
import 'package:azaman/widgets/security/money_unlock_page.dart';

/// The phone's own lock, answering as a test decides.
class FakePhone extends PhoneLock {
  FakePhone({
    this.answer = false,
    this.finger = true,
    bool? secure,
    this.on = true,
    this.every = false,
    this.asks = false,
    this.fingersChanged = false,
  }) : secure = secure ?? finger;

  /// What the check says. Ignored while [sheet] is set.
  bool answer;

  /// Holds the check open, as the phone's sheet does.
  Completer<bool>? sheet;
  bool finger;
  bool secure;
  bool on;
  bool every;

  /// Nobody said yet whether a finger opens this account.
  bool asks;
  bool fingersChanged;
  final reasons = <String>[];
  final passcodes = <bool>[];

  int get asked => reasons.length;

  @override
  Future<bool> get ready async => secure;
  @override
  Future<bool> get hasFinger async => finger;
  @override
  Future<bool> get allowed async => on;
  @override
  Future<void> allow(bool value) async => on = value;
  @override
  Future<bool> get undecided async => asks;
  @override
  Future<bool> get changed async => fingersChanged;
  @override
  Future<void> notNow() async => asks = false;
  @override
  Future<bool> get everyPayment async => every;
  @override
  Future<void> askEveryPayment(bool value) async => every = value;
  @override
  Future<bool> ask(String reason, {bool passcode = false}) async {
    reasons.add(reason);
    passcodes.add(passcode);
    return sheet?.future ?? Future.value(answer);
  }
}

/// The server, with the PIN 2468 unless told otherwise.
class FakeUnlockServer implements AppUnlockGateway, PinCreationGateway {
  FakeUnlockServer({
    this.pin = '2468',
    this.code,
    this.reachable = true,
    this.forgotPin,
    this.refusal,
    this.createRefusal,
  });

  String? pin;

  /// The authenticator's code, or null when there is no authenticator.
  String? code;
  bool reachable;
  PinResetWays? forgotPin;

  /// Said to every PIN, whatever it is.
  AppUnlockRefusal? refusal;
  AppUnlockRefusal? createRefusal;
  final tried = <String>[];
  final created = <String>[];
  int capabilityReads = 0;

  @override
  Future<AppUnlockCapabilities> capabilities() async {
    capabilityReads++;
    if (!reachable) throw const AppUnlockRefusal('CAPABILITIES_UNAVAILABLE');
    return AppUnlockCapabilities(
      pinConfigured: pin != null,
      authenticatorConfigured: code != null,
      phoneVerified: false,
      forgotPin: forgotPin,
    );
  }

  @override
  Future<void> verifyPin(String value) async {
    tried.add(value);
    if (!reachable) throw Exception('offline');
    if (refusal != null) throw refusal!;
    if (pin == null) throw const AppUnlockRefusal('PIN_NOT_CONFIGURED');
    if (value != pin) {
      throw const AppUnlockRefusal('PIN_INVALID', attemptsLeft: 4);
    }
  }

  @override
  Future<void> createPin(String value) async {
    if (createRefusal != null) throw createRefusal!;
    created.add(value);
    pin = value;
  }

  @override
  Future<void> verifyTotp(String token) async {
    if (code == null) throw const AppUnlockRefusal('TOTP_NOT_CONFIGURED');
    if (token != code) {
      throw const AppUnlockRefusal('TOTP_INVALID', attemptsLeft: 3);
    }
  }
}

Finder unlockPage() => find.byType(MoneyUnlockPage);
Finder unlockPin() => find.byKey(const ValueKey('unlock-pin'));

Future<void> typeUnlockPin(WidgetTester tester, String pin) async {
  await tester.enterText(unlockPin(), pin);
  await tester.pumpAndSettle();
}
