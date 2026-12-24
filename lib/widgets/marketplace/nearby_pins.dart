// lib/widgets/marketplace/nearby_pins.dart
// =============================================================================
// PICTURE PINS  (owner-approved mock, 23 Dec 2026:
// design-references/map-pins/map-pins-mock.html)
//
// Two pure parts of the marketplace map:
//   layoutPins   which places are picture cards, small dots or numbered
//                circles at a zoom level. Same places and zoom, same answer.
//   PinPainter   draws one of them. No map, no network: the photo is handed in.
//
// The places arrive nearest first and keep that order: the nearest place wins
// the room for a card, as in the list.
// =============================================================================

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:azaman/experience/launch/azaman_mark.dart';
import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/utils/business_hours.dart';
import 'package:flutter/widgets.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show LatLng;
import 'package:hugeicons_pro/hugeicons.dart';

enum PinKind { card, dot, cluster }

/// One thing drawn on the map: a place, or several places too close together
/// to tell apart at this zoom.
class PlacePin {
  const PlacePin(this.kind, this.places, this.position);

  final PinKind kind;
  final List<BusinessLocation> places;
  final LatLng position;

  BusinessLocation get place => places.first;
  bool get hasPresence => places.any((p) => p.hasPresence);

  String get id => kind == PinKind.cluster
      ? 'group:${(places.map((p) => p.id).toList()..sort()).join(',')}'
      : place.id;
}

/// Card size, and the space from its lower edge to the point it stands on.
const Size kPinCard = Size(58, 70);
const Size kPinCardSelected = Size(92, 112);
const double kPinStem = 11;

/// Places closer than this on screen become one numbered circle.
const double _groupWithin = 36;

/// More pictures than this is a wall, not a map; the rest are dots.
const int _maxCards = 24;

/// Where [at] sits on Google's flat world map at [zoom], in logical pixels.
Offset worldPixel(LatLng at, double zoom) {
  final size = 256 * math.pow(2, zoom);
  final sinLat = math.sin(at.latitude * math.pi / 180).clamp(-0.9999, 0.9999);
  return Offset(
    size * (at.longitude + 180) / 360,
    size * (0.5 - math.log((1 + sinLat) / (1 - sinLat)) / (4 * math.pi)),
  );
}

/// Metres on the ground for one logical pixel.
double metresPerPixel(double latitude, double zoom) =>
    156543.03392 * math.cos(latitude * math.pi / 180) / math.pow(2, zoom);

double clusterDiameter(int count) => count < 10
    ? 40
    : count < 100
    ? 48
    : 56;

List<PlacePin> layoutPins(
  List<BusinessLocation> places, {
  required double zoom,
  String? selectedId,
}) {
  LatLng at(BusinessLocation p) => LatLng(p.latitude!, p.longitude!);
  Rect cardAt(Offset point, Size card) => Rect.fromLTWH(
    point.dx - card.width / 2,
    point.dy - kPinStem - card.height,
    card.width,
    card.height + kPinStem,
  );

  final pins = <PlacePin>[];
  final taken = <Rect>[];
  final groups = <({Offset seed, List<BusinessLocation> places})>[];

  for (final p in places) {
    if (!p.hasCoordinates) continue; // an online-only shop has no pin
    final point = worldPixel(at(p), zoom);
    if (p.id == selectedId) {
      // The chosen place always stands on its own.
      pins.add(PlacePin(PinKind.card, [p], at(p)));
      taken.add(cardAt(point, kPinCardSelected));
      continue;
    }
    final near = groups.where((g) => (g.seed - point).distance < _groupWithin);
    near.isEmpty
        ? groups.add((seed: point, places: [p]))
        : near.first.places.add(p);
  }

  for (final g in groups.where((g) => g.places.length > 1)) {
    final n = g.places.length;
    final middle = LatLng(
      g.places.fold<double>(0, (sum, p) => sum + p.latitude!) / n,
      g.places.fold<double>(0, (sum, p) => sum + p.longitude!) / n,
    );
    pins.add(PlacePin(PinKind.cluster, g.places, middle));
    taken.add(
      Rect.fromCircle(
        center: worldPixel(middle, zoom),
        radius: clusterDiameter(n) / 2,
      ),
    );
  }

  var cards = 0;
  for (final g in groups.where((g) => g.places.length == 1)) {
    final room = cardAt(g.seed, kPinCard);
    final fits = cards < _maxCards && !taken.any((r) => r.overlaps(room));
    if (fits) {
      cards++;
      taken.add(room);
    }
    pins.add(
      PlacePin(
        fits ? PinKind.card : PinKind.dot,
        g.places,
        at(g.places.single),
      ),
    );
  }
  return pins;
}

