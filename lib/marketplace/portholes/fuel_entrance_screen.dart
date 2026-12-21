// =============================================================================
// FUEL: the entrance while the vertical is not open
//
// The public directory only reads verified listings and active outlets.
// It has no wallet, order or pump controls.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/models/business_models.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/marketplace/portholes/vertical_entrance_hero.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/visual/az_vertical_art.dart';

class FuelEntranceScreen extends StatelessWidget {
  const FuelEntranceScreen({
    super.key,
    required this.isDark,
    this.tier = AzTier.lite,
  });

  final bool isDark;

  /// The effect tier the dive already resolved (reduced motion gives Still).
  final AzTier tier;

  @override
  Widget build(BuildContext context) {
    final upper = isDark ? const Color(0xFF0B0D12) : Colors.white;
    final ink = isDark ? Colors.white : const Color(0xFF14171F);
    final lower = isDark ? const Color(0xFF17181A) : const Color(0xFFF9F7F2);
    return Scaffold(
      key: const ValueKey('fuel-entrance'),
      backgroundColor: lower,
      body: Column(
        children: [
          ColoredBox(
            color: upper,
            child: SafeArea(
              bottom: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                    child: Semantics(
                      button: true,
                      label: 'Back to the marketplace',
                      child: IconButton(
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: Icon(HugeIconsStroke.arrowLeft01, color: ink),
                      ),
                    ),
                  ),
                  VerticalEntranceHero(
                    vertical: PortholeVertical.fuel,
                    isDark: isDark,
                    tier: tier,
                    ink: ink,
                    mutedInk: ink.withValues(alpha: .7),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
          Expanded(
            child: SafeArea(
              top: false,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(26),
                    child: SizedBox(
                      height: (MediaQuery.sizeOf(context).height * .40 - 140)
                          .clamp(90.0, 210.0),
                      child: const AzVerticalArt(
                        vertical: PortholeVertical.fuel,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Plan a fuel stop',
                    style: TextStyle(
                      color: ink,
                      fontSize: 25,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Search verified stations by name. Choose a branch to see directions when a map location is available.',
                    style: TextStyle(
                      color: ink.withValues(alpha: .78),
                      height: 1.42,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    icon: const Icon(HugeIconsStroke.search01),
                    label: const Text('Find a station'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 54),
                      backgroundColor: const Color(0xffFFCB53),
                      foregroundColor: const Color(0xff251A09),
                    ),
                    onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      useSafeArea: true,
                      isScrollControlled: true,
                      builder: (sheet) => Padding(
                        padding: EdgeInsets.only(
                          bottom: MediaQuery.viewInsetsOf(sheet).bottom,
                        ),
                        child: const FractionallySizedBox(
                          heightFactor: .88,
                          child: _StationGuide(),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: ink.withValues(alpha: .055),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Icon(HugeIconsStroke.fuelStation, color: ink),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Price per litre: \u2014',
                                  style: TextStyle(
                                    color: ink,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Fuel purchases are not open yet.',
                                  style: TextStyle(
                                    color: ink.withValues(alpha: .75),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StationGuide extends ConsumerStatefulWidget {
  const _StationGuide();
  @override
  ConsumerState<_StationGuide> createState() => _StationGuideState();
}

class _StationGuideState extends ConsumerState<_StationGuide> {
  final stations = <BusinessProfile>[];
  String? cursor;
  String query = '';
  bool loading = false;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    _load('');
  }

  Future<void> _load(String term, {bool more = false}) async {
    if (loading) return;
    setState(() {
      if (!more) {
        stations.clear();
        cursor = null;
      }
      query = term.trim();
      loading = true;
      failed = false;
    });
    try {
      final page = await ref
          .read(businessServiceProvider)
          .searchBusinesses(
            q: query,
            category: 'FUEL',
            verified: true,
            cursor: cursor,
          );
      if (!mounted) return;
      stations.addAll(
        page.businesses.where(
          (s) =>
              s.category == 'FUEL' &&
              s.isVerified &&
              !s.isSuspended &&
              s.bizId.isNotEmpty,
        ),
      );
      cursor = page.hasMore && page.nextCursor != cursor
          ? page.nextCursor
          : null;
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Column(
      children: [
        ListTile(
          title: const Text('Station directory'),
          trailing: CloseButton(onPressed: () => Navigator.pop(context)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            enabled: !loading,
            textInputAction: TextInputAction.search,
            onSubmitted: _load,
            decoration: const InputDecoration(
              labelText: 'Station name',
              prefixIcon: Icon(HugeIconsStroke.search01),
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final station in stations)
                _Stop(key: ValueKey(station.bizId), station: station),
              if (loading)
                const LinearProgressIndicator()
              else if (failed)
                TextButton(
                  onPressed: () => _load(query, more: stations.isNotEmpty),
                  child: const Text('Could not load stations. Retry'),
                )
              else if (cursor != null)
                TextButton(
                  onPressed: () => _load(query, more: true),
                  child: const Text('More stations'),
                )
              else if (stations.isEmpty)
                Text(
                  query.isEmpty
                      ? 'No verified stations listed yet.'
                      : 'No verified station matched that name.',
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Stop extends ConsumerStatefulWidget {
  const _Stop({super.key, required this.station});
  final BusinessProfile station;
  @override
  ConsumerState<_Stop> createState() => _StopState();
}

class _StopState extends ConsumerState<_Stop> {
  Future<List<BusinessLocation>>? locations;
  void load() {
    final request = ref
        .read(businessServiceProvider)
        .getPublicLocations(widget.station.bizId);
    setState(() {
      locations = request;
    });
  }

  Future<void> directions(String url) async {
    try {
      if (await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {
      /* The platform may not have a maps handler. */
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open directions.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    leading: const Icon(HugeIconsStroke.location01),
    title: Text(widget.station.businessName),
    onExpansionChanged: (open) {
      if (open && locations == null) load();
    },
    children: [
      FutureBuilder<List<BusinessLocation>>(
        future: locations,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return TextButton(
              onPressed: load,
              child: const Text('Retry locations'),
            );
          }
          if (!snapshot.hasData) return const LinearProgressIndicator();
          final stops = snapshot.requireData.where(
            (s) => s.isActive && s.businessProfileId == widget.station.id,
          );
          if (stops.isEmpty) {
            return const ListTile(title: Text('No public outlets listed.'));
          }
          return Column(
            children: [
              for (final stop in stops)
                ListTile(
                  title: Text(stop.label),
                  subtitle: Text(
                    stop.address.trim().isEmpty ? '\u2014' : stop.address,
                  ),
                  trailing: stop.directionsUrl == null
                      ? null
                      : IconButton(
                          tooltip: 'Directions to ${stop.label}',
                          icon: const Icon(HugeIconsStroke.arrowRight01),
                          onPressed: () => directions(stop.directionsUrl!),
                        ),
                ),
            ],
          );
        },
      ),
    ],
  );
}
