// The follow-ups to the conversation, tested without widgets:
//   * resume after the app was closed (server is the authority)
//   * tap an earlier answer to change it, later answers kept
//   * permissions one at a time, "Not now" always possible
//   * anonymous analytics events
//   * what the phone remembers holds no secret

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/onboarding_conversation/conversation_analytics.dart';
import 'package:azaman/onboarding_conversation/conversation_controller.dart';
import 'package:azaman/onboarding_conversation/conversation_models.dart';
import 'package:azaman/onboarding_conversation/conversation_permissions.dart';
import 'package:azaman/onboarding_conversation/conversation_progress.dart';
import 'package:azaman/onboarding_conversation/conversation_repository.dart';

import 'fakes.dart';

class _Rig {
  _Rig() {
    container = ProviderContainer(
      overrides: [
        onboardingRepositoryProvider.overrideWithValue(repo),
        onboardingSessionStarterProvider.overrideWithValue(starter),
        onboardingHandleDebounceProvider.overrideWithValue(Duration.zero),
        onboardingProgressStoreProvider.overrideWithValue(store),
        onboardingPermissionsProvider.overrideWithValue(perms),
        onboardingAnalyticsProvider.overrideWithValue(analytics),
        onboardingClockProvider.overrideWithValue(() => now),
      ],
    );
    container.listen(conversationControllerProvider, (_, _) {});
  }

  final repo = FakeRepo();
  final starter = FakeStarter();
  final store = FakeProgressStore();
  final perms = FakePermissions();
  final analytics = RecordingAnalytics();
  DateTime now = DateTime(2026, 12, 14, 10);
  late final ProviderContainer container;

  ConversationController get c =>
      container.read(conversationControllerProvider.notifier);
  ConversationState get s => container.read(conversationControllerProvider);

  Iterable<ThreadItem> get answers =>
      s.thread.where((t) => t.kind == ThreadKind.answer);

  ThreadItem answerOf(ConvStep step) =>
      s.thread.firstWhere((t) => t.kind == ThreadKind.answer && t.step == step);

  Future<void> settle() => pumpEventQueue();

  Future<void> toSource() async {
    c.onHandleChanged('kofi');
    await settle();
    await c.submitHandle();
    c.chooseEmail();
    c.submitEmail('kofi@example.com');
    await c.submitPassword('kofi@example.com', 'Passw0rdOK');
    c.continueFromCelebration();
    c.continueFromAccess();
  }

  /// Source answered with [source], referral skipped when asked, interests
  /// answered, now on the city question.
  Future<void> toCity({HeardAbout source = HeardAbout.friend}) async {
    await toSource();
    c.selectSource(source);
    await c.submitSource();
    if (source.asksForReferralCode) c.skipReferral();
    c.toggleInterest(Vertical.eat);
    await c.submitInterests();
  }

  void dispose() => container.dispose();
}

OnboardingProgress _progress({
  ConvStep step = ConvStep.interests,
  ConvStep? furthest,
  String? handle = 'kofi',
  bool account = true,
  bool applied = false,
  Map<String, String> permissions = const {},
}) => OnboardingProgress(
  step: step,
  furthest: furthest ?? step,
  handle: handle,
  accountCreated: account,
  referralApplied: applied,
  permissions: permissions,
  savedAt: DateTime(2026, 12, 14, 9),
);

