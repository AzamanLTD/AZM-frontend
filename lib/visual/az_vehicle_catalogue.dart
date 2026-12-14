// =============================================================================
// AZAMAN VEHICLE CATALOGUE  (Ride)
//
// The one place that says which picture a Ride vehicle gets.
//
//   * Lists and the departure board show a generic picture of the TYPE of
//     transport (coach, minibus, people carrier, saloon): [azGenericVehicleFor].
//   * Opening a vehicle shows the real make and model picture, when the
//     catalogue has one: [azRealVehicleFor]. A model with no picture yet gets
//     null, and the widget shows a neutral placeholder. A near miss is never
//     shown: a Nissan Urvan does not borrow the Hyundai H-1 picture.
//
// The pictures are lit sprites (albedo, normal, ambient occlusion) rendered in
// AZM-assets (out/proofs/<name>/), shaped on the vehicles Ghana's passenger
// services really run. See AZM-Planning/design-notes/
// 2026-12-13_ghana-vehicle-catalogue.md. Matching reads only what the server
// sent (vehicle type, make, model); nothing here invents a seat count, price
// or availability.
// =============================================================================

import 'package:flutter/foundation.dart';

/// The kind of transport, as far as a picture is concerned.
enum AzVehicleKind { coach, minibus, peopleCarrier, saloon }

/// One vehicle model that has a picture.
@immutable
class AzVehicleModel {
  const AzVehicleModel({
    required this.key,
    required this.make,
    required this.model,
    required this.kind,
    required this.assetName,
  });

  /// Stable catalogue key, e.g. "toyota-hiace".
  final String key;
  final String make;
  final String model;
  final AzVehicleKind kind;

  /// File stem in assets/visual/vehicles/, e.g. "van_hiace".
  final String assetName;

  String get label => '$make $model';
  String get albedoAsset => 'assets/visual/vehicles/${assetName}_albedo.png';
  String get normalAsset => 'assets/visual/vehicles/${assetName}_normal.png';
  String get aoAsset => 'assets/visual/vehicles/${assetName}_ao.png';
}

/// The Ghana catalogue (the six models built so far).
const List<AzVehicleModel> azVehicleCatalogue = [
  AzVehicleModel(
    key: 'toyota-hiace',
    make: 'Toyota',
    model: 'HiAce',
    kind: AzVehicleKind.minibus,
    assetName: 'van_hiace',
  ),
  AzVehicleModel(
    key: 'toyota-voxy',
    make: 'Toyota',
    model: 'Voxy',
    kind: AzVehicleKind.peopleCarrier,
    assetName: 'mpv_voxy',
  ),
  AzVehicleModel(
    key: 'mercedes-benz-sprinter',
    make: 'Mercedes-Benz',
    model: 'Sprinter',
    kind: AzVehicleKind.minibus,
    assetName: 'van_sprinter',
  ),
  AzVehicleModel(
    key: 'hyundai-h-1',
    make: 'Hyundai',
    model: 'H-1',
    kind: AzVehicleKind.minibus,
    assetName: 'van_h1',
  ),
  AzVehicleModel(
    key: 'yutong-coach',
    make: 'Yutong',
    model: 'Coach',
    kind: AzVehicleKind.coach,
    assetName: 'coach_intercity',
  ),
  AzVehicleModel(
    key: 'toyota-corolla',
    make: 'Toyota',
    model: 'Corolla',
    kind: AzVehicleKind.saloon,
    assetName: 'sedan_corolla',
  ),
];

/// The catalogue entry for a key, or null.
AzVehicleModel? azVehicleByKey(String key) {
  for (final m in azVehicleCatalogue) {
    if (m.key == key) return m;
  }
  return null;
}

/// The picture used for a type of transport in lists. Each is the catalogue
/// model that stands for the type.
const Map<AzVehicleKind, String> azGenericVehicleKeys = {
  AzVehicleKind.coach: 'yutong-coach',
  AzVehicleKind.minibus: 'toyota-hiace',
  AzVehicleKind.peopleCarrier: 'toyota-voxy',
  AzVehicleKind.saloon: 'toyota-corolla',
};

String _squash(String? s) =>
    (s ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

/// The kind of transport named by the server's vehicle type, or null when it
/// is missing or not a passenger type we draw (TRUCK, MOTORCYCLE ...).
AzVehicleKind? azVehicleKindFromType(String? type) {
  switch (_squash(type)) {
    case 'coach':
    case 'bus':
    case 'intercity':
    case 'vip':
    case 'vvip':
    case 'midibus':
      return AzVehicleKind.coach;
    case 'minibus':
    case 'trotro':
    case 'van':
    case 'minivan':
      return AzVehicleKind.minibus;
    case 'mpv':
    case 'peoplecarrier':
    case 'familyvan':
      return AzVehicleKind.peopleCarrier;
    case 'car':
    case 'sedan':
    case 'saloon':
    case 'taxi':
    case 'hatchback':
      return AzVehicleKind.saloon;
    default:
      return null;
  }
}

/// The real model for a make and model as the server wrote them, or null
/// when the catalogue has no picture for it. Never a near match.
AzVehicleModel? azRealVehicleFor({String? make, String? model}) {
  final mk = _squash(make);
  final md = _squash(model);
  if (md.isEmpty && mk.isEmpty) return null;
  final both = '$mk$md';

  bool makeIs(String m) => mk.isEmpty || mk.contains(m);

  if (md.contains('hiace') || (mk.contains('hiace') && md.isEmpty)) {
    return azVehicleByKey('toyota-hiace');
  }
  if (md.contains('voxy')) return azVehicleByKey('toyota-voxy');
  if (md.contains('sprinter')) return azVehicleByKey('mercedes-benz-sprinter');
  if ((md == 'h1' || md.startsWith('h1') || md.contains('starex')) &&
      makeIs('hyundai')) {
    return azVehicleByKey('hyundai-h-1');
  }
  if (mk.contains('yutong') && !md.contains('coaster')) {
    return azVehicleByKey('yutong-coach');
  }
  if (md.contains('corolla') || both == 'corolla') {
    return azVehicleByKey('toyota-corolla');
  }
  return null;
}

/// The model used for the generic list picture of a vehicle: from the server's
/// type when it names one we draw, else from the kind of a recognised model,
/// else null (neutral placeholder).
AzVehicleModel? azGenericVehicleFor({
  String? type,
  String? make,
  String? model,
}) {
  final kind =
      azVehicleKindFromType(type) ??
      azRealVehicleFor(make: make, model: model)?.kind;
  if (kind == null) return null;
  return azVehicleByKey(azGenericVehicleKeys[kind]!);
}
