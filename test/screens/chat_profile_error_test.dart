// The chat profile's error state speaks to the member: a plain sentence and a
// Retry action. Raw exception text never reaches the screen.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/chat_profile_provider.dart';
import 'package:azaman/screens/chat_profile_screen.dart';
import 'package:azaman/services/chat_profile_service.dart';

class _NoService implements ChatProfileService {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _ReadyNotifier extends ChatProfileNotifier {
  _ReadyNotifier(String id) : super(id, _NoService()) {
    state = ChatProfileState(
      profile: ChatProfileResponse.fromJson({
        'friendshipId': id,
        'friendSince': '2025-01-01',
        'friend': {'id': 3, 'username': 'Ama', 'createdAt': '2025-01-01'},
      }),
      mediaError: 'offline',
    );
  }
  @override
  Future<void> primeAll() async {}
}

class _FailingNotifier extends ChatProfileNotifier {
  _FailingNotifier(String id, String raw) : super(id, _NoService()) {
    state = ChatProfileState(error: raw);
  }

  int retries = 0;

  @override
  Future<void> primeAll() async {
    retries++;
  }
}

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'short profile scrolls to accessible tabs and failed media is not empty at $scale',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 568);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              chatProfileProvider.overrideWith((ref, id) => _ReadyNotifier(id)),
            ],
            child: MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(
                  size: const Size(320, 568),
                  textScaler: TextScaler.linear(scale),
                ),
                child: const ChatProfileScreen(
                  friendshipId: 'f',
                  fallbackUsername: 'Ama',
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final tabs = find.byType(TabBar);
        // With large text the tab strip may begin below the fold.
        final top = scale == 1 ? tester.getTopLeft(tabs).dy : 568.0;
        await tester.dragFrom(const Offset(165, 490), const Offset(0, -460));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(tabs).dy, lessThan(top));
        expect(tester.getSize(tabs).height, greaterThanOrEqualTo(48));
        expect(find.text('Could not load media'), findsOneWidget);
        expect(find.text('No shared media yet.'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  test('offline failures read as a connection sentence', () {
    expect(
      chatProfileErrorMessage(
        "SocketException: Failed host lookup: 'api.example.com'",
      ),
      'Check your connection and try again.',
    );
  });

  test('anything else reads as a generic sentence, never the raw text', () {
    final shown = chatProfileErrorMessage(
      "Exception: type 'Null' is not a subtype of type 'String'",
    );
    expect(shown, isNot(contains('Exception')));
    expect(shown, isNot(contains('subtype')));
    expect(chatProfileErrorMessage(null), isNotEmpty);
  });

  testWidgets('the error state shows a plain sentence and a working Retry', (
    tester,
  ) async {
    late _FailingNotifier notifier;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          chatProfileProvider.overrideWith((ref, id) {
            return notifier = _FailingNotifier(
              id,
              "SocketException: Failed host lookup: 'api.example.com' "
              '(OS Error: No address associated with hostname, errno = 7)',
            );
          }),
        ],
        child: const MaterialApp(
          home: ChatProfileScreen(
            friendshipId: 'f-1',
            fallbackUsername: 'Bella',
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Could not load profile'), findsOneWidget);
    expect(find.text('Check your connection and try again.'), findsOneWidget);
    expect(find.textContaining('SocketException'), findsNothing);
    expect(find.textContaining('errno'), findsNothing);

    final before = notifier.retries;
    await tester.tap(find.byKey(const ValueKey('chat-profile-retry')));
    await tester.pump();
    expect(notifier.retries, before + 1);
  });
}
