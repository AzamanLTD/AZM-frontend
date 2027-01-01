// The people of the Chat bar.
//
//   * An answer to somebody who asks shows as done only when the server said
//     yes; what went wrong is said on that person's own row.
//   * A row that came as a live event is answered with its own id.
//   * What could not be read is never shown as "nobody".
//   * Who is online stands first; a tap opens the chat.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/widgets/chat/people_sheet.dart';

class _People extends FriendProvider {
  _People(super.ref) {
    isLoading = false;
  }

  final answers = <(String, bool)>[];
  Completer<void> answer = Completer<void>();
  bool read = true;

  @override
  bool get friendsRead => read;
  @override
  Future<void> fetchFriends() async {}
  @override
  Future<void> fetchPendingRequests() async {}
  @override
  Future<void> fetchUnreadCount() async {}
  @override
  Future<void> answerRequest(String id, {required bool accept}) async {
    answers.add((id, accept));
    await answer.future;
    pendingRequests.removeWhere((r) => FriendProvider.requestIdOf(r) == id);
    notifyListeners();
  }
}

Map<String, dynamic> _friend(String id, String name, {bool online = false}) => {
  'friendshipId': id,
  'friend': {'id': id.hashCode, 'username': name, 'isOnline': online},
};

Future<_People> _pump(
  WidgetTester tester,
  void Function(_People p) set, {
  ValueChanged<void Function(BuildContext)>? onOpen,
}) async {
  tester.view.physicalSize = const Size(390, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late _People people;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        friendProvider.overrideWith((ref) {
          people = _People(ref);
          set(people);
          return people;
        }),
      ],
      child: MaterialApp(
        home: Scaffold(body: PeopleSheet(onOpen: onOpen ?? (_) {})),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return people;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'the People shortcuts have the same continuous corners as avatars',
    (tester) async {
      await _pump(tester, (_) {});
      for (final action in ['find', 'scan']) {
        final button = find.byKey(ValueKey('people-$action'));
        final box = tester.widget<Container>(
          find.descendant(of: button, matching: find.byType(Container)).first,
        );
        final shape = (box.decoration! as ShapeDecoration).shape;
        expect(shape, isA<ContinuousRectangleBorder>());
        expect(
          (shape as ContinuousRectangleBorder).borderRadius,
          BorderRadius.circular(39),
        );
        expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      }
    },
  );
  testWidgets('Accept waits for the server and is asked once', (tester) async {
    final people = await _pump(
      tester,
      (p) => p.pendingRequests = [
        {
          'id': 'r1',
          'requester': {'id': 7, 'username': 'ama'},
          'message': 'We met at the shop',
        },
      ],
    );
    expect(find.text('Asking to connect'), findsOneWidget);
    expect(find.text('We met at the shop'), findsOneWidget);

    await tester.tap(find.text('Accept'));
    await tester.pump();
    await tester.tap(find.text('Accept'), warnIfMissed: false);
    await tester.pump();
    expect(people.answers, [('r1', true)]);
    expect(find.text('ama'), findsOneWidget, reason: 'not confirmed yet');

    people.answer.complete();
    await tester.pumpAndSettle();
    expect(find.text('ama'), findsNothing);
    expect(find.text('Asking to connect'), findsNothing);
  });

  testWidgets('a refusal is said on the row, and may be tried again', (
    tester,
  ) async {
    // As a live event brings it: the id is under another name.
    final people = await _pump(
      tester,
      (p) => p.pendingRequests = [
        {
          'friendshipId': 'live9',
          'requester': {'id': 7, 'username': 'ama'},
        },
      ],
    );
    await tester.tap(find.text('Not now'));
    await tester.pump();
    people.answer.completeError(Exception('This request was taken back.'));
    await tester.pumpAndSettle();
    expect(people.answers, [('live9', false)]);
    final row = find.byKey(const ValueKey('people-asking-live9'));
    expect(row, findsOneWidget);
    expect(
      find.descendant(
        of: row,
        matching: find.text('This request was taken back.'),
      ),
      findsOneWidget,
    );

    people.answer = Completer<void>()..complete();
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(row, findsNothing);
  });

  testWidgets('unread is not the same as nobody', (tester) async {
    await _pump(tester, (p) {
      p.read = false;
      p.friendsFailed = true;
      p.pendingRequestsFailed = true;
    });
    expect(find.text('Your people could not be read.'), findsOneWidget);
    expect(find.text('Requests could not be read'), findsOneWidget);
    expect(find.textContaining('Nobody yet'), findsNothing);
    expect(find.text('Try again'), findsNWidgets(2));
  });

  testWidgets('nobody yet says what to do', (tester) async {
    await _pump(tester, (_) {});
    expect(find.textContaining('Nobody yet'), findsOneWidget);
  });

  testWidgets('online first, then by name; a tap leaves for the chat', (
    tester,
  ) async {
    final left = <void Function(BuildContext)>[];
    await _pump(
      tester,
      (p) => p.friends = [
        _friend('f1', 'zed'),
        _friend('f2', 'bea'),
        _friend('f3', 'yaw', online: true),
      ],
      onOpen: left.add,
    );
    double y(String name) => tester.getTopLeft(find.text(name)).dy;
    expect(y('yaw'), lessThan(y('bea')));
    expect(y('bea'), lessThan(y('zed')));
    await tester.tap(find.byKey(const ValueKey('people-friend-f2')));
    expect(left, hasLength(1));
    for (final way in ['find', 'scan']) {
      await tester.tap(find.byKey(ValueKey('people-$way')));
    }
    expect(left, hasLength(3));
  });
}
