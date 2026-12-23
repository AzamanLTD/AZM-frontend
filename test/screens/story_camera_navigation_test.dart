import 'package:azaman/screens/story_camera_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  for (final direct in [true, false]) {
    testWidgets(
      'Camera returns to ${direct ? "Home on direct entry" : "the caller on push"}',
      (tester) async {
        final router = GoRouter(
          initialLocation: direct ? '/camera' : '/chat',
          routes: [
            GoRoute(path: '/', builder: (_, _) => const Text('Home')),
            GoRoute(path: '/chat', builder: (_, _) => const Text('Chat')),
            GoRoute(
              path: '/camera',
              builder: (_, _) =>
                  StoryCameraScreen(onCaptured: (_, _, _) async => false),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(child: MaterialApp.router(routerConfig: router)),
        );
        await tester.pumpAndSettle();
        if (!direct) {
          router.push<void>('/camera');
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text(direct ? 'Home' : 'Chat'), findsOneWidget);
      },
    );
  }
}
