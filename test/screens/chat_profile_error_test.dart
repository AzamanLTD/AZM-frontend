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
