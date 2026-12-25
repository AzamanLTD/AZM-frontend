// lib/business_ride/fleet_screen.dart
// =============================================================================
// VEHICLES: every vehicle with its picture, its plate and seats, and one line
// when something needs somebody. A tap opens the vehicle.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/business_ride/vehicle_data.dart';
import 'package:azaman/business_ride/vehicle_screen.dart';
import 'package:azaman/business_ride/vehicle_steps.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/visual/az_vehicle_image.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/nav_transitions.dart';

class FleetScreen extends ConsumerWidget {
  const FleetScreen({super.key, required this.businessId});

  final String businessId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fleet = ref.watch(vehiclesProvider(businessId));
    final mayManage =
        ref
            .watch(handsProvider(businessId))
            .valueOrNull
            ?.can('transit.fleet.manage') ??
        false;
    Future<void> refresh() async {
      ref.invalidate(vehiclesProvider(businessId));
      ref.invalidate(handsProvider(businessId));
      try {
        await ref.read(vehiclesProvider(businessId).future);
      } catch (_) {
        // The page says it.
      }
    }

    return SettingsPage(
      title: 'Vehicles',
      scrollKey: const PageStorageKey('business-vehicles'),
      onRefresh: refresh,
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          ...fleet.when(
            skipLoadingOnRefresh: true,
            skipError: true,
            loading: () => const [
              Padding(
                padding: EdgeInsets.symmetric(vertical: 60),
                child: Center(child: AzTurning(size: 26)),
              ),
            ],
            error: (e, _) => [
              SettingsProblem(
                tone: tone,
                text: plainError(e),
                onRetry: refresh,
              ),
            ],
            data: (all) => [
              if (all.isEmpty)
                SettingsNote(
                  'No vehicles yet. Add the first one: its kind, its plate and '
                  'how many seats it has.',
                  look: look,
                )
              else
                SettingsCard(
                  tone: tone,
                  children: [
                    for (final v in inOrder(all))
                      _VehicleRow(
                        key: ValueKey('vehicle-${v.id}'),
                        look: look,
                        vehicle: v,
                        onTap: () => pushWithHorizontalTransition<void>(
                          context,
                          VehicleScreen(
                            businessId: businessId,
                            vehicleId: v.id,
                          ),
                        ),
                      ),
                  ],
                ),
              if (mayManage)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: SettingsButton(
                    key: const ValueKey('vehicle-add'),
                    look: look,
                    solid: true,
                    icon: HugeIconsStroke.add01,
                    label: 'Add a vehicle',
                    onTap: () => pushWithHorizontalTransition<void>(
                      context,
                      VehicleSteps.add(businessId: businessId),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  /// What needs somebody first, then by name; off the road last.
  static List<Vehicle> inOrder(List<Vehicle> all) {
    int rank(Vehicle v) => v.onRoad == false
        ? 2
        : v.attention.isEmpty
        ? 1
        : 0;
    return [...all]..sort((a, b) {
      final by = rank(a).compareTo(rank(b));
      return by != 0
          ? by
          : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  }
}

class _VehicleRow extends StatelessWidget {
  const _VehicleRow({
    super.key,
    required this.look,
    required this.vehicle,
    required this.onTap,
  });

  final SettingsLook look;
  final Vehicle vehicle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final v = vehicle;
    final off = v.onRoad == false;
    final says = v.attention.isEmpty ? null : v.attention.first.text;
    final more = v.attention.length - 1;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: () {
            AzamanHaptics.nav();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
            child: Row(
              children: [
                ExcludeSemantics(
                  child: Opacity(
                    opacity: off ? 0.5 : 1,
                    child: VehiclePicture(vehicle: v, width: 76, height: 50),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        v.name,
                        style: TextStyle(
                          color: look.ink,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        v.plateAndSeats,
                        style: TextStyle(color: look.quietInk, fontSize: 13.5),
                      ),
                      if (says != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            more > 0 ? '$says, and $more more' : says,
                            style: TextStyle(
                              color: off ? look.quietInk : look.danger,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Icon(
                  HugeIconsStroke.arrowRight01,
                  size: 16,
                  color: look.quietInk,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The owner's own picture; else the picture of that make and model; else of
/// that kind of vehicle.
class VehiclePicture extends StatelessWidget {
  const VehiclePicture({
    super.key,
    required this.vehicle,
    required this.width,
    required this.height,
  });

  final Vehicle vehicle;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final v = vehicle;
    final real = AzVehicleImage.real(
      make: v.make,
      model: v.model,
      width: width,
      height: height,
    );
    final drawn = real.vehicle != null
        ? real
        : AzVehicleImage.generic(
            type: v.type,
            make: v.make,
            model: v.model,
            width: width,
            height: height,
          );
    if (v.pictures.isEmpty) return drawn;
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(height * 0.28),
      child: Image.network(
        v.pictures.first,
        width: width,
        height: height,
        fit: BoxFit.cover,
        cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).round(),
        errorBuilder: (_, _, _) => drawn,
      ),
    );
  }
}
