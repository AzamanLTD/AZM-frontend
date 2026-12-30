import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/data/demo_interceptor.dart';
import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/services/chat_profile_service.dart';

void main() {
  test('every demo thread has a profile the screen can read', () {
    for (final f in DemoSeedData.friends()) {
      final id = '${f['friendshipId']}';
      final body = DemoSeedData.friendProfile(id);
      final parsed = ChatProfileResponse.fromJson(
        body['profile'] as Map<String, dynamic>,
      );
      expect(parsed.friend.username, (f['friend'] as Map)['username']);
      expect(parsed.friendshipId, id);
    }
  });

  test('the demo server answers the profile route', () {
    final res = DemoInterceptor.tryGet('/friends/101/profile');
    expect(res, isNotNull);
    final body = jsonDecode(res!.body) as Map<String, dynamic>;
    expect(body['profile'], isNotNull);
  });

  test(
    'shared files return the same list contract without inventing downloads',
    () {
      for (final section in ['media', 'docs-links']) {
        final res = DemoInterceptor.tryGet('/friends/101/$section?limit=50')!;
        final body = jsonDecode(res.body);
        expect(body['success'], isTrue);
        expect(body['hasMore'], isFalse);
        expect(body['nextCursor'], isNull);
        final rows = (body['items'] as List).map(
          (row) => VaultItem.fromJson(row),
        );
        expect(body['count'], rows.length);
        if (section == 'media') {
          expect(rows, isEmpty);
        } else {
          expect(rows.first.friendshipId, '101');
          expect(rows.first.type, 'LINK');
          expect(Uri.parse(rows.first.content!).scheme, 'https');
        }
      }
    },
  );

  test('an unknown friendship is not invented', () {
    expect(DemoSeedData.friendProfile('999').containsKey('profile'), isFalse);
  });
}
