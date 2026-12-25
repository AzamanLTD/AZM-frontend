// lib/business_ride/routes_screen.dart
// =============================================================================
// ROUTES: where the business goes, with the usual price, vehicle and times.
// One tap on a route opens it; what is tapped there is corrected. A route put
// away is not offered for new trips and can be brought back.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/business_api.dart' show cedis;
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_ride/route_steps.dart';
import 'package:azaman/business_ride/trip_bits.dart';
import 'package:azaman/business_ride/trip_data.dart';
import 'package:azaman/business_ride/trip_steps.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class RoutesScreen extends ConsumerStatefulWidget {
  const RoutesScreen({super.key, required this.businessId});

  final String businessId;

  @override
  ConsumerState<RoutesScreen> createState() => _RoutesScreenState();
}

class _RoutesScreenState extends ConsumerState<RoutesScreen> {
  Future<void> _again() async {
    ref.invalidate(routesProvider(widget.businessId));
    try {
      await ref.read(routesProvider(widget.businessId).future);
    } catch (_) {
      // The page says it.
    }
  }

  Future<void> _go(Widget page) async {
    await pushWithHorizontalTransition<Object?>(context, page);
    if (mounted) ref.invalidate(routesProvider(widget.businessId));
  }

  @override
  Widget build(BuildContext context) {
    final routes = ref.watch(routesProvider(widget.businessId));
    final plans = mayRide(ref, widget.businessId, planTrips);
    return SettingsPage(
      title: 'Routes',
      onRefresh: _again,
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          ...readRows(
            routes,
            tone: tone,
            again: _again,
            rows: (all) {
              final used = byName(all.where((r) => r.used));
              final away = byName(all.where((r) => !r.used));
              return [
                if (used.isEmpty)
                  SettingsNote(
                    plans
                        ? 'No routes yet. Add where you go, then a week of '
                              'trips takes a few taps.'
                        : 'No routes yet. They show here once somebody adds '
                              'them.',
                    look: look,
                  )
                else
                  _card(tone, look, used),
                if (plans) ...[
                  rideGap,
                  SettingsButton(
                    key: const ValueKey('route-add'),
                    look: look,
                    solid: true,
                    icon: HugeIconsStroke.add01,
                    label: 'Add a route',
                    onTap: () =>
                        _go(RouteSteps.add(businessId: widget.businessId)),
                  ),
                ],
                if (away.isNotEmpty) ...[
                  SettingsGroupTitle('Put away', look: look),
                  _card(tone, look, away),
                ],
              ];
            },
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget _card(AzTwoTone tone, SettingsLook look, List<RideRoute> all) =>
      SettingsCard(
        tone: tone,
        children: [
          for (final r in all)
            SettingsRow(
              key: ValueKey('route-${r.id}'),
              look: look,
              icon: HugeIconsStroke.location05,
              title: r.route,
              subtitle: r.times.isEmpty
                  ? 'No usual times yet'
                  : r.times.join(', '),
              value: cedis(r.fare),
              onTap: () => _go(
                RouteScreen(businessId: widget.businessId, routeId: r.id),
              ),
            ),
        ],
      );
}

List<RideRoute> byName(Iterable<RideRoute> routes) =>
    [...routes]..sort((a, b) => a.route.compareTo(b.route));

/// One route, with each thing about it on a row of its own.
class RouteScreen extends ConsumerStatefulWidget {
  const RouteScreen({
    super.key,
    required this.businessId,
    required this.routeId,
  });

  final String businessId;
  final String routeId;

  @override
  ConsumerState<RouteScreen> createState() => _RouteScreenState();
}

class _RouteScreenState extends ConsumerState<RouteScreen> {
  bool _busy = false;

  Future<void> _use(RideRoute route, bool used) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(tripApiProvider(widget.businessId))
          .correctRoute(route.id, {'isActive': used});
      if (!mounted) return;
      AzamanHaptics.confirm();
      say(
        context,
        used
            ? 'The route is back on your list.'
            : 'Put away. Trips already made stay.',
      );
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      say(context, plainError(e), problem: true);
    }
    setState(() => _busy = false);
    ref.invalidate(routesProvider(widget.businessId));
  }

  Future<void> _go(Widget page) async {
    await pushWithHorizontalTransition<Object?>(context, page);
    if (mounted) ref.invalidate(routesProvider(widget.businessId));
  }

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(routesProvider(widget.businessId));
    final plans = mayRide(ref, widget.businessId, planTrips);
    void again() => ref.invalidate(routesProvider(widget.businessId));
    return SettingsPage(
      title: 'Route',
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          ...readRows(
            read,
            tone: tone,
            again: again,
            rows: (all) {
              final r = all.where((r) => r.id == widget.routeId).firstOrNull;
              return r == null
                  ? [
                      SettingsProblem(
                        tone: tone,
                        text: 'This route is not here any more.',
                        onRetry: again,
                      ),
                    ]
                  : _about(tone, look, r, plans);
            },
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  List<Widget> _about(
    AzTwoTone tone,
    SettingsLook look,
    RideRoute r,
    bool plans,
  ) {
    VoidCallback? fix(RouteAsk ask) => plans
        ? () => _go(
            RouteSteps.correct(
              businessId: widget.businessId,
              route: r,
              only: ask,
            ),
          )
        : null;
    return [
      SettingsCard(
        tone: tone,
        children: [
          SettingsRow(
            key: const ValueKey('route-places'),
            look: look,
            icon: HugeIconsStroke.location05,
            title: r.route,
            onTap: fix(RouteAsk.places),
          ),
          SettingsRow(
            key: const ValueKey('route-fare'),
            look: look,
            icon: HugeIconsStroke.money01,
            title: 'Usual price',
            value: cedis(r.fare),
            onTap: fix(RouteAsk.price),
          ),
          SettingsRow(
            key: const ValueKey('route-times'),
            look: look,
            icon: HugeIconsStroke.clock01,
            title: 'Usual times',
            subtitle: r.times.isEmpty ? '—' : r.times.join(', '),
            onTap: fix(RouteAsk.times),
          ),
          SettingsRow(
            key: const ValueKey('route-length'),
            look: look,
            icon: HugeIconsStroke.hourglass,
            title: 'How long it takes',
            value: lengthWords(r.minutes),
            onTap: fix(RouteAsk.length),
          ),
          SettingsRow(
            key: const ValueKey('route-vehicle'),
            look: look,
            icon: HugeIconsStroke.bus01,
            title: 'Usual vehicle',
            subtitle: r.vehicle == null
                ? '—'
                : '${r.vehicle!.name}, ${r.vehicle!.plateAndSeats}',
            onTap: fix(RouteAsk.vehicle),
          ),
        ],
      ),
      if (plans) ...[
        if (r.used)
          SettingsNote(
            'A change counts for new trips. Trips already made stay.',
            look: look,
          ),
        rideGap,
        if (r.used) ...[
          SettingsButton(
            key: const ValueKey('route-plan'),
            look: look,
            solid: true,
            icon: HugeIconsStroke.add01,
            label: 'Make trips on it',
            onTap: _busy
                ? null
                : () => _go(
                    TripSteps(
                      businessId: widget.businessId,
                      day: dayOf(ref.read(rideNowProvider)()),
                      route: r,
                    ),
                  ),
          ),
          const SizedBox(height: 10),
        ],
        SettingsButton(
          key: const ValueKey('route-use'),
          look: look,
          label: r.used ? 'Put this route away' : 'Bring it back',
          busy: _busy,
          onTap: () => _use(r, !r.used),
        ),
      ],
    ];
  }
}
