// The demo switches live behind one row in the settings drawer, "Developer
// options". The row exists only in demo builds, and opens the sheet that holds
// Launch edition, Work mode, Network, Fail the next change, Jump and Reset.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/demo/demo_overlay.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/widgets/settings_drawer.dart';

class _IdleBusinessNotifier extends MyBusinessNotifier {
  _IdleBusinessNotifier() : super(BusinessService());

  @override
  Future<void> load() async {}
}

Future<void> _pumpDrawer(WidgetTester tester) async {
  tester.view.physicalSize = const Size(420, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final container = ProviderContainer(
    overrides: [
      launchEditionServerProvider.overrideWith((ref) => false),
      currentUserProvider.overrideWith(
        (ref) => Stream.value(
          User(
            id: 'u1',
            username: 'kofi',
            email: 'kofi@example.com',
            token: 't',
            role: 'USER',
            azamanId: 'AZM-8273941',
            kycStatus: KycStatus.verified,
          ),
        ),
      ),
      myEmployeeProvider.overrideWith((ref) => Future.value(null)),
      myBusinessProvider.overrideWith((ref) => _IdleBusinessNotifier()),
    ],
  );
  addTearDown(container.dispose);

  final scaffoldKey = GlobalKey<ScaffoldState>();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: container.read(themeProvider).themeData,
        home: Scaffold(
          key: scaffoldKey,
          endDrawer: const SettingsDrawer(),
          body: const SizedBox.expand(),
        ),
      ),
    ),
  );
  scaffoldKey.currentState!.openEndDrawer();
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(AppConfig.clearDemoModeOverrideForTest);

  testWidgets('a normal build has no Developer options row', (tester) async {
    await _pumpDrawer(tester);
    expect(find.text('All settings'), findsOneWidget);
    expect(find.text('Developer options'), findsNothing);
  });

  testWidgets('a demo build shows the row, and the old Demo pill is gone', (
    tester,
  ) async {
    AppConfig.enableDemoMode();
    await _pumpDrawer(tester);
    expect(find.text('Developer options'), findsOneWidget);
    expect(find.text('DEMO'), findsNothing);
  });

  testWidgets('the sheet holds the demo switches', (tester) async {
    AppConfig.enableDemoMode();
    tester.view.physicalSize = const Size(420, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: ProviderContainer(),
        child: const MaterialApp(home: Scaffold(body: DeveloperOptionsSheet())),
      ),
    );
    expect(find.text('Developer options'), findsOneWidget);
    expect(find.text('Launch edition'), findsOneWidget);
    expect(find.text('Work mode (employee)'), findsOneWidget);
    expect(find.text('Fail the next change'), findsOneWidget);
    expect(find.text('Jump to a screen'), findsOneWidget);
    expect(find.text('Reset demo data'), findsOneWidget);

    final originalRole = DemoState.instance.workStaffRole;
    final originalWork = DemoState.instance.workMode;
    addTearDown(() {
      DemoState.instance.workMode = originalWork;
      DemoState.instance.workStaffRole = originalRole;
    });
    if (!originalWork) await tester.tap(find.text('Work mode (employee)'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('demo-staff')));
    await tester.pump();
    expect(DemoState.instance.workStaffRole, isTrue);
    await tester.tap(find.byKey(const ValueKey('demo-manager')));
    await tester.pump();
    expect(DemoState.instance.workStaffRole, isFalse);
    await tester.tap(find.text('Work mode (employee)'));
    await tester.pump();
    expect(find.byKey(const ValueKey('demo-manager')), findsNothing);
    expect(DemoState.instance.workMode, isFalse);

    // A switch still works: Fail the next change flips the shared state.
    DemoState.instance.failNext = false;
    await tester.tap(find.text('Fail the next change'));
    await tester.pump();
    expect(DemoState.instance.failNext, isTrue);
    DemoState.instance.failNext = false;
  });
}
