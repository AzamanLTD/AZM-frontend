// =============================================================================
// AZAMAN — THE RIVE LOADER SET (loader, success, fail, pull-to-refresh)
//
// Plays the four artboards built in AZM-assets (rive/LOADERS_RIVE.md), one
// file each:
//
//   az_loader.riv        artboard loader        machine Loader
//   az_success.riv       artboard success       machine Success
//   az_fail.riv          artboard fail          machine Fail
//   az_pull_refresh.riv  artboard pull_refresh  machine PullRefresh
//
// Every widget reads the app's effects tier (Full / Lite / Still) and reduced
// motion and hands them to the file as the `tier` and `reducedMotion` inputs,
// together with the app accent. The files draw their own still pose for Still
// and reduced motion, so the runtime is used in all three tiers.
//
// The widget never waits for Rive and never throws. Until the file has loaded
// and bound it shows [fallback] (by default the real three-tier mark, drawn
// from assets/brand/azaman_mark.svg, in the accent); if the file is missing,
// slow, unparsable or lacks the artboard, the fallback simply stays. Under
// `flutter test` the runtime is off, like the Seal and the onboarding set.
//
// Success and fail play once, when they are first shown: mount them only AFTER
// the server has answered. Not yet run against the real runtime on a device.
// =============================================================================

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rive/rive.dart' as rive;

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/seal/az_seal_painter.dart';

/// What one artboard needs to be opened.
class AzRiveSpec {
  const AzRiveSpec(this.asset, this.artboard, this.machine);
  final String asset;
  final String artboard;
  final String machine;
}

const AzRiveSpec kAzLoaderRive = AzRiveSpec(
  'assets/rive/az_loader.riv',
  'loader',
  'Loader',
);
const AzRiveSpec kAzSuccessRive = AzRiveSpec(
  'assets/rive/az_success.riv',
  'success',
  'Success',
);
const AzRiveSpec kAzFailRive = AzRiveSpec(
  'assets/rive/az_fail.riv',
  'fail',
  'Fail',
);
const AzRiveSpec kAzPullRefreshRive = AzRiveSpec(
  'assets/rive/az_pull_refresh.riv',
  'pull_refresh',
  'PullRefresh',
);

// ── Input mapping (pure, tested) ────────────────────────────────────────────

Map<String, Object> _base({
  required AzTier tier,
  required bool reducedMotion,
  required Color accent,
}) => {
  'accent': accent,
  'reducedMotion': reducedMotion || tier == AzTier.still,
  'tier': tier.name,
};

/// Inputs for the loader. [progress] is a determinate 0..1 fill; leave it null
/// when the wait has no known length (it is then not sent at all, never 0).
Map<String, Object> azLoaderInputs({
  required AzTier tier,
  required bool reducedMotion,
  required Color accent,
  bool busy = true,
  double? progress,
}) => {
  ..._base(tier: tier, reducedMotion: reducedMotion, accent: accent),
  'busy': busy,
  if (progress != null && progress.isFinite)
    'progress': progress.clamp(0.0, 1.0),
};

/// Inputs for the success and fail marks (they only take the shared three).
Map<String, Object> azFeedbackInputs({
  required AzTier tier,
  required bool reducedMotion,
  required Color accent,
}) => _base(tier: tier, reducedMotion: reducedMotion, accent: accent);

/// Inputs for the pull-to-refresh mark. `pull` is held at 1 while [busy] so
/// the mark stays raised during the spin.
Map<String, Object> azPullRefreshInputs({
  required AzTier tier,
  required bool reducedMotion,
  required Color accent,
  required double pull,
  required bool busy,
}) => {
  ..._base(tier: tier, reducedMotion: reducedMotion, accent: accent),
  'pull': busy ? 1.0 : (pull.isFinite ? pull.clamp(0.0, 1.0) : 0.0),
  'busy': busy,
};

/// Where inputs go. The Rive runtime implements this over a view model
/// instance; tests use a recorder.
abstract class AzRiveInputSink {
  void setBool(String name, bool value);
  void setNumber(String name, double value);
  void setEnum(String name, String value);
  void setColor(String name, Color value);
  void fire(String name);
}

/// Writes [inputs] to [sink]. An input the file does not have, or a sink that
/// throws, is skipped, never fatal.
void azApplyRiveInputs(AzRiveInputSink sink, Map<String, Object> inputs) {
  for (final e in inputs.entries) {
    final v = e.value;
    try {
      if (v is bool) {
        sink.setBool(e.key, v);
      } else if (v is num) {
        sink.setNumber(e.key, v.toDouble());
      } else if (v is String) {
        sink.setEnum(e.key, v);
      } else if (v is Color) {
        sink.setColor(e.key, v);
      }
    } catch (_) {}
  }
}

