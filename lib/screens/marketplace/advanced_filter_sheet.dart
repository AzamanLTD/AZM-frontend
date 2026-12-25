// =============================================================================
// ADVANCED FILTER SHEET — Flutter V3 Marketplace Sprint (2026-06-21)
//
// Modal bottom sheet opened from the marketplace home's Filter button. Lets
// the user refine by minimum rating, verified-only, delivery
// availability and physical-location presence. Returns a MarketplaceFilters
// on Apply (or null on dismiss); Reset clears everything.
//
// Note: the backend /search endpoint currently filters on category + verified
// + query; the remaining facets (rating, delivery, location) are applied
// client-side over the loaded results, so this sheet drives both.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class MarketplaceFilters {
  final int minRating; // 0 = any
  final bool verifiedOnly;
  final bool deliveryAvailable;
  final bool hasPhysicalLocation;

  const MarketplaceFilters({
    this.minRating = 0,
    this.verifiedOnly = false,
    this.deliveryAvailable = false,
    this.hasPhysicalLocation = false,
  });

  bool get isEmpty =>
      minRating == 0 &&
      !verifiedOnly &&
      !deliveryAvailable &&
      !hasPhysicalLocation;
}

class AdvancedFilterSheet extends ConsumerStatefulWidget {
  final MarketplaceFilters initial;

  /// The sheet's own scroll controller, supplied by [show].
  final ScrollController scrollController;

  const AdvancedFilterSheet({
    super.key,
    required this.initial,
    required this.scrollController,
  });

  // NEW-B: Panel weight, same reasoning as P2PFilterSheet — a facet form
  // taller than the whisper ceiling whose Reset/Apply pair is the point of
  // opening it. That pair is pinned below the scroll area, not left at the
  // end of a list.
  static Future<MarketplaceFilters?> show(
    BuildContext context,
    MarketplaceFilters initial,
  ) {
    return AzamanSheet.showPanel<MarketplaceFilters>(
      context,
      builder: (_, scrollController) => AdvancedFilterSheet(
        initial: initial,
        scrollController: scrollController,
      ),
    );
  }

  @override
  ConsumerState<AdvancedFilterSheet> createState() =>
      _AdvancedFilterSheetState();
}

class _AdvancedFilterSheetState extends ConsumerState<AdvancedFilterSheet> {
  late int _minRating;
  late bool _verifiedOnly;
  late bool _delivery;
  late bool _location;

  @override
  void initState() {
    super.initState();
    _minRating = widget.initial.minRating;
    _verifiedOnly = widget.initial.verifiedOnly;
    _delivery = widget.initial.deliveryAvailable;
    _location = widget.initial.hasPhysicalLocation;
  }

  void _apply() {
    AzamanHaptics.commit();
    Navigator.pop(
      context,
      MarketplaceFilters(
        minRating: _minRating,
        verifiedOnly: _verifiedOnly,
        deliveryAvailable: _delivery,
        hasPhysicalLocation: _location,
      ),
    );
  }

  void _reset() {
    AzamanHaptics.toggle();
    setState(() {
      _minRating = 0;
      _verifiedOnly = false;
      _delivery = false;
      _location = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: ListView(
            controller: widget.scrollController,
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom,
              top: 8,
              left: 20,
              right: 20,
            ),
            children: [
              Text(
                'Filters',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Minimum Rating',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Slider(
                      value: _minRating.toDouble(),
                      min: 0,
                      max: 5,
                      divisions: 5,
                      activeColor: colors.accent,
                      inactiveColor: colors.divider,
                      label: '${_minRating.toStringAsFixed(0)}★',
                      onChanged: (v) => setState(() => _minRating = v.toInt()),
                    ),
                  ),
                  Text(
                    '${_minRating.toStringAsFixed(0)}★',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: colors.accent,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _premiumToggleRow(
                'Verified businesses only',
                HugeIconsSolid.checkmarkBadge01,
                _verifiedOnly,
                (v) => setState(() => _verifiedOnly = v),
                colors,
              ),
              const SizedBox(height: 12),
              _premiumToggleRow(
                'Delivery available',
                HugeIconsStroke.deliveryTruck01,
                _delivery,
                (v) => setState(() => _delivery = v),
                colors,
              ),
              const SizedBox(height: 12),
              _premiumToggleRow(
                'Has physical location',
                HugeIconsStroke.store01,
                _location,
                (v) => setState(() => _location = v),
                colors,
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
        // Reset/Apply pinned: the primary action of a form should never be
        // the thing that scrolls away.
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: _reset,
                  child: Container(
                    height: 48,
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: colors.divider),
                    ),
                    child: Center(
                      child: Text(
                        'Reset',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: GestureDetector(
                  onTap: _apply,
                  child: Container(
                    height: 48,
                    decoration: BoxDecoration(
                      color: colors.accent,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: colors.accent.withValues(alpha: 0.25),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Text(
                        'Apply Filters',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: colors.background,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _premiumToggleRow(
    String label,
    IconData icon,
    bool value,
    ValueChanged<bool> onChanged,
    dynamic colors,
  ) {
    return GestureDetector(
      onTap: () {
        AzamanHaptics.toggle();
        onChanged(!value);
      },
      child: Row(
        children: [
          Icon(icon, size: 18, color: colors.textSecondary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
          ),
          AnimatedContainer(
            duration: 200.ms,
            width: 44,
            height: 26,
            decoration: BoxDecoration(
              color: value ? colors.accent : colors.softSurface,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color: value ? Colors.transparent : colors.divider,
              ),
            ),
            child: AnimatedAlign(
              duration: 200.ms,
              curve: Curves.easeOutCubic,
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: 20,
                height: 20,
                margin: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: value ? colors.background : colors.textTertiary,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
