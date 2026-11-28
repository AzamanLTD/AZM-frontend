// lib/photo_studio/studio_models.dart
// =============================================================================
// Product Photo Studio: the edit, as data.
//
// A studio edit never changes the photo's pixels. It is a small description
// of what to draw: which parts of the photo are the product (a mask from a
// cut-out engine, plus the brush strokes that correct it), how its edge is
// finished, what sits behind it, its shadow, its light and colour, and how it
// is framed. The renderer (studio_renderer.dart) draws that description the
// same way on screen and at export size, so what staff see is what uploads.
// Being plain data, an edit is also cheap to undo, redo and save as a draft.
// =============================================================================

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

double _clamp(num v, double lo, double hi) =>
    v.isNaN ? lo : math.min(hi, math.max(lo, v.toDouble()));

/// What a brush stroke does to the cut-out.
enum MaskStrokeMode {
  /// Remove from the product (make transparent).
  erase,

  /// Bring back part of the original photo.
  restore,
}

/// One brush stroke over the photo.
///
/// Points and radius are in the photo's own space, as fractions (0..1) of its
/// width and height (radius: of its shorter side), so a stroke means the same
/// thing at any preview or export size.
@immutable
class MaskStroke {
  const MaskStroke({
    required this.mode,
    required this.points,
    required this.radius,
    this.hardness = 0.7,
  });

  final MaskStrokeMode mode;
  final List<Offset> points;
  final double radius;

  /// 1 = a crisp edge, 0 = very soft.
  final double hardness;

  MaskStroke withPoint(Offset p) => MaskStroke(
    mode: mode,
    points: [...points, p],
    radius: radius,
    hardness: hardness,
  );

  Map<String, dynamic> toJson() => {
    'mode': mode.name,
    'radius': radius,
    'hardness': hardness,
    'points': [
      for (final p in points) ...[
        double.parse(p.dx.toStringAsFixed(5)),
        double.parse(p.dy.toStringAsFixed(5)),
      ],
    ],
  };

  static MaskStroke? fromJson(Object? json) {
    if (json is! Map) return null;
    final raw = json['points'];
    if (raw is! List || raw.length < 2 || raw.length.isOdd) return null;
    final pts = <Offset>[];
    for (var i = 0; i + 1 < raw.length; i += 2) {
      final x = raw[i], y = raw[i + 1];
      if (x is! num || y is! num) return null;
      pts.add(Offset(x.toDouble(), y.toDouble()));
    }
    return MaskStroke(
      mode: json['mode'] == 'restore'
          ? MaskStrokeMode.restore
          : MaskStrokeMode.erase,
      points: pts,
      radius: _clamp(json['radius'] is num ? json['radius'] as num : 0.03, 0.002, 0.5),
      hardness: _clamp(json['hardness'] is num ? json['hardness'] as num : 0.7, 0, 1),
    );
  }
}

/// How the cut-out's edge is finished.
@immutable
class EdgeSettings {
  const EdgeSettings({this.feather = 0.25, this.shift = 0});

  /// 0 = a hard edge, 1 = a wide soft edge.
  final double feather;

  /// -1 = pull the edge in (trims a fringe of old background), 1 = push it out.
  final double shift;

  EdgeSettings copyWith({double? feather, double? shift}) => EdgeSettings(
    feather: _clamp(feather ?? this.feather, 0, 1),
    shift: _clamp(shift ?? this.shift, -1, 1),
  );

  Map<String, dynamic> toJson() => {'feather': feather, 'shift': shift};

  static EdgeSettings fromJson(Object? json) => json is Map
      ? EdgeSettings(
          feather: _clamp(json['feather'] is num ? json['feather'] as num : 0.25, 0, 1),
          shift: _clamp(json['shift'] is num ? json['shift'] as num : 0, -1, 1),
        )
      : const EdgeSettings();

  @override
  bool operator ==(Object other) =>
      other is EdgeSettings && other.feather == feather && other.shift == shift;
  @override
  int get hashCode => Object.hash(feather, shift);
}

enum StudioBackgroundKind { transparent, solid, gradient, photo }

/// What sits behind the product.
@immutable
class StudioBackground {
  const StudioBackground._({
    required this.kind,
    this.color = const Color(0xFFFFFFFF),
    this.colorB = const Color(0xFFFFFFFF),
    this.vertical = true,
    this.photoId,
    this.blur = 0,
    this.dim = 0,
  });

  const StudioBackground.transparent() : this._(kind: StudioBackgroundKind.transparent);

