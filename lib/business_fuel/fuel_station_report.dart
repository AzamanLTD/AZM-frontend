import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_fuel/fuel_board_data.dart';
import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/models/fuel_board.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// Only the stations returned for this member are included. Stock is a
/// time-limited report from staff. Board prices have their own timestamps.
class FuelStationReport extends StatelessWidget {
  const FuelStationReport({
    super.key,
    required this.boards,
    required this.tone,
    required this.now,
    required this.expanded,
    required this.onToggle,
  });

  final FuelBoards boards;
  final AzTwoTone tone;
  final DateTime now;
  final bool expanded;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final look = SettingsLook.of(tone);
    final count = boards.stops.length;
    final scope = boards.everyStation ? 'active' : 'assigned';
    final needsCheck = boards.stops
        .where(
          (stop) =>
              stop.board.isEmpty ||
              stop.board.any(
                (line) => line.stateAt(now) == FuelState.notConfirmed,
              ),
        )
        .length;
    return SettingsCard(
      tone: tone,
      children: [
        SettingsRow(
          key: const ValueKey('fuel-station-report'),
          look: look,
          icon: HugeIconsStroke.fuelStation,
          title: expanded ? 'Hide station report' : 'Station report',
          subtitle:
              '$count $scope ${count == 1 ? 'station' : 'stations'} · '
              '${needsCheck == 0 ? 'Stock reports up to date' : '$needsCheck awaiting stock updates'}',
          onTap: onToggle,
        ),
        if (expanded) ...[
          for (final stop in boards.stops)
            SettingsRow(
              key: ValueKey('fuel-report-${stop.id}'),
              look: look,
              icon: HugeIconsStroke.location01,
              title: stop.label,
              subtitle: _details(stop),
            ),
          ..._prices(look),
        ],
      ],
    );
  }

  String _details(FuelStop stop) {
    if (stop.board.isEmpty) return 'No grades reported.';
    final states = <FuelState, List<String>>{};
    final missing = <String>[];
    for (final line in stop.board) {
      (states[line.stateAt(now)] ??= []).add(line.label);
      if (line.price == null) missing.add(line.label);
    }
    const labels = {
      FuelState.available: 'Available',
      FuelState.finished: 'Finished',
      FuelState.notConfirmed: 'Not confirmed',
    };
    return [
      if (stop.address.isNotEmpty) stop.address,
      for (final status in FuelState.values)
        if (states[status] case final names?)
          '${labels[status]} · ${names.join(', ')}',
      if (missing.isNotEmpty) 'No price · ${missing.join(', ')}',
      'Oldest stock update · ${fuelAge(stop.oldest!, now)}',
    ].join('\n');
  }

  /// Compare like grades in the same unit, including stations where stock
  /// has run out. An absent price contributes neither a zero nor a range.
  Iterable<Widget> _prices(SettingsLook look) sync* {
    final groups = <(String, String), List<(FuelStop, FuelLine)>>{};
    for (final stop in boards.stops) {
      for (final line in stop.board) {
        (groups[(line.grade, line.unit)] ??= []).add((stop, line));
      }
    }
    for (final rows in groups.values) {
      if (rows.length < 2) continue;
      final line = rows.first.$2;
      final prices = [for (final (_, item) in rows) ?pesewasOf(item.price)]
        ..sort();
      final spread = prices.length < 2
          ? null
          : fromPesewas(prices.last - prices.first);
      yield SettingsRow(
        key: ValueKey('fuel-spread-${line.grade}-${line.unit}'),
        look: look,
        icon: HugeIconsStroke.money01,
        title: '${line.label} · board prices per ${line.unit}',
        subtitle: [
          'Price difference · ${cedis(spread)}',
          for (final (stop, item) in rows)
            [
              stop.label,
              cedis(item.price),
              if (item.pricedAt != null) fuelAge(item.pricedAt!, now),
            ].join(' · '),
        ].join('\n'),
      );
    }
  }
}
