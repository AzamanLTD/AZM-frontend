import 'package:azaman/marketplace/experiences/hotel/stay_hotel_page.dart'
    show stayAmenityIcon, stayAmenityKey;
import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/theme/az_control_motion.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

// Only exact equivalents are interchangeable. Shared or qualified facilities
// must never satisfy the corresponding private-room requirement.
String _factKey(String label) => switch (stayAmenityKey(label)) {
  'own bathroom' => 'private bathroom',
  'ac' => 'air conditioner',
  'desk' => 'work desk',
  final other => other,
};

/// A room type or a photo is never evidence of a particular facility.
/// Preserve qualifications like "in the lobby" or "at an extra charge".
List<String> stayRoomFeatures(HotelRoom room) {
  final labels = <String, String>{};
  for (final raw in [?room.bedConfig, ...room.amenities]) {
    final label = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (label.isEmpty || label == '—') continue;
    labels.putIfAbsent(_factKey(label), () => label);
  }
  return labels.values.toList(growable: false);
}

/// Never estimate a whole stay from a nightly rate or currency conversion.
int? stayTotalPesewas(RoomQuote quote, {bool includeFees = false}) {
  if (includeFees && quote.payCurrencyOrInferred != 'GHS') return null;
  final value = includeFees ? quote.payTotalGhs : quote.totalGhs;
  if (value == null || AzMoney.ghsExact(value) == null) return null;
  final total = int.tryParse(value.trim().replaceFirst('.', ''));
  return total != null && total > 0 && total <= 9007199254740991 ? total : null;
}

String stayBudgetLabel(int pesewas) => pesewas <= 0
    ? '—'
    : AzMoney.ghsExact(
            '${pesewas ~/ 100}.${(pesewas % 100).toString().padLeft(2, '0')}',
          ) ??
          '—';

@immutable
class StayNeeds {
  const StayNeeds({this.essentials = const {}, this.budgetPesewas});
  final Set<String> essentials;
  final int? budgetPesewas;

  bool includes(String label) {
    final key = _factKey(label);
    return essentials.any((item) => _factKey(item) == key);
  }

  StayNeeds toggled(String label) {
    final next = {...essentials};
    if (includes(label)) {
      next.removeWhere((item) => _factKey(item) == _factKey(label));
    } else {
      next.add(label);
    }
    return StayNeeds(
      essentials: Set.unmodifiable(next),
      budgetPesewas: budgetPesewas,
    );
  }

  StayNeeds withBudget(int? amount) =>
      StayNeeds(essentials: essentials, budgetPesewas: amount);

  bool fitsFeatures(HotelRoom room) {
    if (essentials.isEmpty) return true;
    final keys = stayRoomFeatures(room).map(_factKey).toSet();
    return essentials.every((label) => keys.contains(_factKey(label)));
  }

  List<HotelRoom> matching(
    List<HotelRoom> rooms,
    StayQuote quote,
    int guests, {
    bool includeFees = false,
    bool ignoreBudget = false,
  }) {
    if (guests <= 0 || guests != quote.guests || quote.nights < 0) {
      return const [];
    }
    return rooms
        .where((room) {
          final row = quote.rooms[room.id];
          if (room.id.isEmpty ||
              !room.isBookable ||
              room.capacity < guests ||
              room.byDay != (quote.nights == 0) ||
              (quote.roomType != null && quote.roomType != room.roomType) ||
              row == null ||
              !row.bookable ||
              row.roomId != room.id ||
              row.capacity < guests ||
              (row.roomType != null && row.roomType != room.roomType)) {
            return false;
          }
          final total = stayTotalPesewas(row, includeFees: includeFees);
          if (total == null ||
              (!ignoreBudget &&
                  budgetPesewas != null &&
                  total > budgetPesewas!)) {
            return false;
          }
          return fitsFeatures(room);
        })
        .toList(growable: false);
  }
}

const _ink = Color(0xff103f39);
const _gold = Color(0xfff3c883);
const _muted = Color(0xff546461);

IconData stayFeatureIcon(String label) {
  final key = _factKey(label);
  if (key.contains('bed')) return HugeIconsStroke.bedDouble;
  if (key.contains('kitchen')) return HugeIconsStroke.kitchenUtensils;
  if (key.contains('fridge')) return HugeIconsStroke.fridge;
  if (key.contains('desk') || key.contains('workspace')) {
    return HugeIconsStroke.desk;
  }
  if (key.contains('balcony') || key.contains('terrace')) {
    return HugeIconsStroke.terrace;
  }
  if (key.contains('wheelchair') || key.contains('step-free')) {
    return HugeIconsStroke.wheelchair;
  }
  if (key.contains('air conditioning')) return HugeIconsStroke.fan01;
  return stayAmenityIcon(label);
}