void main() {
  late _Rig r;
  setUp(() => r = _Rig());
  tearDown(() => r.dispose());

  group('what the phone remembers', () {
    test('the record holds the position and no secret', () async {
      await r.toSource();
      await r.settle();
      final saved = r.store.saved!;
      expect(saved.step, ConvStep.source);
      expect(saved.accountCreated, isTrue);
      expect(saved.handle, 'kofi');
      final wire = jsonEncode(saved.toJson());
      for (final secret in ['Passw0rdOK', 'example.com', 'tok', 'hold-1']) {
        expect(wire, isNot(contains(secret)), reason: secret);
      }
      expect(saved.toJson().keys.toSet(), {
        'v',
        'step',
        'furthest',
        'handle',
        'accountCreated',
        'referralApplied',
        'permissions',
        'savedAt',
      }, reason: 'no other field is stored');
    });

    test('a damaged or foreign record means "start fresh"', () {
      expect(OnboardingProgress.fromJson('nope'), isNull);
      expect(OnboardingProgress.fromJson({'v': 2}), isNull);
      expect(
        OnboardingProgress.fromJson({
          'v': 1,
          'step': 'unknownStep',
          'furthest': 'source',
          'savedAt': '2026-12-14T09:00:00.000',
        }),
        isNull,
      );
    });

    test('the record round-trips', () {
      final p = _progress(
        step: ConvStep.permContacts,
        applied: true,
        permissions: {'notifications': 'allow'},
      );
      final back = OnboardingProgress.fromJson(
        jsonDecode(jsonEncode(p.toJson())),
      )!;
      expect(back.step, ConvStep.permContacts);
      expect(back.referralApplied, isTrue);
      expect(back.permissions, {'notifications': 'allow'});
      expect(back.handle, 'kofi');
    });

    test('an old record is dropped, not trusted', () async {
      SharedPreferences.setMockInitialValues({});
      final old = PrefsOnboardingProgressStore(
        clock: () => DateTime(2027, 2, 1),
      );
      await old.save(_progress());
      expect(await old.load(), isNull);
      final fresh = PrefsOnboardingProgressStore(
        clock: () => DateTime(2026, 12, 20),
      );
      await fresh.save(_progress());
      expect((await fresh.load())!.handle, 'kofi');
      await fresh.clear();
      expect(await fresh.load(), isNull);
    });
  });

  group('resume', () {
    test('nothing saved: a normal first start, no server call', () async {
      await r.c.resume();
      expect(r.repo.calls, isEmpty);
      expect(r.s.step, ConvStep.handle);
      expect(
        r.analytics.named(ObEvents.started).single.properties['entry'],
        'first_launch',
      );
    });

    test(
      'before the account: the name comes back and is checked again',
      () async {
        r.store.saved = _progress(
          step: ConvStep.signIn,
          account: false,
          handle: 'kofi',
        );
        await r.c.resume();
        await r.settle();
        expect(r.s.handleDraft, 'kofi');
        expect(r.s.step, ConvStep.handle);
        expect(r.repo.calls, ['check:kofi'], reason: 're-checked, not assumed');
        expect(r.s.hold, isNull, reason: 'a hold is never carried over');
      },
    );

    test('a name taken in the meantime shows as taken', () async {
      r.store.saved = _progress(account: false, step: ConvStep.signIn);
      r.repo.onCheck = (h) async => HandleTaken(h);
      await r.c.resume();
      await r.settle();
      expect(r.s.handlePhase, HandleCheckPhase.taken);
      expect(r.s.canSendHandle, isFalse);
    });

    test('with an account: the server decides, answers replay without '
        'animation, the celebration does not repeat', () async {
      r.store.saved = _progress(step: ConvStep.interests, applied: true);
      r.repo.onFetch = () async =>
          const ServerOnboarding(completed: false, howHeard: HeardAbout.friend);
      await r.c.resume();
      expect(r.repo.calls, ['fetchOnboarding']);
      expect(r.s.step, ConvStep.interests);
      expect(r.s.accountCreated, isTrue);
      expect(r.s.savedSource, HeardAbout.friend);
      final replayed = r.s.thread.where((t) => t.replayed).toList();
      expect(
        replayed.where((t) => t.kind == ThreadKind.answer).map((t) => t.text),
        ['@kofi', 'A friend or family member', 'Code added'],
      );
      expect(r.s.thread.where((t) => t.step == ConvStep.celebration), isEmpty);
      // The question being asked now is live (animated), not replayed.
      expect(
        r.s.thread
            .where(
              (t) => t.step == ConvStep.interests && t.kind == ThreadKind.say,
            )
            .every((t) => !t.replayed),
        isTrue,
      );
      // The @handle replays as locked (cannot be edited).
      expect(r.answerOf(ConvStep.handle).locked, isTrue);
    });

    test('an answer the server never kept is asked again', () async {
      r.store.saved = _progress(step: ConvStep.city);
      r.repo.onFetch = () async => const ServerOnboarding(completed: false);
      await r.c.resume();
      expect(r.s.step, ConvStep.source);
      expect(r.s.savedSource, isNull);
    });

    test('answers the server already holds are not asked twice', () async {
      r.store.saved = _progress(step: ConvStep.interests);
      r.repo.onFetch = () async => const ServerOnboarding(
        completed: false,
        howHeard: HeardAbout.media,
        interests: [Vertical.eat, Vertical.ride],
      );
      await r.c.resume();
      expect(r.s.step, ConvStep.city);
      expect(r.s.savedInterests, [Vertical.eat, Vertical.ride]);
      expect(
        r.s.thread.where((t) => t.kind == ThreadKind.answer).map((t) => t.text),
        ['@kofi', 'Radio, TV or an event', 'Eat, Ride'],
      );
    });

    test('the server says it is complete: leave, forget the record', () async {
      r.store.saved = _progress();
      r.repo.onFetch = () async => const ServerOnboarding(completed: true);
      await r.c.resume();
      await r.settle();
      expect(r.s.completed, isTrue);
      expect(r.store.clears, 1);
    });

    test('a signed-out session starts clean and says why', () async {
      r.store.saved = _progress();
      r.repo.onFetch = () =>
          throw const OnboardingServerError('Unauthorized', statusCode: 401);
      await r.c.resume();
      await r.settle();
      expect(r.s.step, ConvStep.handle);
      expect(r.s.accountCreated, isFalse);
      expect(r.s.noticeKind, NoticeKind.error);
      expect(r.store.clears, 1);
    });

    test(
      'offline: nothing is assumed, a retry is offered, then it resumes',
      () async {
        r.store.saved = _progress(step: ConvStep.interests);
        r.repo.onFetch = () => throw const OnboardingOffline();
        await r.c.resume();
        expect(r.s.needsResume, isTrue);
        expect(r.s.noticeKind, NoticeKind.offline);
        expect(r.s.thread.single.text, 'Welcome back.');
        expect(r.s.canGoBack, isFalse);
        r.repo.onFetch = () async => const ServerOnboarding(
          completed: false,
          howHeard: HeardAbout.media,
        );
        await r.c.retryResume();
        expect(r.s.needsResume, isFalse);
        expect(r.s.step, ConvStep.interests);
      },
    );

    test(
      'an expired hold is asked for again when the app comes back',
      () async {
        r.repo.onHold = (h) async => HandleHold(
          handle: h,
          holdId: 'hold-${r.repo.calls.length}',
          expiresAt: r.now.add(const Duration(minutes: 10)),
        );
        r.c.onHandleChanged('kofi');
        await r.settle();
        await r.c.submitHandle();
        final first = r.s.hold!.holdId;
        // Still held: nothing to do.
        await r.c.revalidateHold();
        expect(r.s.hold!.holdId, first);
        r.now = r.now.add(const Duration(minutes: 11));
        await r.c.revalidateHold();
        expect(r.s.hold!.holdId, isNot(first));
        expect(r.repo.calls.where((c) => c.startsWith('hold')).length, 2);
      },
    );

    test('a name lost while away sends the person back, answer kept', () async {
      r.repo.onHold = (h) async => HandleHold(
        handle: h,
        holdId: 'h',
        expiresAt: r.now.add(const Duration(minutes: 10)),
      );
      r.c.onHandleChanged('kofi');
      await r.settle();
      await r.c.submitHandle();
      r.now = r.now.add(const Duration(minutes: 11));
      r.repo.onHold = (_) => throw const HandleLost();
      await r.c.revalidateHold();
      await r.settle();
      expect(r.s.step, ConvStep.handle);
      expect(r.s.handleDraft, 'kofi');
      expect(r.s.hold, isNull);
    });

    test('finishing forgets the record', () async {
      r.repo.onCity = (_) async {};
      r.perms.available = {
        OnboardingPermission.notifications: PermissionAvailability.decided,
        OnboardingPermission.contacts: PermissionAvailability.decided,
      };
      await r.toCity();
      r.c.selectCity('Accra');
      await r.c.submitCity();
      expect(r.s.step, ConvStep.kyc);
      r.repo.onKycLater = () async {};
      await r.c.kycLater();
      expect(r.s.step, ConvStep.done);
      await r.c.finish();
      expect(r.s.completed, isTrue);
      await r.settle();
      expect(r.store.saved, isNull);
    });
  });

  group('tap a bubble to change an answer', () {
    test('the source changes in place and later answers are kept', () async {
      await r.toCity(source: HeardAbout.friend);
      final bubble = r.answerOf(ConvStep.source);
      expect(r.s.canEdit(bubble), isTrue);
      r.c.editAnswer(bubble);
      expect(r.s.editing, ConvStep.source);
      expect(r.s.step, ConvStep.source);
      expect(r.s.source, HeardAbout.friend, reason: 'saved answer preselected');
      expect(r.answers.map((a) => a.step), [
        ConvStep.handle,
      ], reason: 'the old answer and what followed are set aside');

      r.c.selectSource(HeardAbout.media);
      await r.c.submitSource();
      expect(r.s.editing, isNull);
      expect(r.s.step, ConvStep.city, reason: 'back to where the person was');
      expect(r.s.savedSource, HeardAbout.media);
      expect(r.repo.calls.last, 'source:MEDIA_OR_EVENT');
      final texts = r.answers.map((a) => a.text).toList();
      expect(texts, ['@kofi', 'Radio, TV or an event', 'Eat']);
      // The code question no longer applies, and nothing was accepted.
      expect(r.s.thread.where((t) => t.step == ConvStep.referral), isEmpty);
    });

    test(
      'a new recommendation asks for the code, then everything returns',
      () async {
        await r.toCity(source: HeardAbout.media);
        r.c.editAnswer(r.answerOf(ConvStep.source));
        r.c.selectSource(HeardAbout.creator);
        await r.c.submitSource();
        expect(r.s.step, ConvStep.referral);
        expect(r.s.pendingReturn, ConvStep.city);
        expect(
          r.s.canGoBack,
          isFalse,
          reason: 'no back out of the code question',
        );
        r.c.skipReferral();
        expect(r.s.step, ConvStep.city);
        expect(r.s.pendingReturn, isNull);
        final interestsLines = r.s.thread.where(
          (t) => t.step == ConvStep.interests && t.kind == ThreadKind.say,
        );
        expect(interestsLines.length, 2, reason: 'not asked a second time');
        expect(r.answers.map((a) => a.text), [
          '@kofi',
          'A creator or influencer',
          'Eat',
        ]);
      },
    );

    test('an accepted code stays when the source changes (no way to take it '
        'back)', () async {
      await r.toSource();
      r.c.selectSource(HeardAbout.friend);
      await r.c.submitSource();
      await r.c.submitReferral('ama10');
      expect(r.s.referralApplied, isTrue);
      r.c.toggleInterest(Vertical.ride);
      await r.c.submitInterests();
      r.c.editAnswer(r.answerOf(ConvStep.source));
      r.c.selectSource(HeardAbout.media);
      await r.c.submitSource();
      expect(r.s.referralApplied, isTrue);
      expect(
        r.answers.map((a) => a.text),
        containsAll(['AMA10', 'Radio, TV or an event']),
      );
      // The code bubble is not editable.
      expect(r.s.canEdit(r.answerOf(ConvStep.referral)), isFalse);
    });

    test('interests change in place; a skip is not an edit', () async {
      await r.toCity();
      final bubble = r.answerOf(ConvStep.interests);
      r.c.editAnswer(bubble);
      expect(r.s.interests, {Vertical.eat});
      await r.c.submitInterests(skip: true); // ignored while editing
      expect(r.s.editing, ConvStep.interests);
      expect(r.repo.calls.where((c) => c.startsWith('interests')).length, 1);
      r.c.toggleInterest(Vertical.ride);
      await r.c.submitInterests();
      expect(r.s.editing, isNull);
      expect(r.s.savedInterests, [Vertical.eat, Vertical.ride]);
      expect(r.answerOf(ConvStep.interests).text, 'Eat, Ride');
      expect(r.s.step, ConvStep.city);
    });

    test(
      'a failed save keeps the edit open; cancelling restores everything',
      () async {
        await r.toCity(source: HeardAbout.media);
        final before = r.s.thread.map((t) => t.text).toList();
        r.c.editAnswer(r.answerOf(ConvStep.source));
        r.repo.onSource = (_) =>
            throw const OnboardingServerError('Nope', statusCode: 500);
        r.c.selectSource(HeardAbout.socialAd);
        await r.c.submitSource();
        expect(r.s.editing, ConvStep.source, reason: 'nothing shown as saved');
        expect(r.s.savedSource, HeardAbout.media);
        expect(r.s.notice, isNotNull);
        r.c.cancelEdit();
        expect(r.s.editing, isNull);
        expect(r.s.step, ConvStep.city);
        expect(r.s.source, HeardAbout.media);
        expect(r.s.thread.map((t) => t.text).toList(), before);
      },
    );

    test('before the account the name bubble returns to the name', () async {
      r.c.onHandleChanged('kofi');
      await r.settle();
      await r.c.submitHandle();
      final bubble = r.answerOf(ConvStep.handle);
      expect(r.s.canEdit(bubble), isTrue);
      r.c.editAnswer(bubble);
      expect(r.s.step, ConvStep.handle);
      expect(r.s.handleDraft, 'kofi');
      await r.settle();
      expect(r.s.handlePhase, HandleCheckPhase.free, reason: 're-checked');
    });

    test('after the account the name is locked', () async {
      await r.toSource();
      final bubble = r.answerOf(ConvStep.handle);
      expect(bubble.locked, isTrue);
      expect(r.s.canEdit(bubble), isFalse);
      r.c.editAnswer(bubble);
      expect(r.s.editing, isNull);
    });

    test('nothing can be edited while a call is in flight', () async {
      await r.toCity();
      r.c.setBusy(true);
      expect(r.s.canEdit(r.answerOf(ConvStep.source)), isFalse);
      expect(r.s.canGoBack, isFalse);
    });

    test(
      'the back arrow opens the nearest earlier answer, then cancels',
      () async {
        await r.toCity();
        expect(r.s.canGoBack, isTrue);
        r.c.back();
        expect(r.s.editing, ConvStep.interests, reason: 'nearest answer first');
        expect(r.s.canGoBack, isTrue);
        r.c.back();
        expect(r.s.editing, isNull);
        expect(r.s.step, ConvStep.city);
      },
    );

    test('there is nothing to go back to before the first answer', () async {
      await r.toSource();
      expect(r.s.canGoBack, isFalse);
    });

    test('an edit is counted, with the step only', () async {
      await r.toCity();
      r.c.editAnswer(r.answerOf(ConvStep.interests));
      final e = r.analytics.named(ObEvents.editUsed).single;
      expect(e.properties['step'], 'interests');
    });
  });

  group('permissions, one at a time', () {
    Future<void> toPermissions() async {
      await r.toCity();
      r.c.selectCity('Accra');
      await r.c.submitCity();
    }

    test(
      'notifications first, with its reason, then contacts, then KYC',
      () async {
        r.repo.onCity = (_) async {};
        await toPermissions();
        expect(r.s.step, ConvStep.permNotifications);
        expect(r.perms.requested, isEmpty, reason: 'asking waits for "Allow"');
        expect(
          r.s.thread.map((t) => t.text),
          contains('Want a nudge when your order is on its way?'),
        );
        await r.c.decidePermission(allow: true);
        expect(r.perms.requested, [OnboardingPermission.notifications]);
        expect(r.answerOf(ConvStep.permNotifications).text, 'Notifications on');
        expect(r.s.step, ConvStep.permContacts);
        await r.c.decidePermission(allow: true);
        expect(r.perms.requested.last, OnboardingPermission.contacts);
        expect(
          r.s.thread.map((t) => t.text),
          contains('2 of your contacts are already on Azaman.'),
        );
        expect(r.s.step, ConvStep.kyc);
      },
    );

    test('"Not now" never asks the system and never blocks', () async {
      r.repo.onCity = (_) async {};
      await toPermissions();
      await r.c.decidePermission(allow: false);
      await r.c.decidePermission(allow: false);
      expect(r.perms.requested, isEmpty);
      expect(r.s.step, ConvStep.kyc);
      expect(r.s.busy, isFalse);
      final choices = r.analytics.named(ObEvents.permissionResult);
      expect(choices.map((e) => e.properties['result']), [
        'not_now',
        'not_now',
      ]);
    });

    test(
      'a refusal by the system is a calm "Not now", not a dead end',
      () async {
        r.repo.onCity = (_) async {};
        r.perms.results[OnboardingPermission.notifications] =
            const PermissionResult(PermissionOutcome.denied);
        await toPermissions();
        await r.c.decidePermission(allow: true);
        expect(r.answerOf(ConvStep.permNotifications).text, 'Not now');
        expect(
          r.s.thread.map((t) => t.text),
          contains('No problem. You can turn it on later in Settings.'),
        );
        expect(r.s.step, ConvStep.permContacts);
      },
    );

    test('an unknown friend count shows no number', () async {
      r.repo.onCity = (_) async {};
      r.perms.results[OnboardingPermission.contacts] = const PermissionResult(
        PermissionOutcome.granted,
      );
      await toPermissions();
      await r.c.decidePermission(allow: false);
      await r.c.decidePermission(allow: true);
      expect(
        r.s.thread.map((t) => t.text),
        contains('We could not count your friends just now.'),
      );
    });

    for (final (name, result, line) in [
      (
        'a chosen contact with no number is said so',
        const PermissionResult(PermissionOutcome.granted, noNumber: true),
        'That contact has no phone number we can check.',
      ),
      (
        'one person not found is not "none of your contacts"',
        const PermissionResult(PermissionOutcome.granted, friendsFound: 0),
        'We could not find that person on Azaman.',
      ),
      (
        'closing the contact picker points to Chats, not Settings',
        const PermissionResult(PermissionOutcome.denied),
        'No problem. You can find friends any time from Chats.',
      ),
    ]) {
      test(name, () async {
        r.repo.onCity = (_) async {};
        r.perms.results[OnboardingPermission.contacts] = result;
        await toPermissions();
        await r.c.decidePermission(allow: false);
        await r.c.decidePermission(allow: true);
        expect(r.s.thread.map((t) => t.text), contains(line));
        expect(r.s.step, ConvStep.kyc);
      });
    }

    test('a failed lookup is said, not hidden', () async {
      r.repo.onCity = (_) async {};
      r.perms.results[OnboardingPermission.contacts] = const PermissionResult(
        PermissionOutcome.lookupFailed,
      );
      await toPermissions();
      await r.c.decidePermission(allow: false);
      await r.c.decidePermission(allow: true);
      expect(
        r.s.thread.map((t) => t.text),
        contains("We couldn't look just now."),
      );
      expect(r.s.step, ConvStep.kyc);
    });

    test('a permission already decided is not asked again', () async {
      r.repo.onCity = (_) async {};
      r.perms.available = {
        OnboardingPermission.notifications: PermissionAvailability.decided,
        OnboardingPermission.contacts: PermissionAvailability.unavailable,
      };
      await toPermissions();
      expect(r.s.step, ConvStep.kyc);
      expect(r.perms.requested, isEmpty);
    });

    test('the choices are remembered for resume, nothing else', () async {
      r.repo.onCity = (_) async {};
      await toPermissions();
      await r.c.decidePermission(allow: true);
      await r.settle();
      expect(r.store.saved!.permissions, {'notifications': 'allow'});
      expect(r.store.saved!.step, ConvStep.permContacts);
    });

    test(
      'resume lands on a permission step and asks only if still askable',
      () async {
        r.store.saved = _progress(
          step: ConvStep.permContacts,
          permissions: {'notifications': 'allow'},
        );
        r.repo.onFetch = () async => const ServerOnboarding(
          completed: false,
          howHeard: HeardAbout.media,
          interests: [Vertical.eat],
        );
        await r.c.resume();
        expect(r.s.step, ConvStep.permContacts);
        expect(r.perms.requested, isEmpty);
      },
    );
  });

  group('analytics are anonymous', () {
    test('only section 13 names; personal values cannot be built', () {
      expect(
        () => OnboardingEvent.of('ob_unknown', const {}),
        throwsArgumentError,
      );
      for (final bad in ['@kofi', 'AMA10', 'kofi@example.com', 'Kofi Mensah']) {
        expect(
          () => OnboardingEvent.of(ObEvents.sourceSelected, {'option': bad}),
          throwsArgumentError,
          reason: bad,
        );
      }
      expect(
        OnboardingEvent.of(ObEvents.sourceSelected, const {
          'option': 'friend',
        }).properties,
        {'option': 'friend'},
      );
    });

    test('a whole run emits events and none carries the handle, e-mail, '
        'code or city', () async {
      r.repo.onCity = (_) async {};
      r.repo.onKycLater = () async {};
      await r.c.resume();
      r.c.motionTier = 'lite';
      r.c.onHandleChanged('kofi');
      await r.settle();
      await r.c.submitHandle();
      r.c.chooseEmail();
      r.c.submitEmail('kofi@example.com');
      await r.c.submitPassword('kofi@example.com', 'Passw0rdOK');
      r.c.continueFromCelebration();
      r.c.continueFromAccess();
      r.c.selectSource(HeardAbout.friend);
      await r.c.submitSource();
      await r.c.submitReferral('AMA10');
      r.c.toggleInterest(Vertical.eat);
      await r.c.submitInterests();
      r.c.selectCity('Accra');
      await r.c.submitCity();
      await r.c.decidePermission(allow: false);
      await r.c.decidePermission(allow: false);
      await r.c.kycLater();
      await r.c.finish();

      final names = r.analytics.events.map((e) => e.name).toSet();
      expect(
        names,
        containsAll([
          ObEvents.started,
          ObEvents.stepViewed,
          ObEvents.stepCompleted,
          ObEvents.handleChecked,
          ObEvents.handleHold,
          ObEvents.signinMethod,
          ObEvents.sourceSelected,
          ObEvents.referralResult,
          ObEvents.interestsSelected,
          ObEvents.permissionResult,
          ObEvents.completed,
        ]),
      );
      expect(names.difference(ObEvents.all), isEmpty);
      final dump = r.analytics.events.map((e) => e.toString()).join('\n');
      for (final personal in [
        'kofi',
        'example.com',
        'AMA10',
        'ama10',
        'accra',
        'Accra',
        'Passw0rd',
      ]) {
        expect(dump, isNot(contains(personal)), reason: personal);
      }
      expect(
        r.analytics.events.every((e) => e.properties['tier'] != null),
        isTrue,
      );
      expect(r.analytics.named(ObEvents.handleChecked).first.properties, {
        'step': 'handle',
        'tier': 'lite',
        'result': 'free',
        'attempts': '1',
      });
      expect(
        r.analytics.named(ObEvents.handleHold).single.properties['result'],
        'held',
      );
      expect(
        r.analytics.named(ObEvents.completed).single.properties['duration'],
        'lt5s',
      );
    });

    test('buckets follow the note', () {
      expect(durationBucket(const Duration(seconds: 4)), 'lt5s');
      expect(durationBucket(const Duration(seconds: 5)), '5to15s');
      expect(durationBucket(const Duration(seconds: 15)), '15to60s');
      expect(durationBucket(const Duration(seconds: 61)), 'gt60s');
      expect(attemptBucket(1), '1');
      expect(attemptBucket(3), '2to3');
      expect(attemptBucket(4), '4plus');
    });

    test('a broken sink never breaks the conversation', () async {
      final c = ProviderContainer(
        overrides: [
          onboardingRepositoryProvider.overrideWithValue(FakeRepo()),
          onboardingHandleDebounceProvider.overrideWithValue(Duration.zero),
          onboardingProgressStoreProvider.overrideWithValue(
            FakeProgressStore(),
          ),
          onboardingAnalyticsProvider.overrideWithValue(_ThrowingSink()),
        ],
      );
      addTearDown(c.dispose);
      c.listen(conversationControllerProvider, (_, _) {});
      final ctrl = c.read(conversationControllerProvider.notifier);
      ctrl.onHandleChanged('kofi');
      await pumpEventQueue();
      await ctrl.submitHandle();
      expect(c.read(conversationControllerProvider).step, ConvStep.signIn);
    });
  });
}

class _ThrowingSink implements OnboardingAnalytics {
  @override
  void track(OnboardingEvent event) => throw StateError('sink down');
}
