// The contacts screen: nothing is checked until the user asks, and what a
// match offers follows the friendship.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/screens/contacts_screen.dart';
import 'package:azaman/services/contact_service.dart';
import 'package:azaman/widgets/inbox/search_friendship.dart';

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
  _FakeService(this.result, {this.action});

  final ContactDiscoveryResult result;
  final FriendActionResult? action;
  int picks = 0;
  int requests = 0;
  final List<String> typed = [];

  @override
  Future<List<RecentContact>> getRecent() async => const [];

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

  Future<void> pump(WidgetTester tester, _FakeService service) async {
    SharedPreferences.setMockInitialValues({});
    opened.clear();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: ContactsScreen(
            service: service,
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
    expect(service.typed, isEmpty);
    expect(find.text('On Azaman'), findsNothing);
  });

  testWidgets('an accepted friend opens their chat', (tester) async {
    await pump(tester, _FakeService(_found(_friend)));
    await choose(tester);
    expect(find.text('Add friend'), findsNothing);
    await tester.tap(find.byTooltip('Chat with Ama Boateng'));
    expect(opened, ['f-1/ama/42']);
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
