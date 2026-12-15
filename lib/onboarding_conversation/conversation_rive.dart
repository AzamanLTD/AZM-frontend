// =============================================================================
// AZAMAN — CONVERSATIONAL ONBOARDING: THE RIVE ANIMATION SET
//
// Plays the four artboards built in AZM-assets (rive/ONBOARDING_RIVE.md), one
// file each:
//
//   az_greeter.riv      artboard greeter       machine Greeter
//   az_celebrate.riv    artboard celebrate     machine Celebrate
//   az_thinking.riv     artboard thinking      machine Thinking
//   az_chapter_wipe.riv artboard chapter_wipe  machine Wipe
//
// The conversation never waits for Rive. Each slot shows the Flutter stand-in
// (and the static logo) at once. When its file has loaded and bound within
// 1.5 s the artboard takes over; if the file is missing, slow, unparsable or
// has no matching artboard, the stand-in simply stays. Still (and reduced
// motion) keeps the stand-in's settled frame, so Rive never plays when the
// person asked for no movement; every machine also receives `reducedMotion`.
//
// The handle on the celebrate pill is drawn by Flutter on top of the artboard
// (the file has no font): centred at 50% x, 83% y, 156 x 46 of 320.
//
// Not yet run against the real runtime on a device (see the PR notes).
// =============================================================================

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rive/rive.dart' as rive;

import 'package:azaman/onboarding_conversation/conversation_animation.dart';
import 'package:azaman/visual/az_tier.dart';

/// What one artboard needs to be opened.
class RiveSlotSpec {
  const RiveSlotSpec(this.asset, this.artboard, this.machine);
  final String asset;
  final String artboard;
  final String machine;
}

const RiveSlotSpec kGreeterRive = RiveSlotSpec(
  'assets/rive/az_greeter.riv',
  'greeter',
  'Greeter',
);
const RiveSlotSpec kCelebrateRive = RiveSlotSpec(
  'assets/rive/az_celebrate.riv',
  'celebrate',
  'Celebrate',
);
const RiveSlotSpec kThinkingRive = RiveSlotSpec(
  'assets/rive/az_thinking.riv',
  'thinking',
  'Thinking',
);
const RiveSlotSpec kWipeRive = RiveSlotSpec(
  'assets/rive/az_chapter_wipe.riv',
  'chapter_wipe',
  'Wipe',
);

/// The view-model inputs a slot sets, by name. Values: bool, num, String
/// (enum case) or Color. Pure, so the mapping is testable.
Map<String, Object> riveInputsFor(SlotRequest r) {
  final tier = r.tier.name;
  final still = r.tier == AzTier.still;
  switch (r.slot) {
    case OnboardingSlot.greeter:
      return {
        'listening': r.listening,
        'typing': false,
        'mood': r.mood,
        'offline': r.offline,
        'accent': r.accent,
        'reducedMotion': still,
        'tier': tier,
      };
    case OnboardingSlot.celebrate:
      return {'intensity': tier, 'accent': r.accent, 'reducedMotion': still};
    case OnboardingSlot.thinking:
      return {
        'busy': r.busy,
        'accent': r.accent,
        'reducedMotion': still,
        'tier': tier,
      };
    case OnboardingSlot.chapterWipe:
      return {
        'chapter': r.chapter,
        'accent': r.accent,
        'reducedMotion': still,
        'tier': tier,
      };
  }
}

class RiveOnboardingAnimations extends OnboardingAnimationSet {
  RiveOnboardingAnimations({
    OnboardingAnimationSet fallback = const NativeOnboardingAnimations(),
  }) : _fallback = fallback;

  final OnboardingAnimationSet _fallback;

  /// Tests may force the runtime off or on; null decides by environment (off
  /// under `flutter test`, like the Seal).
  @visibleForTesting
  static bool? debugUseRive;

