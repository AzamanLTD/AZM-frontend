// The block and report server as the app sees it. It keeps what it is told, and
// can be slow or refuse.
import 'dart:async';

import 'package:azaman/safety/safety_service.dart';

class FakeSafetyService extends SafetyService {
  /// Newest first, as the server lists them.
  final people = <BlockedPerson>[];
  final asked = <String>[];
  final reports = <(ReportTarget, ReportReason, String?)>[];

  /// The next answer is this refusal, until it is cleared.
  String? refusal;

  /// When set, every answer waits for it.
  Completer<void>? gate;

  Future<void> _answer(String what) async {
    asked.add(what);
    await gate?.future;
    final words = refusal;
    if (words != null) throw SafetyException(words);
  }

  @override
  Future<List<BlockedPerson>> blocks() async {
    final now = [...people];
    await _answer('list');
    return now;
  }

  @override
  Future<void> block(int userId) async {
    await _answer('block $userId');
    people.insert(0, BlockedPerson(id: userId, username: 'person$userId'));
  }

  @override
  Future<void> unblock(int userId) async {
    await _answer('unblock $userId');
    people.removeWhere((p) => p.id == userId);
  }

  @override
  Future<void> report(
    ReportTarget target, {
    required ReportReason reason,
    String? details,
  }) async {
    await _answer('report ${target.type.wire} ${target.id}');
    reports.add((target, reason, details));
  }
}
