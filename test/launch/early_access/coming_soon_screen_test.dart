// The early-access screen (the only trace of a waiting feature): its single
// Notify me action, the honest sign-up states, sizes, and that a waiting
// feature is built nowhere else.
import 'dart:async';
import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/launch/early_access_signup.dart';
import 'package:azaman/launch/early_access/coming_soon_screen.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/theme_provider.dart';

class _Repo implements EarlyAccessRepository {
  _Repo(this.onJoin);
  final Future<void> Function() onJoin;
  int calls = 0;
  void Function(EarlyAccessContact?)? onContact;
  Set<LaunchFeature> joined = <LaunchFeature>{};

  @override
  Future<void> join(LaunchFeature feature, {EarlyAccessContact? contact}) {
    calls++;
    onContact?.call(contact);
    return onJoin();
  }

  @override
  Future<Set<LaunchFeature>> mine() async => joined;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<ThemeProvider> loadedTheme() async {
    final p = ThemeProvider();
    var guard = 0;
    while (!p.isLoaded && guard++ < 100) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    expect(p.isLoaded, isTrue);
    return p;
  }

  Future<ProviderContainer> pumpApp(
    WidgetTester tester,
    Widget home, {
    double textScale = 1.0,
    EarlyAccessRepository? repo,
    bool signedIn = true,
    List<Override> extra = const [],
  }) async {
    tester.view.physicalSize = const Size(1170, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final tp = (await tester.runAsync(loadedTheme))!;
    final container = ProviderContainer(
      overrides: [
        themeProvider.overrideWith((ref) => tp),
        if (repo != null) earlyAccessRepositoryProvider.overrideWithValue(repo),
        earlyAccessSignedInProvider.overrideWithValue(signedIn),
        ...extra,
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: home,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    return container;
  }

  // The screen has its own Notify me; the sheet's is the one inside it.
  Finder inSheet(String text) => find.descendant(
    of: find.byKey(const ValueKey('early-access-sheet')),
    matching: find.text(text),
  );

  String allText(WidgetTester tester) => tester
      .widgetList<Text>(find.byType(Text))
      .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
      .join(' | ');

  group('the sign-up states in the sheet', () {
    Future<void> openSheet(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('coming-soon-notify')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
    }

    testWidgets('Saving… until the server answers, then You\'re on the list', (
      tester,
    ) async {
      final gate = Completer<void>();
      final repo = _Repo(() => gate.future);
      await pumpApp(
        tester,
        const ComingSoonScreen(feature: LaunchFeature.susu),
        repo: repo,
      );
      await openSheet(tester);
      expect(inSheet('Notify me'), findsOneWidget);
      expect(find.text("You're on the list"), findsNothing);

      await tester.tap(find.byKey(const ValueKey('early-access-notify')));
      await tester.pump();
      expect(find.text('Saving…'), findsOneWidget);
      expect(find.text("You're on the list"), findsNothing);
      // Tapping again while saving sends nothing more.
      await tester.tap(find.byKey(const ValueKey('early-access-notify')));
      await tester.pump();
      expect(repo.calls, 1);

      gate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text("You're on the list"), findsWidgets);
      expect(find.byKey(const ValueKey('early-access-joined')), findsOneWidget);
      expect(find.text('Saving…'), findsNothing);
      expect(find.byKey(const ValueKey('early-access-notify')), findsNothing);
    });

    testWidgets('signed out: asks for an email or phone, sends it once', (
      tester,
    ) async {
      EarlyAccessContact? sent;
      final repo = _Repo(() async {});
      repo.onContact = (c) => sent = c;
      await pumpApp(
        tester,
        const ComingSoonScreen(feature: LaunchFeature.save),
        repo: repo,
        signedIn: false,
      );
      await openSheet(tester);
      expect(
        find.byKey(const ValueKey('early-access-contact')),
        findsOneWidget,
      );

      // Nothing typed: nothing is sent, and it says why.
      await tester.tap(find.byKey(const ValueKey('early-access-notify')));
      await tester.pump();
      expect(repo.calls, 0);
      expect(
        find.text('Check your email or phone number and try again.'),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const ValueKey('early-access-contact')),
        'Ama@Example.com',
      );
      await tester.tap(find.byKey(const ValueKey('early-access-notify')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(repo.calls, 1);
      expect(sent?.email, 'ama@example.com');
      expect(find.byKey(const ValueKey('early-access-joined')), findsOneWidget);
    });

    for (final feature in [
      LaunchFeature.save,
      LaunchFeature.susu,
      LaunchFeature.bills,
    ]) {
      testWidgets(
        'early access keeps Not now above the keyboard and home indicator for ${feature.title}',
        (tester) async {
          final repo = _Repo(() async {});
          await pumpApp(
            tester,
            ComingSoonScreen(feature: feature),
            textScale: 2,
            signedIn: false,
            repo: repo,
          );
          await tester.ensureVisible(
            find.byKey(const ValueKey('coming-soon-notify')),
          );
          await tester.pump();
          await openSheet(tester);
          tester.view.physicalSize = const Size(960, 1770);
          tester.view.padding = const FakeViewPadding(bottom: 102);
          await tester.pump();
          final close = find.byKey(const ValueKey('early-access-close'));
          expect(tester.getBottomLeft(close).dy, lessThan(590 - 34));
          final field = find.byKey(const ValueKey('early-access-contact'));
          await tester.ensureVisible(field);
          await tester.showKeyboard(field);
          tester.view.viewInsets = const FakeViewPadding(bottom: 810);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          expect(tester.takeException(), isNull);
          expect(tester.getBottomLeft(close).dy, lessThan(590 - 270));
          final node = tester.getSemantics(find.bySemanticsLabel('Not now'));
          expect(
            node.getSemanticsData().hasAction(SemanticsAction.tap),
            isTrue,
          );
          expect(node.rect.height, greaterThanOrEqualTo(48));
          await tester.tap(close);
          await tester.pumpAndSettle();
          expect(close, findsNothing);
          expect(repo.calls, 0);
        },
      );
    }

    testWidgets('signed in: no contact field is shown', (tester) async {
      await pumpApp(
        tester,
        const ComingSoonScreen(feature: LaunchFeature.save),
        repo: _Repo(() async {}),
      );
      await openSheet(tester);
      expect(find.byKey(const ValueKey('early-access-contact')), findsNothing);
    });

    testWidgets('already joined on the server: no re-prompt', (tester) async {
      final repo = _Repo(() async {});
      repo.joined = {LaunchFeature.bills};
      await pumpApp(
        tester,
        const ComingSoonScreen(feature: LaunchFeature.bills),
        repo: repo,
      );
      await tester.pump(const Duration(milliseconds: 50));
      await openSheet(tester);
      expect(find.byKey(const ValueKey('early-access-joined')), findsOneWidget);
      expect(find.byKey(const ValueKey('early-access-notify')), findsNothing);
    });

    testWidgets('a failure says Could not save. Try again. and can retry', (
      tester,
    ) async {
      var fail = true;
      final repo = _Repo(() async {
        if (fail) throw StateError('route absent');
      });
      await pumpApp(
        tester,
        const ComingSoonScreen(feature: LaunchFeature.bills),
        repo: repo,
      );
      await openSheet(tester);
      await tester.tap(find.byKey(const ValueKey('early-access-notify')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Could not save. Try again.'), findsOneWidget);
      expect(find.text("You're on the list"), findsNothing);
      expect(inSheet('Notify me'), findsOneWidget);

      fail = false;
      await tester.tap(find.byKey(const ValueKey('early-access-notify')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Could not save. Try again.'), findsNothing);
      expect(find.text("You're on the list"), findsWidgets);
      expect(repo.calls, 2);
    });

    testWidgets('after the sheet closes the screen still offers Notify me', (
      tester,
    ) async {
      await pumpApp(
        tester,
        const ComingSoonScreen(feature: LaunchFeature.save),
        repo: _Repo(() async {}),
      );
      await openSheet(tester);
      await tester.tap(find.byKey(const ValueKey('early-access-close')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const ValueKey('early-access-sheet')), findsNothing);
      expect(find.byKey(const ValueKey('coming-soon-notify')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('coming-soon-notify')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const ValueKey('early-access-sheet')), findsOneWidget);
    });
  });

  group('the screen', () {
    testWidgets('Notify me is its only action; no figure, no preview', (
      tester,
    ) async {
      for (final f in LaunchFeature.values) {
        await pumpApp(tester, ComingSoonScreen(feature: f));
        final text = allText(tester);
        expect(
          RegExp(
            r'(coming soon|balance|top.?up|add cash|stored|joined|'
            r"you're on the list|\bGH\S|usdc|\d|—)",
            caseSensitive: false,
          ).hasMatch(text),
          isFalse,
          reason: '${f.id}: $text',
        );
        expect(
          find.byKey(const ValueKey('coming-soon-notify')),
          findsOneWidget,
        );
        expect(find.byType(BackdropFilter), findsNothing);
        expect(find.byKey(const ValueKey('early-access-sheet')), findsNothing);
      }
    });

    testWidgets('large text: no overflow, targets stay 48dp', (tester) async {
      await pumpApp(
        tester,
        const ComingSoonScreen(feature: LaunchFeature.send),
        textScale: 2.0,
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byKey(const ValueKey('coming-soon-notify'))).height,
        greaterThanOrEqualTo(48),
      );
      // At double text size the page scrolls; bring the button into view.
      await tester.ensureVisible(
        find.byKey(const ValueKey('coming-soon-notify')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('coming-soon-notify')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      expect(tester.takeException(), isNull);
      expect(
        tester
            .getSize(find.byKey(const ValueKey('early-access-notify')))
            .height,
        greaterThanOrEqualTo(48),
      );
    });
  });

  group('LaunchGate', () {
    Widget gate() => const Scaffold(
      body: Column(
        children: [
          LaunchGate(feature: LaunchFeature.susu, child: Text('susu-tile')),
          Text('always'),
        ],
      ),
    );

    testWidgets('a waiting feature builds nothing', (tester) async {
      await pumpApp(tester, gate());
      expect(find.text('susu-tile'), findsNothing);
      expect(find.text('always'), findsOneWidget);
    });

    testWidgets('only the features the server locks disappear', (tester) async {
      await pumpApp(
        tester,
        gate(),
        extra: [
          launchEditionServerProvider.overrideWith((ref) => true),
          lockedFeaturesServerProvider.overrideWith(
            (ref) => {LaunchFeature.save},
          ),
        ],
      );
      expect(find.text('susu-tile'), findsOneWidget);
    });

    testWidgets('edition off: the full app shows it', (tester) async {
      await pumpApp(
        tester,
        gate(),
        extra: [launchEditionServerProvider.overrideWith((ref) => false)],
      );
      expect(find.text('susu-tile'), findsOneWidget);
    });
  });
}
