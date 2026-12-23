// =============================================================================
// THE CELEBRATION'S CONTINUE BUTTON, TAPPED FOR REAL
//
// The owner could not get past the sign-up screen where the logo celebrates.
// The /welcome address now goes to sign-in, so this pushes the real
// conversation screen itself over the running shell (the contextual band is
// mounted), walks the real
// conversation to the celebration, and then taps the Continue button at its
// centre through the real hit test, on every audit phone. It fails when the
// button is covered, off the screen or under the band, or when a tap on it does
// not move the conversation on.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/onboarding_conversation/conversation_analytics.dart';
import 'package:azaman/onboarding_conversation/conversation_animation.dart';
import 'package:azaman/onboarding_conversation/conversation_controller.dart';
import 'package:azaman/onboarding_conversation/conversation_models.dart';
import 'package:azaman/onboarding_conversation/conversation_permissions.dart';
import 'package:azaman/onboarding_conversation/conversation_progress.dart';
import 'package:azaman/onboarding_conversation/conversation_repository.dart';
import 'package:azaman/onboarding_conversation/conversation_screen.dart';
import 'package:azaman/onboarding_conversation/conversation_rive.dart'
    show onboardingAnimationsProvider;
import 'package:azaman/services/connectivity_service.dart';

import '../onboarding_conversation/fakes.dart';
import '../support/nav_band_audit.dart';

void main() {
  for (final device in AuditDevice.all) {
    testWidgets(
      'Continue on the celebration is tappable over the shell: ${device.name}',
      (tester) async {
        final app = await BandAuditApp.boot(
          tester,
          extraOverrides: [
            onboardingRepositoryProvider.overrideWithValue(FakeRepo()),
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
        );
        await app.useDevice(device);
        await app.openPushed((_) => const ConversationOnboardingScreen());
        final container = ProviderScope.containerOf(
          tester.element(find.byType(ConversationOnboardingScreen)),
        );
        final c = container.read(conversationControllerProvider.notifier);
        c.onHandleChanged('kofi');
        await app.settle();
        await c.submitHandle();
        c.chooseEmail();
        c.submitEmail('kofi@example.com');
        await c.submitPassword('kofi@example.com', 'Passw0rdOK');
        await app.settle(10);
        tester.takeException();
        expect(
          container.read(conversationControllerProvider).step,
          ConvStep.celebration,
        );

        final button = find.byKey(const Key('bar-action-continue'));
        expect(button, findsOneWidget, reason: 'the Continue button exists');
        final rect = tester.getRect(button);
        final screen = tester.view.physicalSize;
        final bandTop = find.byKey(const Key('contextual-nav-bar'));
        final bandShowing =
            bandTop.evaluate().isNotEmpty &&
            tester.getRect(bandTop).top < screen.height - 1;
        // ignore: avoid_print
        print(
          'celebration ${device.name}: Continue $rect, band showing '
          '$bandShowing',
        );
        expect(rect.bottom, lessThanOrEqualTo(screen.height));
        if (bandShowing) {
          expect(
            rect.bottom,
            lessThanOrEqualTo(tester.getRect(bandTop).top + 0.5),
            reason: 'Continue sits under the contextual band',
          );
        }
        // A real tap at the centre, through the hit test.
        await tester.tap(button, warnIfMissed: false);
        await app.settle(6);
        tester.takeException();
        expect(
          container.read(conversationControllerProvider).step,
          isNot(ConvStep.celebration),
          reason: 'a tap on Continue did not reach the button',
        );
        await app.shutDown();
      },
    );
  }
}
