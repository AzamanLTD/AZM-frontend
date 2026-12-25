import 'dart:convert';

import 'package:azaman/business_ride/journey_act.dart';
import 'package:azaman/models/employee_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/workplace_headers.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// Whether somebody can be on a trip here at all: any active worker may be the
/// conductor of one.
bool ridesAt(BusinessEmployee? employee, String workplace) =>
    employee != null &&
    employee.businessProfileId == workplace &&
    employee.status == EmployeeStatus.active;

bool drivesAt(BusinessEmployee? employee, String workplace) =>
    employee != null &&
    employee.businessProfileId == workplace &&
    employee.status == EmployeeStatus.active &&
    (employee.role == EmployeeRole.driver ||
        employee.role == EmployeeRole.manager);

typedef DriverJob = ({String businessId, String employeeId});

const _unreadable = FormatException('Could not verify your journeys.');

String? _text(dynamic v) =>
    v is String && v.trim().isNotEmpty ? v.trim() : null;
DateTime _date(dynamic v) {
  final d = v is String ? DateTime.tryParse(v) : null;
  if (d == null || !d.isUtc) throw _unreadable;
  return d;
}

class DriverJourney {
  const DriverJourney(
    this.id,
    this.route,
    this.departure,
    this.arrival,
    this.plate,
    this.status,
    this.datedOnly, {
    this.tripId,
    this.state = '',
    this.drives = true,
    this.isHere = false,
  });
  final String id, route, plate, status;

  /// The trip it is for, and the server's own word for where it is.
  final String? tripId;
  final String state;

  /// Else they are the conductor.
  final bool drives;

  /// They said "I am here".
  final bool isHere;
  final DateTime departure;
  final DateTime? arrival;
  final bool datedOnly;

  static const _states = {
    'SCHEDULED': 'Scheduled',
    'ACTIVE': 'Scheduled',
    'DELAYED': 'Delayed',
    'BOARDING': 'Boarding',
    'DEPARTED': 'Departed',
  };
  static const _duties = {
    'ASSIGNED': 'Assigned',
    'CHECKED_IN': 'Checked in',
    'ON_DUTY': 'On duty',
  };

  static List<DriverJourney> read(Object? body, String businessId) {
    if (body is! Map || body['success'] != true || body['schedule'] is! List) {
      throw _unreadable;
    }
    final ids = <String>{};
    final list = <DriverJourney>[];
    for (final row in body['schedule'] as List) {
      // Older servers return an unscoped employee record. Never render it.
      if (row is! Map ||
          row['businessProfileId'] != businessId ||
          row.containsKey('employee') ||
          !row.containsKey('trip') ||
          !row.containsKey('vehicle')) {
        throw _unreadable;
      }
      final id = _text(row['id']);
      final duty = _duties[row['status']];
      if (id == null || !ids.add(id) || duty == null) throw _unreadable;
      final trip = row['trip'], vehicle = row['vehicle'];
      if (vehicle != null &&
          (vehicle is! Map || !vehicle.containsKey('licensePlate'))) {
        throw _unreadable;
      }
      final plate = _text(vehicle?['licensePlate']) ?? '—';
      final date = _date(row['assignmentDate']);
      if (trip == null) {
        list.add(
          DriverJourney(
            id,
            'No trip assigned',
            date,
            null,
            plate,
            duty,
            true,
            drives: row['role'] != 'CONDUCTOR',
          ),
        );
        continue;
      }
      if (trip is! Map ||
          _text(trip['id']) == null ||
          !_states.containsKey(trip['status'])) {
        throw _unreadable;
      }
      final start = _date(trip['departureAt']);
      final end = trip['arrivalAt'] == null ? null : _date(trip['arrivalAt']);
      final route =
          _text(trip['routeName']) ??
          [
            _text(trip['origin']) ?? '—',
            _text(trip['destination']) ?? '—',
          ].join(' to ');
      list.add(
        DriverJourney(
          id,
          route,
          start,
          end,
          plate,
          _states[trip['status']]!,
          false,
          tripId: _text(trip['id']),
          state: trip['status'] as String,
          drives: row['role'] != 'CONDUCTOR',
          isHere: row['status'] != 'ASSIGNED',
        ),
      );
    }
    return list..sort((a, b) => a.departure.compareTo(b.departure));
  }
}

