// The conversation's rules, tested without any widgets:
//   * an answer is a bubble only after the server said yes
//   * the newest handle check wins
//   * "free" is not "mine", and the celebration waits for a real account
//   * routes the server does not have yet save nothing and say so

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/onboarding_conversation/conversation_controller.dart';
import 'package:azaman/onboarding_conversation/conversation_models.dart';
import 'package:azaman/onboarding_conversation/conversation_repository.dart';

import 'fakes.dart';

class _Rig {
  _Rig() {
    container = ProviderContainer(
      overrides: [
        onboardingRepositoryProvider.overrideWithValue(repo),
        onboardingSessionStarterProvider.overrideWithValue(starter),
        onboardingHandleDebounceProvider.overrideWithValue(Duration.zero),
      ],
    );
    container.listen(conversationControllerProvider, (_, _) {});
  }

  final repo = FakeRepo();
  final starter = FakeStarter();
  late final ProviderContainer container;

  ConversationController get c =>
      container.read(conversationControllerProvider.notifier);
  ConversationState get s => container.read(conversationControllerProvider);

  Iterable<ThreadItem> get answers =>
      s.thread.where((t) => t.kind == ThreadKind.answer);

  Future<void> settle() => pumpEventQueue();

  /// Types a free name and sends it, landing on the sign-in step.
  Future<void> toSignIn([String name = 'kofi']) async {
    c.onHandleChanged(name);
    await settle();
    await c.submitHandle();
  }

  Future<void> toCelebration() async {
    await toSignIn();
    c.chooseEmail();
    c.submitEmail('kofi@example.com');
    await c.submitPassword('kofi@example.com', 'Passw0rdOK');
  }

  Future<void> toSource() async {
    await toCelebration();
    c.continueFromCelebration();
    c.continueFromAccess();
  }

  void dispose() => container.dispose();
}