/// The marketplace vertical a business category belongs to, or null.
PortholeVertical? verticalOfWire(String? wire) =>
    switch (wire?.trim().toUpperCase()) {
      'FUEL' => PortholeVertical.fuel,
      'REAL_ESTATE' => PortholeVertical.stay, // hotels saved the old way
      final w? => PortholeVertical.values.where((v) => v.wire == w).firstOrNull,
      null => null,
    };

IconData glyphOfVertical(PortholeVertical? v) => switch (v) {
  PortholeVertical.eat => HugeIconsSolid.restaurant01,
  PortholeVertical.shop => HugeIconsSolid.shoppingBag01,
  PortholeVertical.stay => HugeIconsSolid.hotel01,
  PortholeVertical.ride => HugeIconsSolid.bus01,
  PortholeVertical.fuel => HugeIconsSolid.fuelStation,
  null => HugeIconsSolid.store01,
};

/// "Open · 350 m · Presence". Leaves out what is not known.
String placeFacts(BusinessLocation p, {DateTime? now}) {
  final km = p.distanceKmOrNull;
  return [
    switch (p.openStateNow(now)) {
      OpenState.open => 'Open',
      OpenState.closed => 'Closed',
      OpenState.unknown => null,
    },
    if (km != null)
      km < 1 ? '${(km * 1000).round()} m' : '${km.toStringAsFixed(1)} km',
    if (p.hasPresence) 'Presence',
  ].nonNulls.join(' · ');
}

String placeName(BusinessLocation p) => p.businessName ?? p.label;

/// A drawn pin: its canvas size and the point in it that touches the ground.
typedef PinArt = ({Size size, Offset ground, void Function(Canvas) paint});

class PinPainter {
  const PinPainter({required this.dark, this.fontFamily});

  final bool dark;
  final String? fontFamily;

  static const presence = Color(0xFFA873FF);
  static const _presenceDeep = Color(0xFF7C3AED);
  static const _amber = Color(0xFFF5B941);

  Color get _frame => dark ? const Color(0xFF121316) : const Color(0xFFFFFFFF);
  Color get _ink => dark ? const Color(0xFFFFFFFF) : const Color(0xFF121316);
  Color get _anchor => dark ? const Color(0xFFC9CBD1) : const Color(0xFF5B5E68);