  const StudioBackground.solid(Color color)
    : this._(kind: StudioBackgroundKind.solid, color: color);

  const StudioBackground.gradient(Color from, Color to, {bool vertical = true})
    : this._(
        kind: StudioBackgroundKind.gradient,
        color: from,
        colorB: to,
        vertical: vertical,
      );

  /// The business's own photo behind the product. [photoId] names an image
  /// the editor has loaded; [blur] (0..1) softens it so the product stands
  /// out; [dim] (0..1) darkens it.
  const StudioBackground.photo(String photoId, {double blur = 0, double dim = 0})
    : this._(
        kind: StudioBackgroundKind.photo,
        photoId: photoId,
        blur: blur,
        dim: dim,
      );

  final StudioBackgroundKind kind;
  final Color color;
  final Color colorB;
  final bool vertical;
  final String? photoId;
  final double blur;
  final double dim;

  bool get isTransparent => kind == StudioBackgroundKind.transparent;

  StudioBackground withPhotoLook({double? blur, double? dim}) =>
      kind != StudioBackgroundKind.photo
      ? this
      : StudioBackground.photo(
          photoId!,
          blur: _clamp(blur ?? this.blur, 0, 1),
          dim: _clamp(dim ?? this.dim, 0, 1),
        );

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    if (kind == StudioBackgroundKind.solid || kind == StudioBackgroundKind.gradient)
      'color': color.toARGB32(),
    if (kind == StudioBackgroundKind.gradient) ...{
      'colorB': colorB.toARGB32(),
      'vertical': vertical,
    },
    if (kind == StudioBackgroundKind.photo) ...{
      'photoId': photoId,
      'blur': blur,
      'dim': dim,
    },
  };

  static StudioBackground fromJson(Object? json) {
    if (json is! Map) return const StudioBackground.solid(Color(0xFFFFFFFF));
    Color c(Object? v, int fallback) => Color(v is int ? v : fallback);
    switch (json['kind']) {
      case 'transparent':
        return const StudioBackground.transparent();
      case 'gradient':
        return StudioBackground.gradient(
          c(json['color'], 0xFFFFFFFF),
          c(json['colorB'], 0xFFEDEDED),
          vertical: json['vertical'] != false,
        );
      case 'photo':
        final id = json['photoId'];
        if (id is! String || id.isEmpty) {
          return const StudioBackground.solid(Color(0xFFFFFFFF));
        }
        return StudioBackground.photo(
          id,
          blur: _clamp(json['blur'] is num ? json['blur'] as num : 0, 0, 1),
          dim: _clamp(json['dim'] is num ? json['dim'] as num : 0, 0, 1),
        );
      default:
        return StudioBackground.solid(c(json['color'], 0xFFFFFFFF));
    }
  }

  @override
  bool operator ==(Object other) =>
      other is StudioBackground &&
      other.kind == kind &&
      other.color == color &&
      other.colorB == colorB &&
      other.vertical == vertical &&
      other.photoId == photoId &&
      other.blur == blur &&
      other.dim == dim;
  @override
  int get hashCode => Object.hash(kind, color, colorB, vertical, photoId, blur, dim);
}

enum StudioShadowKind {
  none,

  /// A soft shadow on the surface under the product: it looks set down.
  contact,

  /// A soft copy of the product's shape, offset behind it: it looks lifted.
  drop,
}

@immutable
class StudioShadow {
  const StudioShadow({
    this.kind = StudioShadowKind.contact,
    this.opacity = 0.28,
    this.softness = 0.5,
    this.distance = 0.35,
  });

  const StudioShadow.none() : this(kind: StudioShadowKind.none);

  final StudioShadowKind kind;

  /// 0..1.
  final double opacity;

  /// 0..1: how blurred.
  final double softness;

  /// 0..1: how far the drop shadow falls, or how wide the contact shadow is.
  final double distance;