class _VmiSink implements AzRiveInputSink {
  _VmiSink(this.vmi);
  final rive.ViewModelInstance vmi;
  @override
  void setBool(String n, bool v) => vmi.boolean(n)?.value = v;
  @override
  void setNumber(String n, double v) => vmi.number(n)?.value = v;
  @override
  void setEnum(String n, String v) => vmi.enumerator(n)?.value = v;
  @override
  void setColor(String n, Color v) => vmi.color(n)?.value = v;
  @override
  void fire(String n) => vmi.trigger(n)?.trigger();
}

// ── Loading the files ───────────────────────────────────────────────────────

/// Runtime switches and the shared file cache.
class AzRiveLoaders {
  const AzRiveLoaders._();

  /// Tests may force the runtime off or on; null decides by environment (off
  /// under `flutter test`).
  @visibleForTesting
  static bool? debugUseRive;

  /// Tests may replace file loading (return null to simulate a failure).
  @visibleForTesting
  static Future<rive.File?> Function(String asset)? debugLoader;

  /// Forget loaded files (tests).
  @visibleForTesting
  static void debugReset() => _files.clear();

  static bool get allowed {
    final forced = debugUseRive;
    if (forced != null) return forced;
    if (kIsWeb) return true;
    return !Platform.environment.containsKey('FLUTTER_TEST');
  }

  /// How long the fallback waits for a file before it stays.
  static const Duration loadBudget = Duration(milliseconds: 1500);

  static final Map<String, Future<rive.File?>> _files = {};

  static Future<rive.File?> load(String asset) {
    final cached = _files[asset];
    if (cached != null) return cached;
    final f = (() async {
      try {
        final loader = debugLoader;
        return loader != null
            ? await loader(asset)
            : await rive.File.asset(asset, riveFactory: rive.Factory.rive);
      } catch (_) {
        return null;
      }
    })().timeout(loadBudget, onTimeout: () => null);
    _files[asset] = f;
    // A failure is not remembered: the next widget tries again.
    f.then((file) {
      if (file == null && identical(_files[asset], f)) _files.remove(asset);
    });
    return f;
  }
}

// ── The static fallback ─────────────────────────────────────────────────────

/// The real three-tier mark (crown, middle, foundation) in [color], drawn from
/// the same paths as assets/brand/azaman_mark.svg. Static.
class AzMarkStill extends StatelessWidget {
  const AzMarkStill({super.key, required this.size, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _MarkStillPainter(color)),
  );
}

class _MarkStillPainter extends CustomPainter {
  _MarkStillPainter(this.color);
  final Color color;

  static final List<Path> _paths = [
    azPathFromSvg(kAzMarkCrownPath),
    azPathFromSvg(kAzMarkMiddlePath),
    azPathFromSvg(kAzMarkFoundationPath),
  ];
  static const List<double> _alpha = [1.0, 0.96, 0.90];

  @override
  void paint(Canvas canvas, Size size) {
    const b = kAzMarkBounds;
    final s = (size.width / b.width) < (size.height / b.height)
        ? size.width / b.width
        : size.height / b.height;
    canvas.save();
    canvas.translate(
      (size.width - b.width * s) / 2 - b.left * s,
      (size.height - b.height * s) / 2 - b.top * s,
    );
    canvas.scale(s);
    for (var i = 0; i < _paths.length; i++) {
      canvas.drawPath(
        _paths[i],
        Paint()..color = color.withValues(alpha: color.a * _alpha[i]),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MarkStillPainter old) => old.color != color;
}

// ── The shared view ─────────────────────────────────────────────────────────

class _AzRiveView extends StatefulWidget {
  const _AzRiveView({
    required this.spec,
    required this.inputs,
    required this.size,
    required this.fallback,
    this.fireOnLoad = const [],
  });

  final AzRiveSpec spec;
  final Map<String, Object> inputs;
  final double size;
  final Widget fallback;
  final List<String> fireOnLoad;

  @override
  State<_AzRiveView> createState() => _AzRiveViewState();
}

class _AzRiveViewState extends State<_AzRiveView> {
  rive.RiveWidgetController? _controller;
  rive.ViewModelInstance? _vmi;
  _VmiSink? _sink;

  @override
  void initState() {
    super.initState();
    if (AzRiveLoaders.allowed) _open();
  }

  Future<void> _open() async {
    try {
      final file = await AzRiveLoaders.load(widget.spec.asset);
      if (!mounted || file == null) return;
      final c = rive.RiveWidgetController(
        file,
        artboardSelector: rive.ArtboardSelector.byName(widget.spec.artboard),
        stateMachineSelector: rive.StateMachineSelector.byName(
          widget.spec.machine,
        ),
      );
      final vmi = c.dataBind(rive.DataBind.auto());
      final sink = _VmiSink(vmi);
      azApplyRiveInputs(sink, widget.inputs);
      for (final t in widget.fireOnLoad) {
        try {
          sink.fire(t);
        } catch (_) {}
      }
      setState(() {
        _controller = c;
        _vmi = vmi;
        _sink = sink;
      });
    } catch (_) {
      // Anything wrong with the file or the runtime: the fallback stays.
    }
  }

  @override
  void didUpdateWidget(_AzRiveView old) {
    super.didUpdateWidget(old);
    final sink = _sink;
    if (sink != null && !mapEquals(old.inputs, widget.inputs)) {
      azApplyRiveInputs(sink, widget.inputs);
    }
  }

  @override
  void dispose() {
    try {
      _controller?.dispose();
      _vmi?.dispose();
    } catch (_) {}
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (c == null) return widget.fallback;
    return SizedBox.square(
      dimension: widget.size,
      child: rive.RiveWidget(controller: c, fit: rive.Fit.contain),
    );
  }
}

/// Reads tier, reduced motion and accent for the four public widgets.
class _AzRiveHost extends ConsumerWidget {
  const _AzRiveHost({
    required this.builder,
    required this.size,
    required this.label,
    this.accent,
  });

  final Widget Function(AzTier tier, bool reduced, Color accent) builder;
  final double size;
  final String? label;
  final Color? accent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tier = azTierOf(context, ref);
    final reduced = azReducedMotion(context);
    final color = accent ?? ref.watch(themeProvider).colors.accent;
    Widget child = builder(tier, reduced, color);
    child = SizedBox.square(
      dimension: size,
      child: Center(child: child),
    );
    if (label == null) return ExcludeSemantics(child: child);
    return Semantics(
      label: label,
      container: true,
      child: ExcludeSemantics(child: child),
    );
  }
}

/// A looping loader. Use [progress] only when the length of the wait is known;
/// leave it null otherwise.
class AzRiveLoader extends StatelessWidget {
  const AzRiveLoader({
    super.key,
    this.size = 72,
    this.busy = true,
    this.progress,
    this.accent,
    this.fallback,
    this.semanticLabel = 'Loading',
  });

