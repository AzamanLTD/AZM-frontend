// =============================================================================
// Whether somebody is here, or when they last were.
//
// GET /api/users/:id/status says it once, `user_online` and `user_offline` keep
// it true while a chat is open. Somebody who hides it, or a server that cannot
// say, leaves nothing to show; the words are then left out, never guessed.
// =============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';

/// [lastSeen] is null while they are here and when they do not show it.
typedef Presence = ({bool online, DateTime? lastSeen});

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// 'Last seen today at 9:41 am', 'Last seen yesterday at…', 'Last seen on 3
/// May'. Both times are read on the phone's clock.
String lastSeenWords(DateTime seen, DateTime now) {
  final at = seen.toLocal();
  final hour = at.hour % 12 == 0 ? 12 : at.hour % 12;
  final time =
      '$hour:${'${at.minute}'.padLeft(2, '0')} ${at.hour < 12 ? 'am' : 'pm'}';
  final days = DateTime(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime(at.year, at.month, at.day)).inHours;
  if (days < 12) return 'Last seen today at $time';
  if (days < 36) return 'Last seen yesterday at $time';
  final year = at.year == now.year ? '' : ' ${at.year}';
  return 'Last seen on ${at.day} ${_months[at.month - 1]}$year';
}

/// What to write under a name, or null when there is nothing to say.
String? presenceWords(Presence? presence, DateTime now) => switch (presence) {
  (online: true, lastSeen: _) => 'Online',
  (online: false, lastSeen: final DateTime seen) => lastSeenWords(seen, now),
  _ => null,
};

/// One person by their id, for as long as something shows it.
final presenceProvider = StateNotifierProvider.autoDispose
    .family<PresenceNotifier, Presence?, int>(
      (ref, userId) => PresenceNotifier(ref.watch(apiClientProvider), userId),
    );

class PresenceNotifier extends StateNotifier<Presence?> {
  PresenceNotifier(this._api, this._userId) : super(null) {
    if (_userId <= 0) return;
    SocketService.instance.socketChanges.addListener(_listen);
    _listen();
  }

  final ApiClient _api;
  final int _userId;
  final _stop = <void Function()>[];

  /// Counts live events, so an answer that left before one is not put over it.
  int _heard = 0;

  void _listen() {
    _quiet();
    _read();
    final socket = SocketService.instance.rawSocket;
    if (socket == null) return;
    void on(String event, void Function(DateTime? at) then) {
      _stop.add(
        socket.on(event, (data) {
          if (!mounted || data is! Map || '${data['userId']}' != '$_userId') {
            return;
          }
          _heard++;
          then(DateTime.tryParse('${data['lastSeenAt']}'));
        }),
      );
    }

    on('user_online', (_) => state = (online: true, lastSeen: null));
    on('user_offline', (at) => state = (online: false, lastSeen: at));
    // What was missed while the line was down.
    _stop.add(socket.on('connect', (_) => _read()));
  }

  Future<void> _read() async {
    final heard = _heard;
    try {
      final res = await _api.get('/users/$_userId/status');
      final body = jsonDecode(res.body);
      if (!mounted || heard != _heard || body is! Map) return;
      final online = body['isOnline'] == true;
      state = (
        online: online,
        lastSeen: online ? null : DateTime.tryParse('${body['lastSeenAt']}'),
      );
    } catch (_) {
      // Nothing is known, so nothing is shown.
    }
  }

  void _quiet() {
    for (final stop in _stop) {
      stop();
    }
    _stop.clear();
  }

  @override
  void dispose() {
    SocketService.instance.socketChanges.removeListener(_listen);
    _quiet();
    super.dispose();
  }
}
