// =============================================================================
// BLOCK AND REPORT — what the app asks the server.
//
//   GET    /blocks            the people this member has blocked
//   POST   /blocks            { userId }
//   DELETE /blocks/:userId
//   POST   /reports           { targetType, targetId, reason, details? }
//
// Nothing here reports success before the server confirms it. A server that
// does not have these routes yet answers 404: that is said plainly, as a
// request that did not go through.
// =============================================================================

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/api_client.dart';

/// What can be reported.
enum ReportTargetType {
  user('USER'),
  directMessage('DIRECT_MESSAGE'),
  groupMessage('GROUP_MESSAGE'),
  group('GROUP'),
  story('STORY'),
  businessStory('BUSINESS_STORY'),
  business('BUSINESS'),
  product('PRODUCT'),
  review('REVIEW');

  const ReportTargetType(this.wire);
  final String wire;
}

/// Why it is reported, in the order the sheet lists them.
enum ReportReason {
  scam('SCAM', 'Scam or fraud'),
  spam('SPAM', 'Spam'),
  harassment('HARASSMENT', 'Bullying or harassment'),
  hate('HATE', 'Hate speech'),
  violence('VIOLENCE', 'Violence or threats'),
  nudity('NUDITY', 'Nudity or sexual content'),
  childSafety('CHILD_SAFETY', 'A child may be at risk'),
  impersonation('IMPERSONATION', 'Pretending to be someone else'),
  other('OTHER', 'Something else');

  const ReportReason(this.wire, this.label);
  final String wire;
  final String label;
}

/// The longest note the server keeps with a report.
const int kReportNoteLimit = 500;

/// One thing to report. [type] and [id] are what the server needs.
@immutable
class ReportTarget {
  const ReportTarget(this.type, this.id);

  final ReportTargetType type;
  final String id;
}

/// Someone who can be blocked.
@immutable
class SafetyPerson {
  const SafetyPerson({required this.id, required this.name, this.avatarUrl});

  final int id;
  final String name;
  final String? avatarUrl;

  /// The name, or a plain word when it is not known.
  String get shownName => name.trim().isEmpty ? 'this person' : name.trim();
}

/// One row of the "Blocked people" list.
@immutable
class BlockedPerson {
  const BlockedPerson({
    required this.id,
    required this.username,
    this.displayName,
    this.avatarUrl,
    this.blockedAt,
  });

  final int id;
  final String username;
  final String? displayName;
  final String? avatarUrl;
  final DateTime? blockedAt;

  String get name {
    final shown = displayName?.trim() ?? '';
    return shown.isEmpty ? username : shown;
  }

  /// Null for a row without a usable person id.
  static BlockedPerson? fromJson(Object? json) {
    if (json is! Map) return null;
    final user = json['user'];
    if (user is! Map) return null;
    final id = int.tryParse('${user['id']}');
    if (id == null) return null;
    return BlockedPerson(
      id: id,
      username: (user['username'] ?? '').toString(),
      displayName: user['displayName']?.toString(),
      avatarUrl: user['profilePictureUrl']?.toString(),
      blockedAt: DateTime.tryParse('${json['blockedAt'] ?? ''}'),
    );
  }
}

/// A request that did not go through, with the words to show.
class SafetyException implements Exception {
  const SafetyException(this.message);
  final String message;

  @override
  String toString() => message;
}

class SafetyService {
  const SafetyService();

  Future<List<BlockedPerson>> blocks() async {
    final body = await _ask(
      () => apiClient.get('/blocks'),
      notThere: 'Your blocked list is not available right now.',
      failed: 'Your blocked list could not be loaded. Try again.',
    );
    final rows = body['blocks'];
    if (rows is! List) {
      throw const SafetyException(
        'Your blocked list could not be loaded. Try again.',
      );
    }
    return [
      for (final row in rows)
        if (BlockedPerson.fromJson(row) case final BlockedPerson person) person,
    ];
  }

  Future<void> block(int userId) async {
    final body = await _ask(
      () => apiClient.post('/blocks', {'userId': userId}),
      notThere:
          'Blocking is not available right now. This person is not blocked.',
      failed: 'This person could not be blocked. Try again.',
    );
    if (body['blocked'] != true) {
      throw const SafetyException(
        'This person could not be blocked. Try again.',
      );
    }
  }

  Future<void> unblock(int userId) async {
    final body = await _ask(
      () => apiClient.delete('/blocks/$userId'),
      notThere:
          'Unblocking is not available right now. This person is still '
          'blocked.',
      failed: 'This person could not be unblocked. Try again.',
    );
    if (body['blocked'] != false) {
      throw const SafetyException(
        'This person could not be unblocked. Try again.',
      );
    }
  }

  /// Sends the report. Returns only once the server holds it.
  Future<void> report(
    ReportTarget target, {
    required ReportReason reason,
    String? details,
  }) async {
    final note = details?.trim() ?? '';
    final body = await _ask(
      () => apiClient.post('/reports', {
        'targetType': target.type.wire,
        'targetId': target.id,
        'reason': reason.wire,
        if (note.isNotEmpty) 'details': note,
      }),
      notThere:
          'Your report could not be sent. Reporting is not available for this '
          'right now.',
      failed: 'Your report could not be sent. Try again.',
    );
    final report = body['report'];
    if (report is! Map || report['id'] == null) {
      throw const SafetyException('Your report could not be sent. Try again.');
    }
  }

  Future<Map<String, dynamic>> _ask(
    Future<dynamic> Function() send, {
    required String notThere,
    required String failed,
  }) async {
    try {
      final res = await send();
      final code = res.statusCode as int;
      if (code == 404) throw SafetyException(notThere);
      if (code < 200 || code >= 300) throw SafetyException(failed);
      final body = jsonDecode(res.body as String);
      if (body is Map<String, dynamic> && body['success'] == true) return body;
      throw SafetyException(failed);
    } on SafetyException {
      rethrow;
    } on ApiException catch (e) {
      throw SafetyException(e.statusCode == 404 ? notThere : failed);
    } catch (e) {
      debugPrint('Block and report request failed: $e');
      throw SafetyException(failed);
    }
  }
}

final safetyServiceProvider = Provider<SafetyService>(
  (ref) => const SafetyService(),
);

/// The words for a refusal between two people who cannot contact each other.
/// They never say who blocked whom.
const String kCannotContactCode = 'CANNOT_CONTACT';
const String kCannotContactMessage = 'You cannot send this to them.';

/// [kCannotContactMessage] when [error] is that refusal, else null.
String? cannotContactText(Object error) =>
    error is ApiException && error.code == kCannotContactCode
    ? kCannotContactMessage
    : null;
