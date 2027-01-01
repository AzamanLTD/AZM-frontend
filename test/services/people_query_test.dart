import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/friend_service.dart';
import 'package:azaman/services/recipient_discovery_service.dart';
import 'package:azaman/utils/people_query.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _Directory extends ApiClient {
  final calls = <String>[];
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    calls.add(endpoint);
    return http.Response('{"users":[]}', 200);
  }
}

void main() {
  test(
    'friend and recipient searches keep emails and malformed queries off the wire',
    () async {
      final api = _Directory();
      final people = FriendService.forTesting(api);
      final recipients = RecipientDiscoveryService(api: api);
      for (final text in [
        'ama@example.com',
        '  @ama@example.com',
        'a@b',
        'amy&extra=yes',
        'bob?',
        'x',
        '@@ama',
        'o#tag',
      ]) {
        expect(await people.searchUsers(text, 'token'), isEmpty);
        expect((await recipients.searchDirectory(text)).results, isEmpty);
      }
      expect(api.calls, isEmpty);
      await people.searchUsers(' @ama_name ', 'token');
      await recipients.searchDirectory('AZM-123456789');
      expect(api.calls, [
        '/friends/search?q=%40ama_name',
        '/friends/search?q=AZM-123456789',
      ]);
    },
  );
  test(
    'a numeric profile link stays a handle, ordinary ID lookup stays an ID',
    () {
      expect(
        peopleQuery('123456789', handleOnly: true),
        '/friends/search?q=%40123456789',
      );
      expect(
        peopleQuery('@123456789', handleOnly: true),
        '/friends/search?q=%40123456789',
      );
      expect(peopleQuery('123456789'), '/friends/search?q=123456789');
      expect(peopleQuery('ama@example.com', handleOnly: true), isNull);
      expect(peopleQuery('kofi', handleOnly: true), '/friends/search?q=kofi');
    },
  );
}
