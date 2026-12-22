import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/work/fuel/fuel_station_data.dart';
import '../models/store_presentation.dart';

/// A branch directory. Only a product explicitly attached to a branch can
/// appear under its services. No pump stock or live price is inferred.
class FuelPresentation extends StatefulWidget {
  const FuelPresentation({
    super.key,
    required this.presentation,
    required this.brand,
    required this.stations,
    required this.products,
    required this.launch,
  });
  final StorePresentation presentation;
  final Color brand;
  final List<StationDetails> stations;
  final List<BusinessProduct> products;
  final ValueChanged<String> launch;
  @override
  State<FuelPresentation> createState() => _FuelPresentationState();
}

class _FuelPresentationState extends State<FuelPresentation> {
  String? selected, area;
  @override
  Widget build(BuildContext context) {
    final p = widget.presentation;
    final gap = p.density == 'compact' ? 10.0 : 18.0;
    final stations = widget.stations.where((s) => s.place.isActive).toList();
    final tone = switch (p.palette) {
      'ink' => const Color(0xff232633),
      'clay' => const Color(0xff883619),
      'forest' => const Color(0xff12483c),
      'plum' => const Color(0xff64234d),
      'ocean' => const Color(0xff174c72),
      _ => widget.brand.withAlpha(255),
    };
    final ink = tone.computeLuminance() > .179 ? Colors.black : Colors.white;
    final heading = p.heading.trim().isNotEmpty
        ? p.heading
        : switch (p.template) {
            'services' => 'What do you need?',
            'finder' => 'Choose your area',
            _ => 'Service stations',
          };
    final text = Theme.of(context).textTheme;
    String areaOf(StationDetails s) =>
        [s.place.city, s.place.region]
            .whereType<String>()
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .firstOrNull ??
        'Other locations';
    String name(StationDetails s) =>
        s.place.label.trim().isEmpty ? 'Station' : s.place.label;
    final areas = stations.map(areaOf).toSet();
    final active =
        stations.where((s) => s.place.id == selected).firstOrNull ??
        stations.firstOrNull;
    final filter = areas.contains(area) ? area : areas.firstOrNull;
    Widget action(String label, VoidCallback press, {bool inverted = false}) =>
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            foregroundColor: inverted ? ink : null,
          ),
          onPressed: press,
          child: Text(label),
        );
    Widget panel(StationDetails s, {bool feature = false}) {
      final foreground = feature
          ? ink
          : Theme.of(context).colorScheme.onSurface;
      final phone = s.dial, url = s.place.directionsUrl;
      return Container(
        key: ValueKey('station-${s.place.id}'),
        padding: EdgeInsets.all(gap),
        margin: EdgeInsets.only(bottom: gap),
        decoration: BoxDecoration(
          color: feature
              ? tone
              : Color.alphaBlend(
                  tone.withAlpha(18),
                  Theme.of(context).colorScheme.surface,
                ),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              name(s),
              style: (feature ? text.headlineLarge : text.titleLarge)?.copyWith(
                fontWeight: FontWeight.w900,
                color: foreground,
              ),
            ),
            SizedBox(height: gap / 2),
            Text(
              s.statusAt(DateTime.now(), current: false).text,
              style: text.titleMedium?.copyWith(color: foreground),
            ),
            if (p.showDescription && s.address.isNotEmpty)
              Text(s.address, style: TextStyle(color: foreground)),
            Wrap(
              children: [
                if (url != null)
                  action(
                    'Get directions',
                    () => widget.launch(url),
                    inverted: feature,
                  ),
                if (phone != null)
                  action(
                    'Call station',
                    () => widget.launch(phone.toString()),
                    inverted: feature,
                  ),
                if (feature && stations.length > 1)
                  action(
                    'Next station',
                    () => setState(
                      () => selected =
                          stations[(stations.indexOf(s) + 1) % stations.length]
                              .place
                              .id,
                    ),
                    inverted: true,
                  ),
              ],
            ),
          ],
        ),
      );
    }

    final groups = <String, Set<StationDetails>>{};
    if (p.template == 'services') {
      for (final s in stations) {
        void offer(String label) => groups.putIfAbsent(label, () => {}).add(s);
        if (s.place.directionsUrl != null) offer('Get directions');
        if (s.dial != null) offer('Call a station');
        if (s.hasWeek) offer('Check opening hours');
        for (final product in widget.products) {
          if (product.locationId == s.place.id &&
              product.isActive &&
              !product.stock.soldOut &&
              product.name.trim().isNotEmpty) {
            offer(product.name);
          }
        }
      }
    }
    return Padding(
      padding: EdgeInsets.all(gap),
      child: Column(
        key: ValueKey('fuel-${p.template}'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              heading,
              style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
          SizedBox(height: gap),
          if (active == null)
            const Text('No station details available.')
          else if (p.template == 'station') ...[
            panel(active, feature: true),
            if (stations.length > 1)
              Text('Other locations', style: text.titleMedium),
            for (final s in stations)
              if (s != active)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(name(s)),
                  subtitle: Text(areaOf(s)),
                  onTap: () => setState(() => selected = s.place.id),
                ),
          ] else if (p.template == 'finder') ...[
            Wrap(
              spacing: 8,
              children: [
                for (final city in areas)
                  ChoiceChip(
                    label: Text(city),
                    selected: city == filter,
                    onSelected: (_) => setState(() => area = city),
                  ),
              ],
            ),
            SizedBox(height: gap),
            for (final s in stations)
              if (areaOf(s) == filter) panel(s),
          ] else ...[
            for (final g in groups.entries)
              ExpansionTile(
                title: Text(g.key),
                trailing: const Icon(HugeIconsStroke.arrowDown01),
                children: [for (final s in g.value) panel(s)],
              ),
            ExpansionTile(
              title: const Text('All stations'),
              trailing: const Icon(HugeIconsStroke.arrowDown01),
              initiallyExpanded: groups.isEmpty,
              children: stations.map((s) => panel(s)).toList(),
            ),
          ],
        ],
      ),
    );
  }
}
