// An empty conversation says so, and a failed first load says that instead.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/screens/friends/friend_chat_screen.dart';

Widget _host({required bool failed}) => MaterialApp(
  home: MediaQuery(
    data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
    child: Scaffold(
      body: ChatEmptyHint(ink: Colors.black, name: 'ama', failed: failed),
    ),
  ),
);

void main() {
  testWidgets('an empty chat invites a first message', (tester) async {
    await tester.pumpWidget(_host(failed: false));
    expect(find.text('No messages yet. Say hello to ama.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed load is not shown as an empty chat', (tester) async {
    await tester.pumpWidget(_host(failed: true));
    expect(find.textContaining("Couldn't load this chat"), findsOneWidget);
    expect(find.textContaining('No messages yet'), findsNothing);
  });
}
