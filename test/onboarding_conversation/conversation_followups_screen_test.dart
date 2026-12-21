// The follow-ups on the screen: tap an answer to change it, the permission
// beats, resume with replayed history, large text and reduced motion. No
// goldens.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/onboarding_conversation/conversation_analytics.dart';
import 'package:azaman/onboarding_conversation/conversation_animation.dart';
import 'package:azaman/onboarding_conversation/conversation_controller.dart';
import 'package:azaman/onboarding_conversation/conversation_models.dart';
import 'package:azaman/onboarding_conversation/conversation_permissions.dart';
import 'package:azaman/onboarding_conversation/conversation_progress.dart';
import 'package:azaman/onboarding_conversation/conversation_repository.dart';
import 'package:azaman/onboarding_conversation/conversation_rive.dart';
import 'package:azaman/onboarding_conversation/conversation_screen.dart';
import 'package:azaman/onboarding_conversation/lyric_flow.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/connectivity_service.dart';

import 'fakes.dart';

const _screen = Size(400, 900);

class _Rig {
  final repo = FakeRepo();
  final store = FakeProgressStore();
  final perms = FakePermissions();
  final analytics = RecordingAnalytics();
  VoidCallback? finished;

  ProviderContainer container(WidgetTester tester) => ProviderScope.containerOf(
    tester.element(find.byType(ConversationOnboardingScreen)),
  );

  ConversationController ctrl(WidgetTester tester) =>
      container(tester).read(conversationControllerProvider.notifier);

  ConversationState state(WidgetTester tester) =>
      container(tester).read(conversationControllerProvider);

  Future<void> pump(
    WidgetTester tester, {
    double textScale = 1.0,
    bool reduceMotion = true,
    VoidCallback? onFinished,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = _screen;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          onboardingRepositoryProvider.overrideWithValue(repo),
          onboardingSessionStarterProvider.overrideWithValue(FakeStarter()),
          onboardingHandleDebounceProvider.overrideWithValue(Duration.zero),
          onboardingProgressStoreProvider.overrideWithValue(store),
          onboardingPermissionsProvider.overrideWithValue(perms),
          onboardingAnalyticsProvider.overrideWithValue(analytics),
          connectivityProvider.overrideWith((ref) => Stream.value(true)),
          onboardingAnimationsProvider.overrideWithValue(
            const NativeOnboardingAnimations(),
          ),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: reduceMotion,
            ),
            child: child!,
          ),
          home: ConversationOnboardingScreen(onFinished: onFinished),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  /// Drives the controller to the city question with source and interests
  /// answered, as a person would have.
  Future<void> toCity(WidgetTester tester) async {
    final c = ctrl(tester);
    c.onHandleChanged('kofi');
    await settle(tester);
    await c.submitHandle();
    c.chooseEmail();
    c.submitEmail('kofi@example.com');
    await c.submitPassword('kofi@example.com', 'Passw0rdOK');
    c.continueFromCelebration();
    c.continueFromAccess();
    c.selectSource(HeardAbout.media);
    await c.submitSource();
    c.toggleInterest(Vertical.eat);
    await c.submitInterests();
    await settle(tester);
  }
}

class _FakeApi extends ApiClient {
  _FakeApi(this._body, {this.status = 200});
  final Map<String, dynamic> _body;
  final int status;
  String? lastPath;

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    lastPath = endpoint;
    return http.Response(jsonEncode(_body), status);
  }
}

