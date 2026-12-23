// =============================================================================
// AZAMAN — SEAT 3D CATALOGUE
//
// Which cutaway turntable a vehicle gets in the Ride seat picker, and how its
// cabin is framed. All of it is data: `assets/visual/seat3d/index.json` lists
// the bodies (one folder of WebP frames plus a manifest.json each, rendered in
// AZM-assets by `blender/render_seat_turntable.py`). A new vehicle ships as a
// folder and one index entry; no Dart changes.
//
// A real make and model gets its own body or none (a near miss is never shown:
// a Nissan Urvan does not borrow the HiAce). A vehicle the catalogue does not
// know by model is matched by its seat count, which the server states.
// =============================================================================

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show AssetBundle, rootBundle;

import 'package:azaman/visual/az_vehicle_catalogue.dart';

const String seat3dAssetRoot = 'assets/visual/seat3d';

typedef ShellPoint = (double, double, double);

class ShellFace {
  const ShellFace(this.glass, this.normal, this.vertices);
  final bool glass;
  final ShellPoint normal;
  final List<ShellPoint> vertices;

  factory ShellFace.read(List<dynamic> face) {
    ShellPoint point(List<dynamic> p) => (
      (p[0] as num).toDouble(),
      (p[1] as num).toDouble(),
      (p[2] as num).toDouble(),
    );
    return ShellFace(face.first == 'glass', point(face[1]), [
      for (final p in face.skip(2)) point(p),
    ]);
  }
}

/// One rendered body: the frames, the projection and the cabin it frames.
@immutable
class Seat3dBody {
  const Seat3dBody({
    required this.key,
    required this.frames,
    required this.frameWidth,
    required this.frameHeight,
    required this.elevationDeg,
    required this.worldAcrossWidth,
    required this.centreHeight,
    required this.cabinXMin,
    required this.cabinXMax,
    required this.cabinYMin,
    required this.cabinYMax,
    required this.floorZ,
    this.shell = const [],
    this.models = const [],
    this.minSeats = 0,
    this.maxSeats = 0,
    this.frontPad = 0,
    this.rearPad = 0,
    this.sidePad = 0,
    this.lengthM = 0,
    this.widthM = 0,
    this.noseLen = 0.7,
    this.noseNarrow = 0.9,
    this.tailLen = 0.3,
    this.tailNarrow = 0.96,
    this.doors = const [],
    this.drawn = false,
  });

  /// Folder name under [seat3dAssetRoot], e.g. "van_hiace".
  final String key;
  final int frames;
  final double frameWidth;
  final double frameHeight;
  final double elevationDeg;

  /// World metres across the frame width (orthographic scale).
  final double worldAcrossWidth;

  /// World height (m) at the vertical centre of every frame.
  final double centreHeight;

  /// The cabin floor in the car frame (+x forward, +y left), metres.
  final double cabinXMin;
  final double cabinXMax;
  final double cabinYMin;
  final double cabinYMax;
  final double floorZ;

  /// Catalogue model fragments this body is the real picture of ("hiace").
  final List<String> models;
  final List<ShellFace> shell;

  /// The passenger-seat range this body stands for when the model is unknown.
  /// A body with maxSeats 0 is only ever chosen by its model.
  final int minSeats;
  final int maxSeats;

  /// Metres kept clear of seats at the front (bonnet), rear (boot) and sides.
  final double frontPad;
  final double rearPad;
  final double sidePad;

  /// The outside of the vehicle, metres (0 = work it out from the cabin).
  final double lengthM;
  final double widthM;

  /// How the top-down outline narrows at the front and the rear: the length
  /// of the taper in metres and the width left at the tip (1 = square end).
  final double noseLen;
  final double noseNarrow;
  final double tailLen;
  final double tailNarrow;

  /// Doors drawn on the outline: side (`right` is the kerb side), and the
  /// stretch of the cabin they span as fractions from the front (0) to the
  /// rear (1).
  final List<Seat3dDoor> doors;

  /// A plain cabin drawn around the trip's own seats, for a vehicle with no
  /// rendered body. It has no frames, so it is only ever seen from above.
  final bool drawn;

  /// Outside length and width, with a sensible figure when the manifest has
  /// none.
  double get outerLength =>
      lengthM > 0 ? lengthM : (cabinXMax - cabinXMin) + frontPad + 0.3;
  double get outerWidth =>
      widthM > 0 ? widthM : (cabinYMax - cabinYMin) + 2 * sidePad + 0.12;

  double get degreesPerFrame => 360.0 / frames;

  String framePath(int index) =>
      '$seat3dAssetRoot/$key/${key}_${index.toString().padLeft(4, '0')}.webp';

