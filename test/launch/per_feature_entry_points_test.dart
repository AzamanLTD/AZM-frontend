// Home pills, the + Receive entry and the Recent people sheet follow the
// per-feature lock, not the single edition flag: when the server unlocks only
// some features, only those open and the rest stay behind the glass.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/widgets/home/home_module_figures.dart';
import 'package:azaman/widgets/home/home_plus_actions.dart';
import 'package:azaman/widgets/home/recent_circles.dart';
import 'package:azaman/widgets/home/wallet_modules.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';

const _figure = ModuleFigure(progress: 0.5, semantics: 'half');

List<Override> _lock(Set<LaunchFeature>? locked, {bool edition = true}) => [
  launchEditionServerProvider.overrideWith((ref) => edition),
  lockedFeaturesServerProvider.overrideWith((ref) => locked),
  homeSaveFigureProvider.overrideWithValue(_figure),
  homeSusuFigureProvider.overrideWithValue(_figure),
  homeBillsFigureProvider.overrideWithValue(_figure),
];

Future<void> _pumpRow(WidgetTester tester, List<Override> overrides) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: ThemeProvider.getThemeData(AzamanTheme.light),
        home: const Scaffold(body: WalletModulesRow()),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
}

Set<String> _arcs(WidgetTester tester) => {
  for (final n in const ['Save', 'Susu', 'Bills'])
    if (find.byKey(ValueKey('module-arc-$n')).evaluate().isNotEmpty) n,
};

Future<List<String>> _pumpRouter(
  WidgetTester tester,
  List<Override> overrides,
  Widget Function(BuildContext) launcher,
) async {
  final seen = <String>[];
  Widget stub(String name) => Scaffold(body: Text('screen:$name'));
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (c, s) => Scaffold(body: Builder(builder: launcher)),
      ),
      GoRoute(
        path: '/coming-soon/:feature',
        builder: (c, s) {
          seen.add('glass:${s.pathParameters['feature']}');
          return stub('glass');
        },
      ),
      GoRoute(
        path: AzRoutes.receive,
        builder: (c, s) {
          seen.add('receive');
          return stub('receive');
        },
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pump();
  return seen;
}

void main() {
  group('Home pills carry no figure only where their feature is locked', () {
    testWidgets('full lock: no pill shows a figure', (tester) async {
      await _pumpRow(tester, _lock(null));
      expect(_arcs(tester), isEmpty);
    });

    testWidgets('full unlock: every pill shows its figure', (tester) async {
      await _pumpRow(tester, _lock(null, edition: false));
      expect(_arcs(tester), {'Save', 'Susu', 'Bills'});
    });

    testWidgets('only Save unlocked: Save reads, Susu and Bills wait', (
      tester,
    ) async {
      await _pumpRow(
        tester,
        _lock({LaunchFeature.susu, LaunchFeature.bills, LaunchFeature.send}),
      );
      expect(_arcs(tester), {'Save'});
    });

    testWidgets('only Bills unlocked: Bills reads, Save and Susu wait', (
      tester,
    ) async {
      await _pumpRow(tester, _lock({LaunchFeature.save, LaunchFeature.susu}));
      expect(_arcs(tester), {'Bills'});
    });
  });

  group('+ Receive', () {
    Future<List<String>> tapReceive(
      WidgetTester tester,
      List<Override> overrides,
    ) async {
      final seen = await _pumpRouter(
        tester,
        overrides,
        (context) => TextButton(
          onPressed: () =>
              buildHomePlusActions(context)
                  .firstWhere((a) => a.label == 'Receive')
                  .onTap(),
          child: const Text('go'),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      return seen;
    }

    testWidgets('wallet tools locked: the glass opens', (tester) async {
      final seen = await tapReceive(tester, _lock(null));
      expect(seen, ['glass:wallet-tools']);
    });

    testWidgets('only Save locked: Receive opens', (tester) async {
      final seen = await tapReceive(tester, _lock({LaunchFeature.save}));
      expect(seen, ['receive']);
    });

    testWidgets('full unlock: Receive opens', (tester) async {
      final seen = await tapReceive(tester, _lock(null, edition: false));
      expect(seen, ['receive']);
    });
  });

  group('Recent person sheet: Send and Request', () {
    const circle = RecentCircle(
      kind: RecentCircleKind.person,
      id: 'f1',
      title: 'Ama',
      friendId: 7,
    );

    Future<List<String>> openSend(
      WidgetTester tester,
      List<Override> overrides,
    ) async {
      final seen = await _pumpRouter(
        tester,
        overrides,
        (context) => Consumer(
          builder: (context, ref, _) => Center(
            child: RecentCircleBubble(
              circle: circle,
              colors: homeColors(context, ref),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(RecentCircleBubble));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('recent-person-send')));
      await tester.pumpAndSettle();
      return seen;
    }

    testWidgets('send locked: the glass opens', (tester) async {
      final seen = await openSend(tester, _lock(null));
      expect(seen, ['glass:send']);
    });

    testWidgets('send unlocked while another feature waits: no glass', (
      tester,
    ) async {
      final seen = await openSend(
        tester,
        _lock({LaunchFeature.save, LaunchFeature.walletTools}),
      );
      expect(seen, isEmpty);
    });

    testWidgets('full unlock: no glass', (tester) async {
      final seen = await openSend(tester, _lock(null, edition: false));
      expect(seen, isEmpty);
    });
  });
}