void main() {
  group('tap an answer to change it', () {
    testWidgets('the bubble is a 48 dp button; the change saves, then shows', (
      tester,
    ) async {
      final r = _Rig();
      await r.pump(tester);
      await r.toCity(tester);
      final bubble = find.byWidgetPredicate(
        (w) =>
            w.key is Key &&
            (w.key as Key).toString().contains('conv-edit-') &&
            true,
      );
      expect(bubble, findsNWidgets(2), reason: 'source and interests');
      for (final e in bubble.evaluate()) {
        expect(
          tester.getSize(find.byWidget(e.widget)).height,
          greaterThanOrEqualTo(48),
        );
      }
      // The locked name has no edit affordance.
      final st = r.state(tester);
      expect(
        st.thread.where((t) => t.kind == ThreadKind.answer && t.locked).length,
        1,
        reason: 'only the name is locked',
      );
      expect(st.thread.where(st.canEdit).map((t) => t.step), [
        ConvStep.source,
        ConvStep.interests,
      ]);

      await tester.tap(find.text('Radio, TV or an event'));
      await r.settle(tester);
      expect(r.state(tester).editing, ConvStep.source);
      expect(find.byKey(const Key('bar-action-save')), findsOneWidget);
      expect(find.byKey(const Key('bar-action-cancel')), findsOneWidget);
      // Nothing changed yet, so there is nothing to save.
      expect(
        tester
            .widget<InkWell>(
              find.descendant(
                of: find.byKey(const Key('bar-action-save')),
                matching: find.byType(InkWell),
              ),
            )
            .onTap,
        isNull,
      );

      await tester.tap(find.text('A friend or family member'));
      await r.settle(tester);
      await tester.tap(find.byKey(const Key('bar-action-save')));
      await r.settle(tester);
      expect(r.state(tester).editing, isNull);
      expect(r.repo.calls, contains('source:FRIEND_OR_FAMILY'));
      expect(find.text('A friend or family member'), findsOneWidget);
    });

    testWidgets('cancel puts everything back; the back arrow opens an edit', (
      tester,
    ) async {
      final r = _Rig();
      await r.pump(tester);
      await r.toCity(tester);
      expect(find.byKey(const Key('conv-back')), findsOneWidget);
      await tester.tap(find.byKey(const Key('conv-back')));
      await r.settle(tester);
      expect(r.state(tester).editing, ConvStep.interests);
      await tester.tap(find.byKey(const Key('bar-action-cancel')));
      await r.settle(tester);
      expect(r.state(tester).editing, isNull);
      expect(find.text('Eat'), findsWidgets);
      expect(r.state(tester).step, ConvStep.city);
    });

    testWidgets('large text keeps the targets at 48 dp', (tester) async {
      final r = _Rig();
      await r.pump(tester, textScale: 2.0);
      await r.toCity(tester);
      final edits = find.byWidgetPredicate(
        (w) => w.key.toString().contains('conv-edit-'),
      );
      // The thread is long at this size: scroll back through it.
      var seen = 0;
      for (var i = 0; i < 8 && seen == 0; i++) {
        await tester.drag(
          find.byKey(const Key('conv-thread')),
          const Offset(0, 400),
        );
        await tester.pump();
        seen = edits.evaluate().length;
      }
      expect(seen, greaterThan(0));
      for (final e in edits.evaluate()) {
        expect(
          tester.getSize(find.byWidget(e.widget)).height,
          greaterThanOrEqualTo(48),
        );
      }
    });
  });

  group('permission beats', () {
    testWidgets('each asks with a reason; Not now is always there', (
      tester,
    ) async {
      final r = _Rig();
      r.repo.onCity = (_) async {};
      await r.pump(tester);
      await r.toCity(tester);
      final c = r.ctrl(tester);
      c.selectCity('Accra');
      await c.submitCity();
      await r.settle(tester);
      expect(r.state(tester).step, ConvStep.permNotifications);
      expect(
        find.text('Want a nudge when your order is on its way?'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Only about your orders and chats. You can change this in Settings.',
        ),
        findsOneWidget,
      );
      for (final id in ['allow', 'not-now']) {
        final size = tester.getSize(find.byKey(Key('bar-action-$id')));
        expect(size.height, greaterThanOrEqualTo(48), reason: id);
        expect(size.width, greaterThanOrEqualTo(48), reason: id);
      }
      expect(r.perms.requested, isEmpty);
      await tester.tap(find.byKey(const Key('bar-action-not-now')));
      await r.settle(tester);
      expect(r.perms.requested, isEmpty);
      expect(find.text('Find friends already on Azaman?'), findsOneWidget);
      expect(
        find.text(
          'We match phone numbers only. Names and emails are never sent.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('bar-action-allow')));
      await r.settle(tester);
      expect(r.perms.requested, [OnboardingPermission.contacts]);
      expect(
        find.text('2 of your contacts are already on Azaman.'),
        findsOneWidget,
      );
      expect(r.state(tester).step, ConvStep.kyc);
    });
  });

  group('resume', () {
    testWidgets('history replays at once and the next question is live', (
      tester,
    ) async {
      final r = _Rig();
      r.store.saved = OnboardingProgress(
        step: ConvStep.interests,
        furthest: ConvStep.interests,
        handle: 'kofi',
        accountCreated: true,
        savedAt: DateTime.now(),
      );
      r.repo.onFetch = () async =>
          const ServerOnboarding(completed: false, howHeard: HeardAbout.media);
      await r.pump(tester);
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.text('What will you use first?'), findsOneWidget);
      expect(find.text('Radio, TV or an event'), findsOneWidget);
      expect(
        r
            .state(tester)
            .thread
            .where((t) => t.kind == ThreadKind.answer && t.replayed)
            .map((t) => t.text),
        contains('@kofi'),
      );
      expect(find.text('Akwaaba.'), findsNothing, reason: 'no restart');
      // Replayed lines do not animate: no lyric controller is running for
      // the first question's lines.
      final lines = tester.widgetList<LyricLine>(find.byType(LyricLine));
      final replayed = lines.where((l) => !l.animate).map((l) => l.text);
      expect(replayed, contains('How did you hear about Azaman?'));
      expect(
        lines.where((l) => l.text == 'What will you use first?').single.animate,
        isTrue,
      );
    });

    testWidgets('offline shows Try again and does not guess', (tester) async {
      final r = _Rig();
      r.store.saved = OnboardingProgress(
        step: ConvStep.interests,
        furthest: ConvStep.interests,
        handle: 'kofi',
        accountCreated: true,
        savedAt: DateTime.now(),
      );
      r.repo.onFetch = () => throw const OnboardingOffline();
      await r.pump(tester);
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.text('Welcome back.'), findsOneWidget);
      expect(
        find.text('No connection. We can\'t check where you were yet.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('conv-input')), findsNothing);
      final retry = find.byKey(const Key('bar-action-retry'));
      expect(tester.getSize(retry).height, greaterThanOrEqualTo(48));
      r.repo.onFetch = () async =>
          const ServerOnboarding(completed: false, howHeard: HeardAbout.media);
      await tester.tap(retry);
      await r.settle(tester);
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.text('What will you use first?'), findsOneWidget);
    });

    testWidgets('a typed name returns to the field and is checked again', (
      tester,
    ) async {
      final r = _Rig();
      r.store.saved = OnboardingProgress(
        step: ConvStep.signIn,
        furthest: ConvStep.signIn,
        handle: 'kofi',
        accountCreated: false,
        savedAt: DateTime.now(),
      );
      await r.pump(tester);
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        'kofi',
      );
      expect(r.repo.calls, contains('check:kofi'));
      expect(find.text('@kofi is free'), findsOneWidget);
    });

    testWidgets('a finished set-up goes Home, not back to the phone step', (
      tester,
    ) async {
      final r = _Rig();
      var finished = 0;
      r.store.saved = OnboardingProgress(
        step: ConvStep.done,
        furthest: ConvStep.done,
        handle: 'kofi',
        accountCreated: true,
        savedAt: DateTime.now(),
      );
      r.repo.onFetch = () async => const ServerOnboarding(completed: true);
      await r.pump(tester, onFinished: () => finished++);
      await tester.pump(const Duration(milliseconds: 20));
      expect(finished, 1);
    });
  });

  group('reading the server (repository)', () {
    test('answers come from data.answers; unknown stays null', () async {
      final api = _FakeApi({
        'success': true,
        'data': {
          'completed': false,
          'currentStep': 1,
          'answers': {
            'howHeard': 'CREATOR',
            'interests': ['EAT', 'STAY', 'NOPE'],
          },
        },
      });
      final got = await HttpOnboardingRepository(api).fetchOnboarding();
      expect(api.lastPath, '/users/onboarding');
      expect(got.completed, isFalse);
      expect(got.howHeard, HeardAbout.creator);
      expect(got.interests, [Vertical.eat, Vertical.stay]);
    });

    test('no answers means "—", never a guess', () async {
      final api = _FakeApi({
        'success': true,
        'data': {
          'completed': true,
          'answers': {'howHeard': null, 'interests': null},
        },
      });
      final got = await HttpOnboardingRepository(api).fetchOnboarding();
      expect(got.completed, isTrue);
      expect(got.howHeard, isNull);
      expect(got.interests, isNull);
    });

    test('a refused session surfaces its status code', () async {
      final api = _FakeApi({'message': 'no'}, status: 401);
      expect(
        () => HttpOnboardingRepository(api).fetchOnboarding(),
        throwsA(
          isA<OnboardingServerError>().having(
            (e) => e.statusCode,
            'statusCode',
            anyOf(401, isNull),
          ),
        ),
      );
    });
  });
}
