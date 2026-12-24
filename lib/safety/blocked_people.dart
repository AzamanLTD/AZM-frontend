// =============================================================================
// BLOCKED PEOPLE — who this member has blocked, as the server confirmed it.
//
// The friends list says it for friends (`blockedByMe` on each row). For anyone
// else it comes from GET /blocks, or from a block made in this session. The
// other person is never told, and nothing here is kept on the phone.
// =============================================================================

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/safety/safety_service.dart';

@immutable
class BlockedPeopleState {
  const BlockedPeopleState({
    this.people,
    this.loading = false,
    this.problem,
    this.known = const {},
  });

  /// Null until the list has been read once.
  final List<BlockedPerson>? people;
  final bool loading;

  /// Why the last read failed, in words for the member.
  final String? problem;

  /// What the server confirmed in this session, by person id.
  final Map<int, bool> known;
}

class BlockedPeople extends StateNotifier<BlockedPeopleState> {
  BlockedPeople(this._ref) : super(const BlockedPeopleState());

  final Ref _ref;

  SafetyService get _service => _ref.read(safetyServiceProvider);

  /// Counts blocks and unblocks, so a list read before one of them does not
  /// undo it.
  int _changes = 0;

  Future<void> load() async {
    if (state.loading) return;
    state = BlockedPeopleState(
      people: state.people,
      loading: true,
      known: state.known,
    );
    final before = _changes;
    try {
      final people = await _service.blocks();
      if (!mounted) return;
      if (before != _changes) {
        state = BlockedPeopleState(people: state.people, known: state.known);
        await load();
        return;
      }
      state = BlockedPeopleState(
        people: people,
        known: {
          for (final id in state.known.keys) id: false,
          for (final p in people) p.id: true,
        },
      );
    } on SafetyException catch (e) {
      if (!mounted) return;
      state = BlockedPeopleState(
        people: state.people,
        problem: e.message,
        known: state.known,
      );
    }
  }

  /// Reads the list once, quietly, for a page about someone who is not in the
  /// friends list.
  Future<void> ensureLoaded() async {
    if (state.people == null) await load();
  }

  /// Blocks [person]. Throws [SafetyException] when it did not go through.
  Future<void> block(SafetyPerson person) async {
    await _service.block(person.id);
    if (!mounted) return;
    _changes++;
    final people = state.people;
    state = BlockedPeopleState(
      people: people == null || people.any((p) => p.id == person.id)
          ? people
          : [
              BlockedPerson(
                id: person.id,
                username: person.name,
                avatarUrl: person.avatarUrl,
                blockedAt: DateTime.now(),
              ),
              ...people,
            ],
      loading: state.loading,
      known: {...state.known, person.id: true},
    );
    _tellTheRest(person.id, blocked: true);
  }

  /// Unblocks someone. Throws [SafetyException] when it did not go through.
  Future<void> unblock(int userId) async {
    await _service.unblock(userId);
    if (!mounted) return;
    _changes++;
    state = BlockedPeopleState(
      people: state.people?.where((p) => p.id != userId).toList(),
      loading: state.loading,
      known: {...state.known, userId: false},
    );
    _tellTheRest(userId, blocked: false);
  }

  /// The chat list row and the stories follow at once.
  void _tellTheRest(int userId, {required bool blocked}) {
    _ref.read(friendProvider).markBlocked(userId, blocked);
    if (_ref.exists(storyFeedProvider)) {
      unawaited(_ref.read(storyFeedProvider.notifier).load());
    }
  }
}

/// One account's blocked list: another member signing in starts afresh.
final blockedPeopleProvider =
    StateNotifierProvider<BlockedPeople, BlockedPeopleState>((ref) {
      ref.watch(authProvider.select((a) => a.user?.id));
      return BlockedPeople(ref);
    });

/// Whether this member has blocked the person with this id.
final isBlockedProvider = Provider.autoDispose.family<bool, int>((ref, userId) {
  final row = ref.watch(friendProvider.select((f) => f.blockedByMe(userId)));
  final known = ref.watch(blockedPeopleProvider.select((s) => s.known[userId]));
  return row ?? known ?? false;
});
