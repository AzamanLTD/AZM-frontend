// =============================================================================
// NIGHT OR DAY: how the guest wants the room. Only a hotel that lets rooms for
// the day shows it, so everywhere else a stay is nights and nothing is asked.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/models/stay_when.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';

/// The hours this hotel sells a day for, or null when there is nothing to
/// choose: it sells no days, or no room has a day price.
DayHours? daysSold(List<HotelRoom> rooms) =>
    rooms.where((r) => r.dayPrice != null).firstOrNull?.dayHours;

class StayKindSwitch extends StatelessWidget {
  const StayKindSwitch({
    super.key,
    required this.hours,
    required this.forDay,
    required this.colors,
    required this.onChanged,
  });

  final DayHours hours;
  final bool forDay;
  final AzamanColors colors;

  /// The hotel's hours for a day, null for nights.
  final ValueChanged<DayHours?> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      _side(
        const Key('stay-kind-night'),
        HugeIconsStroke.moon02,
        'Night',
        'For one night or more',
        !forDay,
        null,
      ),
      const SizedBox(width: AzSpace.sm),
      _side(
        const Key('stay-kind-day'),
        HugeIconsStroke.sun03,
        'Day',
        'For the day, ${hours.from} to ${hours.until}',
        forDay,
        hours,
      ),
    ],
  );

  Widget _side(
    Key key,
    IconData icon,
    String label,
    String spoken,
    bool chosen,
    DayHours? value,
  ) {
    final ink = !chosen
        ? colors.textPrimary
        : colors.textPrimary.computeLuminance() > .179
        ? Colors.black
        : Colors.white;
    return Expanded(
      child: Semantics(
        button: true,
        selected: chosen,
        label: spoken,
        excludeSemantics: true,
        child: Material(
          color: chosen ? colors.textPrimary : colors.softSurface,
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(30),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: key,
            onTap: chosen
                ? null
                : () {
                    AzamanHaptics.selection();
                    onChanged(value);
                  },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AzSpace.sm,
                  vertical: AzSpace.sm,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 18, color: ink),
                    const SizedBox(width: AzSpace.sm),
                    Flexible(
                      child: Text(
                        label,
                        style: AzText.bodyL.copyWith(
                          color: ink,
                          fontWeight: FontWeight.w700,
                        ),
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
