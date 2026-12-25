// =============================================================================
// AZAMAN — THE BAR OF THE PAGE A PERSON IS ON
//
// On Chat and on Marketplace the bottom bar turns to that page: Marketplace has
// the way back at the left and the cart at the right, Chat has people at the
// left and the way back at the right. This one flag is the seam between the
// shell (which tab is chosen), the bar, and the two pages.
//
//   * Entering Chat or Marketplace sets it true; Home sets it false.
//   * Back sets it false: the full bar returns and the page stays. A change of
//     PRESENTATION, never a navigation.
//   * Touching the page's own content sets it true again.
//
// The pages stay mounted and unchanged through every change of this flag.
// =============================================================================

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the bottom bar shows the page's own bar. Only meaningful while Chat
/// or Marketplace is the selected tab.
final navPageFocusProvider = StateProvider<bool>((ref) => false);