/// The parent retains preferences when returning from room comparison.
class StayNeedsPanel extends ConsumerWidget {
  const StayNeedsPanel({
    super.key,
    required this.rooms,
    required this.quote,
    required this.guests,
    required this.needs,
    required this.onChanged,
    this.includeFees = false,
  });
  final List<HotelRoom> rooms;
  final StayQuote quote;
  final int guests;
  final StayNeeds needs;
  final ValueChanged<StayNeeds> onChanged;
  final bool includeFees;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final motion = AzControlMotion.of(context, ref);
    final eligible = const StayNeeds().matching(
      rooms,
      quote,
      guests,
      includeFees: includeFees,
    );
    final labels = <String, String>{};
    final counts = <String, int>{};
    final amounts = <int>{};
    for (final room in eligible) {
      final total = stayTotalPesewas(
        quote.rooms[room.id]!,
        includeFees: includeFees,
      );
      if (total != null) amounts.add(total);
      for (final label in stayRoomFeatures(room)) {
        final key = _factKey(label);
        labels.putIfAbsent(key, () => label);
        counts[key] = (counts[key] ?? 0) + 1;
      }
    }
    // Leave a previously selected feature removable if inventory changes.
    for (final label in needs.essentials) {
      labels.putIfAbsent(_factKey(label), () => label);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          labels.isEmpty
              ? 'No room features listed for this stay.'
              : 'Choose your must-haves. Leave any open to compare more rooms.',
          style: const TextStyle(color: _muted, fontSize: 14, height: 1.4),
        ),
        const SizedBox(height: 12),
        for (final entry in labels.entries)
          _feature(entry.value, counts[entry.key] ?? 0, motion),
        const SizedBox(height: 12),
        _budget(amounts),
      ],
    );
  }

  Widget _feature(String label, int count, AzControlMotion motion) {
    final chosen = needs.includes(label);
    final evidence = count == 0
        ? 'Unavailable for this stay'
        : count == 1
        ? 'Listed for one room'
        : 'Listed for $count rooms';
    void toggle() => onChanged(needs.toggled(label));
    return Semantics(
      button: true,
      selected: chosen,
      label: '$label. $evidence',
      onTap: toggle,
      excludeSemantics: true,
      child: ScaleTap(
        onTap: toggle,
        scaleDown: motion.pressedScale,
        duration: motion.press,
        key: ValueKey((label, motion.tier)),
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: const BoxDecoration(
            color: Colors.transparent,
            border: Border(bottom: BorderSide(color: Color(0x12172523))),
          ),
          child: Row(
            children: [
              AnimatedContainer(
                width: 46,
                height: 46,
                duration: motion.selection,
                curve: motion.curve,
                decoration: BoxDecoration(
                  color: chosen ? _ink : const Color(0xffeeeae1),
                  borderRadius: BorderRadius.circular(17),
                ),
                child: Icon(
                  stayFeatureIcon(label),
                  size: 25,
                  color: chosen ? _gold : _ink,
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: _ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      evidence,
                      style: const TextStyle(fontSize: 13, color: _muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                chosen ? HugeIconsStroke.tick02 : HugeIconsStroke.add01,
                color: _ink,
                size: 21,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _budget(Set<int> amounts) {
    // Stops represent real prices. Keep the previous cap when a new quote
    // changes the available amounts. The final stop removes the limit.
    final cap = needs.budgetPesewas;
    final stops = {...amounts, ?cap}.toList()..sort();
    int? at(double index) =>
        index.round() == stops.length ? null : stops[index.round()];
    String label(int? amount) =>
        amount == null ? 'No limit' : stayBudgetLabel(amount);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xfff2eee4),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            children: [
              const Text(
                'Whole stay budget',
                style: TextStyle(color: _ink, fontWeight: FontWeight.w600),
              ),
              Text(
                stops.isEmpty ? '—' : label(cap),
                style: const TextStyle(
                  color: _ink,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          if (stops.isNotEmpty)
            Semantics(
              label: 'Maximum total',
              child: Slider(
                value: (cap == null ? stops.length : stops.indexOf(cap))
                    .toDouble(),
                activeColor: _ink,
                inactiveColor: const Color(0xffd3d3c7),
                max: stops.length.toDouble(),
                divisions: stops.length,
                semanticFormatterCallback: (value) => label(at(value)),
                onChanged: (value) => onChanged(needs.withBudget(at(value))),
              ),
            ),
        ],
      ),
    );
  }
}
