// AZAMAN - WALLET MATERIALS
//
// The card selects the colours. A wallet selects the finish independently.
// Keep persisted material identifiers stable across visual revisions.
// Carbon leather is the original pouch and stays the default, so every
// existing member keeps exactly the wallet they have today.
import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/painting.dart';

/// Preference key for the chosen wallet material.
const String kWalletMaterialPrefKey = 'azaman_wallet_material';

/// How a material's surface texture is drawn.
enum WalletGrain {
  /// Sparse speckle: leather pores.
  speckle,

  /// Fine diagonal twill: canvas and denim.
  twill,

  /// Long horizontal hairlines: brushed metal.
  brushed,

  /// A small woven check: a printed cloth.
  weave,
}

enum WalletMaterial {
  carbonLeather('carbon_leather', 'Carbon leather'),
  tanLeather('tan_leather', 'Matte'),
  canvas('canvas', 'Stitched'),
  denim('denim', 'Satin'),
  brushedMetal('brushed_metal', 'Enamel'),
  wovenPrint('woven_print', 'Translucent');

  const WalletMaterial(this.storageValue, this.label);

  final String storageValue;
  final String label;

  WalletMaterialSpec get spec => kWalletMaterialSpecs[this]!;
}

/// Unknown or missing values fall back to the original carbon pouch.
WalletMaterial walletMaterialFromStorage(String? raw) {
  for (final m in WalletMaterial.values) {
    if (m.storageValue == raw) return m;
  }
  return WalletMaterial.carbonLeather;
}

/// Everything the pouch painter needs to draw one material.
@immutable
class WalletMaterialSpec {
  const WalletMaterialSpec({
    required this.top,
    required this.mid,
    required this.bottom,
    required this.stitch,
    required this.tack,
    required this.grain,
    required this.grainInk,
    required this.grainAlpha,
    this.stitched = true,
    this.sheen = 0.0,
  });

  final Color top;
  final Color mid;
  final Color bottom;
  final Color stitch;
  final Color tack;
  final WalletGrain grain;
  final Color grainInk;
  final double grainAlpha;

  /// Metal has no thread: it is riveted only.
  final bool stitched;

  /// Extra specular band strength across the body (metal catches light).
  final double sheen;
}

const Map<WalletMaterial, WalletMaterialSpec> kWalletMaterialSpecs = {
  WalletMaterial.carbonLeather: WalletMaterialSpec(
    top: Color(0xFF33363B),
    mid: Color(0xFF232629),
    bottom: Color(0xFF17181B),
    stitch: Color(0xFF78797D),
    tack: Color(0xFF101114),
    grain: WalletGrain.speckle,
    grainInk: Color(0xFFFFFFFF),
    grainAlpha: 0.028,
  ),
  WalletMaterial.tanLeather: WalletMaterialSpec(
    top: Color(0xFF596356),
    mid: Color(0xFF525954),
    bottom: Color(0xFF454D46),
    stitch: Color(0xFFA4AD9E),
    tack: Color(0xFF303834),
    grain: WalletGrain.speckle,
    grainInk: Color(0xFF39423C),
    grainAlpha: 0.02,
  ),
  WalletMaterial.canvas: WalletMaterialSpec(
    top: Color(0xFF555F55),
    mid: Color(0xFF424C43),
    bottom: Color(0xFF333D35),
    stitch: Color(0xFFE9E4CF),
    tack: Color(0xFF34331F),
    grain: WalletGrain.twill,
    grainInk: Color(0xFF000000),
    grainAlpha: 0.09,
  ),
  WalletMaterial.denim: WalletMaterialSpec(
    top: Color(0xFF34394B),
    mid: Color(0xFF817F90),
    bottom: Color(0xFF353948),
    stitch: Color(0xFFA2A6BF),
    tack: Color(0xFF27283A),
    grain: WalletGrain.twill,
    grainInk: Color(0xFFFFFFFF),
    grainAlpha: 0.025,
    stitched: false,
    sheen: .08,
  ),
  WalletMaterial.brushedMetal: WalletMaterialSpec(
    top: Color(0xFF535B68),
    mid: Color(0xFF343944),
    bottom: Color(0xFF20252D),
    stitch: Color(0x00000000),
    tack: Color(0xFF3A3D42),
    grain: WalletGrain.brushed,
    grainInk: Color(0xFFFFFFFF),
    grainAlpha: 0.10,
    stitched: false,
    sheen: 0.16,
  ),
  WalletMaterial.wovenPrint: WalletMaterialSpec(
    top: Color(0xFF687992),
    mid: Color(0xFF445574),
    bottom: Color(0xFF29344A),
    stitch: Color(0xFFCADDED),
    tack: Color(0xFF243246),
    grain: WalletGrain.weave,
    grainInk: Color(0xFFCADDED),
    grainAlpha: 0.025,
    stitched: false,
    sheen: .18,
  ),
};
