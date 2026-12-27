import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_provider.dart';

/// Riverpod retains an AsyncNotifier across dependency changes. Retire
/// outstanding reads and writes when its original member leaves.
abstract class MemberRecords<T> extends AsyncNotifier<T> {
  int _session = 0;
  int _read = 0;

  int get session => _session;

  void requireSession(int ticket) {
    if (ticket != _session) {
      throw StateError('The account changed. Please try again.');
    }
  }

  Future<T> loadForMember(T empty, Future<T> Function() fetch) {
    ref.watch(authProvider.select((auth) => auth.user?.id));
    ref.onDispose(() {
      _session++;
      _read++;
    });
    if (state.hasValue) {
      state = AsyncData(empty);
      state = const AsyncLoading();
    }
    return fetch();
  }

  Future<void> refreshRecords(Future<T> Function() fetch) async {
    final request = ++_read;
    state = const AsyncLoading();
    final next = await AsyncValue.guard(fetch);
    if (request == _read) state = next;
  }
}