final driverJourneysProvider = FutureProvider.autoDispose
    .family<List<DriverJourney>, DriverJob>((ref, job) async {
      final api = ref.watch(apiClientProvider);
      final response = await api.get(
        '/business-os/transit/drivers/my-schedule?view=work',
        headers: workplaceHeaders(job.businessId),
      );
      if (response.statusCode != 200) throw _unreadable;
      return DriverJourney.read(jsonDecode(response.body), job.businessId);
    });

class MyJourneys extends ConsumerStatefulWidget {
  const MyJourneys({super.key, required this.job, this.onlyWhenAny = false});
  final DriverJob job;

  /// For somebody who is on a trip now and then: nothing is shown until they
  /// are.
  final bool onlyWhenAny;
  @override
  ConsumerState<MyJourneys> createState() => _MyJourneysState();
}

class _MyJourneysState extends ConsumerState<MyJourneys>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(driverJourneysProvider(widget.job));
    }
  }

  bool expanded = false;
  @override
  Widget build(BuildContext context) {
    final provider = driverJourneysProvider(widget.job);
    final result = ref.watch(provider);
    final colors = ref.watch(themeProvider).colors;
    final rows = result.asData?.value;
    final when = DateFormat('EEE d MMM, HH:mm', 'en_US');
    if (widget.onlyWhenAny && (rows == null || rows.isEmpty)) {
      return const SizedBox.shrink();
    }
    final look = SettingsLook.of(AzTwoTone.of(ref.watch(themeProvider)));
    return Container(
      margin: widget.onlyWhenAny ? const EdgeInsets.only(top: 14) : null,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.border),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: colors.textPrimary, fontSize: 15, height: 1.4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: const Text(
                      'My journeys',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh journeys',
                  onPressed: result.isLoading
                      ? null
                      : () => ref.invalidate(provider),
                  icon: const Icon(HugeIconsStroke.refresh),
                ),
              ],
            ),
            if (result.isLoading)
              const LinearProgressIndicator(semanticsLabel: 'Loading journeys')
            else if (result.hasError || rows == null) ...[
              const Text('Your journeys could not be checked.'),
              TextButton(
                onPressed: () => ref.invalidate(provider),
                child: const Text('Try again'),
              ),
            ] else if (rows.isEmpty)
              const Text('No journeys assigned here.')
            else ...[
              const Text('Ghana time'),
              for (final row in rows.take(expanded ? rows.length : 3))
                Semantics(
                  container: true,
                  child: Padding(
                    key: ValueKey(row.id),
                    padding: const EdgeInsets.only(top: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          row.route,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          row.datedOnly
                              ? DateFormat(
                                  'EEE d MMM',
                                  'en_US',
                                ).format(row.departure)
                              : 'Leaves ${when.format(row.departure)}',
                        ),
                        if (!row.datedOnly)
                          Text(
                            'Arrives ${row.arrival == null ? '—' : when.format(row.arrival!)}',
                          ),
                        Text('${row.status} · Vehicle ${row.plate}'),
                        if (!row.drives) const Text('You are the conductor'),
                        if (row.isHere) const Text('You are here'),
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: JourneyAct(
                            businessId: widget.job.businessId,
                            journey: row,
                            look: look,
                            onDone: () => ref.invalidate(provider),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (rows.length > 3)
                TextButton(
                  onPressed: () => setState(() => expanded = !expanded),
                  child: Text(
                    expanded
                        ? 'Show fewer'
                        : 'Show all ${rows.length} journeys',
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
