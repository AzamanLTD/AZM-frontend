// The update page shows what our server demanded, never what a link says.

import 'package:azaman/router/app_router.dart';
import 'package:azaman/screens/force_update_screen.dart';
import 'package:azaman/services/version_gate_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

VersionGateResult _from(String url) =>
    VersionGateResult(updateRequired: true, updateUrl: url);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => VersionGateResult.demanded = null);

  test('an update comes only from the stores or our own site', () {
    for (final url in [
      'https://play.google.com/store/apps/details?id=com.azaman.app',
      'https://apps.apple.com/app/id1',
      'https://azaman.tech/app',
    ]) {
      expect(_from(url).page, Uri.parse(url));
    }
    for (final url in [
      '',
      'https://attacker.example/azaman.apk',
      'http://azaman.tech/app',
      'https://azaman.tech.attacker.example/app',
      'https://azaman.tech@attacker.example/app',
      'https://azaman.tech:8443/app',
      'javascript:alert(1)',
      'intent://azaman.tech/app',
    ]) {
      expect(_from(url).page, isNull, reason: url);
    }
  });

  test('a link to it opens the start page unless our server demanded it', () {
    final route = appRouter.configuration.routes
        .whereType<GoRoute>()
        .firstWhere((r) => r.path == '/force-update');
    final context = _NoContext();
    final state = _NoState();
    expect(route.redirect!(context, state), '/');
    VersionGateResult.demanded = _from('https://azaman.tech/app');
    expect(route.redirect!(context, state), isNull);
  });

  testWidgets('a strange address gives no button', (tester) async {
    Future<void> show(String url) => tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(home: ForceUpdateScreen(update: _from(url))),
      ),
    );
    await show('https://attacker.example/azaman.apk');
    expect(find.text('Update Now'), findsNothing);
    await show('https://azaman.tech/app');
    expect(find.text('Update Now'), findsOneWidget);
  });
}

class _NoContext extends Fake implements BuildContext {}

class _NoState extends Fake implements GoRouterState {}
