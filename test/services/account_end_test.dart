// What one person loaded is gone before the next one signs in on this phone.

import 'package:azaman/demo/demo_overlay.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/account_end.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// A list that does not know whose it is, as most of them do not.
final _payments = StateProvider<List<String>>((ref) => const []);

/// This kind keeps its last answer even while it asks again.
final _wages = FutureProvider<String>((ref) async => _server);
String _server = '';

class _Auth extends AuthProvider {
  User? who;
  String? why;
  @override
  User? get user => who;
  @override
  String? get error => why;
  void become(String? id, {String? because}) {
    who = id == null
        ? null
        : User(id: id, username: id, email: '', token: 't', role: 'USER');
    why = because;
    notifyListeners();
  }
}

void main() {
  late GoRouter router;
  late List<_Auth> auths;

  Future<void> open(WidgetTester tester) async {
    auths = [];
    router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: AzRoutes.login,
          builder: (_, _) => const Scaffold(body: Text('Sign in')),
        ),
        GoRoute(
          path: '/home',
          builder: (_, _) => Scaffold(
            body: Consumer(
              builder: (_, ref, _) => Text(
                'pay ${ref.watch(_payments).join()} '
                'wage ${ref.watch(_wages).valueOrNull ?? 'none'}',
              ),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      DemoSessionHost(
        child: _App(router: router, auths: auths),
      ),
    );
    await tester.pumpAndSettle();
  }

  ProviderContainer scope(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(AccountEndWatch)));

  testWidgets('the next person sees nothing of the last one', (tester) async {
    _server = '900 of Ama';
    await open(tester);
    auths.last.become('ama');
    scope(tester).read(_payments.notifier).state = ['20 of Ama'];
    await tester.pumpAndSettle();
    expect(find.text('pay 20 of Ama wage 900 of Ama'), findsOneWidget);

    auths.last.become(null);
    router.go(AzRoutes.login);
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
    expect(auths, hasLength(2), reason: 'everything was made anew');

    expect(
      scope(tester).exists(_wages),
      isFalse,
      reason: 'the page on its way out asks nothing for nobody',
    );

    auths.last.become('kofi');
    router.go('/home');
    _server = '100 of Kofi';
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Ama'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('pay  wage 100 of Kofi'), findsOneWidget);
  });

  testWidgets('nothing is thrown away before the sign-in page is up', (
    tester,
  ) async {
    await open(tester);
    auths.last.become('ama');
    await tester.pumpAndSettle();
    auths.last.become(null);
    await tester.pumpAndSettle();
    expect(auths, hasLength(1));
    router.go(AzRoutes.login);
    await tester.pumpAndSettle();
    expect(auths, hasLength(2));
  });

  testWidgets('the reason a session was refused is still said', (tester) async {
    await open(tester);
    auths.last.become('ama');
    await tester.pumpAndSettle();
    auths.last.become(null, because: 'This account is blocked.');
    router.go(AzRoutes.login);
    await tester.pumpAndSettle();
    expect(find.text('This account is blocked.'), findsOneWidget);
  });

  testWidgets('opening the sign-in page with nobody there does nothing', (
    tester,
  ) async {
    await open(tester);
    router.go(AzRoutes.login);
    await tester.pumpAndSettle();
    expect(auths, hasLength(1));
  });
}

class _App extends StatelessWidget {
  const _App({required this.router, required this.auths});
  final GoRouter router;
  final List<_Auth> auths;

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: [
      authProvider.overrideWith((ref) {
        final auth = _Auth();
        auths.add(auth);
        return auth;
      }),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      builder: (_, child) => Stack(
        children: [
          child!,
          AccountEndWatch(router: router, startAgain: DemoSessionHost.restart),
        ],
      ),
    ),
  );
}
