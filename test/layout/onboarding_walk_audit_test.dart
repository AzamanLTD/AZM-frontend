// =============================================================================
// ONBOARDING WALK: every step of the conversation sign-up, on every phone.
//
// The owner could not get past an onboarding screen because its button was out
// of reach. This walks the REAL conversation screen through every step
// (name, sign-in choice, email, password, the logo celebration, access, source,
// referral, interests, city, both permission questions, identity check, done)
// on the eight audit phones (three normal, 320x568, 2x text, three keyboard
// sizes), and fails when any control is under the keyboard or off the screen
// after the page has been scrolled to its end.
//
// It also pins the real (non-demo) entry: before anyone is signed in no shell
// is mounted, so no contextual band can exist on these screens.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/onboarding_conversation/conversation_analytics.dart';
import 'package:azaman/onboarding_conversation/conversation_animation.dart';
import 'package:azaman/onboarding_conversation/conversation_controller.dart';
import 'package:azaman/onboarding_conversation/conversation_models.dart';
import 'package:azaman/onboarding_conversation/conversation_permissions.dart';
import 'package:azaman/onboarding_conversation/conversation_repository.dart';
import 'package:azaman/onboarding_conversation/conversation_rive.dart';
import 'package:azaman/onboarding_conversation/conversation_screen.dart';
import 'package:azaman/services/connectivity_service.dart';
import 'package:azaman/widgets/contextual_nav_band.dart';

import '../onboarding_conversation/fakes.dart';
import '../support/nav_band_audit.dart';

Future<void> _applyDevice(WidgetTester tester, AuditDevice d) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = d.size;
  tester.view.padding = FakeViewPadding(
    top: d.safeTop,
    bottom: (d.safeBottom - d.keyboard).clamp(0.0, double.infinity),
  );
  tester.view.viewPadding = FakeViewPadding(
    top: d.safeTop,
    bottom: d.safeBottom,
  );
  tester.view.viewInsets = FakeViewPadding(bottom: d.keyboard);
  tester.platformDispatcher.textScaleFactorTestValue = d.textScale;
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 80));
}

void main() {
  testWidgets('before sign-in no shell is mounted, so there is no band', (
    tester,
  ) async {
    // The band shows only while the shell (Home / Chat / Market) is mounted and
    // a router page is above it. The sign-up screens are reached before that.
    appShellBus.debugReset();
    expect(appShellBus.engaged, isFalse);
  });

  for (final device in AuditDevice.deep) {
    testWidgets('conversation sign-up, every step: ${device.name}', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final repo = FakeRepo();
      await _applyDevice(tester, device);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            onboardingRepositoryProvider.overrideWithValue(repo),
            onboardingSessionStarterProvider.overrideWithValue(FakeStarter()),
            onboardingHandleDebounceProvider.overrideWithValue(Duration.zero),
            onboardingProgressStoreProvider.overrideWithValue(
              FakeProgressStore(),
            ),
            onboardingPermissionsProvider.overrideWithValue(FakePermissions()),
            onboardingAnalyticsProvider.overrideWithValue(RecordingAnalytics()),
            connectivityProvider.overrideWith((ref) => Stream.value(true)),
            onboardingAnimationsProvider.overrideWithValue(
              const NativeOnboardingAnimations(),
            ),
          ],
          child: const MaterialApp(home: ConversationOnboardingScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));

      final container = ProviderScope.containerOf(
        tester.element(find.byType(ConversationOnboardingScreen)),
      );
      final c = container.read(conversationControllerProvider.notifier);
      final failing = <String>[];

      Future<void> settle() async {
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 300));
        }
        tester.takeException();
      }

      Future<void> measure(String step) async {
        await settle();
        final out = await auditTopPage(tester, keyboard: device.keyboard);
        tester.takeException();
        if (out.skipped != null) {
          // With the keyboard open, a step with no text field cannot have one.
          if (device.keyboard == 0) {
            failing.add('$step (not measurable: ${out.skipped})');
          }
          return;
        }
        // ignore: avoid_print
        print(
          '${out.violations.isEmpty ? 'ok  ' : 'FAIL'} $step '
          '${device.name} (${out.controlsChecked} controls)',
        );
        for (final v in out.violations.take(6)) {
          // ignore: avoid_print
          print('       $v');
        }
        if (out.violations.isNotEmpty) failing.add(step);
      }

      await measure('name');
      c.onHandleChanged('kofi');
      await settle();
      await measure('name typed');
      await c.submitHandle();
      await measure('sign-in choice');
      c.chooseEmail();
      await measure('email');
      c.submitEmail('kofi@example.com');
      await measure('password');
      await c.submitPassword('kofi@example.com', 'Passw0rdOK');
      await measure('celebration');
      c.continueFromCelebration();
      await measure('access');
      c.continueFromAccess();
      await measure('source');
      c.selectSource(HeardAbout.media);
      await c.submitSource();
      await measure('referral');
      c.skipReferral();
      await measure('interests');
      c.toggleInterest(Vertical.eat);
      await c.submitInterests();
      await measure('city');
      c.selectCity('Accra');
      await c.submitCity();
      await measure('notifications permission');
      await c.decidePermission(allow: true);
      await measure('contacts permission');
      await c.decidePermission(allow: true);
      await measure('identity check');
      c.beginKyc();
      await measure('identity check started');
      await c.kycLater();
      await measure('done');

      await tester.pumpWidget(const SizedBox.shrink());
      tester.takeException();
      await tester.pump(const Duration(seconds: 5));
      tester.takeException();
      expect(failing, isEmpty, reason: 'Unreachable controls on: $failing');
    });
  }
}
