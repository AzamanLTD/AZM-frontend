// AZAMAN - WALLET MATERIALS
//
// Owner model (6 Dec 2026): the CARD is the one colour choice; it drives the
// accent and the Home tones. The WALLET is a material. It changes only the
// pouch the cards sit in, never the accent, the Home tones or any text, so
// a material can never cost the app contrast.
//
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
  tanLeather('tan_leather', 'Tan leather'),
  canvas('canvas', 'Canvas'),
  denim('denim', 'Denim'),
  brushedMetal('brushed_metal', 'Brushed metal'),
  wovenPrint('woven_print', 'Woven print');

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
    top: Color(0xFFA8754A),
    mid: Color(0xFF8A5C36),
    bottom: Color(0xFF5E3D22),
    stitch: Color(0xFFF0DDBF),
    tack: Color(0xFF3B2614),
    grain: WalletGrain.speckle,
    grainInk: Color(0xFF2A1A0C),
    grainAlpha: 0.10,
  ),
  WalletMaterial.canvas: WalletMaterialSpec(
    top: Color(0xFF8C8A78),
    mid: Color(0xFF75735F),
    bottom: Color(0xFF55543F),
    stitch: Color(0xFFE9E4CF),
    tack: Color(0xFF34331F),
    grain: WalletGrain.twill,
    grainInk: Color(0xFF000000),
    grainAlpha: 0.09,
  ),
  WalletMaterial.denim: WalletMaterialSpec(
    top: Color(0xFF41608A),
    mid: Color(0xFF304B70),
    bottom: Color(0xFF1F324D),
    stitch: Color(0xFFE3A64B),
    tack: Color(0xFF8A6A3A),
    grain: WalletGrain.twill,
    grainInk: Color(0xFFFFFFFF),
    grainAlpha: 0.07,
  ),
  WalletMaterial.brushedMetal: WalletMaterialSpec(
    top: Color(0xFF9EA3AA),
    mid: Color(0xFF7D828A),
    bottom: Color(0xFF55595F),
    stitch: Color(0x00000000),
    tack: Color(0xFF3A3D42),
    grain: WalletGrain.brushed,
    grainInk: Color(0xFFFFFFFF),
    grainAlpha: 0.10,
    stitched: false,
    sheen: 0.16,
  ),
  WalletMaterial.wovenPrint: WalletMaterialSpec(
    top: Color(0xFF7A2E2A),
    mid: Color(0xFF63231F),
    bottom: Color(0xFF431613),
    stitch: Color(0xFFE6B54A),
    tack: Color(0xFF2A0D0B),
    grain: WalletGrain.weave,
    grainInk: Color(0xFFE6B54A),
    grainAlpha: 0.12,
  ),
};
