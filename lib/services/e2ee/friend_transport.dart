import 'dart:convert';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/e2ee/e2ee_service.dart';

typedef Packet = Map<String, dynamic>;

/// Plain text never enters this adapter. A missing or disabled endpoint is a
/// failed delivery, never a reason to retry via the normal text endpoint.
abstract interface class FriendTransport {
  Future<String> register(Packet publicDevice);
  Future<Packet> review(String friendship);
  Future<Packet> approve(String friendship, Packet snapshot);
  Future<Packet> claim(String friendship, int peer);
  Future<String> relay(String friendship, String localId, Packet envelope);
}

/// A direct, current server read. Kept separate so an offline relay cannot
/// supply stale cache entries in place of the member's visible history.
abstract interface class FriendHistorySource {
  Future<List<Packet>> recentPrivateRows(String friendship, int peer);
}

class FriendApi implements FriendTransport, FriendHistorySource {
  FriendApi(this.client);
  final ApiClient client;

  Packet _body(int status, String raw) {
    if (status != 200 && status != 201) throw E2eeException('CHAT_UNAVAILABLE');
    final response = jsonDecode(raw);
    if (response is! Packet || response['success'] != true) {
      throw E2eeException('CHAT_UNAVAILABLE');
    }
    return response;
  }

  @override
  Future<List<Packet>> recentPrivateRows(String friendship, int peer) async {
    final r = await client.get(
      '/friends/chat/${Uri.encodeComponent(friendship)}/messages?limit=50',
    );
    final page = _body(r.statusCode, r.body);
    final rows = page['messages'];
    if (r.statusCode != 200 ||
        page['friend'] is! Packet ||
        page['friend']['id'] != peer ||
        page['encryptionRequired'] != true ||
        page['encryptionPending'] != false ||
        !page.containsKey('disappearAfterSeconds') ||
        page['disappearAfterSeconds'] != null ||
        rows is! List ||
        rows.length > 50 ||
        rows.any((row) => row is! Packet)) {
      throw E2eeException('HISTORY_UNAVAILABLE');
    }
    return rows.cast<Packet>();
  }

  @override
  Future<String> register(Packet publicDevice) async {
    final r = await client.post('/e2ee/devices', publicDevice);
    return _body(r.statusCode, r.body)['data']['deviceId'] as String;
  }

  String _path(String friendship) =>
      '/e2ee/friendships/${Uri.encodeComponent(friendship)}';

  @override
  Future<Packet> review(String friendship) async {
    final r = await client.get(_path(friendship));
    return _body(r.statusCode, r.body)['data'] as Packet;
  }

  @override
  Future<Packet> approve(String friendship, Packet snapshot) async {
    final r = await client.post(_path(friendship), snapshot);
    return _body(r.statusCode, r.body)['data'] as Packet;
  }

  @override
  Future<Packet> claim(String friendship, int peer) async {
    final r = await client.get(
      '/e2ee/keys/$peer?friendshipId=${Uri.encodeQueryComponent(friendship)}',
    );
    return _body(r.statusCode, r.body)['data'] as Packet;
  }

  @override
  Future<String> relay(
    String friendship,
    String localId,
    Packet envelope,
  ) async {
    final r = await client.post(
      '/friends/chat/${Uri.encodeComponent(friendship)}/messages',
      {'localId': localId, 'e2ee': envelope},
    );
    final result = _body(r.statusCode, r.body);
    if (result['encrypted'] != true ||
        result['friendshipId'] != friendship ||
        result['localId'] != localId ||
        result['id'] is! String ||
        (result['id'] as String).trim().isEmpty) {
      throw E2eeException('CHAT_UNCONFIRMED');
    }
    return result['id'] as String;
  }
}