  final double size;
  final bool busy;
  final double? progress;
  final Color? accent;

  /// Shown until the file plays; null means the static mark.
  final Widget? fallback;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => _AzRiveHost(
    size: size,
    label: semanticLabel,
    accent: accent,
    builder: (tier, reduced, color) => _AzRiveView(
      spec: kAzLoaderRive,
      size: size,
      inputs: azLoaderInputs(
        tier: tier,
        reducedMotion: reduced,
        accent: color,
        busy: busy,
        progress: progress,
      ),
      fallback: fallback ?? AzMarkStill(size: size * 0.6, color: color),
    ),
  );
}

/// The success mark. Plays once when first shown: mount it only after the
/// server has confirmed.
class AzRiveSuccess extends StatelessWidget {
  const AzRiveSuccess({
    super.key,
    this.size = 96,
    this.accent,
    this.fallback,
    this.semanticLabel = 'Done',
  });

  final double size;
  final Color? accent;
  final Widget? fallback;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => _AzRiveHost(
    size: size,
    label: semanticLabel,
    accent: accent,
    builder: (tier, reduced, color) => _AzRiveView(
      spec: kAzSuccessRive,
      size: size,
      fireOnLoad: const ['fire'],
      inputs: azFeedbackInputs(
        tier: tier,
        reducedMotion: reduced,
        accent: color,
      ),
      fallback: fallback ?? AzMarkStill(size: size * 0.6, color: color),
    ),
  );
}

/// The fail mark. Plays once when first shown: mount it when the server has
/// answered with an error.
class AzRiveFail extends StatelessWidget {
  const AzRiveFail({
    super.key,
    this.size = 96,
    this.accent,
    this.fallback,
    this.semanticLabel = 'Something went wrong',
  });

  final double size;
  final Color? accent;
  final Widget? fallback;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => _AzRiveHost(
    size: size,
    label: semanticLabel,
    accent: accent,
    builder: (tier, reduced, color) => _AzRiveView(
      spec: kAzFailRive,
      size: size,
      fireOnLoad: const ['fire'],
      inputs: azFeedbackInputs(
        tier: tier,
        reducedMotion: reduced,
        accent: color,
      ),
      fallback: fallback ?? AzMarkStill(size: size * 0.6, color: color),
    ),
  );
}

/// The pull-to-refresh mark. [pull] is the drag progress 0..1, [busy] is true
/// while the refresh runs.
class AzRivePullRefresh extends StatelessWidget {
  const AzRivePullRefresh({
    super.key,
    required this.pull,
    required this.busy,
    this.size = 56,
    this.accent,
    this.fallback,
  });

  final double pull;
  final bool busy;
  final double size;
  final Color? accent;
  final Widget? fallback;

  @override
  Widget build(BuildContext context) => _AzRiveHost(
    size: size,
    label: null,
    accent: accent,
    builder: (tier, reduced, color) => _AzRiveView(
      spec: kAzPullRefreshRive,
      size: size,
      inputs: azPullRefreshInputs(
        tier: tier,
        reducedMotion: reduced,
        accent: color,
        pull: pull,
        busy: busy,
      ),
      fallback: fallback ?? AzMarkStill(size: size * 0.6, color: color),
    ),
  );
}
