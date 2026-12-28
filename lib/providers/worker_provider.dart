// =============================================================================
// WORKER PROVIDER — Riverpod state for the Worker Sub-Portal
// API pattern: jsonDecode(res.body) — matches BusinessService
// Endpoint convention: ApiClient.baseUrl already carries the '/api'
// prefix, so paths are written WITHOUT it (e.g. '/business-os/...').
// Writing '/api/business-os/...' doubles to '/api/api/...' → 404.
// =============================================================================

import 'package:azaman/config.dart';
import 'package:azaman/services/workplace_headers.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/models/employee_models.dart';
import 'package:azaman/services/business_service.dart';

/// Today's scheduled shift at a workplace, as the workplaces list reports it.
/// Null on a workplace means no shift is scheduled today, which does not stop
/// the member clocking in (owner decision, 16 Dec 2026).
class WorkplaceShift {
  const WorkplaceShift({
    required this.id,
    required this.start,
    required this.end,
    this.label,
  });

  final String id;
  final DateTime start;
  final DateTime end;
  final String? label;

  static WorkplaceShift? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final start = DateTime.tryParse('${raw['startTime']}');
    final end = DateTime.tryParse('${raw['endTime']}');
    final id = (raw['id'] ?? '').toString();
    if (start == null || end == null || id.isEmpty) return null;
    return WorkplaceShift(
      id: id,
      start: start,
      end: end,
      label: raw['shiftLabel']?.toString(),
    );
  }
}

/// One job the member holds: a business, its line of work and their role
/// there. A person with two or more jobs picks which one the hub shows.
///
/// The fields after [roleLabel] are a PROPOSED extension of
/// GET /business-os/employees/my-workplaces (the backend does not send them
/// yet). Every one is optional, and a missing value reads as unknown, never as
/// a made-up default: no device flag means "unknown", not "no device".
class Workplace {
  const Workplace({
    required this.id,
    required this.businessName,
    required this.vertical,
    required this.roleLabel,
    this.highestRole = false,
    this.todayShift,
    this.hasPresenceDevice,
    this.themeHex,
  });

  final String id;
  final String businessName;

  /// Eat, Shop, Stay, Ride or Fuel, as the server names the line of work.
  final String vertical;
  final String roleLabel;

  /// True for the highest employee role a business can give (General
  /// manager). That job opens on My Business, with On Shift one tap away.
  final bool highestRole;

  /// Today's scheduled shift, or null when there is none.
  final WorkplaceShift? todayShift;

  /// Whether the workplace has a presence device that can see the phone.
  /// Null when the server does not say. Clock-in works either way.
  final bool? hasPresenceDevice;

  /// The business's own Work colour (Store Studio), as "#RRGGBB". Null keeps
  /// the Seal blue default.
  final String? themeHex;

  factory Workplace.fromJson(Map<String, dynamic> j) => Workplace(
    id: (j['id'] ?? '').toString(),
    businessName: (j['businessName'] ?? '').toString(),
    vertical: (j['vertical'] ?? '').toString(),
    roleLabel: (j['roleLabel'] ?? '').toString(),
    highestRole: j['highestRole'] == true,
    todayShift: WorkplaceShift.fromJson(j['todayShift']),
    hasPresenceDevice: j['hasPresenceDevice'] is bool
        ? j['hasPresenceDevice'] as bool
        : null,
    themeHex: j['themeHex']?.toString(),
  );
}

/// A change of member can leave the default workplace id unchanged. Watch
/// both identities and clear Riverpod's retained value before the next read,
/// including when that read fails or the new member has no workplace.
FutureProvider<T> _workRecords<T>(T empty, Future<T> Function(Ref ref) load) {
  return FutureProvider<T>((ref) {
    ref.watch(authProvider.select((auth) => auth.user?.id));
    if (ref.state.hasValue) {
      ref.state = AsyncData(empty);
      ref.state = const AsyncLoading();
    }
    return load(ref);
  });
}

/// The job the member picked in the hub. Null means the server's default (the
/// first one it lists), which is also the only one for most people.
final activeWorkplaceProvider = StateProvider<String?>((ref) {
  ref.watch(authProvider.select((auth) => auth.user?.id));
  return null;
});

/// Only older servers without the listing endpoint need the dashboard
/// fallback. An empty list means the member has no active jobs.
class WorkplaceListUnsupported implements Exception {
  const WorkplaceListUnsupported();
}

