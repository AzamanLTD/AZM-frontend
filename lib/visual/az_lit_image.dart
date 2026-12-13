// =============================================================================
// AZAMAN LIT IMAGE  (plan U.1)
//
// Relights a picture from its three maps (albedo, normal, ambient occlusion)
// with the One Sun light. The maps are the three files the asset pipeline
// renders: albedo RGB, normal RGB (0..1 encoded, camera space, +Y up), and AO
// as a greyscale image.
//
//   Full  — fragment shader (shaders/az_lit.frag), live light incl. tilt
//   Lite  — the albedo with one baked multiply (fixed light, no shader)
//   Still — the plain albedo
//
// If the shader cannot be loaded, or a map fails to decode, the widget shows
// the Lite look instead. It never shows an error or an empty box.
// =============================================================================

import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/visual/az_light.dart';
import 'package:azaman/visual/az_tier.dart';

const String azLitShaderAsset = 'shaders/az_lit.frag';

/// The compiled shader, or null if it could not be loaded. Tests replace it.
final azLitProgramProvider = FutureProvider<ui.FragmentProgram?>((ref) async {
  try {
    return await ui.FragmentProgram.fromAsset(azLitShaderAsset);
  } catch (e) {
    debugPrint('AzLitImage: shader unavailable, using Lite look ($e)');
    return null;
  }
});

/// The single baked multiply used for the Lite look. Pure.
///
/// The light's colour is blended a third of the way towards white-to-colour
/// and dimmed a little at night, so a Lite picture still matches the time of
/// day without a moving light.
Color azLiteTint(AzLight light) {
  final c = Color.lerp(const Color(0xFFFFFFFF), light.color, 0.35)!;
  final k = 0.75 + 0.25 * light.intensity.clamp(0.0, 1.0);
  int ch(double v) => (v * k * 255).round().clamp(0, 255);
  return Color.fromARGB(255, ch(c.r), ch(c.g), ch(c.b));
}

class AzLitImage extends ConsumerStatefulWidget {
  const AzLitImage({
    super.key,
    required this.albedo,
    required this.normal,
    required this.ao,
    this.light,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.semanticLabel,
  });

  final ImageProvider albedo;
  final ImageProvider normal;
  final ImageProvider ao;

  /// The light to use. When null the app's One Sun light is used (with tilt in
  /// the Full tier).
  final AzLight? light;

  final double? width;
  final double? height;
  final BoxFit fit;
  final String? semanticLabel;

  @override
  ConsumerState<AzLitImage> createState() => _AzLitImageState();
}

class _Resolved {
  _Resolved(this.stream, this.listener);
  final ImageStream stream;
  final ImageStreamListener listener;
  ImageInfo? info;
  bool failed = false;
}

