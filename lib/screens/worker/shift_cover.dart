// =============================================================================
// SHIFT COVER — asking a colleague to take a shift, and offering to take one
//
// Shared by My shifts (Find cover) and Open shift swaps (Cover this shift).
// The server decides everything: who is asking (the session, never an id sent
// from here), whether the shift can still change hands, and which of two
// people was first. A shift moves only when a manager approves it in the
// portal, so nothing here ever shows one as handed over.
// =============================================================================

import 'dart:convert';

import 'package:azaman/utils/person_name.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/workplace_headers.dart';
import 'package:azaman/widgets/az_message.dart';

/// Adds the picked workplace to a worker path, as the other worker reads do.
String workplacePath(String path, String? workplaceId) => workplaceId == null
    ? path
    : '$path?workplace=${Uri.encodeQueryComponent(workplaceId)}';

/// One swap as the server reports it. A missing value stays unknown.
class ShiftCover {
  const ShiftCover({
    required this.id,
    required this.businessId,
    required this.shiftId,
    required this.status,
    required this.isMine,
    required this.canClaim,
    this.startRaw,
    this.endRaw,
    this.label,
    this.requesterName,
    this.claimerId,
    this.claimerName,
    this.reason,
    this.managerNote,
    this.blockedCode,
  });

  factory ShiftCover.fromJson(Map<String, dynamic> j) {
    final shift = j['requestingShift'];
    return ShiftCover(
      id: _text(j['id']) ?? '',
      businessId: _text(j['businessProfileId']) ?? '',
      shiftId: _text(j['requestingShiftId']) ?? '',
      status: _text(j['status']) ?? '',
      isMine: j['isMine'] == true,
      canClaim: j['canClaim'] == true,
      startRaw: shift is Map ? _text(shift['startTime']) : null,
      endRaw: shift is Map ? _text(shift['endTime']) : null,
      label: shift is Map ? _text(shift['shiftLabel']) : null,
      requesterName: _username(j['requestingEmployee']),
      claimerId: _text(j['claimingEmployeeId']),
      claimerName: _username(j['claimingEmployee']),
      reason: _text(j['reason']),
      managerNote: _text(j['managerNote']),
      blockedCode: _text(j['blockedCode']),
    );
  }

  final String id;
  final String businessId;
  final String shiftId;

  /// PENDING, APPROVED, REJECTED, CANCELLED or EXPIRED.
  final String status;

  /// The caller asked for this cover (true) or may take or has taken it.
  final bool isMine;
  final bool canClaim;

  /// The shift's times exactly as the server sent them. They go back with the
  /// claim, so the server can refuse a shift that has moved since.
  final String? startRaw;
  final String? endRaw;
  final String? label;
  final String? requesterName;
  final String? claimerId;
  final String? claimerName;
  final String? reason;
  final String? managerNote;
  final String? blockedCode;

  bool get isPending => status == 'PENDING';
  bool get isClaimed => claimerId != null;
  DateTime? get start => DateTime.tryParse(startRaw ?? '');
  DateTime? get end => DateTime.tryParse(endRaw ?? '');
  String get when => shiftWhen(start, end);
  String get requester => requesterName ?? 'A colleague';
  String get claimer => claimerName ?? 'A colleague';

