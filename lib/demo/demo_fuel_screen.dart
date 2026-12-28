// =============================================================================
// AZAMAN — DEMO FUEL: the stations, then the full station flow.
//
// Shown only in demo mode, in place of the honest "not open yet" Fuel page
// (which the real app keeps). A note says the stations are demo ones. Every
// number comes from the demo server; unknown shows "—". Choosing a station
// opens the full-screen flow (pump, fuel and amount, pay, receipt) in
// lib/marketplace/experiences/fuel/.
// =============================================================================

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/experiences/fuel/fuel_art.dart';
import 'package:azaman/marketplace/experiences/fuel/fuel_clock.dart';
import 'package:azaman/marketplace/experiences/fuel/fuel_models.dart';
import 'package:azaman/marketplace/experiences/fuel/fuel_station_screen.dart';
import 'package:azaman/marketplace/portholes/vertical_entrance_hero.dart';
import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/az_loading.dart';

class DemoFuelScreen extends ConsumerStatefulWidget {
  const DemoFuelScreen({super.key, required this.isDark, required this.tier});
  final bool isDark;
  final AzTier tier;

  @override
  ConsumerState<DemoFuelScreen> createState() => _DemoFuelScreenState();
}

class _DemoFuelScreenState extends ConsumerState<DemoFuelScreen> {
  List<FuelStation>? _stations;
  double? _wallet;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final res = await ref.read(apiClientProvider).get('/demo/fuel/stations');
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final list = [
        for (final s in (body['stations'] as List).cast<Map<String, dynamic>>())
          FuelStation.fromJson(s),
      ];
      if (mounted) {
        setState(() {
          _stations = list;
          _wallet = double.tryParse('${body['walletGhs']}');
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Stations could not be loaded.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final upper = widget.isDark ? const Color(0xFF0B0D12) : Colors.white;
    final ink = widget.isDark ? Colors.white : const Color(0xFF14171F);
    return Scaffold(
      key: const ValueKey('fuel-demo'),
      backgroundColor: kFuelLower,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [kFuelLowerTop, kFuelLowerBottom],
          ),
        ),
        child: FuelClockHost(
          tier: widget.tier,
          builder: (context, clock) => Column(
            children: [
              ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(28),
                ),
                child: ColoredBox(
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
                              icon: Icon(
                                HugeIconsStroke.arrowLeft01,
                                color: ink,
                              ),
                            ),
                          ),
                        ),
                        // The decorative header has a fixed height. Station
                        // details below keep the full system text scale.
                        MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 1.2,
                          child: VerticalEntranceHero(
                            vertical: PortholeVertical.fuel,
                            isDark: widget.isDark,
                            tier: widget.tier,
                            ink: ink,
                            mutedInk: ink.withValues(alpha: .7),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                  children: [
                    Text(
                      'Demo stations. Fuel is not open on the real server yet.',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: .78),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_error != null)
                      Text(_error!, style: const TextStyle(color: Colors.white))
                    else if (_stations == null)
                      const Padding(
                        padding: EdgeInsets.only(top: 40),
                        child: AzLoadingRows(rows: 3),
                      )
                    else
                      for (final s in _stations!)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: _StationCard(
                            station: s,
                            clock: clock,
                            onTap: () => openFuelStation(
                              context,
                              station: s,
                              walletGhs: _wallet,
                              isDark: widget.isDark,
                              tier: widget.tier,
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StationCard extends StatelessWidget {
  const _StationCard({
    required this.station,
    required this.clock,
    required this.onTap,
  });
  final FuelStation station;
  final ValueListenable<double>? clock;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = station;
    return Semantics(
      button: true,
      label: '${s.name}, ${s.area}, ${s.hours}, ${s.pumpsText}',
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        key: ValueKey('fuel-station-${s.id}'),
        onTap: onTap,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: ShapeDecoration(
            color: Colors.black.withValues(alpha: .24),
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(28),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 150,
                child: FuelDuskScene(
                  accent: s.accent,
                  clock: clock,
                  pylon: fuelPylon(s),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 14, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -.3,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${s.area} · ${s.hours}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: .72),
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final g in s.grades) _PriceChip(grade: g),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: s.freePumps > 0
                                      ? const Color(0xFF4ADE80)
                                      : const Color(0xFFFFB020),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  s.pumpsText,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: .85),
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      width: 48,
                      height: 48,
                      decoration: const ShapeDecoration(
                        color: Colors.white,
                        shape: CircleBorder(),
                      ),
                      child: const Icon(
                        HugeIconsStroke.arrowRight01,
                        color: Color(0xFF14171F),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PriceChip extends StatelessWidget {
  const _PriceChip({required this.grade});
  final FuelGrade grade;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: ShapeDecoration(
      color: Colors.white.withValues(alpha: .12),
      shape: const StadiumBorder(),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: grade.color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            '${grade.label} ${grade.priceText}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    ),
  );
}
