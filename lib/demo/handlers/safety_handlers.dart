// =============================================================================
// AZAMAN — DEMO: BLOCK AND REPORT
//
//   GET    /blocks            who the demo member has blocked
//   POST   /blocks            { userId }
//   DELETE /blocks/:userId
//   POST   /reports           { targetType, targetId, reason, details? }
//   GET    /friends           the seeded friends, with blockedByMe
//   GET    /stories/feed      without the stories of blocked people
//
// Kept for the session only, like everything the demo server remembers.
// =============================================================================

import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/safety/safety_service.dart';

/// Everyone the demo can name: friends, and the authors of the stories.
Map<int, Map<String, dynamic>> _people() {
  final out = <int, Map<String, dynamic>>{};
  void add(Object? id, Object? person) {
    final key = int.tryParse('$id');
    if (key == null || person is! Map) return;
    out.putIfAbsent(
      key,
      () => {
        'id': key,
        'username': person['username'],
        'displayName': person['displayName'],
        'profilePictureUrl': person['profilePictureUrl'],
      },
    );
  }

  for (final row in DemoSeedData.friends()) {
    final friend = row['friend'] as Map;
    add(friend['id'], friend);
  }
  for (final group in DemoSeedData.storiesFeed()['groups'] as List) {
    add((group as Map)['authorId'], group['author']);
  }
  return out;
}

DemoReply? safetyHandler(DemoCall call) {
  final bucket = DemoState.instance.bucket('safety');
  // Person id to when they were blocked, oldest first.
  final blocked =
      bucket.putIfAbsent('blocked', () => <int, String>{}) as Map<int, String>;
  final reports =
      bucket.putIfAbsent('reports', () => <String, String>{})
          as Map<String, String>;
  final path = call.path;

  if (call.method == 'GET' && path == '/blocks') {
    final people = _people();
    return DemoReply.ok({
      'success': true,
      'blocks': [
        for (final entry in blocked.entries.toList().reversed)
          {
            'user':
                people[entry.key] ??
                {
                  'id': entry.key,
                  'username': 'member${entry.key}',
                  'displayName': null,
                  'profilePictureUrl': null,
                },
            'blockedAt': entry.value,
          },
      ],
    });
  }

  if (call.method == 'POST' && path == '/blocks') {
    final id = int.tryParse('${call.body['userId']}');
    if (id == null) {
      return DemoReply.error(400, 'Say who to block.', code: 'INVALID_BODY');
    }
    blocked.putIfAbsent(id, () => DateTime.now().toUtc().toIso8601String());
    return const DemoReply.ok({'success': true, 'blocked': true});
  }

  if (call.method == 'DELETE' && path.startsWith('/blocks/')) {
    final id = int.tryParse(path.substring('/blocks/'.length));
    if (id == null) {
      return DemoReply.error(400, 'Say who to unblock.', code: 'INVALID_BODY');
    }
    blocked.remove(id);
    return const DemoReply.ok({'success': true, 'blocked': false});
  }

  if (call.method == 'POST' && path == '/reports') {
    final type = '${call.body['targetType']}';
    final target = '${call.body['targetId'] ?? ''}';
    final reason = '${call.body['reason']}';
    final details = call.body['details']?.toString() ?? '';
    if (target.isEmpty ||
        !ReportTargetType.values.any((t) => t.wire == type) ||
        !ReportReason.values.any((r) => r.wire == reason) ||
        details.length > kReportNoteLimit) {
      return DemoReply.error(
        400,
        'Choose what to report and why.',
        code: 'INVALID_BODY',
      );
    }
    final key = '$type:$target';
    final known = reports[key];
    final id = known ?? 'demo-report-${reports.length + 1}';
    reports[key] = id;
    final body = {
      'success': true,
      'report': {'id': id, 'status': 'OPEN'},
    };
    return known == null ? DemoReply.created(body) : DemoReply.ok(body);
  }

  // Keys include the chat kind so matching identifiers cannot share a setting.
  final preferences =
      bucket.putIfAbsent('chatPreferences', () => <String, Map<String, bool>>{})
          as Map<String, Map<String, bool>>;
  final chat = RegExp(
    r'^/(friends|group-chats)/([^/]+)/chat-preferences$',
  ).firstMatch(path);
  if (call.method == 'PUT' && chat != null) {
    final group = chat.group(1) == 'group-chats';
    final id = chat.group(2)!;
    final key = '${chat.group(1)}/$id';
    final rows = group ? DemoSeedData.groupChats() : DemoSeedData.friends();
    if (!rows.any(
      (row) => row[group ? 'id' : 'friendshipId'].toString() == id,
    )) {
      return DemoReply.error(404, 'Chat not found.', code: 'NOT_FOUND');
    }
    const fields = {'archived', 'muted'};
    if (call.body.isEmpty ||
        call.body.entries.any(
          (e) => !fields.contains(e.key) || e.value is! bool,
        )) {
      return DemoReply.error(
        400,
        'Invalid chat preference.',
        code: 'INVALID_BODY',
      );
    }
    final updated = <String, bool>{
      ...?preferences[key],
      ...call.body.cast<String, bool>(),
    };
    preferences[key] = updated;
    return DemoReply.ok({'success': true, ...updated});
  }

  if (call.method == 'GET' && path == '/group-chats') {
    return DemoReply.ok({
      'groups': [
        for (final row in DemoSeedData.groupChats())
          {...row, ...?preferences['group-chats/${row['id']}']},
      ],
    });
  }

  if (call.method == 'GET' && path == '/friends') {
    return DemoReply.ok({
      'friends': [
        for (final row in DemoSeedData.friends())
          {
            ...row,
            ...?preferences['friends/${row['friendshipId']}'],
            'blockedByMe': blocked.containsKey((row['friend'] as Map)['id']),
          },
      ],
    });
  }

  if (call.method == 'GET' && path == '/stories/feed' && blocked.isNotEmpty) {
    final feed = DemoSeedData.storiesFeed();
    return DemoReply.ok({
      ...feed,
      'groups': [
        for (final group in feed['groups'] as List)
          if (!blocked.containsKey((group as Map)['authorId'])) group,
      ],
    });
  }

  return null;
}
