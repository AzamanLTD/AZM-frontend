// How long money stays unlocked after the person leaves the app. Kept on this
// phone for each account. Until the choice is read, and for anyone who never
// made one, money locks the moment the app is left.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/auth_provider.dart';

const kMoneyOpenTimes = <Duration>[
  Duration.zero,
  Duration(minutes: 1),
  Duration(minutes: 5),
  Duration(minutes: 15),
];

String moneyOpenTimeWords(Duration time) => switch (time.inMinutes) {
  0 => 'Locks at once',
  1 => '1 minute',
  final m => '$m minutes',
};

@visibleForTesting
String moneyOpenTimeKey(String userId) => 'az_money_open_for.$userId';

class MoneyOpenTime extends Notifier<Duration> {
  int _generation = 0;
  String? _userId;

  @override
  Duration build() {
    _userId = ref.watch(authProvider.select((auth) => auth.user?.id));
    final generation = ++_generation;
    if (_userId case final userId?) _read(userId, generation);
    return Duration.zero;
  }

  Future<void> _read(String userId, int generation) async {
    int? seconds;
    try {
      final prefs = await SharedPreferences.getInstance();
      seconds = prefs.getInt(moneyOpenTimeKey(userId));
    } catch (_) {
      // Phone storage did not answer: the strict choice stands.
    }
    if (generation != _generation || seconds == null) return;
    state = kMoneyOpenTimes.firstWhere(
      (time) => time.inSeconds == seconds,
      orElse: () => Duration.zero,
    );
  }

  /// False when the phone did not keep it, and then nothing has changed.
  Future<bool> choose(Duration time) async {
    final userId = _userId;
    if (userId == null) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setInt(moneyOpenTimeKey(userId), time.inSeconds)) {
        return false;
      }
    } catch (_) {
      return false;
    }
    if (userId != _userId) return false;
    _generation++;
    state = time;
    return true;
  }
}

final moneyOpenTimeProvider = NotifierProvider<MoneyOpenTime, Duration>(
  MoneyOpenTime.new,
);
