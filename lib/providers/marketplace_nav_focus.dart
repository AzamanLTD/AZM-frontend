// =============================================================================
// AZAMAN — MARKETPLACE-FOCUSED NAV STATE  (correction I)
//
// At the Marketplace ROOT the bottom navigation reorganises itself around
// Shopping: [ (back) ( Marketplace ) ] — a back circle beside the
// Marketplace pill in the bottom middle. This provider is the ONE shared
// seam between the shell (tab selection), the nav band (Marketplace mode)
// and the Marketplace screen (the content-tap re-entry).
//
// Semantics:
//   * focused == true  → Marketplace mode is showing.
//   * Entering the Marketplace tab sets it true.
//   * The back circle sets it false (the full nav row and the + launcher
//     return, Marketplace stays selected — a PRESENTATION change, never a
//     navigation).
//   * Tapping anywhere on Marketplace content sets it back to true while
//     the user is still on the Marketplace root.
//   * Selecting Home or Chat sets it false (leaving Marketplace normally).
//
// It is a contextual presentation of the ROOT TAB state, never a pushed
// route, and the Marketplace screen stays mounted and unchanged through
// every transition of this flag.
// =============================================================================

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the bottom navigation is in the focused Marketplace state.
/// Only meaningful while the Marketplace tab is the selected root tab.
final marketplaceNavFocusProvider = StateProvider<bool>((ref) => false);
