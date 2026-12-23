// =============================================================================
// AZAMAN VEHICLE IMAGE  (Ride)
//
// A Ride vehicle picture, lit with the One Sun light through [AzLitImage]
// (Full: shader, Lite: one baked multiply, Still: plain albedo; reduced motion
// gives Still). The catalogue (az_vehicle_catalogue.dart) decides which
// picture; a vehicle with no picture yet shows a neutral placeholder, never a
// wrong vehicle.
//
//   AzVehicleImage.generic(...)  the type of transport, for lists
//   AzVehicleImage.real(...)     the real make and model, for an opened vehicle
// =============================================================================

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/visual/az_lit_image.dart';
import 'package:azaman/visual/az_vehicle_catalogue.dart';

class AzVehicleImage extends StatelessWidget {
  /// The picture of a type of transport (lists, the board).
  AzVehicleImage.generic({
    this.livery,
    super.key,
    String? type,
    String? make,
    String? model,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.placeholderColor,
  }) : vehicle = azGenericVehicleFor(type: type, make: make, model: model),
       generic = true;

  /// The picture of the real make and model (the opened vehicle).
  AzVehicleImage.real({
    super.key,
    String? make,
    String? model,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.placeholderColor,
  }) : livery = null,
       vehicle = azRealVehicleFor(make: make, model: model),
       generic = false;

  /// The catalogue entry shown, or null for the neutral placeholder.
  final AzVehicleModel? vehicle;
  final bool generic;
  final Color? livery;
  final double? width;
  final double? height;
  final BoxFit fit;

  /// The colour of the placeholder mark (defaults to a quiet tone of the
  /// theme's ink).
  final Color? placeholderColor;

  @override
  Widget build(BuildContext context) {
    final v = vehicle;
    if (v == null) {
      return _Placeholder(
        width: width,
        height: height,
        color: placeholderColor,
      );
    }
    return vehicleLivery(
      livery,
      AzLitImage(
        key: ValueKey('az-vehicle-${v.key}'),
        albedo: AssetImage(v.albedoAsset),
        normal: AssetImage(v.normalAsset),
        ao: AssetImage(v.aoAsset),
        width: width,
        height: height,
        fit: fit,
        // A list picture only names the type; the model is named on open.
        semanticLabel: generic ? _kindLabel(v.kind) : v.label,
      ),
    );
  }
}

String _kindLabel(AzVehicleKind k) => switch (k) {
  AzVehicleKind.coach => 'Coach',
  AzVehicleKind.minibus => 'Minibus',
  AzVehicleKind.peopleCarrier => 'People carrier',
  AzVehicleKind.saloon => 'Saloon car',
};

/// Neutral stand-in: the bus mark on its own. It is not a vehicle drawing,
/// so it can never show the wrong model.
class _Placeholder extends StatelessWidget {
  const _Placeholder({this.width, this.height, this.color});
  final double? width;
  final double? height;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ink =
        color ?? Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5);
    final box = [width, height].whereType<double>();
    final side = box.isEmpty ? 24.0 : box.reduce((a, b) => a < b ? a : b);
    return SizedBox(
      key: const ValueKey('az-vehicle-placeholder'),
      width: width,
      height: height,
      child: Center(
        child: Icon(
          HugeIconsStroke.bus01,
          size: (side * 0.5).clamp(14.0, 32.0),
          color: ink,
          semanticLabel: 'Picture not available yet',
        ),
      ),
    );
  }
}

/// Multiply the neutral paint by the operator colour while retaining shading.
/// Keep the windows and tyres dark and the transparent background clear.
Widget vehicleLivery(Color? color, Widget child) {
  if (color == null) return child;
  final tint = Color.lerp(Colors.white, color, .70)!;
  return ColorFiltered(
    colorFilter: ColorFilter.matrix([
      tint.r,
      0,
      0,
      0,
      0,
      0,
      tint.g,
      0,
      0,
      0,
      0,
      0,
      tint.b,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
    ]),
    child: child,
  );
}