  StudioShadow copyWith({
    StudioShadowKind? kind,
    double? opacity,
    double? softness,
    double? distance,
  }) => StudioShadow(
    kind: kind ?? this.kind,
    opacity: _clamp(opacity ?? this.opacity, 0, 1),
    softness: _clamp(softness ?? this.softness, 0, 1),
    distance: _clamp(distance ?? this.distance, 0, 1),
  );

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'opacity': opacity,
    'softness': softness,
    'distance': distance,
  };

  static StudioShadow fromJson(Object? json) {
    if (json is! Map) return const StudioShadow();
    final kind = StudioShadowKind.values.firstWhere(
      (k) => k.name == json['kind'],
      orElse: () => StudioShadowKind.contact,
    );
    double n(String k, double d) => _clamp(json[k] is num ? json[k] as num : d, 0, 1);
    return StudioShadow(
      kind: kind,
      opacity: n('opacity', 0.28),
      softness: n('softness', 0.5),
      distance: n('distance', 0.35),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is StudioShadow &&
      other.kind == kind &&
      other.opacity == opacity &&
      other.softness == softness &&
      other.distance == distance;
  @override
  int get hashCode => Object.hash(kind, opacity, softness, distance);
}

/// Light and colour, each -1..1 with 0 meaning "as shot".
@immutable
class StudioAdjustments {
  const StudioAdjustments({
    this.brightness = 0,
    this.contrast = 0,
    this.saturation = 0,
    this.warmth = 0,
  });

  final double brightness;
  final double contrast;
  final double saturation;
  final double warmth;

  bool get isNeutral =>
      brightness == 0 && contrast == 0 && saturation == 0 && warmth == 0;

  StudioAdjustments copyWith({
    double? brightness,
    double? contrast,
    double? saturation,
    double? warmth,
  }) => StudioAdjustments(
    brightness: _clamp(brightness ?? this.brightness, -1, 1),
    contrast: _clamp(contrast ?? this.contrast, -1, 1),
    saturation: _clamp(saturation ?? this.saturation, -1, 1),
    warmth: _clamp(warmth ?? this.warmth, -1, 1),
  );

  /// The 5x4 colour matrix for these settings (row-major, offsets in 0..255),
  /// applied in this order: saturation, contrast, brightness, warmth.
  List<double> get matrix {
    // Saturation around Rec. 709 luma.
    final s = 1 + saturation * (saturation < 0 ? 1.0 : 0.9);
    const lr = 0.2126, lg = 0.7152, lb = 0.0722;
    final sr = (1 - s) * lr, sg = (1 - s) * lg, sb = (1 - s) * lb;
    // Contrast around mid grey, then brightness as a lift.
    final c = 1 + contrast * (contrast < 0 ? 0.6 : 0.8);
    final lift = 255 * (0.5 * (1 - c)) + brightness * 64;
    // Warmth: red up and blue down, or the reverse.
    final wr = 1 + warmth * 0.12, wb = 1 - warmth * 0.12;
    return <double>[
      (sr + s) * c * wr, sg * c * wr, sb * c * wr, 0, lift * wr,
      sr * c, (sg + s) * c, sb * c, 0, lift,
      sr * c * wb, sg * c * wb, (sb + s) * c * wb, 0, lift * wb,
      0, 0, 0, 1, 0,
    ];
  }

  ui.ColorFilter? get filter => isNeutral ? null : ui.ColorFilter.matrix(matrix);

  Map<String, dynamic> toJson() => {
    'brightness': brightness,
    'contrast': contrast,
    'saturation': saturation,
    'warmth': warmth,
  };

  static StudioAdjustments fromJson(Object? json) {
    if (json is! Map) return const StudioAdjustments();
    double n(String k) => _clamp(json[k] is num ? json[k] as num : 0, -1, 1);
    return StudioAdjustments(
      brightness: n('brightness'),
      contrast: n('contrast'),
      saturation: n('saturation'),
      warmth: n('warmth'),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is StudioAdjustments &&
      other.brightness == brightness &&
      other.contrast == contrast &&
      other.saturation == saturation &&
      other.warmth == warmth;
  @override
  int get hashCode => Object.hash(brightness, contrast, saturation, warmth);
}

/// The shape of the finished picture.
enum StudioFrame {
  /// Product grids and most marketplaces.
  square('Square', 1, 1),

  /// Menus and wide cards.
  landscape('Menu 4:3', 4, 3),

  /// Tall cards and stories.
  portrait('Portrait 4:5', 4, 5);

  const StudioFrame(this.label, this.w, this.h);
  final String label;
  final int w;
  final int h;

  double get aspect => w / h;

  /// Export size in pixels with the longer side at [longSide].
  ui.Size pixelSize([int longSide = 1600]) => w >= h
      ? ui.Size(longSide.toDouble(), (longSide * h / w).roundToDouble())
      : ui.Size((longSide * w / h).roundToDouble(), longSide.toDouble());

  static StudioFrame fromName(Object? name) => StudioFrame.values.firstWhere(
    (f) => f.name == name,
    orElse: () => StudioFrame.square,
  );
}

/// Where the product sits in the frame, relative to the automatic fit (the
/// product centred and filling most of the frame).
@immutable
class SubjectPlacement {
  const SubjectPlacement({
    this.scale = 1,
    this.offset = Offset.zero,
    this.rotation = 0,
  });

  /// Multiplies the automatic fit: 1 = as fitted.
  final double scale;

  /// Shift from the centre, as fractions of the frame's width and height.
  final Offset offset;

  /// Radians.
  final double rotation;

  SubjectPlacement copyWith({double? scale, Offset? offset, double? rotation}) {
    final o = offset ?? this.offset;
    return SubjectPlacement(
      scale: _clamp(scale ?? this.scale, 0.2, 4),
      offset: Offset(_clamp(o.dx, -1, 1), _clamp(o.dy, -1, 1)),
      rotation: rotation ?? this.rotation,
    );
  }

  Map<String, dynamic> toJson() => {
    'scale': scale,
    'dx': offset.dx,
    'dy': offset.dy,
    'rotation': rotation,
  };

  static SubjectPlacement fromJson(Object? json) => json is Map
      ? SubjectPlacement(
          scale: _clamp(json['scale'] is num ? json['scale'] as num : 1, 0.2, 4),
          offset: Offset(
            _clamp(json['dx'] is num ? json['dx'] as num : 0, -1, 1),
            _clamp(json['dy'] is num ? json['dy'] as num : 0, -1, 1),
          ),
          rotation: json['rotation'] is num ? (json['rotation'] as num).toDouble() : 0,
        )
      : const SubjectPlacement();

  @override
  bool operator ==(Object other) =>
      other is SubjectPlacement &&
      other.scale == scale &&
      other.offset == offset &&
      other.rotation == rotation;
  @override
  int get hashCode => Object.hash(scale, offset, rotation);
}

/// The whole edit.
@immutable
class StudioDocument {
  const StudioDocument({
    this.strokes = const [],
    this.edge = const EdgeSettings(),
    this.background = const StudioBackground.solid(Color(0xFFFFFFFF)),
    this.shadow = const StudioShadow(),
    this.adjustments = const StudioAdjustments(),
    this.frame = StudioFrame.square,
    this.placement = const SubjectPlacement(),
  });

  final List<MaskStroke> strokes;
  final EdgeSettings edge;
  final StudioBackground background;
  final StudioShadow shadow;
  final StudioAdjustments adjustments;
  final StudioFrame frame;
  final SubjectPlacement placement;

  StudioDocument copyWith({
    List<MaskStroke>? strokes,
    EdgeSettings? edge,
    StudioBackground? background,
    StudioShadow? shadow,
    StudioAdjustments? adjustments,
    StudioFrame? frame,
    SubjectPlacement? placement,
  }) => StudioDocument(
    strokes: strokes ?? this.strokes,
    edge: edge ?? this.edge,
    background: background ?? this.background,
    shadow: shadow ?? this.shadow,
    adjustments: adjustments ?? this.adjustments,
    frame: frame ?? this.frame,
    placement: placement ?? this.placement,
  );

  /// True when [other] draws the same picture (same strokes list, same
  /// settings), so a change that ended where it began is not an undo step.
  bool sameAs(StudioDocument other) =>
      identical(this, other) ||
      (identical(strokes, other.strokes) &&
          edge == other.edge &&
          background == other.background &&
          shadow == other.shadow &&
          adjustments == other.adjustments &&
          frame == other.frame &&
          placement == other.placement);

  Map<String, dynamic> toJson() => {
    'version': 1,
    'strokes': [for (final s in strokes) s.toJson()],
    'edge': edge.toJson(),
    'background': background.toJson(),
    'shadow': shadow.toJson(),
    'adjustments': adjustments.toJson(),
    'frame': frame.name,
    'placement': placement.toJson(),
  };

  static StudioDocument fromJson(Object? json) {
    if (json is! Map) return const StudioDocument();
    final strokes = <MaskStroke>[];
    final raw = json['strokes'];
    if (raw is List) {
      for (final s in raw) {
        final stroke = MaskStroke.fromJson(s);
        if (stroke != null) strokes.add(stroke);
      }
    }
    return StudioDocument(
      strokes: strokes,
      edge: EdgeSettings.fromJson(json['edge']),
      background: StudioBackground.fromJson(json['background']),
      shadow: StudioShadow.fromJson(json['shadow']),
      adjustments: StudioAdjustments.fromJson(json['adjustments']),
      frame: StudioFrame.fromName(json['frame']),
      placement: SubjectPlacement.fromJson(json['placement']),
    );
  }
}
