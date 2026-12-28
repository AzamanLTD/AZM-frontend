// =============================================================================
// THE MARKETPLACE CONTROL ROW
//
// The row under the portholes. It replaces the old bottom category dial and
// the Mix die: the portholes are the category selector now (a porthole opens
// its vertical), so this row only carries what is left:
//
//   Places | Items   on a vertical's entrance only. Places lists the stores,
//                    Items lists what they sell (dishes, products, rooms,
//                    trips) in that vertical.
//   Mix              a shuffle across every vertical ("for you").
//   Near you         the list ordered by distance.
//
// Every control is a 48 dp target, announces its selected state, and sits on
// the lower tone's colours. Full eases the change and dips on press, Lite
// eases it, Still switches at once (reduced motion gives Still).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/providers/theme_provider.dart' show AzamanColors;
import 'package:azaman/visual/az_tier.dart';

/// The two words for a vertical's Places | Items toggle (what the screen
/// lists in each state), used for visible and spoken labels.
({String places, String items}) placesItemsWords(PortholeVertical v) =>
    switch (v) {
      PortholeVertical.eat => (places: 'Restaurants', items: 'Dishes'),
      PortholeVertical.shop => (places: 'Stores', items: 'Products'),
      PortholeVertical.stay => (places: 'Hotels', items: 'Events'),
      PortholeVertical.ride => (places: 'Operators', items: 'Trips'),
      PortholeVertical.fuel => (places: 'Stations', items: 'Fuel'),
    };

class MarketplaceControlRow extends StatelessWidget {
  const MarketplaceControlRow({
    super.key,
    required this.colors,
    required this.tier,
    required this.vertical,
    required this.itemsOn,
    required this.mixOn,
    required this.nearYouOn,
    required this.onPlaces,
    required this.onItems,
    required this.onMix,
    required this.onNearYou,
  });

  final AzamanColors colors;
  final AzTier tier;

  /// The vertical this screen is the entrance of, or null on the bare
  /// marketplace (no Places | Items toggle there: Mix is the cross-vertical
  /// items feed).
  final PortholeVertical? vertical;
  final bool itemsOn;
  final bool mixOn;
  final bool nearYouOn;
  final VoidCallback onPlaces;
  final VoidCallback onItems;
  final VoidCallback? onMix;
  final VoidCallback onNearYou;

  Duration get _ease => switch (tier) {
    AzTier.full => const Duration(milliseconds: 200),
    AzTier.lite => const Duration(milliseconds: 120),
    AzTier.still => Duration.zero,
  };

  @override
  Widget build(BuildContext context) {
    final v = vertical;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          // Reachable at any width and text scale; it only scrolls when the
          // three controls would not fit.
          scrollDirection: Axis.horizontal,
          physics: const ClampingScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: box.maxWidth),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Left cluster: Places | Items (entrance only), then Mix.
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (v != null) ...[
                      _Segments(
                        key: const ValueKey('marketplace-places-items'),
                        colors: colors,
                        ease: _ease,
                        words: placesItemsWords(v),
                        itemsOn: itemsOn,
                        onPlaces: onPlaces,
                        onItems: onItems,
                      ),
                      const SizedBox(width: 8),
                    ],
                    if (onMix != null)
                      _Pill(
                        key: const ValueKey('marketplace-mix-entry'),
                        icon: HugeIconsStroke.shuffle,
                        label: 'Mix',
                        semantics: 'Mix: shuffle across every vertical',
                        on: mixOn,
                        colors: colors,
                        tier: tier,
                        ease: _ease,
                        onTap: onMix!,
                      ),
                  ],
                ),
                // Near you stays at the far end of the row.
                _Pill(
                  key: const ValueKey('marketplace-near-you'),
                  icon: HugeIconsStroke.navigation01,
                  label: 'Near you',
                  semantics: 'Near you: closest first',
                  on: nearYouOn,
                  colors: colors,
                  tier: tier,
                  ease: _ease,
                  onTap: onNearYou,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One toggle pill: 48 dp tall hit area around a 36 dp pill.
class _Pill extends StatefulWidget {
  const _Pill({
    super.key,
    required this.icon,
    required this.label,
    required this.semantics,
    required this.on,
    required this.colors,
    required this.tier,
    required this.ease,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String semantics;
  final bool on;
  final AzamanColors colors;
  final AzTier tier;
  final Duration ease;
  final VoidCallback onTap;

  @override
  State<_Pill> createState() => _PillState();
}

class _PillState extends State<_Pill> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final on = widget.on;
    return Semantics(
      button: true,
      selected: on,
      label: widget.semantics,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: (_) => setState(() => _down = true),
        onTapUp: (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Center(
            child: AnimatedScale(
              scale: _down && widget.tier != AzTier.still ? 0.96 : 1,
              duration: const Duration(milliseconds: 110),
              curve: Curves.easeOutCubic,
              child: AnimatedContainer(
                duration: widget.ease,
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: on ? c.accent.withValues(alpha: 0.14) : c.card,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: on ? c.accent : c.divider,
                    width: on ? 1.2 : 0.5,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      widget.icon,
                      size: 16,
                      color: on ? c.accent : c.textTertiary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      widget.label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: on ? c.accent : c.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The Places | Items toggle: one pill split in two, 48 dp tall targets.
class _Segments extends StatelessWidget {
  const _Segments({
    super.key,
    required this.colors,
    required this.ease,
    required this.words,
    required this.itemsOn,
    required this.onPlaces,
    required this.onItems,
  });

  final AzamanColors colors;
  final Duration ease;
  final ({String places, String items}) words;
  final bool itemsOn;
  final VoidCallback onPlaces;
  final VoidCallback onItems;

  Widget _seg({
    required Key key,
    required String text,
    required String spoken,
    required bool on,
    required VoidCallback onTap,
  }) {
    final c = colors;
    return Semantics(
      button: true,
      selected: on,
      label: spoken,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Center(
            child: AnimatedContainer(
              duration: ease,
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? c.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: on
                      ? (c.accent.computeLuminance() > 0.4
                            ? const Color(0xFF14171F)
                            : Colors.white)
                      : c.textSecondary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.divider, width: 0.5),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _seg(
              key: const ValueKey('marketplace-places'),
              text: words.places,
              spoken: 'Places: ${words.places}',
              on: !itemsOn,
              onTap: onPlaces,
            ),
            _seg(
              key: const ValueKey('marketplace-items'),
              text: words.items,
              spoken: 'Items: ${words.items}',
              on: itemsOn,
              onTap: onItems,
            ),
          ],
        ),
      ),
    );
  }
}
