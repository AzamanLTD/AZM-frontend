// The contacts screen: nothing is checked until the user asks, and what a
// match offers follows the friendship.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/screens/contacts_screen.dart';
import 'package:azaman/services/contact_service.dart';
import 'package:azaman/widgets/inbox/search_friendship.dart';
import 'package:azaman/widgets/team_badge.dart';

const _stranger = MatchedContact(
  azamanId: 'AZM-000000042',
  displayName: 'Ama Boateng',
);
const _friend = MatchedContact(
  azamanId: 'AZM-000000042',
  displayName: 'Ama Boateng',
  standing: SearchFriendship.friends,
  friendshipId: 'f-1',
  friendId: 42,
  username: 'ama',
);

class _FakeService implements ContactService {
  _FakeService(
    this.result, {
    this.action,
    this.ownVerified,
    this.recent = const [],
  });

  final ContactDiscoveryResult result;
  final FriendActionResult? action;
  bool? ownVerified;
  final List<RecentContact> recent;
  Completer<ContactDiscoveryResult>? pending;
  int scans = 0;
  @override
  Future<ContactDiscoveryResult> discoverAddressBook({
    required bool Function() stillWanted,
    String defaultDialCode = kDefaultDialCode,
  }) async {
    scans++;
    return result;
  }

  int picks = 0;
  int requests = 0;
  final List<String> typed = [];

  @override
  Future<List<RecentContact>> getRecent() async => recent;

  @override
  Future<bool?> ownNumberVerified() async => ownVerified;

  @override
  Future<ContactDiscoveryResult> discoverExistingMembers({
    String defaultDialCode = kDefaultDialCode,
  }) async {
    picks++;
    return result;
  }

  @override
  Future<ContactDiscoveryResult> discoverTypedNumber(
    String raw, {
    String defaultDialCode = kDefaultDialCode,
  }) async {
    typed.add(raw);
    if (pending != null) return pending!.future;
    return result;
  }