class _AzLitImageState extends ConsumerState<AzLitImage> {
  _Resolved? _albedo, _normal, _ao;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolveAll();
  }

  @override
  void didUpdateWidget(AzLitImage old) {
    super.didUpdateWidget(old);
    if (old.albedo != widget.albedo ||
        old.normal != widget.normal ||
        old.ao != widget.ao) {
      _resolveAll();
    }
  }

  void _resolveAll() {
    final cfg = createLocalImageConfiguration(context);
    _albedo = _swap(_albedo, widget.albedo, cfg);
    _normal = _swap(_normal, widget.normal, cfg);
    _ao = _swap(_ao, widget.ao, cfg);
  }

  _Resolved _swap(_Resolved? old, ImageProvider p, ImageConfiguration cfg) {
    final stream = p.resolve(cfg);
    if (old != null && old.stream.key == stream.key) return old;
    _release(old);
    late final _Resolved r;
    final listener = ImageStreamListener(
      (info, _) {
        if (!mounted) {
          info.dispose();
          return;
        }
        setState(() {
          r.info?.dispose();
          r.info = info;
        });
      },
      onError: (_, _) {
        if (mounted) setState(() => r.failed = true);
      },
    );
    r = _Resolved(stream, listener);
    stream.addListener(listener);
    return r;
  }

  void _release(_Resolved? r) {
    if (r == null) return;
    r.stream.removeListener(r.listener);
    r.info?.dispose();
    r.info = null;
  }

  @override
  void dispose() {
    _release(_albedo);
    _release(_normal);
    _release(_ao);
    super.dispose();
  }

  Widget _plain() => Image(
    image: widget.albedo,
    width: widget.width,
    height: widget.height,
    fit: widget.fit,
    semanticLabel: widget.semanticLabel,
    gaplessPlayback: true,
  );

  Widget _lite(AzLight light) => Image(
    image: widget.albedo,
    width: widget.width,
    height: widget.height,
    fit: widget.fit,
    color: azLiteTint(light),
    colorBlendMode: BlendMode.modulate,
    semanticLabel: widget.semanticLabel,
    gaplessPlayback: true,
  );

  @override
  Widget build(BuildContext context) {
    final tier = azTierOf(context, ref);
    if (tier == AzTier.still) return _plain();

    final base = ref.watch(azBaseLightProvider);
    var light = widget.light ?? base;
    if (tier == AzTier.lite) return _lite(light);

    // Full: live tilt only for the app light, never for an explicit light.
    if (widget.light == null && azTiltAllowed(tier)) {
      final tilt = ref.watch(azTiltProvider).valueOrNull ?? AzTilt.zero;
      light = azLightForTier(base, tilt, tier);
    }

    final program = ref.watch(azLitProgramProvider).valueOrNull;
    final a = _albedo?.info, n = _normal?.info, o = _ao?.info;
    if (program == null || a == null || n == null || o == null) {
      return _lite(light);
    }
    return Semantics(
      label: widget.semanticLabel,
      image: true,
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: CustomPaint(
          size: Size.infinite,
          painter: AzLitPainter(
            program: program,
            albedo: a.image,
            normal: n.image,
            ao: o.image,
            light: light,
            fit: widget.fit,
          ),
        ),
      ),
    );
  }
}

class AzLitPainter extends CustomPainter {
  AzLitPainter({
    required this.program,
    required this.albedo,
    required this.normal,
    required this.ao,
    required this.light,
    required this.fit,
  });

  final ui.FragmentProgram program;
  final ui.Image albedo;
  final ui.Image normal;
  final ui.Image ao;
  final AzLight light;
  final BoxFit fit;

  @override
  void paint(Canvas canvas, Size size) {
    final src = Size(albedo.width.toDouble(), albedo.height.toDouble());
    final fitted = applyBoxFit(fit, src, size);
    final dest = Alignment.center.inscribe(
      fitted.destination,
      Offset.zero & size,
    );

    final shader = program.fragmentShader();
    final d = light.direction;
    final c = light.color;
    shader
      ..setFloat(0, dest.left)
      ..setFloat(1, dest.top)
      ..setFloat(2, dest.width)
      ..setFloat(3, dest.height)
      ..setFloat(4, d.x)
      ..setFloat(5, d.y)
      ..setFloat(6, d.z)
      ..setFloat(7, c.r)
      ..setFloat(8, c.g)
      ..setFloat(9, c.b)
      ..setFloat(10, light.intensity)
      ..setFloat(11, light.softness)
      ..setImageSampler(0, albedo)
      ..setImageSampler(1, normal)
      ..setImageSampler(2, ao);
    canvas.save();
    canvas.clipRect(dest);
    canvas.drawRect(dest, Paint()..shader = shader);
    canvas.restore();
    shader.dispose();
  }

  @override
  bool shouldRepaint(AzLitPainter old) =>
      old.light != light ||
      old.albedo != albedo ||
      old.normal != normal ||
      old.ao != ao ||
      old.fit != fit ||
      old.program != program;
}