  /// Tests may replace file loading (return null to simulate a failure).
  @visibleForTesting
  static Future<rive.File?> Function(String asset)? debugLoader;

  /// Forget loaded files (tests).
  @visibleForTesting
  static void debugReset() => _files.clear();

  static bool get _allowed {
    final forced = debugUseRive;
    if (forced != null) return forced;
    if (kIsWeb) return true;
    return !Platform.environment.containsKey('FLUTTER_TEST');
  }

  static final Map<String, Future<rive.File?>> _files = {};

  /// How long the stand-in waits for a file before it stays for good.
  static const Duration loadBudget = Duration(milliseconds: 1500);

  static Future<rive.File?> _load(String asset) => _files[asset] ??= () async {
    try {
      final loader = debugLoader;
      final f = loader != null
          ? await loader(asset)
          : await rive.File.asset(asset, riveFactory: rive.Factory.rive);
      return f;
    } catch (_) {
      return null;
    }
  }().timeout(loadBudget, onTimeout: () => null);

  @override
  Widget build(BuildContext context, SlotRequest r) {
    final stand = _fallback.build(context, r);
    if (!_allowed) return stand;
    switch (r.slot) {
      case OnboardingSlot.greeter:
        // The greeter is the settled real mark at the size the screen asks
        // for. The artboard drew the tiers small with gaps between them, so
        // the stand-in (which honours the size, the breath and the mood) is
        // used instead; the file is kept for a redrawn artboard.
        return stand;
      case OnboardingSlot.celebrate:
        if (r.tier == AzTier.still) return stand;
        final box = r.size * 2.4;
        return _RiveSlot(
          key: const ValueKey('rive-celebrate'),
          spec: kCelebrateRive,
          request: r,
          fallback: stand,
          size: box,
          fireOnLoad: const ['fire'],
          overlay: _HandlePill(handle: r.handle, box: box),
        );
      case OnboardingSlot.thinking:
        if (r.tier == AzTier.still || !r.busy) return stand;
        return _RiveSlot(
          key: const ValueKey('rive-thinking'),
          spec: kThinkingRive,
          request: r,
          fallback: stand,
          size: r.size,
        );
      case OnboardingSlot.chapterWipe:
        // The wipe is the one slot that fills the screen: Full only.
        if (r.tier != AzTier.full || r.chapter == 0) return stand;
        return _RiveWipe(
          key: ValueKey('rive-wipe-${r.chapter}'),
          request: r,
          fallback: stand,
        );
    }
  }
}

/// The handle, drawn by Flutter on the celebrate pill.
class _HandlePill extends StatelessWidget {
  const _HandlePill({required this.handle, required this.box});
  final String? handle;
  final double box;

