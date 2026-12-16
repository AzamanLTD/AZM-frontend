// Home pills, the + Receive entry and the Recent people sheet follow the
// per-feature lock, not the single edition flag: when the server unlocks only
// some features, only those exist and the rest are not built at all.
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
          seen.add('early-access:${s.pathParameters['feature']}');
          return stub('early-access');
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

  group('+ launcher actions', () {
    Future<List<String>> labels(
      WidgetTester tester,
      List<Override> overrides,
    ) async {
      late List<String> out;
      await _pumpRouter(
        tester,
        overrides,
        (context) => Consumer(
          builder: (context, ref, _) {
            out = [
              for (final a in buildHomePlusActions(
                context,
                isWaiting: (f) => ref.watch(featureLockedProvider(f)),
              ))
                a.label,
            ];
            return const SizedBox.shrink();
          },
        ),
      );
      return out;
    }

    testWidgets('everything waiting: no action exists at all', (tester) async {
      expect(await labels(tester, _lock(null)), isEmpty);
    });

    testWidgets('only Save locked: every money action is offered', (
      tester,
    ) async {
      expect(await labels(tester, _lock({LaunchFeature.save})), [
        'Send',
        'Receive',
        'Add Cash',
        'Withdraw',
        'Convert',
      ]);
    });

    testWidgets('only wallet tools locked: just Send remains', (tester) async {
      expect(await labels(tester, _lock({LaunchFeature.walletTools})), [
        'Send',
      ]);
    });

    testWidgets('full unlock: the whole list', (tester) async {
      expect(await labels(tester, _lock(null, edition: false)), [
        'Send',
        'Receive',
        'Add Cash',
        'Withdraw',
        'Convert',
      ]);
    });
  });

  group('Recent person sheet: Send and Request', () {
    const circle = RecentCircle(
      kind: RecentCircleKind.person,
      id: 'f1',
      title: 'Ama',
      friendId: 7,
    );

    Future<void> openSheet(
      WidgetTester tester,
      List<Override> overrides,
    ) async {
      await _pumpRouter(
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
    }

    testWidgets('send locked: only Chat is offered', (tester) async {
      await openSheet(tester, _lock(null));
      expect(find.byKey(const ValueKey('recent-person-send')), findsNothing);
      expect(find.byKey(const ValueKey('recent-person-request')), findsNothing);
      expect(find.byKey(const ValueKey('recent-person-chat')), findsOneWidget);
    });

    testWidgets('send unlocked while another feature waits: all three', (
      tester,
    ) async {
      await openSheet(
        tester,
        _lock({LaunchFeature.save, LaunchFeature.walletTools}),
      );
      expect(find.byKey(const ValueKey('recent-person-send')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('recent-person-request')),
        findsOneWidget,
      );
    });

    testWidgets('full unlock: all three', (tester) async {
      await openSheet(tester, _lock(null, edition: false));
      expect(find.byKey(const ValueKey('recent-person-send')), findsOneWidget);
    });
  });
}
