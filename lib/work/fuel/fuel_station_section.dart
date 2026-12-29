// lib/work/fuel/fuel_station_section.dart
// =============================================================================
// STATION (Work mode, Fuel, real server): where each station is, when it is
// open, holiday hours, its phone and directions. The same facts as the business
// portal's Fuel stations page, read only.
//
// An attendant can match a driver's reference and amount at a station they
// manage. The availability board remains separate. A request needs no price
// and its acknowledgement records neither payment nor fuel delivered.
// =============================================================================

import 'dart:async';

import 'package:azaman/business_place/place_steps.dart';
import 'package:azaman/widgets/nav_transitions.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:azaman/business_fuel/fuel_board_body.dart';
import 'package:azaman/business_fuel/fuel_board_data.dart';
import 'package:azaman/config.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/work/fuel/fuel_requests.dart';
import 'package:azaman/work/fuel/fuel_station_data.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// Opens the phone's maps or dialler; false when nothing could open it.
final stationLaunchProvider = Provider<Future<bool> Function(Uri)>(
  (ref) =>
      (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
);

class FuelStationSection extends ConsumerStatefulWidget {
  const FuelStationSection({
    super.key,
    required this.access,
    required this.tone,
    this.clock = DateTime.now,
  });

  final StaffAccess access;
  final WorkTone tone;
  final DateTime Function() clock;

  @override
  ConsumerState<FuelStationSection> createState() => _FuelStationSectionState();
}

class _FuelStationSectionState extends ConsumerState<FuelStationSection>
    with WidgetsBindingObserver {
  /// Stations whose whole week is showing.
  final _expanded = <String>{};

  /// The outcome of the last tap, under the station it belongs to.
  ({String id, bool ok, String text})? _outcome;
  Timer? _clockTimer;
  late int _calendarDay;
  int _action = 0;

  int get _today =>
      widget.clock().toUtc().millisecondsSinceEpoch ~/
      Duration.millisecondsPerDay;

  @override
  void didUpdateWidget(FuelStationSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.access;
    if (before.business.id != _key.businessId ||
        before.business.bizId != _key.bizId ||
        before.can('locations.manage') != _manage) {
      _action++;
      _expanded.clear();
      _outcome = null;
      _calendarDay = _today;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _calendarDay = _today;
    // Keeps "Open now" true while the screen stays up.
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      // The server anchors the exception calendar to the Ghana day.
      final today = _today;
      if (today != _calendarDay) {
        _calendarDay = today;
        ref.invalidate(stationsProvider(_key));
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clockTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The clock stops and the hours may change while the app is away.
    if (state == AppLifecycleState.resumed) {
      _calendarDay = _today;
      ref.invalidate(stationsProvider(_key));
    }
  }

  bool get _manage => widget.access.can('locations.manage');

  StationsKey get _key => (
    businessId: widget.access.business.id,
    bizId: widget.access.business.bizId,
    manage: _manage,
  );

  void _tell(int action, String id, bool ok, String text) {
    if (mounted && action == _action) {
      setState(() => _outcome = (id: id, ok: ok, text: text));
    }
  }

  Future<void> _open(String id, Uri uri, String failure) async {
    final action = ++_action;
    setState(() => _outcome = null);
    var opened = false;
    try {
      opened = await ref.read(stationLaunchProvider)(uri);
    } catch (_) {
      // No app on this phone handles it.
    }
    if (!opened) _tell(action, id, false, failure);
  }

  Future<void> _copy(String id, String address) async {
    final action = ++_action;
    try {
      await Clipboard.setData(ClipboardData(text: address));
      _tell(action, id, true, 'Address copied.');
    } catch (_) {
      _tell(action, id, false, 'The address could not be copied.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final read = ref.watch(stationsProvider(_key));
    final stations = read.valueOrNull?.stations;
    void again() {
      ref.invalidate(stationsProvider(_key));
      if (widget.access.can(kFuelBoardRight)) {
        ref.invalidate(fuelBoardProvider(widget.access.business.id));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.access.can(kFuelBoardRight)) ...[
          if (!AppConfig.demoMode && _key.businessId.isNotEmpty)
            FuelRequests(
              key: ValueKey('fuel-requests-${_key.businessId}'),
              stationKey: _key,
              businessName: widget.access.business.businessName,
              clock: widget.clock,
            ),
          FuelBoardBody(
            key: const ValueKey('work-fuel-board'),
            canAudit: widget.access.can('audit.view'),
            businessId: widget.access.business.id,
            tone: AzTwoTone.of(ref.watch(themeProvider)),
            clock: widget.clock,
          ),
          const SizedBox(height: 20),
        ],
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  (stations?.length ?? 0) > 1 ? 'Stations' : 'Station',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('stations-refresh'),
              tooltip: 'Refresh station details',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: read.isLoading ? null : again,
              icon: Icon(
                HugeIconsStroke.refresh,
                size: 22,
                color: colors.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (stations != null) ...[
          if (read.hasError && !read.isLoading) ...[
            WorkNote(
              key: const ValueKey('stations-stale'),
              kind: WorkNoteKind.warning,
              icon: HugeIconsStroke.alert02,
              text:
                  '${stationErrorText(read.error!)} These are the details '
                  'loaded earlier.',
            ),
            const SizedBox(height: 12),
          ],
          if (stations.isEmpty)
            WorkNote(
              key: const ValueKey('stations-empty'),
              kind: WorkNoteKind.info,
              icon: HugeIconsStroke.location01,
              text: _manage
                  ? 'No station has been added.'
                  : 'No station is listed yet. Your manager can add one.',
            ),
          if (_manage && !read.hasError && !read.isLoading) ...[
            const SizedBox(height: 12),
            WorkButton(
              key: const ValueKey('stations-add'),
              label: 'Add a station',
              tone: widget.tone,
              kind: WorkButtonKind.quiet,
              onTap: () async {
                final key = _key;
                await pushWithHorizontalTransition<void>(
                  context,
                  WhereSteps.add(
                    businessId: key.businessId,
                    word: 'station',
                    first: stations.isEmpty,
                  ),
                );
                if (mounted && _key == key) again();
              },
            ),
            const SizedBox(height: 12),
          ],
          for (final s in stations)
            _card(s, colors, current: !read.hasError && !read.isLoading),
        ] else if (read.isLoading)
          Padding(
            key: const ValueKey('stations-loading'),
            padding: const EdgeInsets.all(32),
            child: AzLoadingRows(
              ink: widget.tone.seed,
              label: 'Loading station details',
            ),
          )
        else ...[
          WorkNote(
            key: const ValueKey('stations-problem'),
            kind: WorkNoteKind.warning,
            icon: HugeIconsStroke.alert02,
            text: stationErrorText(read.error ?? read.requireValue.refusal!),
          ),
          const SizedBox(height: 12),
          WorkButton(
            key: const ValueKey('stations-retry'),
            label: 'Try again',
            kind: WorkButtonKind.quiet,
            onTap: again,
          ),
        ],
        const SizedBox(height: 12),
        const WorkNote(
          key: ValueKey('stations-scope'),
          kind: WorkNoteKind.info,
          icon: HugeIconsStroke.fuelStation,
          text:
              'Check the driver’s reference and amount. Confirm payment separately at the station.',
        ),
      ],
    );
  }

  Widget _card(StationDetails s, AzamanColors colors, {required bool current}) {
    final place = s.place;
    final id = place.id;
    final shown = place.isActive;
    final address = s.address;
    final directions = place.directionsUrl;
    final dial = s.dial;
    final outcome = _outcome;

    return Container(
      key: ValueKey('station-$id'),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: ShapeDecoration(
        color: colors.surface,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(40),
          side: BorderSide(color: colors.border),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              WorkBadge(vertical: 'fuel', fill: widget.tone.upper),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      place.label.trim().isEmpty ? '—' : place.label,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      address.isEmpty ? '—' : address,
                      key: ValueKey('station-address-$id'),
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 14,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              if (address.isNotEmpty)
                IconButton(
                  key: ValueKey('station-copy-$id'),
                  tooltip: 'Copy address',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: () => _copy(id, address),
                  icon: Icon(
                    HugeIconsStroke.copy01,
                    size: 20,
                    color: colors.textSecondary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (!shown)
            WorkNote(
              key: ValueKey('station-hidden-$id'),
              kind: WorkNoteKind.warning,
              icon: HugeIconsStroke.viewOff,
              text: 'Deactivated. Customers do not see this station.',
            )
          else if (s.hasWeek || (s.specialDays?.isNotEmpty ?? false))
            _status(s.statusAt(widget.clock(), current: current), id),
          _hours(s, colors),
          if (shown) ..._special(s, colors),
          if (directions == null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'No map pin is set, so directions are not available.',
                key: ValueKey('station-no-pin-$id'),
                style: TextStyle(color: colors.textSecondary, fontSize: 13),
              ),
            ),
          const SizedBox(height: 8),
          _line(
            colors,
            'Phone',
            place.phoneNumber?.trim(),
            'station-phone-$id',
          ),
          if (directions != null || dial != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (directions != null)
                  Expanded(
                    child: WorkButton(
                      key: ValueKey('station-directions-$id'),
                      label: 'Directions',
                      tone: widget.tone,
                      icon: HugeIconsStroke.navigation03,
                      onTap: () => _open(
                        id,
                        Uri.parse(directions),
                        'No app on this phone could open directions.',
                      ),
                    ),
                  ),
                if (directions != null && dial != null)
                  const SizedBox(width: 12),
                if (dial != null)
                  Expanded(
                    child: WorkButton(
                      key: ValueKey('station-call-$id'),
                      label: 'Call',
                      kind: WorkButtonKind.quiet,
                      icon: HugeIconsStroke.call,
                      onTap: () =>
                          _open(id, dial, 'This phone could not start a call.'),
                    ),
                  ),
              ],
            ),
          ],
          if (outcome != null && outcome.id == id) ...[
            const SizedBox(height: 10),
            Semantics(
              liveRegion: true,
              child: WorkNote(
                key: ValueKey('station-outcome-$id'),
                kind: outcome.ok ? WorkNoteKind.info : WorkNoteKind.warning,
                icon: outcome.ok
                    ? HugeIconsStroke.copy01
                    : HugeIconsStroke.alert02,
                text: outcome.text,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _status(StationStatus status, String id) => WorkNote(
    key: ValueKey('station-status-$id'),
    kind: switch (status.open) {
      true => WorkNoteKind.confirmed,
      false => WorkNoteKind.warning,
      null => WorkNoteKind.info,
    },
    icon: HugeIconsStroke.clock01,
    text: status.text,
  );

  Widget _hours(StationDetails s, AzamanColors colors) {
    final id = s.place.id;
    if (!s.hasWeek) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text(
          'Opening hours are not set.',
          key: ValueKey('station-no-hours-$id'),
          style: TextStyle(color: colors.textSecondary, fontSize: 14),
        ),
      );
    }
    const names = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    final expanded = _expanded.contains(id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          expanded: expanded,
          child: InkWell(
            key: ValueKey('station-week-$id'),
            onTap: () => setState(
              () => expanded ? _expanded.remove(id) : _expanded.add(id),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Usual opening hours',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Icon(
                    expanded
                        ? HugeIconsStroke.arrowUp01
                        : HugeIconsStroke.arrowDown01,
                    size: 20,
                    color: colors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (expanded)
          for (final (i, day) in kStationDays.indexed)
            _line(colors, names[i], s.usual(day).text, 'station-$day-$id'),
      ],
    );
  }

  List<Widget> _special(StationDetails s, AzamanColors colors) {
    final id = s.place.id;
    final days = s.specialDays;
    if (days != null && days.isEmpty) return const [];
    return [
      const SizedBox(height: 4),
      Text(
        days == null
            ? 'Holiday hours did not load. Check before relying on these hours.'
            : 'Holiday and special hours',
        key: ValueKey('station-special-$id'),
        style: TextStyle(
          color: days == null ? colors.textSecondary : colors.textPrimary,
          fontWeight: days == null ? FontWeight.w500 : FontWeight.w700,
        ),
      ),
      for (final d in days ?? const <StationSpecialDay>[])
        _line(colors, d.label, d.hours.text, 'station-${d.date}-$id'),
    ];
  }

  Widget _line(AzamanColors colors, String label, String? value, String key) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Text(label, style: TextStyle(color: colors.textSecondary)),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                value == null || value.isEmpty ? '—' : value,
                key: ValueKey(key),
                textAlign: TextAlign.end,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );
}