  @override
  Widget build(BuildContext context) {
    final w = box * 156 / 320;
    final h = box * 46 / 320;
    return Positioned(
      left: box * 0.5 - w / 2,
      top: box * 0.83 - h / 2,
      width: w,
      height: h,
      child: Semantics(
        label: '@${handle ?? '—'}',
        excludeSemantics: true,
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '@${handle ?? '—'}',
              key: const Key('conv-celebrate-handle'),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

void _apply(rive.ViewModelInstance vmi, Map<String, Object> inputs) {
  for (final e in inputs.entries) {
    final v = e.value;
    try {
      if (v is bool) {
        vmi.boolean(e.key)?.value = v;
      } else if (v is num) {
        vmi.number(e.key)?.value = v.toDouble();
      } else if (v is String) {
        vmi.enumerator(e.key)?.value = v;
      } else if (v is Color) {
        vmi.color(e.key)?.value = v;
      }
    } catch (_) {
      // An input the file does not have is skipped, never fatal.
    }
  }
}

/// Opens [spec], shows [fallback] until it plays.
class _RiveSlot extends StatefulWidget {
  const _RiveSlot({
    super.key,
    required this.spec,
    required this.request,
    required this.fallback,
    required this.size,
    this.fireOnLoad = const [],
    this.overlay,
  });

  final RiveSlotSpec spec;
  final SlotRequest request;
  final Widget fallback;
  final double size;
  final List<String> fireOnLoad;
  final Widget? overlay;

  @override
  State<_RiveSlot> createState() => _RiveSlotState();
}

class _RiveSlotState extends State<_RiveSlot> {
  rive.RiveWidgetController? _controller;
  rive.ViewModelInstance? _vmi;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    final file = await RiveOnboardingAnimations._load(widget.spec.asset);
    if (!mounted || file == null) return;
    try {
      final c = rive.RiveWidgetController(
        file,
        artboardSelector: rive.ArtboardSelector.byName(widget.spec.artboard),
        stateMachineSelector: rive.StateMachineSelector.byName(
          widget.spec.machine,
        ),
      );
      final vmi = c.dataBind(rive.DataBind.auto());
      _apply(vmi, riveInputsFor(widget.request));
      for (final t in widget.fireOnLoad) {
        vmi.trigger(t)?.trigger();
      }
      setState(() {
        _controller = c;
        _vmi = vmi;
      });
    } catch (_) {
      // Anything wrong with the file or the runtime: the stand-in stays.
    }
  }

  @override
  void didUpdateWidget(_RiveSlot old) {
    super.didUpdateWidget(old);
    final vmi = _vmi;
    if (vmi != null) _apply(vmi, riveInputsFor(widget.request));
  }

  @override
  void dispose() {
    _controller?.dispose();
    _vmi?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (c == null) return widget.fallback;
    // Decorative: the words nearby carry the meaning.
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: widget.size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: rive.RiveWidget(controller: c, fit: rive.Fit.contain),
            ),
            ?widget.overlay,
          ],
        ),
      ),
    );
  }
}

/// Plays the wipe once by scrubbing `progress` from 0 to 100 in 450 ms.
class _RiveWipe extends StatefulWidget {
  const _RiveWipe({super.key, required this.request, required this.fallback});
  final SlotRequest request;
  final Widget fallback;

  @override
  State<_RiveWipe> createState() => _RiveWipeState();
}

class _RiveWipeState extends State<_RiveWipe>
    with SingleTickerProviderStateMixin {
  late final AnimationController _t = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
  );
  rive.RiveWidgetController? _controller;
  rive.ViewModelInstance? _vmi;

  @override
  void initState() {
    super.initState();
    _t.addListener(() {
      _vmi?.number('progress')?.value = _t.value * 100;
    });
    _open();
  }

  Future<void> _open() async {
    final file = await RiveOnboardingAnimations._load(kWipeRive.asset);
    if (!mounted || file == null) return;
    try {
      final c = rive.RiveWidgetController(
        file,
        artboardSelector: rive.ArtboardSelector.byName(kWipeRive.artboard),
        stateMachineSelector: rive.StateMachineSelector.byName(
          kWipeRive.machine,
        ),
      );
      final vmi = c.dataBind(rive.DataBind.auto());
      _apply(vmi, riveInputsFor(widget.request));
      vmi.number('progress')?.value = 0;
      setState(() {
        _controller = c;
        _vmi = vmi;
      });
      _t.forward();
    } catch (_) {
      // The stand-in stays.
    }
  }

  @override
  void dispose() {
    _t.dispose();
    _controller?.dispose();
    _vmi?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (c == null) return widget.fallback;
    if (_t.isCompleted) return const SizedBox.shrink();
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _t,
          builder: (_, _) => _t.isCompleted
              ? const SizedBox.shrink()
              : rive.RiveWidget(controller: c, fit: rive.Fit.cover),
        ),
      ),
    );
  }
}

/// The set the screen uses: Rive artboards over the Flutter stand-in.
final onboardingAnimationsProvider = Provider<OnboardingAnimationSet>(
  (ref) => RiveOnboardingAnimations(),
);