void main() {
  late _Rig r;
  setUp(() => r = _Rig());
  tearDown(() => r.dispose());

  group('handle rules', () {
    test('folds case and a leading @; no dots allowed', () {
      expect(HandleRules.normalise('  @Kofi_1 '), 'kofi_1');
      expect(
        HandleRules.problemWith('kofi.mensah'),
        HandleProblem.badCharacter,
      );
      expect(HandleRules.problemWith('ab'), HandleProblem.tooShort);
      expect(HandleRules.problemWith('a' * 31), HandleProblem.tooLong);
      expect(HandleRules.problemWith('ko fi'), HandleProblem.hasSpace);
      expect(HandleRules.problemWith('kofi_1'), isNull);
      expect(HandleRules.problemWith(''), isNull);
    });
  });

  group('handle step', () {
    test('send is off until the server says free for THIS text', () async {
      r.c.onHandleChanged('kofi');
      expect(r.s.canSendHandle, isFalse);
      await r.settle();
      expect(r.s.handlePhase, HandleCheckPhase.free);
      expect(r.s.canSendHandle, isTrue);
      r.c.onHandleChanged('kofim');
      expect(r.s.canSendHandle, isFalse, reason: 'new text, not yet checked');
    });

    test('a slow answer for older text never enables the wrong name', () async {
      final slow = Completer<HandleCheck>();
      r.repo.onCheck = (h) =>
          h == 'kofi' ? slow.future : Future.value(HandleTaken(h));
      r.c.onHandleChanged('kofi');
      await r.settle();
      r.c.onHandleChanged('kofia');
      await r.settle();
      expect(r.s.handlePhase, HandleCheckPhase.taken);
      slow.complete(const HandleFree('kofi')); // arrives late
      await r.settle();
      expect(r.s.handlePhase, HandleCheckPhase.taken);
      expect(r.s.canSendHandle, isFalse);
    });

    test('a bad character is refused on the phone without a request', () async {
      r.c.onHandleChanged('kofi.m');
      await r.settle();
      expect(r.s.handlePhase, HandleCheckPhase.invalid);
      expect(r.repo.calls.where((c) => c.startsWith('check')), isEmpty);
    });

    test('taken shows the server suggestions', () async {
      r.repo.onCheck = (h) async =>
          HandleTaken(h, suggestions: const ['kofi1', 'kofi_gh']);
      r.c.onHandleChanged('kofi');
      await r.settle();
      expect(r.s.handlePhase, HandleCheckPhase.taken);
      expect(r.s.suggestions, ['kofi1', 'kofi_gh']);
    });

    test('offline keeps the text and says so; coming back re-checks', () async {
      r.c.setOnline(false);
      r.c.onHandleChanged('kofi');
      await r.settle();
      expect(r.s.handleDraft, 'kofi');
      expect(r.s.handlePhase, HandleCheckPhase.offline);
      expect(r.repo.calls, isEmpty);
      r.c.setOnline(true);
      await r.settle();
      expect(r.s.handlePhase, HandleCheckPhase.free);
    });

    test(
      'a route the server does not have yet is shown as unavailable',
      () async {
        r.repo.onCheck = (_) =>
            throw const OnboardingUnavailable('the handle check');
        r.c.onHandleChanged('kofi');
        await r.settle();
        expect(r.s.handlePhase, HandleCheckPhase.unavailable);
        expect(r.s.canSendHandle, isFalse);
      },
    );

    test(
      'the handle bubble appears only after the hold is confirmed',
      () async {
        final hold = Completer<HandleHold>();
        r.repo.onHold = (_) => hold.future;
        r.c.onHandleChanged('kofi');
        await r.settle();
        final sending = r.c.submitHandle();
        await r.settle();
        expect(r.s.busy, isTrue);
        expect(r.answers, isEmpty, reason: 'in flight, nothing shown as saved');
        expect(r.s.step, ConvStep.handle);
        hold.complete(
          HandleHold(handle: 'kofi', holdId: 'h', expiresAt: DateTime(2100)),
        );
        await sending;
        expect(r.answers.map((a) => a.text), ['@kofi']);
        expect(r.s.step, ConvStep.signIn);
      },
    );

    test(
      '"just taken" at hold time stays on the name with fresh names',
      () async {
        r.repo.onHold = (_) => throw const HandleLost();
        r.c.onHandleChanged('kofi');
        await r.settle();
        await r.c.submitHandle();
        expect(r.s.step, ConvStep.handle);
        expect(r.answers, isEmpty);
        expect(r.s.thread.last.text, contains('Someone just took it'));
      },
    );
  });

  group('sign-in and the celebration', () {
    test('the celebration waits for a real account', () async {
      await r.toSignIn();
      r.c.chooseEmail();
      r.c.submitEmail('kofi@example.com');
      final gate = Completer<OnboardingAccount>();
      r.repo.onRegister = (_, _, _, _) => gate.future;
      final sending = r.c.submitPassword('kofi@example.com', 'Passw0rdOK');
      await r.settle();
      expect(r.s.step, ConvStep.signIn, reason: 'no celebration in flight');
      gate.complete(
        const OnboardingAccount(
          userJson: {'id': 1, 'username': 'kofi'},
          token: 't',
        ),
      );
      await sending;
      expect(r.s.step, ConvStep.celebration);
      expect(r.s.accountCreated, isTrue);
      expect(r.starter.started, 1);
      // The handle answer is now locked.
      expect(r.answers.first.locked, isTrue);
    });

    test(
      'a failed sign-up keeps the person on sign-in with the reason',
      () async {
        await r.toSignIn();
        r.c.chooseEmail();
        r.c.submitEmail('kofi@example.com');
        r.repo.onRegister = (_, _, _, _) => throw const OnboardingServerError(
          'Email already in use.',
          statusCode: 409,
        );
        await r.c.submitPassword('kofi@example.com', 'Passw0rdOK');
        expect(r.s.step, ConvStep.signIn);
        expect(r.s.accountCreated, isFalse);
        expect(r.s.notice, 'Email already in use.');
      },
    );

    test('a hold that ran out sends the person back to the name', () async {
      await r.toSignIn();
      r.c.chooseEmail();
      r.c.submitEmail('kofi@example.com');
      r.repo.onRegister = (_, _, _, _) => throw const HandleLost();
      await r.c.submitPassword('kofi@example.com', 'Passw0rdOK');
      expect(r.s.step, ConvStep.handle);
      expect(r.s.handleDraft, 'kofi', reason: 'the answer is kept');
      expect(r.answers, isEmpty);
    });

    test('a weak password never reaches the server', () async {
      await r.toSignIn();
      r.c.chooseEmail();
      r.c.submitEmail('kofi@example.com');
      await r.c.submitPassword('kofi@example.com', 'short');
      expect(r.repo.calls.where((c) => c.startsWith('register')), isEmpty);
    });

    test('back from sign-in returns to the name, kept as typed', () async {
      await r.toSignIn();
      r.c.back();
      expect(r.s.step, ConvStep.handle);
      expect(r.s.handleDraft, 'kofi');
      expect(r.answers, isEmpty);
    });

    test('Google or Apple into an existing account skips the conversation', () {
      r.c.ssoSucceeded(username: 'old', isNewUser: false);
      expect(r.s.existingAccount, isTrue);
      expect(r.s.step, ConvStep.handle);
    });

    test('the handle shows "—" when the server did not send one', () {
      r.c.ssoSucceeded(username: null, isNewUser: true);
      expect(r.s.step, ConvStep.celebration);
      expect(r.s.thread.map((t) => t.text), contains("You're in, @—."));
    });
  });

  group('answers are saved before they are shown', () {
    test('how did you hear: a failed save shows no bubble', () async {
      await r.toSource();
      r.c.selectSource(HeardAbout.friend);
      r.repo.onSource = (_) => throw const OnboardingOffline();
      await r.c.submitSource();
      expect(r.s.step, ConvStep.source);
      expect(r.answers, hasLength(1), reason: 'only the locked handle');
      expect(r.s.noticeKind, NoticeKind.offline);
      expect(r.s.savedSource, isNull);
    });

    test(
      'a route that is not on the server yet saves nothing and says so',
      () async {
        await r.toSource();
        r.c.selectSource(HeardAbout.friend);
        r.repo.onSource = (_) =>
            throw const OnboardingUnavailable('saving how you heard about us');
        await r.c.submitSource();
        expect(r.s.step, ConvStep.source);
        expect(r.s.noticeKind, NoticeKind.unavailable);
        expect(r.s.notice, contains('Nothing was saved'));
      },
    );

    test(
      'a recommendation asks for the code; anything else does not',
      () async {
        await r.toSource();
        r.c.selectSource(HeardAbout.friend);
        await r.c.submitSource();
        expect(r.s.step, ConvStep.referral);

        final r2 = _Rig();
        addTearDown(r2.dispose);
        await r2.toSource();
        r2.c.selectSource(HeardAbout.media);
        await r2.c.submitSource();
        expect(r2.s.step, ConvStep.interests);
      },
    );

    test('"rather not say" is a recorded neutral answer', () async {
      await r.toSource();
      await r.c.submitSource(skip: true);
      expect(r.repo.calls, contains('source:NO_ANSWER'));
      expect(r.s.step, ConvStep.interests);
    });

    test('referral accepted shows the referrer, "—" when withheld', () async {
      await r.toSource();
      r.c.selectSource(HeardAbout.creator);
      await r.c.submitSource();
      await r.c.submitReferral(' AMA 10 ');
      expect(r.repo.calls, contains('referral:AMA10'));
      expect(r.s.step, ConvStep.interests);
      expect(
        r.s.thread.map((t) => t.text),
        contains('Code accepted. You were invited by @ama.'),
      );

      final r2 = _Rig();
      addTearDown(r2.dispose);
      r2.repo.onReferral = (_) async =>
          const ReferralResult(ReferralOutcome.accepted);
      await r2.toSource();
      r2.c.selectSource(HeardAbout.friend);
      await r2.c.submitSource();
      await r2.c.submitReferral('AMA10');
      expect(
        r2.s.thread.map((t) => t.text),
        contains('Code accepted. You were invited by @—.'),
      );
    });

    test("a friend's username is a code, as they spell it", () async {
      await r.toSource();
      r.c.selectSource(HeardAbout.friend);
      await r.c.submitSource();
      await r.c.submitReferral('@Esi_Mensah_Accra2026 ');
      expect(r.repo.calls, contains('referral:Esi_Mensah_Accra2026'));
      expect(r.s.step, ConvStep.interests);
    });

    test('referral refusals stay on the question without a bubble', () async {
      await r.toSource();
      r.c.selectSource(HeardAbout.friend);
      await r.c.submitSource();
      for (final (outcome, phase) in [
        (ReferralOutcome.unknown, ReferralPhase.unknown),
        (ReferralOutcome.cannotUse, ReferralPhase.cannotUse),
        (ReferralOutcome.tooManyTries, ReferralPhase.tooMany),
      ]) {
        r.repo.onReferral = (_) async => ReferralResult(outcome);
        await r.c.submitReferral('AMA10');
        expect(r.s.step, ConvStep.referral);
        expect(r.s.referralPhase, phase);
        expect(r.s.referralApplied, isFalse);
      }
      await r.c.submitReferral('x');
      expect(r.s.referralPhase, ReferralPhase.badFormat);
    });

    test('skipping the code records nothing and moves on', () async {
      await r.toSource();
      r.c.selectSource(HeardAbout.friend);
      await r.c.submitSource();
      r.c.skipReferral();
      expect(r.s.step, ConvStep.interests);
      expect(r.repo.calls.where((c) => c.startsWith('referral')), isEmpty);
    });

    test('interests and city: saved on the server first, then shown', () async {
      await r.toSource();
      await r.c.submitSource(skip: true);
      r.c.toggleInterest(Vertical.ride);
      r.c.toggleInterest(Vertical.eat);
      await r.c.submitInterests();
      expect(r.repo.calls, contains('interests:eat,ride'));
      expect(r.answers.last.text, 'Eat, Ride');
      expect(r.s.step, ConvStep.city);

      r.c.selectCity('Accra');
      await r.c.submitCity();
      expect(r.s.savedCity, 'Accra');
      expect(r.s.step, ConvStep.kyc);
    });

    test('a skipped city stays unknown, never a default', () async {
      await r.toSource();
      await r.c.submitSource(skip: true);
      await r.c.submitInterests(skip: true);
      await r.c.submitCity(skip: true);
      expect(r.s.savedCity, isNull);
      expect(r.repo.calls.where((c) => c.startsWith('city')), isEmpty);
      expect(r.s.step, ConvStep.kyc);
    });
  });

  group('verify now or later', () {
    Future<void> toKyc() async {
      await r.toSource();
      await r.c.submitSource(skip: true);
      await r.c.submitInterests(skip: true);
      await r.c.submitCity(skip: true);
    }

    test('later is saved on the server before it is shown', () async {
      await toKyc();
      await r.c.kycLater();
      expect(r.repo.calls, contains('kycLater'));
      expect(r.s.savedKycLater, isTrue);
      expect(r.s.step, ConvStep.done);
    });

    test('later that fails stays put', () async {
      await toKyc();
      r.repo.onKycLater = () =>
          throw const OnboardingUnavailable('saving your choice');
      await r.c.kycLater();
      expect(r.s.step, ConvStep.kyc);
      expect(r.s.savedKycLater, isFalse);
    });

    test('the Seal follows the server status, never a local guess', () async {
      await toKyc();
      r.c.beginKyc();
      expect(r.s.kycStarted, isTrue);
      expect(r.s.kyc, KycPhase.unknown);
      await r.c.refreshKyc();
      expect(r.s.kyc, KycPhase.pending);
      r.repo.onKycStatus = () async => KycPhase.verified;
      await r.c.refreshKyc();
      expect(r.s.kyc, KycPhase.verified);
      r.c.continueAfterKyc();
      expect(r.s.step, ConvStep.done);
    });

    test('continue is refused until the server says verified', () async {
      await toKyc();
      r.c.beginKyc();
      await r.c.refreshKyc();
      r.c.continueAfterKyc();
      expect(r.s.step, ConvStep.kyc);
    });

    test('rejected is shown as rejected', () async {
      await toKyc();
      r.repo.onKycStatus = () async => KycPhase.rejected;
      r.c.beginKyc();
      await r.c.refreshKyc();
      expect(r.s.kyc, KycPhase.rejected);
    });
  });

  group('finishing', () {
    Future<void> toDone() async {
      await r.toSource();
      r.c.selectSource(HeardAbout.media);
      await r.c.submitSource();
      r.c.toggleInterest(Vertical.fuel);
      await r.c.submitInterests();
      await r.c.submitCity(skip: true);
      r.c.beginKyc();
      await r.c.kycLater();
    }

    test('the app only leaves after the server confirms', () async {
      await toDone();
      r.repo.onComplete = (_) =>
          throw const OnboardingServerError('x', statusCode: 500);
      await r.c.finish();
      expect(r.s.completed, isFalse);
      expect(r.s.notice, "Couldn't finish. Try again.");
      r.repo.onComplete = (_) async {};
      await r.c.finish();
      expect(r.s.completed, isTrue);
    });

    test(
      'only confirmed answers are sent, and an unknown city is left out',
      () async {
        await toDone();
        await r.c.finish();
        expect(r.repo.lastComplete, {
          'howHeard': 'MEDIA_OR_EVENT',
          'interests': ['FUEL'],
        });
      },
    );
  });
}
