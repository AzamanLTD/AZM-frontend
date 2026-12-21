import 'dart:convert';
import 'shift_cover.dart' show workplacePath;
import 'package:azaman/services/workplace_headers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/models/employee_models.dart';
import 'package:azaman/services/api_client.dart';

class WorkerTimeOffScreen extends ConsumerStatefulWidget {
  const WorkerTimeOffScreen({super.key});

  @override
  ConsumerState<WorkerTimeOffScreen> createState() =>
      _WorkerTimeOffScreenState();
}

class _WorkerTimeOffScreenState extends ConsumerState<WorkerTimeOffScreen> {
  bool _submitting = false;

  Future<void> _submitRequest() async {
    if (_submitting || _startDate == null || _endDate == null) return;
    final job = ref.read(activeWorkplaceProvider);
    setState(() => _submitting = true);
    try {
      final client = ref.read(apiClientProvider);
      final res = await client
          .post(workplacePath('/business-os/employees/time-off', job), {
            'type': _selectedType.name.toUpperCase(),
            'startDate': _wire(_startDate!),
            'endDate': _wire(_endDate!),
            'reason': _reasonController.text,
          }, headers: workplaceHeaders(job));
      if (!mounted || ref.read(activeWorkplaceProvider) != job) return;
      final body = jsonDecode(res.body);
      final row = body['request'];
      if (res.statusCode == 201 &&
          body['success'] == true &&
          row is Map &&
          (row['id'] as String?)?.isNotEmpty == true &&
          (row['businessProfileId'] == null ||
              job == null ||
              row['businessProfileId'] == job) &&
          row['type'] == _selectedType.name.toUpperCase() &&
          row['startDate'].toString().startsWith(_wire(_startDate!)) &&
          row['endDate'].toString().startsWith(_wire(_endDate!))) {
        ref.invalidate(myTimeOffProvider);
        _reasonController.clear();
        _startDate = null;
        _endDate = null;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Time off request submitted'),
              backgroundColor: Colors.green,
            ),
          );
        }
      } else {
        throw const FormatException();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Request unconfirmed. Check your requests before sending again.',
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  TimeOffType _selectedType = TimeOffType.personal;
  DateTime? _startDate, _endDate;
  String _wire(DateTime date) => date.toIso8601String().split('T').first;
  Future<void> _pickDates() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final job = ref.read(activeWorkplaceProvider);
    final range = await showDateRangePicker(
      context: context,
      firstDate: today,
      lastDate: DateTime(9999, 12, 31),
      helpText: 'Choose days off',
      saveText: 'Use dates',
      initialDateRange: _startDate == null || _startDate!.isBefore(today)
          ? null
          : DateTimeRange(start: _startDate!, end: _endDate!),
    );
    if (range != null && mounted && job == ref.read(activeWorkplaceProvider)) {
      setState(() {
        _startDate = range.start;
        _endDate = range.end;
      });
    }
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  final _reasonController = TextEditingController();

  @override
  Widget build(BuildContext context) {
    ref.listen(activeWorkplaceProvider, (prev, next) {
      if (prev != next) {
        _reasonController.clear();
        setState(() {
          _startDate = null;
          _endDate = null;
          _selectedType = TimeOffType.personal;
        });
      }
    });
    final colors = ref.watch(themeProvider).colors;
    final timeOffAsync = ref.watch(myTimeOffProvider);
    final employer = ref.watch(activeWorkplaceProvider) == null
        ? null
        : ref.watch(currentWorkplaceProvider)?.businessName;

    return Scaffold(
      backgroundColor: colors.scaffoldBackground,
      appBar: AppBar(
        title: const Text(
          'Time Off',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        backgroundColor: colors.surface,
        iconTheme: IconThemeData(color: colors.textPrimary),
      ),
      body: ListView(
        padding: navBandScrollPadding(context, base: const EdgeInsets.all(16)),
        children: [
          // Request form
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.border, width: 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Request Time Off',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 16),
                if (employer != null && employer.isNotEmpty) ...[
                  Text(
                    'Request for $employer',
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                // Type dropdown
                DropdownButtonFormField<TimeOffType>(
                  initialValue: _selectedType,
                  decoration: InputDecoration(
                    labelText: 'Type of leave',
                    labelStyle: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 12,
                    ),
                    filled: true,
                    fillColor: colors.scaffoldBackground,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: colors.border),
                    ),
                  ),
                  items: TimeOffType.values
                      .map(
                        (t) => DropdownMenuItem(
                          value: t,
                          child: Text(
                            t.name[0].toUpperCase() + t.name.substring(1),
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: _submitting
                      ? null
                      : (v) => setState(() => _selectedType = v!),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 52),
                      foregroundColor: colors.textPrimary,
                    ),
                    onPressed: _submitting ? null : _pickDates,
                    child: Text(
                      _startDate == null
                          ? 'Choose days off'
                          : _startDate == _endDate
                          ? _fmtDate(_startDate!)
                          : '${_fmtDate(_startDate!)} to ${_fmtDate(_endDate!)}',
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  enabled: !_submitting,
                  maxLength: 500,
                  controller: _reasonController,
                  maxLines: 2,
                  decoration: InputDecoration(
                    hintText: 'Reason (optional)',
                    hintStyle: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 13,
                    ),
                    filled: true,
                    fillColor: colors.scaffoldBackground,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: colors.border),
                    ),
                  ),
                  style: TextStyle(color: colors.textPrimary, fontSize: 14),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _submitting || _startDate == null
                        ? null
                        : _submitRequest,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colors.accent,
                      foregroundColor: colors.onAccent,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _submitting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.black,
                            ),
                          )
                        : const Text(
                            'Submit Request',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          // Existing requests
          Text(
            'My Requests',
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          timeOffAsync.when(
            loading: () =>
                Center(child: CircularProgressIndicator(color: colors.accent)),
            error: (_, __) => TextButton(
              onPressed: () => ref.invalidate(myTimeOffProvider),
              child: const Text('Could not load requests. Try again'),
            ),
            data: (requests) {
              if (requests.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text(
                      'No requests yet',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 14,
                      ),
                    ),
                  ),
                );
              }
              return Column(
                children: requests
                    .map((r) => _TimeOffTile(request: r, colors: colors))
                    .toList(),
              );
            },
          ),
        ],
      ),
    );
  }

  String _fmtDate(DateTime dt) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
  }
}

class _TimeOffTile extends StatelessWidget {
  final TimeOffRequest request;
  final dynamic colors;
  const _TimeOffTile({required this.request, required this.colors});

  @override
  Widget build(BuildContext context) {
    final statusColor = switch (request.status) {
      TimeOffStatus.approved => colors.success,
      TimeOffStatus.pending => colors.warning,
      TimeOffStatus.rejected => colors.danger,
      TimeOffStatus.cancelled => colors.textSecondary,
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border, width: 1),
      ),
      child: Row(
        children: [
          Icon(Icons.beach_access, color: colors.accent, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  request.type.name.toUpperCase(),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '${_fmtDate(request.startDate)} - ${_fmtDate(request.endDate)}',
                  style: TextStyle(color: colors.textSecondary, fontSize: 12),
                ),
                if (request.reason != null)
                  Text(
                    request.reason!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colors.textSecondary, fontSize: 11),
                  ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              request.status.name.toUpperCase(),
              style: TextStyle(
                color: statusColor,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _fmtDate(DateTime dt) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[dt.month - 1]} ${dt.day}';
  }
}