  static String? _text(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  static String? _username(Object? employee) {
    final user = employee is Map ? employee['user'] : null;
    return user is Map ? _text(PersonName.of(user)) : null;
  }
}

/// "Thu 24 Dec, 08:00–16:00" in the phone's own time, or a dash.
String shiftWhen(DateTime? start, DateTime? end) {
  if (start == null || end == null) return '—';
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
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
  String time(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  final s = start.toLocal();
  final e = end.toLocal();
  return '${days[s.weekday - 1]} ${s.day} ${months[s.month - 1]}, '
      '${time(s)}–${time(e)}';
}

class ShiftCoverService {
  const ShiftCoverService(this._api);

  final ApiClient _api;

  /// The swaps the caller asked for or offered to cover, newest first.
  Future<List<ShiftCover>> mine(String? workplaceId) async {
    final res = await _api.get(
      workplacePath('/business-os/employees/my-shift-swaps', workplaceId),
      headers: workplaceHeaders(workplaceId),
    );
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (body['success'] != true) {
      throw const FormatException('Shift swaps were not returned.');
    }
    return (body['swaps'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .map(ShiftCover.fromJson)
        .toList();
  }

  /// Asks colleagues at [businessId], the shift's own workplace, for cover.
  Future<ShiftCover> request({
    required String shiftId,
    required String businessId,
    String? workplaceId,
  }) async {
    final res = await _api.post(
      workplacePath(
        '/business-os/employees/shifts/${Uri.encodeComponent(shiftId)}/request-swap',
        workplaceId,
      ),
      <String, dynamic>{},
      headers: workplaceHeaders(businessId),
    );
    return _confirmed(res.body, (swap) => swap.shiftId == shiftId);
  }

  /// Offers to cover [cover]. The body names no person: the server takes the
  /// caller from the session.
  Future<ShiftCover> claim(ShiftCover cover, {String? workplaceId}) async {
    final res = await _api.post(
      workplacePath(
        '/business-os/shifts/swaps/${Uri.encodeComponent(cover.id)}/claim',
        workplaceId,
      ),
      {'expectedStartTime': cover.startRaw, 'expectedEndTime': cover.endRaw},
      headers: workplaceHeaders(cover.businessId),
    );
    return _confirmed(
      res.body,
      (swap) => swap.id == cover.id && swap.isClaimed,
    );
  }

  /// Only an answer that names this swap, waiting, counts as done.
  static ShiftCover _confirmed(String raw, bool Function(ShiftCover) matches) {
    final body = jsonDecode(raw) as Map<String, dynamic>;
    final swap = body['swap'];
    if (body['success'] == true && swap is Map<String, dynamic>) {
      final cover = ShiftCover.fromJson(swap);
      if (cover.id.isNotEmpty && cover.isPending && matches(cover)) {
        return cover;
      }
    }
    throw const FormatException('The server did not confirm the change.');
  }
}

final shiftCoverServiceProvider = Provider<ShiftCoverService>(
  (ref) => ShiftCoverService(ref.watch(apiClientProvider)),
);

/// Fails when the server cannot be read, so a screen can say so instead of
/// offering an action on a state it does not know.
final myShiftCoversProvider = FutureProvider.autoDispose<List<ShiftCover>>(
  (ref) => ref
      .watch(shiftCoverServiceProvider)
      .mine(ref.watch(activeWorkplaceProvider)),
);

/// What to tell the member when asking or offering did not go through.
String shiftCoverError(Object error) {
  if (error is ApiException) {
    switch (error.code) {
      case 'SWAP_ALREADY_REQUESTED':
        return 'You have already asked for cover for this shift.';
      case 'SWAP_CLAIMED_BY_YOU':
        return 'You have already offered to cover this shift.';
      case 'SWAP_ALREADY_CLAIMED':
      case 'SWAP_CLOSED':
      case 'SWAP_NOT_FOUND':
        return 'Someone else has taken this shift, or it is no longer open.';
      case 'SHIFT_CHANGED':
        return 'This shift has changed. Check the new details first.';
      case 'SHIFT_STARTED':
      case 'SHIFT_NOT_SCHEDULED':
        return 'This shift has started or is no longer scheduled.';
      case 'SHIFT_OVERLAP':
        return 'You already have a shift, or an offer to cover one, at this time.';
      case 'OWN_SWAP':
        return 'This is your own shift.';
      case 'NOT_YOUR_SHIFT':
      case 'SHIFT_NOT_FOUND':
        return 'This shift is no longer on your schedule.';
      case 'NOT_ACTIVE_EMPLOYEE':
        return 'You are not active staff at this workplace.';
    }
    if (error.statusCode >= 400 && error.statusCode < 500) {
      return error.message;
    }
  }
  return 'We could not confirm that this went through. Check the list before you try again.';
}

void showShiftCoverMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(azMessage(message));
}

/// A line that says something could not be read, with a way to try again.
class ShiftCoverRetry extends StatelessWidget {
  const ShiftCoverRetry({
    super.key,
    required this.colors,
    required this.message,
    required this.onRetry,
  });

  final AzamanColors colors;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            message,
            style: TextStyle(color: colors.textSecondary, fontSize: 13),
          ),
        ),
        TextButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    ),
  );
}
