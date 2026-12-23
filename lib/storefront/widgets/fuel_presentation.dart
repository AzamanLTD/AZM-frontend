import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/storefront/widgets/store_detail_style.dart';
import 'package:azaman/work/fuel/fuel_station_data.dart';
import '../models/store_presentation.dart';

/// A branch directory. Only a product explicitly attached to a branch can
/// appear under its services. No pump stock or live price is inferred: where
/// other shops style a price, a station styles its opening hours.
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
    String? recordedArea(StationDetails s) => [s.place.city, s.place.region]
        .whereType<String>()
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .firstOrNull;
    String areaOf(StationDetails s) => recordedArea(s) ?? 'Other locations';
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
    Widget label(StationDetails station, int index, Color ink) => Align(
      alignment: AlignmentDirectional.centerStart,
      child: storeLabel(
        styling: p.styling,
        category: recordedArea(station) ?? '',
        index: index,
        ink: ink,
      ),
    );
    Widget panel(StationDetails s, int index, {bool feature = false}) {
      final foreground = feature
          ? ink
          : Theme.of(context).colorScheme.onSurface;
      final phone = s.dial, url = s.place.directionsUrl;
      final title = Text(
        name(s),
        style: (feature ? text.headlineLarge : text.titleLarge)?.copyWith(
          fontWeight: FontWeight.w900,
          color: foreground,
        ),
      );
      final hours = s.statusAt(DateTime.now(), current: false).text;
      final hoursLine = Text(
        hours,
        style: text.titleMedium?.copyWith(color: foreground),
      );
      final address = p.showDescription && s.address.isNotEmpty
          ? Text(s.address, style: TextStyle(color: foreground))
          : null;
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
            label(s, index, foreground),
            ...switch (p.styling?.price) {
              'aligned' => [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  runSpacing: 4,
                  children: [title, _Hours(hours, foreground)],
                ),
                ?address,
              ],
              'below' => [
                title,
                ?address,
                SizedBox(height: gap / 2),
                hoursLine,
              ],
              _ => [title, SizedBox(height: gap / 2), hoursLine, ?address],
            },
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
              style: storeHeading(
                (text.headlineSmall ?? const TextStyle()).copyWith(
                  fontWeight: FontWeight.w800,
                ),
                p.styling,
              ),
            ),
          ),
          SizedBox(height: gap),
          if (active == null)
            const Text('No station details available.')
          else if (p.template == 'station') ...[
            panel(active, stations.indexOf(active), feature: true),
            if (stations.length > 1)
              Text('Other locations', style: text.titleMedium),
            for (final (i, s) in stations.indexed)
              if (s != active)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      label(s, i, Theme.of(context).colorScheme.onSurface),
                      Text(name(s)),
                    ],
                  ),
                  subtitle:
                      p.styling?.label == 'category' && recordedArea(s) != null
                      ? null
                      : Text(areaOf(s)),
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
            for (final (i, s)
                in stations.where((s) => areaOf(s) == filter).indexed)
              panel(s, i),
          ] else ...[
            for (final g in groups.entries)
              ExpansionTile(
                title: Text(g.key),
                trailing: const Icon(HugeIconsStroke.arrowDown01),
                children: [for (final (i, s) in g.value.indexed) panel(s, i)],
              ),
            ExpansionTile(
              title: const Text('All stations'),
              trailing: const Icon(HugeIconsStroke.arrowDown01),
              initiallyExpanded: groups.isEmpty,
              children: [for (final (i, s) in stations.indexed) panel(s, i)],
            ),
          ],
        ],
      ),
    );
  }
}

/// The hours as a figure under what they are: "Usual hours today", then
/// "06:00 to 22:00". A sentence that is not in two parts stays whole.
class _Hours extends StatelessWidget {
  const _Hours(this.words, this.ink);
  final String words;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final at = words.indexOf(': ');
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (at > 0)
            Text(
              words.substring(0, at),
              style: text.bodySmall?.copyWith(color: ink),
            ),
          Text(
            at > 0 ? words.substring(at + 2) : words,
            style: text.titleMedium?.copyWith(
              color: ink,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
