// =============================================================================
// WORKER PROVIDER — Riverpod state for the Worker Sub-Portal
// API pattern: jsonDecode(res.body) — matches BusinessService
// Endpoint convention: ApiClient.baseUrl already carries the '/api'
// prefix, so paths are written WITHOUT it (e.g. '/business-os/...').
// Writing '/api/business-os/...' doubles to '/api/api/...' → 404.
// =============================================================================

import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/models/employee_models.dart';
import 'package:azaman/services/business_service.dart';

/// One job the member holds: a business, its line of work and their role
/// there. A person with two or more jobs picks which one the hub shows.
class Workplace {
  const Workplace({
    required this.id,
    required this.businessName,
    required this.vertical,
    required this.roleLabel,
  });

  final String id;
  final String businessName;

  /// Eat, Shop, Stay, Ride or Fuel, as the server names the line of work.
  final String vertical;
  final String roleLabel;

  factory Workplace.fromJson(Map<String, dynamic> j) => Workplace(
    id: (j['id'] ?? '').toString(),
    businessName: (j['businessName'] ?? '').toString(),
    vertical: (j['vertical'] ?? '').toString(),
    roleLabel: (j['roleLabel'] ?? '').toString(),
  );
}

/// The job the member picked in the hub. Null means the server's default (the
/// first one it lists), which is also the only one for most people.
final activeWorkplaceProvider = StateProvider<String?>((ref) => null);

/// GET /business-os/employees/my-workplaces. A server that does not list
/// workplaces answers with an error and the list is empty, so no switcher
/// shows and the hub works as it always has.
final myWorkplacesProvider = FutureProvider<List<Workplace>>((ref) async {
  final client = ref.read(apiClientProvider);
  try {
    final res = await client.get('/business-os/employees/my-workplaces');
    if (res.statusCode != 200) return [];
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final list = body['workplaces'] as List<dynamic>? ?? [];
    return list
        .whereType<Map<String, dynamic>>()
        .map(Workplace.fromJson)
        .toList();
  } catch (_) {
    return [];
  }
});

/// The workplace the hub is showing: the picked one, else the first listed.
final currentWorkplaceProvider = Provider<Workplace?>((ref) {
  final all = ref.watch(myWorkplacesProvider).valueOrNull ?? const [];
  if (all.isEmpty) return null;
  final id = ref.watch(activeWorkplaceProvider);
  return all.firstWhere((w) => w.id == id, orElse: () => all.first);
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
  try {
    return await ref
        .watch(businessServiceProvider)
        .getStaffAccess(workplaceId: ref.watch(activeWorkplaceProvider));
  } catch (_) {
    // A failed lookup shows no work tiles; the server refuses anyway.
    return null;
  }
});

final workerDashboardProvider = FutureProvider<WorkerDashboard?>((ref) async {
  final client = ref.read(apiClientProvider);
  try {
    final res = await client.get(
      _at(ref, '/business-os/employees/my-dashboard'),
    );
    if (res.statusCode != 200) return null;
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (body['success'] != true) return null;
    final dash = body['dashboard'];
    if (dash == null) return null;
    return WorkerDashboard.fromJson(dash as Map<String, dynamic>);
  } catch (_) {
    return null;
  }
});

final myEmployeeProvider = FutureProvider<BusinessEmployee?>((ref) async {
  final client = ref.read(apiClientProvider);
  try {
    final res = await client.get(_at(ref, '/business-os/employees/me'));
    if (res.statusCode != 200) return null;
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (body['success'] != true) return null;
    final emp = body['employee'];
    if (emp == null) return null;
    return BusinessEmployee.fromJson(emp as Map<String, dynamic>);
  } catch (_) {
    return null;
  }
});

final myShiftsProvider = FutureProvider<List<Shift>>((ref) async {
  final client = ref.read(apiClientProvider);
  try {
    final res = await client.get(_at(ref, '/business-os/employees/my-shifts'));
    if (res.statusCode != 200) return [];
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final list = body['shifts'] as List<dynamic>? ?? [];
    return list.map((s) => Shift.fromJson(s as Map<String, dynamic>)).toList();
  } catch (_) {
    return [];
  }
});

final myPayrollProvider = FutureProvider<List<PayrollRecord>>((ref) async {
  final client = ref.read(apiClientProvider);
  try {
    final res = await client.get(_at(ref, '/business-os/employees/my-payroll'));
    if (res.statusCode != 200) return [];
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final list = body['records'] as List<dynamic>? ?? [];
    return list
        .map((r) => PayrollRecord.fromJson(r as Map<String, dynamic>))
        .toList();
  } catch (_) {
    return [];
  }
});

final myEwaProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  final client = ref.read(apiClientProvider);
  try {
    final res = await client.get(
      _at(ref, '/business-os/employees/my-earnings'),
    );
    if (res.statusCode != 200) return {};
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    return {
      'ewaAvailable': (body['ewaAvailable'] as num?)?.toDouble() ?? 0,
      'accruedWages': (body['accruedWages'] as num?)?.toDouble() ?? 0,
      'withdrawnEarly': (body['withdrawnEarly'] as num?)?.toDouble() ?? 0,
      'ewaEligible': body['ewaEligible'] ?? false,
      'ewaHistory': body['ewaHistory'] ?? [],
    };
  } catch (_) {
    return {};
  }
});

final myFeedbackProvider = FutureProvider<List<EmployeeFeedback>>((ref) async {
  final client = ref.read(apiClientProvider);
  try {
    final res = await client.get(
      _at(ref, '/business-os/employees/my-feedback'),
    );
    if (res.statusCode != 200) return [];
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final list = body['feedback'] as List<dynamic>? ?? [];
    return list
        .map((f) => EmployeeFeedback.fromJson(f as Map<String, dynamic>))
        .toList();
  } catch (_) {
    return [];
  }
});

final myTimeOffProvider = FutureProvider<List<TimeOffRequest>>((ref) async {
  final client = ref.read(apiClientProvider);
  try {
    final res = await client.get(_at(ref, '/business-os/time-off/my-requests'));
    if (res.statusCode != 200) return [];
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final list = body['requests'] as List<dynamic>? ?? [];
    return list
        .map((t) => TimeOffRequest.fromJson(t as Map<String, dynamic>))
        .toList();
  } catch (_) {
    return [];
  }
});
