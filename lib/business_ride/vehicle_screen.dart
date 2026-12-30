// lib/business_ride/vehicle_screen.dart
// =============================================================================
// ONE VEHICLE: its picture, what needs somebody, then the daily acts first
// (its next trips, its driver, repairs, on or off the road) and the details
// that rarely change behind one more row each.
// =============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:azaman/widgets/photo_frame.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/business_ride/fleet_screen.dart' show VehiclePicture;
import 'package:azaman/business_ride/off_road_steps.dart';
import 'package:azaman/business_ride/paper_steps.dart';
import 'package:azaman/business_ride/vehicle_data.dart';
import 'package:azaman/business_ride/vehicle_steps.dart';
import 'package:azaman/business_ride/seat_plan_screen.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/work/ride/repair_journal.dart';
import 'package:azaman/work/ride/ride_live_data.dart'
    show FleetVehicle, RideLiveService;

final paperDay = DateFormat('d MMM yyyy');

class VehicleScreen extends ConsumerStatefulWidget {
  const VehicleScreen({
    super.key,
    required this.businessId,
    required this.vehicleId,
    this.picker,
  });

  final String businessId;
  final String vehicleId;
  final ImagePicker? picker;

  @override
  ConsumerState<VehicleScreen> createState() => _VehicleScreenState();
}

class _VehicleScreenState extends ConsumerState<VehicleScreen> {
  bool _trips = false;
  bool _details = false;
  bool _sending = false;

  (String, String) get _key => (widget.businessId, widget.vehicleId);

  void _readAgain() {
    ref.invalidate(vehiclePageProvider(_key));
    ref.invalidate(vehiclesProvider(widget.businessId));
  }

  Future<void> _go(Widget page) async {
    await pushWithHorizontalTransition<void>(context, page);
    if (mounted) _readAgain();
  }

  void _layout(VehiclePage page) => _go(
    SeatPlanScreen(
      businessId: widget.businessId,
      vehicle: page.vehicle,
      initial: page.plan!,
    ),
  );

  void _correct(Vehicle v, VehicleQuestion q) => _go(
    VehicleSteps.correct(businessId: widget.businessId, vehicle: v, only: q),
  );

  Future<void> _repairs(Vehicle v) async {
    await showRepairJournal(
      context,
      RideLiveService(
        ref.read(apiClientProvider),
        workplaceId: widget.businessId,
      ),
      FleetVehicle(
        id: v.id,
        name: v.name,
        active: v.onRoad,
        needsMaintenance: null,
        plate: v.plate,
        capacity: v.seats,
        driver: v.driverName,
      ),
    );
    if (mounted) _readAgain();
  }

  /// One act at a time that saves from this page. The page is read again after
  /// every one, whatever became of it: only the server knows.
  Future<void> _act(
    Future<void> Function(VehicleApi api) act,
    String done,
  ) async {
    if (_sending) return;
    setState(() => _sending = true);
    try {
      await act(ref.read(vehicleApiProvider(widget.businessId)));
      if (mounted) {
        AzamanHaptics.confirm();
        say(context, done);
      }
    } catch (e) {
      if (mounted) {
        AzamanHaptics.warn();
        say(context, plainError(e), problem: true);
      }
    }
    if (!mounted) return;
    setState(() => _sending = false);
    _readAgain();
  }

