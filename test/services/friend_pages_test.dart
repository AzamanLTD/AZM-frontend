// Every friend is read, however many pages the server needs.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/friend_service.dart';

import '../support/secure_storage_stub.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'pages are joined, a chat that moved between them is told once',
    () async {
      SharedPreferences.setMockInitialValues({});
      stubSecureStorage();
      final asked = <Map<String, String>>[];
      final pages = [
        {
          'friends': [
            {'friendshipId': 'a'},
            {'friendshipId': 'b'},
          ],
          'hasMore': true,
          'nextCursor': 'b',
        },
        {
          'friends': [
            {'friendshipId': 'b'},
            {'friendshipId': 'c'},
          ],
          'hasMore': false,
          'nextCursor': null,
        },
      ];
      final service = FriendService.forTesting(
        ApiClient(
          client: MockClient((request) async {
            asked.add(request.url.queryParameters);
            return http.Response(jsonEncode(pages[asked.length - 1]), 200);
          }),
        ),
      );
      final friends = await service.getFriends('tok');
      expect(friends.map((f) => f['friendshipId']), ['a', 'b', 'c']);
      expect(asked, [
        {'limit': '100'},
        {'limit': '100', 'cursor': 'b'},
      ]);
    },
  );
}
