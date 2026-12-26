// Close friends: a tick moves only when the server kept it, nobody jumps under
// the finger, and the choice for one story is offered only where it is kept.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/close_friends_provider.dart';
import 'package:azaman/screens/close_friends_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/stories/story_audience.dart';

import '../support/chat_server_fake.dart' show useSecureStorage;

class _Server {
  _Server(this.close, {this.forStories = true, this.rule = 'FRIENDS'});

  final Set<int> close;
  final bool forStories;
  final String rule;
  bool refuses = false;
  Completer<void>? hold;
  final asked = <String>[];

  ApiClient get api => ApiClient(
    client: MockClient((request) async {
      http.Response json(Object? body, [int status = 200]) =>
          http.Response(jsonEncode(body), status);
      final path = request.url.path;
      if (path.endsWith('/privacy-choices')) {
        return json({
          'success': true,
          'data': {
            'lastSeen': 'FRIENDS',
            'readMarks': true,
            'friendRequests': 'EVERYONE',
            'groupAdds': 'EVERYONE',
            'stories': rule,
          },
        });
      }
      if (request.method == 'GET') {
        return json({
          'success': true,
          'data': [
            for (final id in close) {'id': id},
          ],
          if (forStories) 'forStories': true,
        });
      }
      asked.add('${request.method} ${path.split('/').last} ${request.body}');
      if (hold != null) await hold!.future;
      if (refuses) return json({'message': 'No'}, 500);
      request.method == 'POST'
          ? close.add((jsonDecode(request.body) as Map)['friendId'] as int)
          : close.remove(int.parse(path.split('/').last));
      return json({'success': true});
    }),
  );
}

const _friends = [
  {'id': 1, 'displayName': 'Ama Serwaa', 'username': 'ama'},
  {'id': 2, 'displayName': 'Kofi Mensah', 'username': 'kofi'},
  {'id': 3, 'displayName': 'Efua Boateng', 'username': 'efua'},
];

Future<void> _pump(WidgetTester tester, _Server server, Widget home) async {
  tester.view
    ..physicalSize = const Size(390, 844)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(server.api),
        currentUserProvider.overrideWith(
          (ref) => Stream.value(
            User(
              id: '7',
              username: 'me',
              email: '',
              token: 't',
              role: 'USER',
              availableBalance: 0,
            ),
          ),
        ),
        friendsToChooseProvider.overrideWith((_) async => _friends),
      ],
      child: MaterialApp(home: home),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Finder _row(int id) => find.byKey(ValueKey('close-$id'));

bool _ticked(WidgetTester tester, int id) => tester
    .widget<Semantics>(
      find
          .descendant(
            of: _row(id),
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.checked != null,
            ),
          )
          .first,
    )
    .properties
    .checked!;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    useSecureStorage({});
  });

  testWidgets('everybody is on one list, the chosen ones first', (
    tester,
  ) async {
    final server = _Server({3});
    await _pump(tester, server, const CloseFriendsScreen());
    expect(
      tester.getTopLeft(_row(3)).dy,
      lessThan(tester.getTopLeft(_row(1)).dy),
    );
    expect(
      [
        for (final id in [1, 2, 3]) _ticked(tester, id),
      ],
      [false, false, true],
    );
    expect(find.textContaining('1 person.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'kof');
    await tester.pump();
    expect(_row(2), findsOneWidget);
    expect(_row(1), findsNothing);
  });

  testWidgets('a tick waits for the server, and nobody moves', (tester) async {
    final server = _Server({3})..hold = Completer();
    await _pump(tester, server, const CloseFriendsScreen());
    final at = tester.getTopLeft(_row(2));
    await tester.tap(_row(2));
    await tester.pump();
    expect(_ticked(tester, 2), isFalse);
    await tester.tap(_row(2), warnIfMissed: false);
    server.hold!.complete();
    await _settle(tester);
    expect(server.asked, ['POST close-friends {"friendId":2}']);
    expect(_ticked(tester, 2), isTrue);
    expect(tester.getTopLeft(_row(2)), at);
    expect(find.textContaining('2 people.'), findsOneWidget);

    await tester.tap(_row(3));
    await _settle(tester);
    expect(_ticked(tester, 3), isFalse);
    expect(server.close, {2});
  });

  testWidgets('a change that was not kept is said on its row', (tester) async {
    final server = _Server({3})..refuses = true;
    await _pump(tester, server, const CloseFriendsScreen());
    await tester.tap(_row(3));
    await _settle(tester);
    expect(_ticked(tester, 3), isTrue);
    expect(find.text('Not saved. Still on the list.'), findsOneWidget);
    server.refuses = false;
    await tester.tap(_row(3));
    await _settle(tester);
    expect(find.textContaining('Not saved'), findsNothing);
    expect(_ticked(tester, 3), isFalse);
  });

  group('while posting', () {
    late bool closeOnly;
    Widget host() {
      closeOnly = false;
      return Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: StatefulBuilder(
            builder: (_, setState) => StoryAudiencePill(
              closeOnly: closeOnly,
              onChanged: (on) => setState(() => closeOnly = on),
            ),
          ),
        ),
      );
    }

    final pill = find.byKey(const ValueKey('story-audience'));
    Finder choice(String id) => find.byKey(ValueKey('story-audience-$id'));

    testWidgets('all friends unless close friends are picked', (tester) async {
      await _pump(tester, _Server({1, 3}), host());
      expect(find.text('All friends'), findsOneWidget);
      await tester.tap(pill);
      await _settle(tester);
      expect(find.text('2 people'), findsOneWidget);
      await tester.tap(choice('close'));
      await _settle(tester);
      expect(closeOnly, isTrue);
      expect(find.text('Close friends'), findsOneWidget);
      expect(find.text('Who sees this story?'), findsNothing);
    });

    testWidgets('a server that would show it to all offers no choice', (
      tester,
    ) async {
      await _pump(tester, _Server({1}, forStories: false), host());
      expect(pill, findsNothing);
    });

    testWidgets('with nobody on the list, the list comes first', (
      tester,
    ) async {
      final server = _Server({});
      await _pump(tester, server, host());
      await tester.tap(pill);
      await _settle(tester);
      await tester.tap(choice('close'));
      await _settle(tester);
      expect(closeOnly, isFalse);
      expect(find.byType(CloseFriendsScreen), findsOneWidget);
      await tester.tap(_row(2));
      await _settle(tester);
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(server.close, {2});
      expect(closeOnly, isTrue);
    });

    testWidgets('the choice for all stories rules, and is said', (
      tester,
    ) async {
      await _pump(tester, _Server({1}, rule: 'NOBODY'), host());
      expect(find.text('Nobody'), findsOneWidget);
      await tester.tap(pill);
      await _settle(tester);
      expect(choice('all'), findsNothing);
      expect(choice('close'), findsNothing);
      expect(choice('privacy'), findsOneWidget);
    });
  });
}