  /// Reads a manifest.json written by render_seat_turntable.py, with the
  /// index entry's matching and framing data.
  factory Seat3dBody.fromJson(
    Map<String, dynamic> manifest, {
    Map<String, dynamic> entry = const {},
  }) {
    double n(dynamic v, [double d = 0]) => v is num ? v.toDouble() : d;
    final x = (manifest['cabin_x_m'] as List).map(n).toList();
    final y = (manifest['cabin_y_m'] as List).map(n).toList();
    return Seat3dBody(
      key: (entry['key'] ?? manifest['name']) as String,
      frames: (manifest['frames'] as num).toInt(),
      frameWidth: n(manifest['width']),
      frameHeight: n(manifest['height']),
      elevationDeg: n(manifest['elevation_deg']),
      worldAcrossWidth: n(manifest['world_units_across_width']),
      centreHeight: n(manifest['image_centre_height_m']),
      cabinXMin: x.reduce(math.min),
      cabinXMax: x.reduce(math.max),
      cabinYMin: y.reduce(math.min),
      cabinYMax: y.reduce(math.max),
      shell: [
        for (final f in manifest['shell'] as List? ?? const [])
          ShellFace.read(f),
      ],
      floorZ: n(manifest['cabin_floor_z_m']),
      models: [for (final m in (entry['models'] as List? ?? const [])) '$m'],
      minSeats: (entry['minSeats'] as num?)?.toInt() ?? 0,
      maxSeats: (entry['maxSeats'] as num?)?.toInt() ?? 0,
      frontPad: n(entry['frontPad']),
      rearPad: n(entry['rearPad']),
      sidePad: n(entry['sidePad']),
      lengthM: n(manifest['length_m']),
      widthM: n(manifest['width_m']),
      noseLen: n(entry['noseLen'], 0.7),
      noseNarrow: n(entry['noseNarrow'], 0.9),
      tailLen: n(entry['tailLen'], 0.3),
      tailNarrow: n(entry['tailNarrow'], 0.96),
      doors: [
        for (final d in (entry['doors'] as List? ?? const []))
          if (d is Map<String, dynamic>) Seat3dDoor.fromJson(d),
      ],
    );
  }
}

/// A door on the outline of the top view.
@immutable
class Seat3dDoor {
  const Seat3dDoor({
    required this.right,
    required this.from,
    required this.to,
    this.sliding = false,
  });

  /// The kerb side (right-hand side of a left-hand-drive vehicle).
  final bool right;
  final double from;
  final double to;
  final bool sliding;

  factory Seat3dDoor.fromJson(Map<String, dynamic> j) => Seat3dDoor(
    right: '${j['side']}'.toLowerCase() != 'left',
    from: (j['from'] as num?)?.toDouble() ?? 0.2,
    to: (j['to'] as num?)?.toDouble() ?? 0.5,
    sliding: j['sliding'] == true,
  );
}

String _squash(String? s) =>
    (s ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

/// The set of bodies the app ships, and the rule that picks one.
@immutable
class Seat3dCatalogue {
  const Seat3dCatalogue(this.bodies);

  final List<Seat3dBody> bodies;

  static const empty = Seat3dCatalogue([]);

  /// The body for a vehicle, or null when it has none and its seats are
  /// shown in a drawn cabin (`drawnCabinFor`).
  ///
  /// [passengerSeats] is the number of bookable seats the server sent.
  Seat3dBody? bodyFor({
    String? make,
    String? model,
    required int passengerSeats,
  }) {
    if (bodies.isEmpty || passengerSeats <= 0) return null;
    final real = azRealVehicleFor(make: make, model: model);
    // Some seat bodies ship before their matching list illustrations.
    final md = _squash(real?.model ?? model ?? '');
    if (md.isNotEmpty) {
      for (final b in bodies) {
        if (b.models.any((m) => md.contains(_squash(m)))) return b;
      }
      // A recognised model must never borrow another vehicle's body.
      if (real != null) return null;
    }
    // Some model the catalogue does not know: only the seat count is known.
    Seat3dBody? best;
    for (final b in bodies) {
      if (b.maxSeats == 0) continue;
      if (passengerSeats < b.minSeats || passengerSeats > b.maxSeats) continue;
      if (best == null || b.maxSeats < best.maxSeats) best = b;
    }
    return best;
  }

  /// Reads index.json and every body's manifest from [bundle].
  static Future<Seat3dCatalogue> load({AssetBundle? bundle}) async {
    final b = bundle ?? rootBundle;
    try {
      final index =
          jsonDecode(await b.loadString('$seat3dAssetRoot/index.json'))
              as Map<String, dynamic>;
      final out = <Seat3dBody>[];
      for (final raw in index['bodies'] as List) {
        final entry = raw as Map<String, dynamic>;
        final key = entry['key'] as String;
        try {
          final manifest =
              jsonDecode(
                    await b.loadString('$seat3dAssetRoot/$key/manifest.json'),
                  )
                  as Map<String, dynamic>;
          // A missing overlay must never hide a usable seat plan.
          try {
            manifest['shell'] = jsonDecode(
              await b.loadString('$seat3dAssetRoot/$key/shell.json'),
            );
            out.add(Seat3dBody.fromJson(manifest, entry: entry));
            continue;
          } catch (_) {
            manifest.remove('shell');
          }
          out.add(Seat3dBody.fromJson(manifest, entry: entry));
        } catch (_) {
          // A body whose files are missing is left out: that vehicle gets
          // the drawn cabin, the rest still work.
        }
      }
      return Seat3dCatalogue(out);
    } catch (_) {
      // No catalogue: every vehicle gets the drawn cabin.
      return Seat3dCatalogue.empty;
    }
  }
}