  Future<void> _addPicture(Vehicle v) async {
    final workplace = widget.businessId;
    bool allowed() =>
        mounted &&
        widget.businessId == workplace &&
        ref
                .read(handsProvider(workplace))
                .valueOrNull
                ?.can('transit.fleet.manage') ==
            true;
    if (_sending) return;
    final XFile? picked;
    try {
      picked = await (widget.picker ?? ImagePicker()).pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        imageQuality: 85,
      );
    } catch (e) {
      if (mounted) say(context, plainError(e), problem: true);
      return;
    }
    if (picked == null || !mounted) return;
    final file = await frameFile(
      context,
      File(picked.path),
      PhotoShape.gallery,
    );
    if (file == null) return;
    try {
      if (!allowed()) return;
      await _act((api) async {
        final url = await api.upload(file);
        if (!allowed()) throw StateError('Workplace access changed.');
        await api.correct(v, {
          'imageUrls': [url, ...v.pictures.skip(1)],
        });
      }, 'The picture is on. Passengers see it when they book.');
    } finally {
      await discardFrame(file);
    }
  }

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(vehiclePageProvider(_key));
    final hands = ref.watch(handsProvider(widget.businessId)).valueOrNull;
    final page = read.valueOrNull;
    if (page == null) {
      return SettingsPage(
        title: 'Vehicles',
        lower: (context, tone, look) => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: read.hasError
              ? SettingsProblem(
                  tone: tone,
                  text: plainError(read.error),
                  onRetry: _readAgain,
                )
              : const Center(child: AzTurning(size: 26)),
        ),
      );
    }
    final v = page.vehicle;
    final may = hands?.can('transit.fleet.manage') ?? false;
    final mayRepair = hands?.can('transit.maintenance.manage') ?? false;
    final off = v.onRoad == false;
    return SettingsPage(
      title: v.name,
      onRefresh: () async {
        _readAgain();
        try {
          await ref.read(vehiclePageProvider(_key).future);
        } catch (_) {
          // What was read before stays on the page.
        }
      },
      upper: (context, tone, look) => Column(
        children: [
          ExcludeSemantics(
            child: Opacity(
              opacity: off ? 0.55 : 1,
              child: VehiclePicture(vehicle: v, width: 210, height: 124),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            [v.plateAndSeats, if (off) 'Off the road'].join(' · '),
            textAlign: TextAlign.center,
            style: TextStyle(color: tone.upper.textPrimary, fontSize: 14.5),
          ),
        ],
      ),
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          ..._attention(tone, look, page, may),
          if (off && may) ...[
            SettingsButton(
              key: const ValueKey('vehicle-back'),
              look: look,
              solid: true,
              label: 'Back on the road',
              busy: _sending,
              onTap: () => _act(
                (api) => api.setOnRoad(v.id, onRoad: true),
                'Back on the road.',
              ),
            ),
            const SizedBox(height: 14),
          ],
          SettingsCard(
            tone: tone,
            children: [
              SettingsRow(
                key: const ValueKey('vehicle-trips'),
                look: look,
                icon: HugeIconsStroke.calendar03,
                title: 'Next trips',
                value: page.trips.isEmpty ? 'None' : '${page.trips.length}',
                trailing: page.trips.isEmpty ? null : _arrow(look, _trips),
                onTap: page.trips.isEmpty
                    ? null
                    : () => setState(() => _trips = !_trips),
              ),
              if (_trips)
                for (final t in page.trips) TripLine(look: look, trip: t),
              SettingsRow(
                key: const ValueKey('vehicle-driver-row'),
                look: look,
                icon: HugeIconsStroke.user,
                title: 'Usual driver',
                value: v.driverName ?? 'Not set',
                onTap: may ? () => _correct(v, VehicleQuestion.driver) : null,
              ),
              if (may)
                SettingsRow(
                  key: const ValueKey('vehicle-seat-layout'),
                  look: look,
                  icon: HugeIconsStroke.bus01,
                  title: 'Seat layout',
                  subtitle: page.plan == null
                      ? 'Reload to check the saved layout'
                      : page.seatMapDecides
                      ? 'Review the seats on every departure'
                      : 'Draw seats for counter and app bookings',
                  onTap: page.plan == null ? null : () => _layout(page),
                ),
              if (mayRepair)
                SettingsRow(
                  key: const ValueKey('vehicle-repair'),
                  look: look,
                  icon: HugeIconsStroke.wrench01,
                  title: page.openRepairs == 0 ? 'Log a repair' : 'Repairs',
                  value: page.openRepairs == 0
                      ? null
                      : '${page.openRepairs} open',
                  onTap: () => page.openRepairs == 0
                      ? _go(
                          RepairStep(businessId: widget.businessId, vehicle: v),
                        )
                      : _repairs(v),
                ),
              if (may && !off)
                SettingsRow(
                  key: const ValueKey('vehicle-off'),
                  look: look,
                  icon: HugeIconsStroke.pause,
                  title: 'Take off the road',
                  onTap: () => _go(
                    OffRoadSteps(businessId: widget.businessId, vehicle: v),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          SettingsCard(
            tone: tone,
            children: [
              SettingsRow(
                key: const ValueKey('vehicle-details'),
                look: look,
                icon: HugeIconsStroke.settings02,
                title: 'Details, picture and papers',
                trailing: _arrow(look, _details),
                onTap: () => setState(() => _details = !_details),
              ),
              if (_details) ..._detailRows(look, page, may),
            ],
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget _arrow(SettingsLook look, bool open) => Icon(
    open ? HugeIconsStroke.arrowUp01 : HugeIconsStroke.arrowDown01,
    size: 16,
    color: look.quietInk,
  );

  /// At most two lines; "off the road" is said by the page itself.
  List<Widget> _attention(
    AzTwoTone tone,
    SettingsLook look,
    VehiclePage page,
    bool may,
  ) {
    final says = page.vehicle.attention
        .where((a) => a.kind != 'OFF_ROAD' && a.text.isNotEmpty)
        .take(2)
        .toList();
    if (says.isEmpty) return const [];
    return [
      SettingsCard(
        tone: tone,
        children: [
          for (final a in says)
            SettingsRow(
              key: ValueKey('vehicle-says-${a.kind}'),
              look: look,
              icon: HugeIconsStroke.alert02,
              danger: a.kind == 'PAPER_ENDED',
              title: a.text,
              subtitle: switch (a.kind) {
                'PAPER_ENDING' ||
                'PAPER_ENDED' => 'Type the new date when you have the paper',
                'NO_SEAT_MAP' =>
                  may && page.plan != null
                      ? 'Draw the seat layout'
                      : 'Ask a fleet manager to draw the seats',
                _ => null,
              },
              onTap: may && a.kind == 'NO_SEAT_MAP' && page.plan != null
                  ? () => _layout(page)
                  : !may || a.paperId == null
                  ? null
                  : () {
                      for (final p in page.papers) {
                        if (p.id == a.paperId) _renew(page.vehicle, p);
                      }
                    },
            ),
        ],
      ),
      const SizedBox(height: 14),
    ];
  }

  void _renew(Vehicle v, Paper p) => _go(
    PaperSteps.renew(businessId: widget.businessId, vehicleId: v.id, paper: p),
  );

  List<Widget> _detailRows(SettingsLook look, VehiclePage page, bool may) {
    final v = page.vehicle;
    VoidCallback? ask(VehicleQuestion q) => may ? () => _correct(v, q) : null;
    return [
      if (may)
        SettingsRow(
          key: const ValueKey('vehicle-picture'),
          look: look,
          icon: HugeIconsStroke.image01,
          title: v.pictures.isEmpty ? 'Add a picture' : 'Change the picture',
          value: _sending ? 'Sending…' : null,
          onTap: () => _addPicture(v),
        ),
      if (may && v.pictures.isNotEmpty)
        SettingsRow(
          key: const ValueKey('vehicle-picture-remove'),
          look: look,
          icon: HugeIconsStroke.delete02,
          title: 'Remove the picture',
          onTap: () => _act(
            (api) => api.correct(v, {'imageUrls': v.pictures.skip(1).toList()}),
            'The picture is removed.',
          ),
        ),
      SettingsRow(
        key: const ValueKey('vehicle-kind-row'),
        look: look,
        icon: HugeIconsStroke.bus01,
        title: 'Kind',
        value: v.kindLabel,
        onTap: ask(VehicleQuestion.kind),
      ),
      SettingsRow(
        key: const ValueKey('vehicle-name-row'),
        look: look,
        icon: HugeIconsStroke.tag01,
        title: 'Make and model',
        value: v.make == null && v.model == null ? 'Not set' : v.name,
        onTap: ask(VehicleQuestion.name),
      ),
      SettingsRow(
        key: const ValueKey('vehicle-plate-row'),
        look: look,
        icon: HugeIconsStroke.creditCard,
        title: 'Number plate',
        value: v.plate ?? 'Not set',
        onTap: ask(VehicleQuestion.plate),
      ),
      SettingsRow(
        key: const ValueKey('vehicle-seats-row'),
        look: look,
        icon: HugeIconsStroke.userGroup,
        title: 'Seats',
        value: v.seats?.toString() ?? '—',
        subtitle: page.seatMapDecides ? 'Counted from the seat layout' : null,
        onTap: page.seatMapDecides ? null : ask(VehicleQuestion.seats),
      ),
      for (final p in page.papers)
        SettingsRow(
          key: ValueKey('paper-${p.id}'),
          look: look,
          icon: HugeIconsStroke.file01,
          danger: p.state == PaperState.ended,
          title: p.name,
          value: p.ends == null
              ? '—'
              : p.state == PaperState.ended
              ? 'Ended ${paperDay.format(p.ends!)}'
              : 'Until ${paperDay.format(p.ends!)}',
          onTap: may ? () => _renew(v, p) : null,
        ),
      if (may)
        SettingsRow(
          key: const ValueKey('paper-add'),
          look: look,
          icon: HugeIconsStroke.add01,
          title: 'Add a paper',
          subtitle: page.papers.isEmpty
              ? 'Azaman reminds you 30, 7 and 1 day before it ends'
              : null,
          onTap: () => _go(
            PaperSteps.add(businessId: widget.businessId, vehicleId: v.id),
          ),
        ),
    ];
  }
}