  Paint get _shadow => Paint()
    ..color = const Color(0x59000000)
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);

  void _dot(Canvas canvas, Offset at, bool hasPresence) {
    canvas
      ..drawCircle(at, 6.5, Paint()..color = _frame)
      ..drawCircle(at, 4.5, Paint()..color = hasPresence ? presence : _anchor);
  }

  TextPainter _text(String text, double size, FontWeight weight, Paint ink) =>
      TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: fontFamily,
            fontSize: size,
            fontWeight: weight,
            height: 1.25,
            foreground: ink,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      );

  PinArt dot({required bool hasPresence}) => (
    size: const Size(36, 36),
    ground: const Offset(18, 18),
    paint: (c) => _dot(c, const Offset(18, 18), hasPresence),
  );

  PinArt cluster(int count, {required bool hasPresence}) {
    final d = clusterDiameter(count);
    final side = d + 16;
    final centre = Offset(side / 2, side / 2);
    return (
      size: Size(side, side),
      ground: centre,
      paint: (c) {
        c
          ..drawCircle(centre.translate(0, 3), d / 2 - 1, _shadow)
          ..drawCircle(
            centre,
            d / 2,
            Paint()..color = hasPresence ? presence : _amber,
          )
          ..drawCircle(centre, d / 2 - 3, Paint()..color = _frame);
        final t = _text(
          count > 999 ? '999+' : '$count',
          15,
          FontWeight.w700,
          Paint()..color = _ink,
        )..layout();
        t.paint(c, centre - Offset(t.width / 2, t.height / 2));
      },
    );
  }

  /// The user: their own picture in the app's squircle.
  PinArt me(ui.Image? photo) {
    const centre = Offset(25, 25);
    final box = Rect.fromCenter(center: centre, width: 38, height: 38);
    return (
      size: const Size(50, 50),
      ground: centre,
      paint: (c) {
        c
          ..drawRRect(_round(box.shift(const Offset(0, 2)), 14), _shadow)
          ..drawRRect(_round(box, 14), Paint()..color = _amber);
        _picture(
          c,
          _round(box.deflate(3), 11),
          photo,
          glyph: HugeIconsSolid.user,
          colour: const Color(0xFF3A3D46),
        );
      },
    );
  }

  PinArt card(BusinessLocation p, {ui.Image? photo, bool selected = false}) {
    final card = selected ? kPinCardSelected : kPinCard;
    final corner = selected ? 25.0 : 17.0;
    final border = selected ? 4.0 : 3.0;
    const top = 14.0;
    final width = selected ? 196.0 : card.width + 26;
    final ground = Offset(width / 2, top + card.height + kPinStem);
    final height = ground.dy + (selected ? 54 : 10);
    final box = Rect.fromLTWH(
      ground.dx - card.width / 2,
      top,
      card.width,
      card.height,
    );
    final vertical = verticalOfWire(p.businessCategory);
    return (
      size: Size(width, height),
      ground: ground,
      paint: (c) {
        c.drawRRect(_round(box.shift(const Offset(0, 4)), corner), _shadow);
        final frame = Paint()..color = _frame;
        // The pointer: a small square on its corner, half behind the card.
        c
          ..save()
          ..translate(ground.dx, box.bottom - 1)
          ..rotate(math.pi / 4)
          ..drawRRect(
            _round(
              Rect.fromCenter(center: Offset.zero, width: 12, height: 12),
              2,
            ),
            frame,
          )
          ..restore()
          ..drawRRect(_round(box, corner), frame);
        _picture(
          c,
          _round(box.deflate(border), corner - border),
          photo,
          glyph: glyphOfVertical(vertical),
          colour: vertical?.color ?? const Color(0xFF5B5E68),
          closed: p.openStateNow() == OpenState.closed,
        );
        if (p.hasPresence) _badge(c, Offset(box.right - 5, box.top + 5));
        _dot(c, ground, p.hasPresence);
        if (selected) {
          _label(c, placeName(p), Offset(ground.dx, ground.dy + 10), width, 15);
          _label(
            c,
            placeFacts(p),
            Offset(ground.dx, ground.dy + 30),
            width,
            12.5,
          );
        }
      },
    );
  }

  static RRect _round(Rect r, double radius) =>
      RRect.fromRectAndRadius(r, Radius.circular(radius));

  /// The photo filling [box], or the category's own icon on its colour. A
  /// closed place loses its colour.
  void _picture(
    Canvas canvas,
    RRect box,
    ui.Image? photo, {
    required IconData glyph,
    required Color colour,
    bool closed = false,
  }) {
    canvas
      ..save()
      ..clipRRect(box)
      ..saveLayer(
        box.outerRect,
        Paint()..colorFilter = closed ? _greyed : null,
      );
    if (photo != null) {
      paintImage(
        canvas: canvas,
        rect: box.outerRect,
        image: photo,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
      );
    } else {
      canvas.drawRect(box.outerRect, Paint()..color = colour);
      final icon = TextPainter(
        text: TextSpan(
          text: String.fromCharCode(glyph.codePoint),
          style: TextStyle(
            fontFamily: glyph.fontFamily,
            package: glyph.fontPackage,
            fontSize: box.width * 0.46,
            height: 1,
            color: const Color(0xFFFFFFFF),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      icon.paint(canvas, box.center - Offset(icon.width / 2, icon.height / 2));
    }
    canvas
      ..restore()
      ..restore();
  }

  static const _greyed = ColorFilter.matrix(<double>[
    0.16, 0.54, 0.05, 0, 0, //
    0.16, 0.54, 0.05, 0, 0, //
    0.16, 0.54, 0.05, 0, 0, //
    0, 0, 0, 1, 0,
  ]);

  void _badge(Canvas canvas, Offset centre) {
    final box = Rect.fromCenter(center: centre, width: 23, height: 23);
    canvas
      ..drawRRect(_round(box, 9), Paint()..color = _frame)
      ..drawRRect(_round(box.deflate(2), 7), Paint()..color = _presenceDeep)
      ..drawPath(
        AzamanMarkGeometry.unionOn(AzamanMarkGeometry.inkRect(centre, 12)),
        Paint()..color = const Color(0xFFFFFFFF),
      );
  }

  /// Words straight on the map, edged so they read over roads and names.
  void _label(Canvas canvas, String text, Offset top, double width, double pt) {
    if (text.isEmpty) return;
    final weight = pt > 14 ? FontWeight.w700 : FontWeight.w600;
    for (final ink in [
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeJoin = StrokeJoin.round
        ..color = _frame,
      Paint()..color = _ink,
    ]) {
      final t = _text(text, pt, weight, ink)..layout(maxWidth: width - 8);
      t.paint(canvas, top.translate(-t.width / 2, 0));
    }
  }

  /// [art] as a PNG at [pixelRatio].
  static Future<Uint8List> png(PinArt art, double pixelRatio) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(pixelRatio);
    art.paint(canvas);
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      (art.size.width * pixelRatio).ceil(),
      (art.size.height * pixelRatio).ceil(),
    );
    picture.dispose();
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }
}