final myWorkplacesProvider = _workRecords<List<Workplace>>(const [], (
  ref,
) async {
  final client = ref.read(apiClientProvider);
  try {
    final res = await client.get('/business-os/employees/my-workplaces');
    if (res.statusCode == 404) throw const WorkplaceListUnsupported();
    if (res.statusCode != 200) {
      throw const FormatException('Could not check workplaces.');
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final list = body['workplaces'];
    if (body['success'] == false || list is! List) {
      throw const FormatException('Invalid workplace list.');
    }
    final jobs = list
        .cast<Map<String, dynamic>>()
        .map(Workplace.fromJson)
        .toList();
    if (jobs.any((job) => job.id.trim().isEmpty)) {
      throw const FormatException('Missing workplace identity.');
    }
    return jobs;
  } on ApiException catch (error) {
    if (error.statusCode == 404) throw const WorkplaceListUnsupported();
    rethrow;
  }
});

/// The workplace the hub is showing: the picked one, else the first listed.
final currentWorkplaceProvider = Provider<Workplace?>((ref) {
  final all = ref.watch(myWorkplacesProvider).asData?.value ?? const [];
  if (all.isEmpty) return null;
  final id = ref.watch(activeWorkplaceProvider);
  if (id == null) return all.first;
  for (final workplace in all) {
    if (workplace.id == id) return workplace;
  }
  return null;
});

/// Use the job shown in Work even before the member uses the switcher.
/// An unscoped business request may otherwise resolve to a store they own.
final workBusinessIdProvider = Provider<String?>(
  (ref) =>
      ref.watch(activeWorkplaceProvider) ??
      ref.watch(currentWorkplaceProvider)?.id,
);

/// The business whose shifts the worker screens show: the picked workplace,
/// else the first listed. Null while the workplaces are unknown, when shifts
/// from several jobs cannot be told apart.
final scheduleBusinessIdProvider = Provider<String?>((ref) {
  final id = ref.watch(workBusinessIdProvider);
  // The demo names a job and its business differently; the server does not.
  return id != null && AppConfig.demoMode ? 'biz-$id' : id;
});

/// Adds the picked workplace to a worker path; nothing is added when none is
/// picked, so a server that does not know workplaces sees the same call.
String _at(Ref ref, String path) {
  final id = ref.watch(activeWorkplaceProvider);
  if (id == null) return path;
  final sep = path.contains('?') ? '&' : '?';
  return '$path${sep}workplace=${Uri.encodeQueryComponent(id)}';
}

/// The staff member's rights at their employer's business (null for owners
/// and customers). Drives the worker hub's Work section.
final staffAccessProvider = FutureProvider.autoDispose<StaffAccess?>((
  ref,
) async {
  ref.watch(authProvider.select((auth) => auth.user?.id));
  if (ref.state.hasValue) {
    ref.state = const AsyncData(null);
    ref.state = const AsyncLoading();
  }
  // A network error is distinct from a confirmed absence of staff access.
  final service = ref.watch(businessServiceProvider);
  var selected = ref.watch(workBusinessIdProvider);
  if (selected == null) {
    var retired = false;
    ref.onDispose(() => retired = true);
    try {
      final jobs = await ref.watch(myWorkplacesProvider.future);
      if (retired || jobs.isEmpty) return null;
      selected = jobs.first.id;
    } on WorkplaceListUnsupported {
      if (retired) return null;
      final employee = (await ref.watch(
        workerDashboardProvider.future,
      ))?.employee;
      if (retired ||
          employee == null ||
          employee.status != EmployeeStatus.active) {
        return null;
      }
      selected = employee.businessProfileId;
    }
  }
  final access = await service.getStaffAccess(workplaceId: selected);
  if (access != null &&
      access.business.id != selected &&
      !(AppConfig.demoMode && access.business.id == 'biz-$selected')) {
    throw const FormatException('The workplace could not be confirmed.');
  }
  return access;
});

final workerDashboardProvider = _workRecords<WorkerDashboard?>(null, (
  ref,
) async {
  final client = ref.read(apiClientProvider);
  final selected = ref.watch(activeWorkplaceProvider);
  if (selected != null &&
      !RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(selected)) {
    return null;
  }
  final res = await client.get(
    _at(ref, '/business-os/employees/my-dashboard'),
    headers: workplaceHeaders(selected),
  );
  final body = jsonDecode(res.body) as Map<String, dynamic>;
  if (res.statusCode != 200 ||
      body['success'] != true ||
      !body.containsKey('dashboard')) {
    throw const FormatException('Could not check your workplace.');
  }
  final dash = body['dashboard'];
  if (dash == null) return null;
  final dashboard = WorkerDashboard.fromJson(dash as Map<String, dynamic>);
  final employee = dashboard.employee;
  if (selected != null &&
      employee != null &&
      employee.businessProfileId != selected &&
      !(AppConfig.demoMode && employee.businessProfileId == 'biz-$selected')) {
    throw const FormatException('The dashboard belongs to another workplace.');
  }
  for (final shift in [dashboard.currentShift, dashboard.nextShift]) {
    if (shift == null || employee == null) continue;
    if ((shift.employeeId.isNotEmpty && shift.employeeId != employee.id) ||
        (shift.businessProfileId.isNotEmpty &&
            shift.businessProfileId != employee.businessProfileId)) {
      throw const FormatException('Could not confirm the shift assignment.');
    }
  }
  return dashboard;
});

final myEmployeeProvider = _workRecords<BusinessEmployee?>(null, (ref) async {
  final client = ref.read(apiClientProvider);
  final selected = ref.watch(activeWorkplaceProvider);
  try {
    final res = await client.get(
      _at(ref, '/business-os/employees/me'),
      headers: workplaceHeaders(selected),
    );
    if (res.statusCode != 200) return null;
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (body['success'] != true) return null;
    final emp = body['employee'];
    // The generic employee model defaults an unknown status to active.
    // A navigation entitlement requires an explicit server answer.
    if (emp is! Map<String, dynamic> ||
        emp['status'] != 'ACTIVE' ||
        (emp['businessProfileId']?.toString().trim() ?? '').isEmpty ||
        (emp['id']?.toString().trim() ?? '').isEmpty) {
      return null;
    }
    final employee = BusinessEmployee.fromJson(emp);
    if (selected != null &&
        employee.businessProfileId != selected &&
        !(AppConfig.demoMode &&
            employee.businessProfileId == 'biz-$selected')) {
      return null;
    }
    return employee;
  } catch (_) {
    return null;
  }
});

/// Every shift the member holds, at all their workplaces together: the server
/// does not narrow this list, so a screen keeps only the rows of
/// [scheduleBusinessIdProvider]. A failed read, or a row that cannot be read,
/// is an error and never an empty or shorter schedule.
final myShiftsProvider = _workRecords<List<Shift>>(const [], (ref) async {
  final client = ref.read(apiClientProvider);
  final res = await client.get(
    _at(ref, '/business-os/employees/my-shifts'),
    headers: workplaceHeaders(ref.watch(activeWorkplaceProvider)),
  );
  final Object? body = jsonDecode(res.body);
  if (res.statusCode != 200 ||
      body is! Map ||
      body['success'] != true ||
      body['shifts'] is! List) {
    throw const FormatException('Schedule unavailable.');
  }
  return [
    for (final raw in body['shifts'] as List)
      Shift.tryParse(raw) ??
          (throw const FormatException('A shift could not be read.')),
  ];
});

Future<Map<String, dynamic>> _workerRead(Ref ref, String path) async {
  final client = ref.watch(apiClientProvider);
  final workplace = ref.watch(activeWorkplaceProvider);
  final res = await client.get(
    _at(ref, path),
    headers: workplaceHeaders(workplace),
  );
  final data = jsonDecode(res.body);
  if (res.statusCode != 200 ||
      data is! Map<String, dynamic> ||
      data['success'] != true) {
    throw const FormatException('Work records unavailable.');
  }
  return data;
}

Future<List<T>> _personalRows<T>(
  Ref ref,
  String path,
  String key,
  T Function(Map<String, dynamic>) parse,
) async {
  final workplace = ref.watch(activeWorkplaceProvider);
  final body = await _workerRead(ref, path);
  final rows = body[key];
  if (rows is! List) throw const FormatException('Work records unavailable.');
  return rows.map<T>((row) {
    if (row is! Map<String, dynamic> ||
        row['id'] is! String ||
        (row['id'] as String).isEmpty ||
        (workplace != null &&
            !AppConfig.demoMode &&
            row['businessProfileId'] != null &&
            row['businessProfileId'] != workplace)) {
      throw const FormatException('Check your selected workplace.');
    }
    return parse(row);
  }).toList();
}

final myPayrollProvider = _workRecords<List<PayrollRecord>>(const [], (ref) {
  return _personalRows(
    ref,
    '/business-os/employees/my-payroll',
    'records',
    PayrollRecord.fromJson,
  );
});

final myEwaProvider = _workRecords<Map<String, dynamic>>(
  const <String, dynamic>{},
  (ref) async {
    final body = await _workerRead(ref, '/business-os/employees/my-earnings');
    final eligibility = body['ewaEligible'];
    if (body['ewaHistory'] is! List) {
      throw const FormatException('Earnings unavailable.');
    }
    return {
      ...body,
      'ewaEligible': eligibility is Map
          ? eligibility['eligible'] == true
          : eligibility == true,
    };
  },
);

final myFeedbackProvider = _workRecords<List<EmployeeFeedback>>(const [], (
  ref,
) {
  return _personalRows(
    ref,
    '/business-os/employees/my-feedback',
    'feedback',
    EmployeeFeedback.fromJson,
  );
});

final myTimeOffProvider = _workRecords<List<TimeOffRequest>>(const [], (ref) {
  return _personalRows(
    ref,
    '/business-os/time-off/my-requests',
    'requests',
    TimeOffRequest.fromJson,
  );
});
