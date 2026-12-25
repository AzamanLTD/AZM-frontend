import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_motion_host.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/logo_trace_loader.dart';
import 'package:azaman/widgets/premium_shimmer.dart';
import 'package:azaman/widgets/thinking_orb.dart';

class _Loop extends StatefulWidget {
  const _Loop({this.when = true});
  final bool when;

  @override
  State<_Loop> createState() => _LoopState();
}

class _LoopState extends State<_Loop> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    c.loopInMotion(context, reverse: true, rest: 0.4, when: widget.when);
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

/// The app's binding for these tests, to read its answer directly.
class _HomeApp extends StatelessWidget {
  const _HomeApp({required this.child, this.os = false});
  final Widget child;
  final bool os;

  @override
  Widget build(BuildContext context) => ProviderScope(
    child: MaterialApp(
      builder: (context, page) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: os),
        child: AzMotionHost(child: page!),
      ),
      home: Scaffold(body: Center(child: child)),
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AzSensory.apply(const SensoryPreferences());
    AzSensory.stillChosen = false;
  });
  tearDown(() {
    AzSensory.apply(const SensoryPreferences());
    AzSensory.stillChosen = false;
  });

  _LoopState loop(WidgetTester tester) => tester.state(find.byType(_Loop));
  WidgetRef refOf(WidgetTester tester) =>
      tester.element(find.byType(AzMotionHost)) as WidgetRef;

  test('Still wins, then the app choice, then the phone', () {
    expect(AzSensory.reducesMotion(false), isFalse);
    expect(AzSensory.reducesMotion(true), isTrue);
    AzSensory.apply(const SensoryPreferences(forceReduceMotion: false));
    expect(AzSensory.reducesMotion(true), isFalse);
    AzSensory.apply(const SensoryPreferences(forceReduceMotion: true));
    expect(AzSensory.reducesMotion(false), isTrue);
    AzSensory.apply(const SensoryPreferences(forceReduceMotion: false));
    AzSensory.stillChosen = true;
    expect(AzSensory.reducesMotion(false), isTrue);
  });

  testWidgets('a loop stops and starts with the app setting while open', (
    tester,
  ) async {
    await tester.pumpWidget(const _HomeApp(child: _Loop()));
    await tester.pump(const Duration(milliseconds: 50));
    expect(loop(tester).c.isAnimating, isTrue);

    await refOf(tester).read(sensoryProvider).setForceReduceMotion(true);
    await tester.pump();
    expect(loop(tester).c.isAnimating, isFalse);
    expect(loop(tester).c.value, 0.4);

    await refOf(tester).read(sensoryProvider).setForceReduceMotion(null);
    await tester.pump();
    expect(loop(tester).c.isAnimating, isTrue);
  });

  testWidgets('choosing the Still look holds a loop still', (tester) async {
    await tester.pumpWidget(const _HomeApp(child: _Loop()));
    await tester.pump(const Duration(milliseconds: 50));
    await refOf(
      tester,
    ).read(azTierControllerProvider.notifier).setOverride(AzTierOverride.still);
    await tester.pump();
    expect(loop(tester).c.isAnimating, isFalse);
  });

  testWidgets('a loop that is not wanted rests', (tester) async {
    await tester.pumpWidget(const _HomeApp(child: _Loop(when: false)));
    expect(loop(tester).c.isAnimating, isFalse);
  });

  testWidgets('MediaQuery carries the app choice to every page', (
    tester,
  ) async {
    late bool below;
    Widget app({required bool os}) => _HomeApp(
      os: os,
      child: Builder(
        builder: (context) {
          below = MediaQuery.disableAnimationsOf(context);
          return const SizedBox();
        },
      ),
    );
    await tester.pumpWidget(app(os: true));
    await tester.pump();
    expect(below, isTrue);
    await refOf(tester).read(sensoryProvider).setForceReduceMotion(false);
    await tester.pump();
    expect(below, isFalse);
  });

  for (final (name, child) in <(String, Widget)>[
    ('logo loader', const LogoTraceLoader()),
    ('thinking dots', const ThinkingOrb()),
    ('shimmer', const PremiumShimmer(child: SizedBox(width: 40, height: 40))),
  ]) {
    testWidgets('$name is a still picture with reduced motion', (tester) async {
      await tester.pumpWidget(_HomeApp(os: true, child: child));
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.byWidget(child), findsOneWidget);
    });
  }
}