  @override
  Future<FriendActionResult> requestFriend(MatchedContact person) async {
    requests++;
    return action!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ContactDiscoveryResult _found(MatchedContact m) =>
    ContactDiscoveryResult(status: ContactDiscoveryStatus.ok, matches: [m]);

void main() {
  final opened = <String>[];

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> pump(
    WidgetTester tester,
    _FakeService service, {
    Future<void> Function()? verifyNumber,
  }) async {
    SharedPreferences.setMockInitialValues({});
    opened.clear();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: ContactsScreen(
            service: service,
            verifyNumber: (_) async => verifyNumber?.call(),
            openChat:
                (
                  _, {
                  required friendshipId,
                  required username,
                  required friendId,
                }) => opened.add('$friendshipId/$username/$friendId'),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> choose(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('contacts-choose')));
    await settle(tester);
  }

  testWidgets('opening the screen checks nothing', (tester) async {
    final service = _FakeService(_found(_stranger));
    await pump(tester, service);
    expect(service.picks, 0);
    expect(service.scans, 0);
    expect(service.typed, isEmpty);
    expect(find.text('On Azaman'), findsNothing);
  });

  testWidgets('checking all contacts requires consent each time', (
    tester,
  ) async {
    final service = _FakeService(_found(_friend));
    await pump(tester, service);
    final all = find.byKey(const Key('contacts-all'));
    await tester.tap(all);
    await tester.pumpAndSettle();
    expect(service.scans, 0);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(service.scans, 0);
    await tester.tap(all);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contacts-confirm-all')));
    await tester.pumpAndSettle();
    expect(service.scans, 1);
    expect(service.picks, 0);
    expect(find.byTooltip('Chat with Ama Boateng'), findsOneWidget);
    await tester.tap(all);
    await tester.pumpAndSettle();
    expect(service.scans, 1);
    expect(find.text('Check numbers once'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('an accepted friend opens their chat', (tester) async {
    await pump(tester, _FakeService(_found(_friend)));
    await choose(tester);
    expect(find.text('Add friend'), findsNothing);
    await tester.tap(find.byTooltip('Chat with Ama Boateng'));
    expect(opened, ['f-1/ama/42']);
  });

  testWidgets('someone from Azaman is marked, found by number or recent', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(
      tester,
      _FakeService(
        _found(
          const MatchedContact(
            azamanId: 'AZM-000000042',
            displayName: 'Ama Serwaa Boateng Mensah',
            badge: TeamBadge.dev,
          ),
        ),
        recent: [
          RecentContact(
            friendshipId: 'f-2',
            userId: '43',
            username: 'esi',
            updatedAt: DateTime(2026, 12, 1),
            badge: TeamBadge.admin,
          ),
        ],
      ),
    );
    expect(find.text('Admin'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Chat with esi, Azaman admin'),
      findsOneWidget,
    );
    await choose(tester);
    await tester.scrollUntilVisible(
      find.text('Dev'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Dev'), findsOneWidget);
    expect(find.text('Ama Serwaa Boateng Mensah'), findsOneWidget);
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('a stranger gets a request, never a chat', (tester) async {
    final service = _FakeService(
      _found(_stranger),
      action: FriendActionResult.done(
        _stranger.withStanding(SearchFriendship.requestSent),
      ),
    );
    await pump(tester, service);
    await choose(tester);
    expect(find.byTooltip('Chat with Ama Boateng'), findsNothing);
    await tester.tap(find.text('Add friend'));
    await settle(tester);
    expect(service.requests, 1);
    expect(find.text('Request sent'), findsOneWidget);
    expect(opened, isEmpty);
  });

  testWidgets('a refused request is not shown as sent', (tester) async {
    await pump(
      tester,
      _FakeService(
        _found(_stranger),
        action: const FriendActionResult.failed('Unable to send.'),
      ),
    );
    await choose(tester);
    await tester.tap(find.text('Add friend'));
    await settle(tester);
    expect(find.text('Request sent'), findsNothing);
    expect(find.text('Add friend'), findsOneWidget);
    expect(find.text('Unable to send.'), findsOneWidget);
  });

  testWidgets('editing a number hides its match and rejects a late result', (
    t,
  ) async {
    final service = _FakeService(_found(_friend));
    await pump(t, service);
    await t.tap(find.byKey(const Key('contacts-type')));
    await settle(t);
    final phone = find.byKey(const Key('contacts-number'));
    final check = find.byKey(const Key('contacts-check'));
    await t.enterText(phone, '0244123456');
    await t.tap(check);
    await settle(t);
    expect(find.text('Ama Boateng'), findsOneWidget);
    await t.enterText(phone, '0244123457');
    await t.pump();
    expect(find.text('Ama Boateng'), findsNothing);
    service.pending = Completer<ContactDiscoveryResult>();
    await t.tap(check);
    await t.pump();
    await t.enterText(phone, '0244123458');
    service.pending!.complete(_found(_friend));
    await settle(t);
    expect(find.text('Ama Boateng'), findsNothing);
    expect(service.typed, ['0244123456', '0244123457']);
    expect(opened, isEmpty);
  });

  testWidgets('a typed number is checked on its own', (tester) async {
    final service = _FakeService(
      const ContactDiscoveryResult(status: ContactDiscoveryStatus.ok),
    );
    await pump(tester, service);
    await tester.tap(find.byKey(const Key('contacts-type')));
    await settle(tester);
    await tester.enterText(
      find.byKey(const Key('contacts-number')),
      '0244123456',
    );
    await tester.tap(find.byKey(const Key('contacts-check')));
    await settle(tester);
    expect(service.typed, ['0244123456']);
    expect(service.picks, 0);
    expect(
      find.textContaining('We could not find that person'),
      findsOneWidget,
    );
  });

  testWidgets("a picked person shows this phone's name beside Azaman's", (
    tester,
  ) async {
    await pump(
      tester,
      _FakeService(
        const ContactDiscoveryResult(
          status: ContactDiscoveryStatus.ok,
          matches: [_stranger],
          savedName: 'Ama Work',
        ),
      ),
    );
    await choose(tester);
    expect(find.text('Ama Boateng'), findsOneWidget);
    expect(find.text('Saved on your phone as Ama Work'), findsOneWidget);
  });

  testWidgets('the same name is not said twice, nor for a typed number', (
    tester,
  ) async {
    await pump(
      tester,
      _FakeService(
        const ContactDiscoveryResult(
          status: ContactDiscoveryStatus.ok,
          matches: [_stranger],
          savedName: 'ama boateng',
        ),
      ),
    );
    await choose(tester);
    expect(find.text('Ama Boateng'), findsOneWidget);
    expect(find.textContaining('Saved on your phone'), findsNothing);

    await pump(tester, _FakeService(_found(_stranger)));
    await choose(tester);
    expect(find.textContaining('Saved on your phone'), findsNothing);
  });

  testWidgets('an unverified number can be verified from here', (tester) async {
    final service = _FakeService(_found(_stranger), ownVerified: false);
    await pump(
      tester,
      service,
      verifyNumber: () async => service.ownVerified = true,
    );
    expect(find.text('People cannot find you by number yet'), findsOneWidget);
    await tester.tap(find.byKey(const Key('contacts-verify-own')));
    await settle(tester);
    // Gone because the server was asked again, not because the page opened.
    expect(find.text('People cannot find you by number yet'), findsNothing);
  });

  testWidgets('leaving without verifying changes nothing', (tester) async {
    await pump(tester, _FakeService(_found(_stranger), ownVerified: false));
    await tester.tap(find.byKey(const Key('contacts-verify-own')));
    await settle(tester);
    expect(find.text('People cannot find you by number yet'), findsOneWidget);
  });

  testWidgets('a verified or unknown number is not mentioned', (tester) async {
    for (final known in [true, null]) {
      await pump(tester, _FakeService(_found(_stranger), ownVerified: known));
      expect(find.textContaining('People cannot find you'), findsNothing);
    }
  });

  testWidgets('it fits a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(
      tester,
      _FakeService(
        const ContactDiscoveryResult(
          status: ContactDiscoveryStatus.ok,
          matches: [_stranger],
          savedName: 'Ama from the market in Kumasi',
        ),
        ownVerified: false,
      ),
    );
    await tester.ensureVisible(find.byKey(const Key('contacts-choose')));
    await settle(tester);
    await choose(tester);
    for (final shown in [
      find.text('Saved on your phone as Ama from the market in Kumasi'),
      find.byKey(const Key('contacts-verify-own')),
    ]) {
      await tester.scrollUntilVisible(shown, 200);
      expect(shown, findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('closing the picker says nothing', (tester) async {
    await pump(
      tester,
      _FakeService(
        const ContactDiscoveryResult(
          status: ContactDiscoveryStatus.permissionDenied,
          cancelled: true,
        ),
      ),
    );
    await choose(tester);
    expect(find.textContaining('Contacts access is off'), findsNothing);
    expect(find.text('Choose a contact'), findsOneWidget);
  });
}
