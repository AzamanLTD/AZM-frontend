// People search → profiles: the friendship mapping the search rows use, and
// the public profile a stranger opens on.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/screens/person_profile_screen.dart';
import 'package:azaman/widgets/inbox/search_friendship.dart';

import '../support/chat_server_fake.dart' show SignedInMember, me;

void main() {
  group('searchFriendshipState reads what the backend sends', () {
    test('an accepted friendship is Friends (it used to show Add)', () {
      expect(
        searchFriendshipState({'id': 1, 'friendshipStatus': 'ACCEPTED'}),
        SearchFriendship.friends,
      );
    });
    test('a pending request I sent is Request sent', () {
      expect(
        searchFriendshipState({
          'friendshipStatus': 'PENDING',
          'isFriendRequestSender': true,
        }),
        SearchFriendship.requestSent,
      );
    });
    test('a pending request they sent is Requested you', () {
      expect(
        searchFriendshipState({
          'friendshipStatus': 'PENDING',
          'isFriendRequestSender': false,
        }),
        SearchFriendship.requestedYou,
      );
    });
    test('blocked is unavailable; nothing is none', () {
      expect(
        searchFriendshipState({'friendshipStatus': 'BLOCKED'}),
        SearchFriendship.unavailable,
      );
      expect(searchFriendshipState({'id': 2}), SearchFriendship.none);
    });
    test('the local flag set right after sending still counts', () {
      expect(
        searchFriendshipState({'requestSent': true}),
        SearchFriendship.requestSent,
      );
    });
  });

  group('PublicProfile', () {
    PublicProfile read(Object? friendship) => PublicProfile.fromJson({
      'id': 7,
      'username': 'esi',
      'bio': '  Sells kente ',
      'isVerified': true,
      'memberSince': '2026-01-10T00:00:00Z',
    }, friendship: friendship);

    test('reads the person and what stands between the two', () {
      final p = read({'id': 'f1', 'status': 'PENDING', 'sentByMe': false});
      expect(p.username, 'esi');
      expect(p.bio, 'Sells kente');
      expect(p.friendship, (id: 'f1', friends: false, sentByMe: false));
      expect(
        read({'id': 'f1', 'status': 'ACCEPTED', 'sentByMe': true}).friendship,
        (id: 'f1', friends: true, sentByMe: true),
      );
      expect(read(null).friendship, isNull);
    });
    test('an empty bio is no bio', () {
      expect(
        PublicProfile.fromJson({'id': 1, 'username': 'a', 'bio': ' '}).bio,
        isNull,
      );
    });
  });

  late _Answers people;
  setUp(() => people = _Answers());

  Future<void> pumpPerson(
    WidgetTester tester, {
    PersonTie? tie,
    PublicProfileLoader? loader,
    int id = 8,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          friendProvider.overrideWith((ref) => _People(ref, people)),
          authProvider.overrideWith((ref) => SignedInMember()),
        ],
        child: MaterialApp(
          home: PersonProfileScreen(
            userId: id,
            username: 'esi',
            loader:
                loader ??
                (_) async => PublicProfile(
                  id: id,
                  username: 'esi',
                  isVerified: true,
                  bio: 'Sells kente',
                  friendship: people.answered == true
                      ? (id: tie!.id, friends: true, sentByMe: false)
                      : people.asked != null
                      ? (id: 'f9', friends: false, sentByMe: true)
                      : people.answered == false
                      ? null
                      : tie,
                ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Finder key(String k) => find.byKey(ValueKey(k));
  Future<void> tap(WidgetTester tester, String k) async {
    await tester.tap(key(k));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
  }

  testWidgets('a stranger: Add friend asks once, then waits for the answer', (
    tester,
  ) async {
    await pumpPerson(tester);
    expect(find.text('@esi'), findsOneWidget);
    expect(find.text('Sells kente'), findsOneWidget);
    // What somebody traded is nobody else's business.
    expect(find.text('Trades'), findsNothing);
    await tap(tester, 'person-add-friend');
    await tester.enterText(find.byType(TextField), 'We met at church');
    await tap(tester, 'add-friend-send');
    expect(people.asked, (8, 'We met at church'));
    expect(find.text('Request sent'), findsOneWidget);
    expect(key('person-add-friend'), findsNothing);
  });

  testWidgets('a refused request says why and stays open', (tester) async {
    people.refuse = true;
    await pumpPerson(tester);
    await tap(tester, 'person-add-friend');
    await tap(tester, 'add-friend-send');
    expect(find.text('Not now.'), findsOneWidget);
    expect(key('add-friend-send'), findsOneWidget);
    expect(find.text('Request sent'), findsNothing);
  });

  testWidgets('someone who asked first can be answered here', (tester) async {
    const tie = (id: 'f1', friends: false, sentByMe: false);
    await pumpPerson(tester, tie: tie);
    expect(key('person-decline'), findsOneWidget);
    await tap(tester, 'person-accept');
    expect(people.answeredId, 'f1');
    expect(key('person-message'), findsOneWidget);
    expect(key('person-accept'), findsNothing);
  });

  testWidgets('declining puts the page back to Add friend', (tester) async {
    await pumpPerson(tester, tie: (id: 'f1', friends: false, sentByMe: false));
    await tap(tester, 'person-decline');
    expect(key('person-add-friend'), findsOneWidget);
  });

  testWidgets('my own page offers me nothing to do', (tester) async {
    await pumpPerson(tester, id: me);
    expect(find.text('Sells kente'), findsOneWidget);
    expect(key('person-add-friend'), findsNothing);
  });

  testWidgets('a failed load says so and can retry', (tester) async {
    var calls = 0;
    await pumpPerson(
      tester,
      loader: (id) async {
        calls++;
        throw Exception('nope');
      },
    );
    expect(find.text('Could not load this profile.'), findsOneWidget);
    expect(key('person-add-friend'), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(calls, 2);
  });
}

/// What the page asked of the server, and how the server takes it.
class _Answers {
  (int, String)? asked;
  bool? answered;
  String? answeredId;
  bool refuse = false;
}

class _People extends FriendProvider {
  _People(super.ref, this.said);

  final _Answers said;

  @override
  Future<bool> sendRequest(int addresseeId, String message) async {
    if (said.refuse) {
      error = 'Not now.';
      return false;
    }
    said.asked = (addresseeId, message);
    return true;
  }

  @override
  Future<void> answerRequest(String id, {required bool accept}) async {
    said.answeredId = id;
    said.answered = accept;
  }
}
